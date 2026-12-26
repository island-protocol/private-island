import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:flutter/services.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pbgrpc.dart";
import "package:island/lock/model/phrase.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/members/model/recovery.dart";
import "package:island/members/store/calls.dart";
import "package:island/members/store/lock.dart";
import "package:island/members/store/members.dart";

final recoveryStarted = Event<void>();
final recoveryCopied = Event<void>();
final recoverySaved = Event<void>();
final recoveryClosed = Event<void>();

const recoveryName = "recovery phrase";

Future<IList<String>> loadWordlist() async =>
    (await rootBundle.loadString("assets/bip39/english.txt"))
        .split("\n")
        .map((word) => word.trim())
        .where((word) => word.isNotEmpty)
        .toIList();

final recovery = Store<Recovery>.accum((ctx) {
  ctx
    ..on(recoveryStarted).drop((_) async* {
      final entropy = Bip39.fresh();
      final words = (await loadWordlist()).phrase(entropy);
      entropy.wipe();
      yield (_) => Recovery.shown(words);
    })
    ..on(recoveryCopied).drop((_) async* {
      if (ctx.current case RecoveryShown(:final words)) {
        await tunnel(ctx)
            .copySecret(words.join(" "), const Duration(seconds: 60));
      }
    })
    ..on(recoverySaved).drop((_) async* {
      final words = switch (ctx.current) {
        RecoveryShown(:final words) || RecoveryFailed(:final words) => words,
        _ => null,
      };
      if (words == null) {
        return;
      }
      yield (_) => Recovery.saving(words);
      if ((await loadWordlist()).read(words.join(" ")) case PhraseEntropy(
        :final entropy,
      )) {
        final seeds = entropy.recoverySeeds;
        entropy.wipe();
        try {
          final public = await tunnel(ctx).lockPublicFromSeeds(seeds);
          final key = LockKey(
            name: recoveryName,
            ed25519: public.ed25519,
            mlDsa: public.mlDsa,
            recovery: true,
          );
          await ctx.island(
            (client) => client.offerLockKey(OfferLockKeyRequest(key: key)),
          );
          final trusting = ctx.read(canSign);
          if (trusting) {
            trustAsked(ctx, key);
          }
          yield (_) => Recovery.done(trusting: trusting, check: key.shown);
        } on Object catch (error) {
          yield (_) => Recovery.failed(words: words, detail: "$error");
        } finally {
          seeds.wipe();
        }
      }
    })
    ..on(recoveryClosed).set((_) => const Recovery.idle());
  return const Recovery.idle();
});
