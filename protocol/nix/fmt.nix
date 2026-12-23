{ pkgs, lib, ... }:
let
  inherit (pkgs) git jq nixfmt;
  inherit (lib.fileset) toSource unions;

  source = toSource {
    root = ../.;
    fileset = unions [
      ../flake.nix
      ../nix
    ];
  };

  nixFiles = "flake.nix nix/*.nix";
in
{
  flake.output.checks.fmt-check = pkgs.runCommandLocal "fmt-check" { } ''
    cd ${source}
    ${nixfmt}/bin/nixfmt --check ${nixFiles}
    touch $out
  '';

  tasks.fmt = {
    description = "Format the Nix and the protobuf in place";
    body = ''
      set -euo pipefail
      cd "$(${git}/bin/git rev-parse --show-toplevel)"
      ${nixfmt}/bin/nixfmt ${nixFiles}
      HOME="$(mktemp -d)" ${pkgs.buf}/bin/buf format -w
    '';
  };
}
