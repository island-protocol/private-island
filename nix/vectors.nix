{ pkgs, protocol, ... }:
let
  inherit (pkgs.lib.fileset) toSource unions;

  tests = toSource {
    root = ../.;
    fileset = unions [
      ../backend/core/test
      ../backend/server/test
      ../mobile/test
    ];
  };
in
{
  flake.output.checks.vectors-check =
    pkgs.runCommandLocal "vectors-check" { nativeBuildInputs = [ pkgs.jq ]; }
      ''
        missing=0
        while IFS= read -r value; do
          if ! grep -rqF -- "$value" ${tests}; then
            echo "no test holds the protocol's vector: $value" >&2
            missing=1
          fi
        done < <(jq -r '[paths(type == "string") as $path | select($path[-1] != "about") | getpath($path)] | .[] | select(length >= 16)' ${protocol.lib.vectors})
        [ "$missing" = 0 ]
        touch $out
      '';
}
