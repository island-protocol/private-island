# The machine tests. `nix flake check` runs them with the programs that a host gets.
# `legacyPackages.<system>.everyday` has them with the everyday build, and `mixed` with one part
# of the island on these programs and the others on the ones before Kelp: hosts and devices
# change one after the other.
{
  before-kelp,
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

  before = before-kelp.packages.${system}.island;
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
          before-kelp = before;
          module = self.nixosModules.island;
        }
      ) files
    );

  links = tests [
    ./vm-test.nix
    ./lan-vm-test.nix
    ./ssh-vm-test.nix
  ];
  all = tests [
    ./vm-test.nix
    ./lan-vm-test.nix
    ./ssh-vm-test.nix
    ./tunneld-vm-test.nix
    ./drain-vm-test.nix
    ./swap-vm-test.nix
  ];

  # One part has the programs from here.
  mixed = lib.concatMapAttrs (
    part: programs: lib.mapAttrs' (name: lib.nameValuePair "${part}-${name}") (links programs)
  ) (lib.mapAttrs (part: _: everywhere before // { ${part} = packages.island; }) (everywhere null));
in
{
  flake.output = lib.mkIf isLinux {
    checks = all (everywhere packages.island) // {
      inherit (mixed) member-island-lan-direct-vm;
    };
    legacyPackages = {
      everyday = all (everywhere packages.island-everyday);
      inherit mixed;
    };
  };
}
