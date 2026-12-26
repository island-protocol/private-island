import "dart:async";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/keys.dart";
import "package:island/follow/local.dart";
import "package:island/island/edge.dart";
import "package:island/island/model/held.dart";
import "package:island/island/store/sampler.dart";
import "package:island/logs/store/shipping.dart";
import "package:island_tunnel/island_tunnel.dart";

final chainAsked = Event<String>();
final rejoinAsked = Event<String>();
final edgeRejoined = Event<String>();

class Rejoiner {
  Rejoiner();

  /// The second the last rejoin was issued at, taken before it is sent: the
  /// edge may have taken it even when its answer was lost.
  var _issued = 0;

  Future<bool> rejoin(StoreAcc<Object?> ctx) async {
    final at = ctx.read(deployment);
    final own = ctx.read(ownKey);
    if (ctx.read(held) case HeldMember(:final edgeBase)
        when at != null && own != null) {
      _issued = Edge.rejoinIssued(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        _issued,
      );
      await Edge.rejoin(at, own, edgeBase, _issued);
      edgeRekeyed(ctx, edgeBase);
      edgeRejoined(ctx, edgeBase);
      return true;
    }
    return false;
  }
}

final rejoiner = Store<Rejoiner>.accum((_) => Rejoiner());

final wakeChain = Store<void>.accum((ctx) {
  final changes = tunnel(ctx)
      .networkChanges()
      .listen((own) => networkChanged(ctx, own.toIList()));
  Future<void> rejoin(String why) async {
    try {
      if (await rejoiner(ctx).rejoin(ctx)) {
        note(ctx, "follow", "$why: rejoined the edge on the base key");
      }
    } on Object catch (error) {
      note(
        ctx,
        "follow",
        "$why: the edge was not rejoined: ${described(error)}; again on the "
            "next event",
      );
    }
  }

  ISet<String> alive = const ISetConst({});
  TunnelState? state;
  ctx
    ..on(ctx.dispose).parallel((_) async* {
      await changes.cancel();
    })
    ..on(networkChanged).run((_) => chainAsked(ctx, "the network changed"))
    ..on(deviceWoke).run((_) => chainAsked(ctx, "the device woke"))
    ..on(tunnelStarted).run((_) => chainAsked(ctx, "the tunnel started"))
    ..on(systemRead).run((read) {
      final before = state;
      state = read.state;
      // A tunnel the system started, not the app: one already connected when
      // the app starts, or one the system brought back after replacing the
      // extension in an upgrade. It runs on the keys it was saved with, so the
      // start chain runs for it as for any start.
      if (read.state == TunnelState.connected &&
          before != TunnelState.connected) {
        chainAsked(ctx, "the tunnel is connected");
      }
    })
    ..on(chainAsked).restart((why) async* {
      if (!ctx.read(active)) {
        return;
      }
      await rejoin(why);
      pairingDue(ctx);
      homeDirectoryDue(ctx);
      shippingDue(ctx);
    })
    ..on(rejoinAsked).drop((why) async* {
      if (ctx.read(active)) {
        await rejoin(why);
      }
    })
    ..on(links).run((now) {
      final before = alive;
      alive = now;
      final current = ctx.read(plan);
      if (current == null) {
        return;
      }
      final home = current.hub.publicKey;
      final edge = current.edge.publicKey;
      if (before.contains(edge) && !now.contains(edge)) {
        rejoinAsked(ctx, "the edge link went silent");
      }
      if (before.contains(home) && !now.contains(home)) {
        note(ctx, "follow", "the home link went silent: pairing again now");
        pairingDue(ctx);
      }
      if (!before.contains(home) && now.contains(home)) {
        homeDirectoryDue(ctx);
      }
    });
});
