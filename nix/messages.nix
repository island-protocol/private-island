# Island/Wire.kelp, as protoc-gen-kelp writes it from the protocol's .proto.
{
  kelp,
  pkgs,
  protocol,
}:
let
  tools = kelp.packages.${pkgs.stdenv.hostPlatform.system};
in
rec {
  module =
    pkgs.runCommandLocal "Wire.kelp"
      {
        nativeBuildInputs = [
          pkgs.protobuf
          tools.kelp
          tools.protoc-gen-kelp
        ];
      }
      ''
        protoc -I ${protocol.lib.proto} --kelp_out=. --kelp_opt=types=${../Island/Wire.types} \
          island/v1/island.proto
        kelp fmt Island/V1/Island.kelp
        cp Island/V1/Island.kelp "$out"
      '';

  # It is committed, so that the project builds without Nix.
  check = pkgs.runCommandLocal "messages" { } ''
    diff -u ${../Island/Wire.kelp} ${module} || {
      echo "the messages changed: nix run .#messages"
      exit 1
    }
    touch "$out"
  '';

  write = pkgs.writeShellApplication {
    name = "messages";
    runtimeInputs = [ pkgs.git ];
    text = ''
      cd "$(git rev-parse --show-toplevel)"
      install -m 644 ${module} Island/Wire.kelp
    '';
  };
}
