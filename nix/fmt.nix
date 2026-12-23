{
  kelp,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs) git nixfmt;
  inherit (lib.fileset) fileFilter toSource unions;

  root = ../.;

  nixFiles = "flake.nix nix/*.nix nixos/*.nix";

  formatKelp =
    arguments:
    "${lib.getExe kelp.packages.${pkgs.stdenv.hostPlatform.system}.kelp} fmt ${arguments} backend";

  formatNix = arguments: "${nixfmt}/bin/nixfmt ${arguments} ${nixFiles}";

  source = toSource {
    inherit root;
    fileset = unions [
      (root + "/flake.nix")
      (root + "/nix")
      (root + "/nixos")
      (fileFilter (file: file.hasExt "kelp") (root + "/backend"))
    ];
  };
in
{
  flake.output.checks.fmt-check = pkgs.runCommandLocal "fmt-check" { } ''
    cd ${source}
    ${formatKelp "--check"}
    ${formatNix "--check"}
    touch $out
  '';

  tasks.fmt = {
    description = "Format the Kelp, the Nix and the protobuf in place";
    body = ''
      set -euo pipefail
      cd "$(${git}/bin/git rev-parse --show-toplevel)"
      ${formatKelp ""}
      ${formatNix ""}
      cd protocol && HOME="$(mktemp -d)" ${pkgs.buf}/bin/buf format -w
    '';
  };
}
