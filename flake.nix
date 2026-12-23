{
  description = "The backend of private island in Kelp";

  inputs = {
    kelp.url = "github:purplenoodlesoop/kelp/a0a0e5f83d95614eaf437c2025702e0190a64341";
    protocol = {
      url = "github:island-protocol/island";
      inputs.nixpkgs.follows = "kelp/nixpkgs";
      inputs.core-flake.follows = "kelp/core-flake";
    };
    # For its machine tests, which run with the programs of this repository.
    private-island.url = "github:island-protocol/private-island";
  };

  outputs =
    {
      kelp,
      protocol,
      private-island,
      ...
    }:
    let
      inherit (kelp.inputs) nixpkgs;
      mains = {
        island-coordinator = "Coordinator";
        island-agent = "HomeAgent";
        island = "Island";
        # Not a program of the island: a machine test plays an app with it.
        trial-ship-logs = "Trial.ShipLogs";
      };
      project = kelp.lib.project {
        src = ./.;
        main = mains;
        testFiles = pkgs: {
          "vectors.json" = protocol.lib.vectors;
          # Home certifies with it, and the tests do so for real.
          "ssh-keygen" = pkgs.lib.getExe' pkgs.openssh "ssh-keygen";
        };
      };
      # `nix build .#machineTests.<part>-<test>`. Not among the checks: they take
      # virtual machines and private island's Haskell, and CI runs them apart.
      machineTestsOf =
        packages:
        import ./nix/machine-tests.nix {
          inherit packages private-island;
          system = "x86_64-linux";
        };
      programs = project.packages.x86_64-linux;
      machineTests = machineTestsOf programs;
      # The same with the programs as they are released: optimised, and each built as a whole.
      releaseTests = machineTestsOf (
        programs // builtins.mapAttrs (name: _: programs."${name}-release") mains
      );
      messages =
        system:
        import ./nix/messages.nix {
          inherit kelp protocol;
          pkgs = nixpkgs.legacyPackages.${system};
        };
    in
    project
    // {
      inherit machineTests releaseTests;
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
          list-machine-tests = {
            type = "app";
            program = nixpkgs.lib.getExe (
              nixpkgs.legacyPackages.${system}.writeShellScriptBin "list-machine-tests" ''
                echo 'tests=${
                  builtins.toJSON (
                    builtins.filter (name: !nixpkgs.lib.hasPrefix "haskell-" name) (builtins.attrNames machineTests)
                  )
                }'
              ''
            );
            meta.description = "Name the machine tests of what is written here, for CI";
          };
        }
      ) project.apps;
    };
}
