import "dart:io";

import "package:caffeine/caffeine.dart";
import "package:island/follow/follower.dart";
import "package:island/island/store/following.dart";
import "package:island/island/store/sampler.dart";
import "package:island_tunnel/island_tunnel.dart";

final extensionRead = Event<({ExtensionState? state})>();
final extensionAsked = Event<void>();

final systemExtension = Store<ExtensionState?>.accum((ctx) {
  if (!Platform.isMacOS) {
    return null;
  }
  ctx
    ..on(extensionAsked).drop((_) async* {
      try {
        extensionRead(ctx, (state: await tunnel(ctx).extension()));
      } on Object catch (error) {
        note(
          ctx,
          "follow",
          "reading the network extension: ${described(error)}",
        );
      }
    })
    ..on(statusAsked).run((_) => extensionAsked(ctx))
    ..on(systemRead).run((_) => extensionAsked(ctx))
    ..on(deviceWoke).run((_) => extensionAsked(ctx))
    ..on(extensionRead).set((read) => read.state);
  extensionAsked(ctx);
  return null;
});
