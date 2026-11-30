import "dart:convert";

import "package:fast_immutable_collections/fast_immutable_collections.dart";
import "package:freezed_annotation/freezed_annotation.dart";
import "package:island/app/name.dart";

part "termux.freezed.dart";

enum TermuxMissing {
  termux,
  permission,
  externalApps,
  openssh,
  answer;

  String get line => switch (this) {
    termux => "Install Termux from F-Droid to SSH from this phone",
    permission =>
      "Allow $appName to run commands in Termux, in Android's app settings",
    externalApps => "In Termux, set allow-external-apps = true in ~/.termux/termux.properties",
    openssh => "In Termux, run pkg install openssh",
    answer => "Termux did not answer",
  };
}

@freezed
sealed class TermuxOutcome with _$TermuxOutcome {
  const factory TermuxOutcome.ran(String stdout) = TermuxRan;

  const factory TermuxOutcome.missing(TermuxMissing what) = TermuxAbsent;

  const factory TermuxOutcome.failed(String reason) = TermuxFailed;

  factory TermuxOutcome.of(Map<Object?, Object?> raw) {
    final errmsg = "${raw["errmsg"] ?? ""}";
    return switch (raw) {
      {"missing": "termux"} => const TermuxOutcome.missing(
        TermuxMissing.termux,
      ),
      {"missing": "permission"} => const TermuxOutcome.missing(
        TermuxMissing.permission,
      ),
      {"missing": _} => const TermuxOutcome.missing(TermuxMissing.answer),
      _ when errmsg.contains("allow-external-apps") =>
        const TermuxOutcome.missing(TermuxMissing.externalApps),
      {"err": final int err} when err != -1 => TermuxOutcome.failed(errmsg),
      {"exitCode": TermuxScript.noOpenssh} => const TermuxOutcome.missing(
        TermuxMissing.openssh,
      ),
      {"exitCode": final int code} when code != 0 => TermuxOutcome.failed(
        "${raw["stderr"] ?? "exit $code"}".trim(),
      ),
      _ => TermuxOutcome.ran("${raw["stdout"] ?? ""}"),
    };
  }
}

@freezed
abstract class TermuxKey with _$TermuxKey {
  const factory TermuxKey({
    required String publicKey,
    int? renewAfter,
    @Default(false) bool revoked,
  }) = _TermuxKey;

  const TermuxKey._();

  static TermuxKey? parse(String stdout) {
    final lines = stdout
        .split("\n")
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toIList();
    final first = lines.firstOrNull;
    if (first == null || !first.startsWith("ssh-ed25519 ")) {
      return null;
    }
    return lines.length >= 3
        ? TermuxKey(
            publicKey: first,
            renewAfter: int.tryParse(lines[1]),
            revoked: lines[2] == "revoked",
          )
        : TermuxKey(publicKey: first);
  }

  bool due(DateTime now) {
    final after = renewAfter;
    return revoked ||
        after == null ||
        now.millisecondsSinceEpoch ~/ 1000 >= after;
  }
}

final class TermuxScript {
  const TermuxScript._();

  static const noOpenssh = 3;

  static const _keyed = r'''
command -v ssh-keygen >/dev/null || exit 3
d="$HOME/.ssh/island"
mkdir -p "$d" && chmod 700 "$HOME/.ssh" "$d"
[ -f "$d/id_ed25519" ] || ssh-keygen -q -t ed25519 -N "" -C island -f "$d/id_ed25519" || exit 1
cat "$d/id_ed25519.pub"
if [ -f "$d/id_ed25519-cert.pub" ] && [ -f "$d/renew-after" ]; then
  cat "$d/renew-after"
  if [ -f "$d/revoked.krl" ] && ! ssh-keygen -Q -f "$d/revoked.krl" "$d/id_ed25519-cert.pub" >/dev/null 2>&1; then echo revoked; else echo held; fi
fi
''';

  static const _install = r'''
set -e
d="$HOME/.ssh/island"
put() { [ -n "$2" ] || return 0; printf %s "$2" | base64 -d > "$d/$1.new"; chmod 600 "$d/$1.new"; mv "$d/$1.new" "$d/$1"; }
put revoked.krl "$1"
put known_hosts "$2"
put id_ed25519-cert.pub "$3"
put renew-after "$4"
put config "$5"
c="$HOME/.ssh/config"
line="Include ~/.ssh/island/config"
if [ ! -L "$c" ] && ! grep -qxF "$line" "$c" 2>/dev/null; then
  { printf '%s\n\n' "$line"; cat "$c" 2>/dev/null || true; } > "$c.new"
  chmod 600 "$c.new"
  mv "$c.new" "$c"
fi
''';

  static IList<String> keyed() => const IListConst(["-c", _keyed, "island"]);

  static IList<String> install({
    required List<int> revoked,
    required String knownHosts,
    required String config,
    String? certificate,
    int? renewAfter,
  }) => IList([
    "-c",
    _install,
    "island",
    base64Encode(revoked),
    _encoded(knownHosts),
    _encoded(certificate == null ? null : "$certificate\n"),
    _encoded(renewAfter == null ? null : "$renewAfter\n"),
    _encoded(config),
  ]);

  static String _encoded(String? text) =>
      text == null ? "" : base64Encode(utf8.encode(text));

  static int renewAfterOf(int validAfter, int validBefore) =>
      validAfter + (validBefore - validAfter) ~/ 2;
}
