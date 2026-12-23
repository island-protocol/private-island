# The protocol's messages, in protocol/. Its vectors are read by the tests of the backend and the app.
{ lib, pkgs, ... }:
let
  inherit (lib.fileset) toSource unions;

  source = toSource {
    root = ../protocol;
    fileset = unions [
      ../protocol/buf.yaml
      ../protocol/proto
    ];
  };
in
{
  flake.output.checks = {
    proto-check = pkgs.runCommandLocal "proto-check" { nativeBuildInputs = [ pkgs.buf ]; } ''
      cd ${source}
      export HOME="$TMPDIR"
      buf lint
      buf format --diff --exit-code
      buf build -o /dev/null
      touch $out
    '';
  };
}
