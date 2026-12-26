import "package:caffeine/caffeine.dart";
import "package:flutter/services.dart";
import "package:flutter/widgets.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";
import "package:island/members/store/listing_steps.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/proposal_steps.dart";

final rosterAsked = Event<void>();
final approveAsked = Event<Member>();
final removeAsked = Event<Admitted>();
final renameAsked = Event<({Admitted member, String name})>();
final dismissAsked = Event<Member>();
final trustAsked = Event<LockKey>();
final networkTrustAsked = Event<Deployment>();
final lockOfferAsked = Event<String>();
final countersignAsked = Event<SignedRoster>();
final rosterSigned = Event<SignedRoster>();

final renameField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose).run((_) => controller.dispose());
  return controller;
});

final listing = Store<Listing>.accum((ctx) {
  ctx
    ..on(rosterAsked).restart((_) => ctx.listed())
    ..on(trusted).restart((_) => ctx.listed())
    ..on(approveAsked).queue(
      (member) =>
          ctx.signing("Let ${member.name} join your island", (next, mine) {
            next.members.add(
              Admitted(
                name: member.name,
                publicKey: member.publicKey,
                address: member.address,
                approvedBy: mine.fingerprint,
              ),
            );
          }),
    )
    ..on(removeAsked).queue(
      (member) => ctx.signing("Remove ${member.name} from your island", (
        next,
        _,
      ) {
        next.members.removeWhere((each) => each.publicKey == member.publicKey);
      }),
    )
    ..on(renameAsked).queue(
      (asked) => ctx.signing(
        "Rename ${asked.member.name} to ${asked.name}",
        (next, _) => next.rename(asked.member.publicKey, asked.name),
      ),
    )
    ..on(trustAsked).queue(
      (key) => ctx.signing("Let ${key.named} approve devices", (next, _) {
        if (key.recovery) {
          next.lockKeys.removeWhere((each) => each.recovery);
        }
        next.lockKeys.add(key);
      }),
    )
    ..on(networkTrustAsked).queue(ctx.networkTrusted)
    ..on(rosterSigned).queue(ctx.submitted)
    ..on(countersignAsked).queue(ctx.countersigned)
    ..on(dismissAsked).queue((member) async* {
      yield (_) => ctx.busy("Turning ${member.name} away…");
      try {
        await ctx.island(
          (client) =>
              client.dismiss(DismissRequest(publicKey: member.publicKey)),
        );
      } on Object catch (error) {
        yield* ctx.listed("${member.name} is still waiting.", "$error");
        return;
      }
      yield* ctx.listed();
    })
    ..on(lockOfferAsked).drop((name) async* {
      yield (_) => ctx.busy("Getting this device ready to approve…");
      try {
        final made = await tunnel(ctx).lockCreate();
        ownLockAsked(ctx);
        await ctx.island(
          (client) => client.offerLockKey(
            OfferLockKeyRequest(
              key: LockKey(
                name: name,
                ed25519: made.ed25519,
                mlDsa: made.mlDsa,
              ),
            ),
          ),
        );
      } on PlatformException catch (error) {
        yield* ctx.listed(
          "This device can't approve.",
          error.message ?? error.code,
        );
        return;
      } on GrpcError catch (error) {
        yield* ctx.listed(
          "This device can't approve.",
          error.message ?? error.codeName,
        );
        return;
      }
      yield* ctx.listed();
    });
  rosterAsked(ctx);
  return const Listing.loading();
});
