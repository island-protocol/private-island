import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:grpc/grpc.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/calls.dart";

final inviteAsked = Event<String>();
final inviteCopied = Event<String>();

const askFor = Duration(seconds: 30);

final inviting = Store<Inviting>.accum((ctx) {
  ctx
    ..on(inviteCopied).drop((text) async* {
      await tunnel(ctx).copySecret(text, const Duration(minutes: 10));
    })
    ..on(inviteAsked).restart((named) async* {
      final slot = named.isEmpty ? null : named;
      final what = slot ?? "any device";
      note(ctx, "members", "add a device: asked for $what");
      yield (_) => Inviting.working(slot: slot);
      try {
        final made = await ctx
            .island((client) {
              note(ctx, "members", "add a device: asking the edge");
              return client.invite(InviteRequest(pin: true, slot: slot));
            })
            .timeout(askFor);
        note(ctx, "members", "add a device: code made for $what");
        yield (_) => Inviting.open(made, slot: slot);
      } on GrpcError catch (error) {
        note(
          ctx,
          "members",
          "add a device: the edge answered ${error.codeName}: ${error.message}",
          error: true,
        );
        yield (_) =>
            Inviting.failed(error.message ?? error.codeName, slot: slot);
      } on TimeoutException {
        note(ctx, "members", "add a device: no answer in time", error: true);
        yield (_) => Inviting.failed(
          "No answer from the island within ${askFor.inSeconds} seconds.",
          slot: slot,
        );
      } on Object catch (error) {
        note(ctx, "members", "add a device: failed: $error", error: true);
        yield (_) => Inviting.failed("$error", slot: slot);
      }
    });
  return const Inviting.idle();
});
