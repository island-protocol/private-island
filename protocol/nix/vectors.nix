{ pkgs, ... }:
{
  flake.output.checks.vectors-check =
    pkgs.runCommandLocal "vectors-check" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        jq -e 'type == "object"' ${../vectors/vectors.json} > /dev/null
        touch $out
      '';
}
