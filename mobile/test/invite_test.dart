import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_caffeine/flutter_caffeine.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/app/name.dart";
import "package:island/app/theme.dart";
import "package:island/follow/follower.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/model/deployment.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/inviting.dart";
import "package:island/members/store/members.dart";
import "package:island/members/widget/invite_screen.dart";
import "package:material_ui/material_ui.dart";

final _code = InviteResponse(
  code: "invitation",
  pin: "1234",
  expiresUnix: Int64(1800000000),
);

final _noDeployment = Store<Deployment?>.accum(
  (_) => null,
  debugLabel: "noDeployment",
);

final _asked = Store<Inviting>.accum((ctx) {
  ctx.on(inviteAsked, (named) async* {
    yield Inviting.open(_code, slot: named.isEmpty ? null : named);
  });
  return const Inviting.idle();
}, debugLabel: "asked");

final _silent = Store<Inviting>.accum(
  (_) => const Inviting.idle(),
  debugLabel: "silent",
);

Store<Listing> _listed(Iterable<LimitedSlot> slots) => Store<Listing>.accum(
  (_) => Listing.listed(
    members: const IListConst([]),
    offered: const IListConst([]),
    slots: slots.toIList(),
  ),
  debugLabel: "listed",
);

Widget _screen(Iterable<LimitedSlot> slots, {Store<Inviting>? asking}) =>
    Caffeine(
      scopeFactory: (_) => Scope(
        overrides: {
          MappingStoreOverride(from: deployment, to: _noDeployment),
          MappingStoreOverride(from: inviting, to: asking ?? _asked),
          MappingStoreOverride(from: listing, to: _listed(slots)),
        },
      ),
      child: MaterialApp(theme: lightTheme, home: const InviteScreen()),
    );

void main() {
  testWidgets("a declared limited device is offered beside any device", (
    tester,
  ) async {
    await tester.pumpWidget(
      _screen([LimitedSlot(name: "guest-laptop", address: "10.20.0.40")]),
    );
    await tester.pump();
    expect(find.text("Any device"), findsOneWidget);
    expect(find.text("guest-laptop"), findsOneWidget);
    ChoiceChip chip(String label) => tester.widget<ChoiceChip>(
      find.ancestor(of: find.text(label), matching: find.byType(ChoiceChip)),
    );
    expect(chip("Any device").selected, isTrue);
    await tester.tap(find.text("guest-laptop"));
    await tester.pump();
    await tester.pump();
    expect(chip("guest-laptop").selected, isTrue);
    expect(chip("Any device").selected, isFalse);
    await tester.tap(find.text("Any device"));
    await tester.pump();
    await tester.pump();
    expect(chip("Any device").selected, isTrue);
  });

  testWidgets("without limited devices the screen adds nothing", (
    tester,
  ) async {
    await tester.pumpWidget(_screen(const []));
    await tester.pump();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(
      find.text(
        "Install $appName on the new device, open it and scan this code.",
      ),
      findsOneWidget,
    );
  });

  testWidgets("opening the screen asks for a code by itself", (tester) async {
    await tester.pumpWidget(_screen(const []));
    await tester.pump();
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Copy invite"), findsOneWidget);
  });

  testWidgets("a screen with no request under way is no spinner", (
    tester,
  ) async {
    await tester.pumpWidget(_screen(const [], asking: _silent));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text("Make a code"), findsOneWidget);
  });
}
