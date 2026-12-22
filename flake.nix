{
  description = "The backend of private island in Kelp";

  inputs = {
    # The branch with the wrapper libraries, until they are on main.
    kelp.url = "github:purplenoodlesoop/kelp/s2-lib";
    protocol = {
      url = "github:island-protocol/island";
      inputs.nixpkgs.follows = "kelp/nixpkgs";
      inputs.core-flake.follows = "kelp/core-flake";
    };
  };

  outputs =
    { kelp, protocol, ... }:
    let
      inherit (kelp.inputs) nixpkgs;
      project = kelp.lib.project {
        src = ./.;
        main.island-coordinator = "Coordinator";
        testFiles."vectors.json" = protocol.lib.vectors;
      };
      messages =
        system:
        import ./nix/messages.nix {
          inherit kelp protocol;
          pkgs = nixpkgs.legacyPackages.${system};
        };
    in
    project
    // {
      checks = builtins.mapAttrs (
        system: checks: checks // { messages = (messages system).check; }
      ) project.checks;
      apps = builtins.mapAttrs (
        system: apps:
        apps
        // {
          messages = {
            type = "app";
            program = nixpkgs.lib.getExe (messages system).write;
            meta.description = "Write Island/Wire.kelp from the protocol's .proto";
          };
        }
      ) project.apps;
    };
}
