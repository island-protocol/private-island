# The machine tests. The checks have the everyday build of the programs, and those that wait for
# WireGuard have a clock that runs fast. `legacyPackages.<system>.installed` has all of them with the
# programs that a host gets, on the real clock, which CI runs every night.
{
  config,
  lib,
  pkgs,
  protocol,
  self,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isLinux system;
  inherit (config.flake) packages;

  everywhere = island: {
    edge = island;
    hub = island;
    member = island;
  };

  tests =
    {
      clock,
      programs,
      bundles,
    }:
    lib.mergeAttrsList (
      map
        (
          file:
          import file {
            inherit
              bundles
              clock
              lib
              pkgs
              protocol
              ;
            programs = everywhere programs;
            inherit (packages) trial-ship-logs;
            inherit (packages.linux-app) appId;
            module = self.nixosModules.island;
          }
        )
        (
          [
            ./vm-test.nix
            ./lan-vm-test.nix
            ./ssh-vm-test.nix
            ./tunneld-vm-test.nix
            ./drain-vm-test.nix
          ]
          ++ lib.optional (system == "x86_64-linux") ./bundle-vm-test.nix
        )
    );

  checks = tests {
    clock = 5;
    programs = packages.island-everyday;
    bundles = packages.everyday-bundles;
  };
in
{
  flake.output = lib.mkIf isLinux {
    inherit checks;
    legacyPackages.installed = tests {
      clock = 1;
      programs = packages.island;
      bundles = packages.bundles;
    };
  };

  # Each has a job of its own, of the same name.
  ci.parts = lib.mkIf isLinux (lib.mapAttrs (name: _: [ name ]) checks);
}
