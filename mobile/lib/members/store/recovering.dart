import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:flutter/widgets.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/lock/model/phrase.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/recovery.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";
import "package:island/members/store/recovery.dart";

final recoverOpened = Event<void>();

final phraseField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose).run((_) => controller.dispose());
  return controller;
});
final phraseTyped = Event<({SignedRoster proposal, String typed})>();

final recovering = Store<Recovering>.accum((ctx) {
  Stream<Edit<Recovering>> countersigned(
    SignedRoster proposal,
    Uint8List seeds,
  ) async* {
    final at = ctx.read(deployment);
    final expected = ctx.read(recoveryKey);
    final public = await tunnel(ctx).lockPublicFromSeeds(seeds);
    final key = LockKey(ed25519: public.ed25519, mlDsa: public.mlDsa);
    if (expected == null || !key.same(expected)) {
      yield (_) => const Recovering.wrong(
        "These words aren't your island's recovery phrase.",
      );
      return;
    }
    final checked = at == null
        ? null
        : await proposal.proposed(
            current: ctx.read(trusted)?.signed,
            deployment: at,
            tunnel: tunnel(ctx),
          );
    if (checked == null || checked.valid.any((each) => each.same(key))) {
      yield (_) => const Recovering.wrong(
        "This change could not be checked, so it was not confirmed.",
      );
      return;
    }
    final signature = await tunnel(
      ctx,
    ).lockSignWithSeeds(seeds, SignedRosterCheck.signedBytes(proposal.roster));
    rosterSigned(
      ctx,
      proposal.deepCopy()
        ..countersignatures.add(
          Countersignature(
            signer: key.fingerprint,
            ed25519Signature: signature.ed25519,
            mlDsaSignature: signature.mlDsa,
          ),
        ),
    );
    ctx.read(phraseField).clear();
    yield (_) => const Recovering.done();
  }

  ctx
    ..on(recoverOpened).parallel((_) async* {
      ctx.read(phraseField).clear();
      yield (_) => const Recovering.idle();
    })
    ..on(phraseTyped).drop((typed) async* {
      yield (_) => const Recovering.working();
      switch ((await loadWordlist()).read(typed.typed)) {
        case PhraseCount(:final words):
          yield (_) => Recovering.wrong(
            "A recovery phrase has 24 words. This has $words.",
          );
        case PhraseUnknown(:final word):
          yield (_) => Recovering.wrong(
            "“$word” isn't one of the recovery words. Check the spelling.",
          );
        case PhraseChecksum():
          yield (_) => const Recovering.wrong(
            "These words don't fit together. Check them for a typo.",
          );
        case PhraseEntropy(:final entropy):
          final seeds = entropy.recoverySeeds;
          entropy.wipe();
          try {
            yield* countersigned(typed.proposal, seeds);
          } on Object catch (error) {
            yield (_) => Recovering.wrong(
              "Couldn't confirm with these words.",
              detail: "$error",
            );
          } finally {
            seeds.wipe();
          }
      }
    });
  return const Recovering.idle();
});
