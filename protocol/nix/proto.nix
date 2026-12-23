{ lib, pkgs, ... }:
let
  inherit (lib.fileset) toSource unions;

  source = toSource {
    root = ../.;
    fileset = unions [
      ../buf.yaml
      ../proto
    ];
  };
in
{
  flake.output.checks.proto-check =
    pkgs.runCommandLocal "proto-check" { nativeBuildInputs = [ pkgs.buf ]; }
      ''
        cd ${source}
        export HOME="$TMPDIR"
        buf lint
        buf format --diff --exit-code
        buf build -o /dev/null
        touch $out
      '';
}
