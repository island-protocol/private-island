# The machine tests. `nix flake check` runs them with the programs that a host gets.
# `legacyPackages.<system>.everyday` has them with the everyday build.
{
  config,
  lib,
  pkgs,
  protocol,
  self,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isLinux;
  inherit (config.flake) packages;

  everywhere = island: {
    edge = island;
    hub = island;
    member = island;
  };

  tests =
    files: programs:
    lib.mergeAttrsList (
      map (
        file:
        import file {
          inherit
            lib
            pkgs
            programs
            protocol
            ;
          inherit (packages) trial-ship-logs;
          module = self.nixosModules.island;
        }
      ) files
    );

  all = tests [
    ./vm-test.nix
    ./lan-vm-test.nix
    ./ssh-vm-test.nix
    ./tunneld-vm-test.nix
    ./drain-vm-test.nix
  ];
in
{
  flake.output = lib.mkIf isLinux {
    checks = all (everywhere packages.island);
    legacyPackages.everyday = all (everywhere packages.island-everyday);
  };
}
