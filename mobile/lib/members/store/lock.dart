import "package:caffeine/caffeine.dart";
import "package:collection/collection.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island_tunnel/island_tunnel.dart";

final ownLockAsked = Event<void>();

final ownLock = Store<LockKey?>.accum((ctx) {
  ctx.on(ownLockAsked).drop((_) async* {
    if (await tunnel(ctx).lockPublic() case final LockPublic found) {
      yield (_) => LockKey(ed25519: found.ed25519, mlDsa: found.mlDsa);
    }
  });
  ownLockAsked(ctx);
  return null;
});

final lockKeys = Store<IList<LockKey>>.derive(
  (ctx) =>
      trusted(ctx)?.roster.lockKeys.toIList() ??
      deployment(ctx)?.genesis ??
      const IListConst<LockKey>([]),
);

final canSign = Store<bool>.derive((ctx) {
  final mine = ownLock(ctx);
  return mine != null && lockKeys(ctx).any((key) => key.same(mine));
});

final recoveryKey = Store<LockKey?>.derive(
  (ctx) => lockKeys(ctx).firstWhereOrNull((key) => key.recovery),
);

extension SameLockKey on LockKey {
  bool same(LockKey other) =>
      const ListEquality<int>().equals(fingerprint, other.fingerprint);
}
