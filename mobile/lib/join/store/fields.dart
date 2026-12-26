import "package:caffeine/caffeine.dart";
import "package:flutter/widgets.dart";

final nameField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose).run((_) => controller.dispose());
  return controller;
});

final digitsToggled = Event<void>();

final digitsShown = Store<bool>.accum((ctx) {
  ctx.on(digitsToggled).set((_) => !ctx.current);
  return false;
});

final pinField = Store<TextEditingController>.accum((ctx) {
  final controller = TextEditingController();
  ctx.on(ctx.dispose).run((_) => controller.dispose());
  return controller;
});
