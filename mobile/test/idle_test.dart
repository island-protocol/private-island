import "dart:async";
import "dart:convert";
import "dart:typed_data";

import "package:caffeine/caffeine.dart";
import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:fixnum/fixnum.dart";
import "package:flutter_test/flutter_test.dart";
import "package:island/follow/follower.dart";
import "package:island/follow/local.dart";
import "package:island/gen/island/v1/island.pb.dart";
import "package:island/island/keeper.dart";
import "package:island/island/model/deployment.dart";
import "package:island/lock/model/roster_check.dart";
import "package:island/logs/model/shipped.dart";
import "package:island/members/model/listing.dart";
import "package:island/members/store/members.dart";
import "package:island/members/store/proposal.dart";
import "package:island_tunnel/island_tunnel.dart";

final class _Kept implements SecretStore {
  final _values = <String, String>{};

  @override
  Future<String?> read({required String key}) async => _values[key];

  @override
  Future<void> write({required String key, required String value}) async =>
      _values[key] = value;

  @override
  Future<void> delete({required String key}) async => _values.remove(key);
}

final class _Tunnel implements TunnelPlatform {
  var _verified = 0;

  /// When set, each verification waits here until the test answers it.
  List<Completer<bool>>? held;

  @override
  Future<bool> lockVerify({
    required Uint8List ed25519Public,
    required Uint8List mlDsaPublic,
    required Uint8List message,
    required Uint8List ed25519Signature,
    required Uint8List mlDsaSignature,
  }) async {
    _verified++;
    final waiting = held;
    if (waiting == null) {
      return true;
    }
    final answer = Completer<bool>();
    waiting.add(answer);
    return answer.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _lock = LockPin(
  name: "laptop",
  ed25519: base64Encode(List.filled(32, 1)),
  mlDsa: base64Encode(List.filled(1952, 2)),
);

final _at = Deployment(
  host: "203.0.113.3",
  port: 7443,
  certificate: "",
  hubKey: "hub=",
  hubAddress: "10.20.0.1",
  edgeKey: "edge=",
  edgeAddress: "10.20.0.3",
  edgePort: 51820,
  prefix: 24,
  coordinatorPort: 7400,
  edgeKem: "",
  hubSigning: const HubSigning(ed25519: "", mlDsa: ""),
  poolFirst: "10.20.0.20",
  poolLast: "10.20.0.99",
  lockKeys: IList([_lock]),
);

final _first = SignedRoster(
  roster: Roster(version: Int64.ONE, lockKeys: _at.genesis).writeToBuffer(),
  signer: _at.genesis.first.fingerprint,
  ed25519Signature: List.filled(64, 3),
  mlDsaSignature: List.filled(3309, 4),
);

final _listed = Event<Listing>(debugLabel: "listed");

final _listing = Store<Listing>.accum((ctx) {
  ctx.on(_listed).set((next) => next);
  return const Listing.loading();
}, debugLabel: "fakeListing");

void main() {
  late _Tunnel tunnel;
  setUp(() {
    tunnel = _Tunnel();
    IslandTunnel.platform = tunnel;
    Keeper.store = _Kept();
  });

  Scope made() {
    final scope = Scope(
      overrides: {
        deployment.overrideWith(
          Store<Deployment?>.accum((_) => _at, debugLabel: "fixedAt"),
        ),
        listing.overrideWith(_listing),
      },
    );
    addTearDown(scope.dispose);
    return scope;
  }

  testWidgets("the held roster heard again checks nothing", (tester) async {
    final scope = made()..read(trusted);
    await tester.pump();
    rosterHeard(scope, _first);
    await tester.pump();
    expect(scope.read(trusted)?.signed, _first);
    final once = tunnel._verified;
    expect(once, 1);

    rosterHeard(scope, _first);
    rosterHeard(scope, _first.deepCopy());
    await tester.pump(const Duration(minutes: 1));
    expect(tunnel._verified, once);
  });

  testWidgets("a proposal is checked once", (tester) async {
    final scope = made()..read(checkedProposal);
    await tester.pump();
    _listed(
      scope,
      Listing.listed(
        members: const IListConst([]),
        offered: const IListConst([]),
        proposal: _first,
      ),
    );
    await tester.pump();
    expect(scope.read(checkedProposal)?.signed, _first);
    expect(tunnel._verified, 1);

    for (final working in ["Saving the change…", null]) {
      _listed(
        scope,
        Listing.listed(
          members: const IListConst([]),
          offered: const IListConst([]),
          proposal: _first.deepCopy(),
          working: working,
        ),
      );
      await tester.pump();
    }
    expect(scope.read(checkedProposal)?.signed, _first);
    expect(tunnel._verified, 1);
  });

  testWidgets("a check cut short still answers the proposal heard again", (
    tester,
  ) async {
    final scope = made()..read(checkedProposal);
    await tester.pump();
    final second = _first.deepCopy()..ed25519Signature = List.filled(64, 5);
    void list(SignedRoster proposal, String? working) => _listed(
      scope,
      Listing.listed(
        members: const IListConst([]),
        offered: const IListConst([]),
        proposal: proposal.deepCopy(),
        working: working,
      ),
    );

    list(_first, null);
    await tester.pump();
    expect(scope.read(checkedProposal)?.signed, _first);

    final held = tunnel.held = [];
    list(second, "a");
    await tester.pump();
    list(second, "b");
    await tester.pump();
    expect(held, hasLength(2));
    held.first.complete(true);
    await tester.pump();
    list(second, null);
    await tester.pump();
    for (final answer in held.skip(1)) {
      answer.complete(true);
    }
    await tester.pump(const Duration(minutes: 1));
    expect(scope.read(checkedProposal)?.signed, second);
  });

  testWidgets("a directory heard again with the same bytes checks nothing", (
    tester,
  ) async {
    final scope = made()..read(plan);
    await tester.pump();
    final signed = SignedDirectory(
      directory: Directory(
        issuedUnix: Int64(DateTime.now().millisecondsSinceEpoch ~/ 1000),
      ).writeToBuffer(),
      ed25519Signature: List.filled(64, 6),
      mlDsaSignature: List.filled(3309, 7),
    );
    directoryHeard(scope, signed);
    await tester.pump();
    expect(tunnel._verified, 1);

    directoryHeard(scope, signed.deepCopy());
    homeDirectoryHeard(scope, signed.deepCopy());
    await tester.pump();
    expect(tunnel._verified, 1);

    directoryHeard(
      scope,
      signed.deepCopy()..ed25519Signature = List.filled(64, 8),
    );
    await tester.pump();
    expect(tunnel._verified, 2);
  });

  test("a long log is read off the UI isolate into the same batches", () async {
    final start = DateTime.utc(2026, 12, 9);
    final log = [
      for (var at = 0; at < 40000; at++)
        "${start.add(Duration(seconds: at)).toIso8601String()} follow $at",
    ].join("\n");
    final kept = Shipped(at: start.add(const Duration(seconds: 1000)));
    final pending = await Shipped.pending(log, kept);
    expect(pending, Shipped.batches(Shipped.unsent(log, kept)));
    expect(pending.expand((batch) => batch).length, 40000 - 1000);
  });
}
