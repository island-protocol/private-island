# Private island's own machine tests, unchanged, with programs that are written
# here in the place of the Haskell ones: each on its own, so that its author
# sees its own result, and all together.
{
  private-island,
  # This repository's programs by name. One that is not there yet has no tests.
  packages,
  system,
}:
let
  pkgs = private-island.inputs.nixpkgs.legacyPackages.${system};
  inherit (pkgs) lib;

  haskell = private-island.packages.${system}.island;

  # Which commands of which program each part has taken over. The others are
  # still answered by the Haskell program of the same name.
  parts = {
    coordinator.island-coordinator = [
      "run"
      "invite"
      "revoke"
      "locks"
      "network"
      "kem-keygen"
      "offer-recovery"
      "install"
    ];
    home.island-agent = [
      "run"
      "drain"
      "install"
    ];
    member.island = [ "follow" ];
    machine.island = [ "machine" ];
    commands.island = [
      "join"
      "roster"
      "network"
      "lock-keygen"
    ];
    ssh.island = [ "ssh" ];
    desktop.island = [ "tunneld" ];
  };

  # Private island's tests, and the parts that each is about.
  tests = {
    island = {
      file = "vm-test.nix";
      check = "island-vm";
      parts = [
        "coordinator"
        "home"
        "member"
        "commands"
      ];
    };
    lan-direct = {
      file = "lan-vm-test.nix";
      check = "island-lan-direct-vm";
      parts = [
        "coordinator"
        "home"
        "member"
        "commands"
      ];
    };
    lan-machine = {
      file = "lan-vm-test.nix";
      check = "island-lan-machine-vm";
      parts = [
        "coordinator"
        "home"
        "member"
        "machine"
        "commands"
      ];
    };
    nat-direct = {
      file = "lan-vm-test.nix";
      check = "island-nat-direct-vm";
      parts = [
        "coordinator"
        "home"
        "member"
        "commands"
      ];
    };
    ssh = {
      file = "ssh-vm-test.nix";
      check = "island-ssh-vm";
      parts = [
        "home"
        "ssh"
        "commands"
      ];
    };
    tunneld = {
      file = "tunneld-vm-test.nix";
      check = "island-tunneld-vm";
      parts = [ "desktop" ];
    };
  };

  isThere = part: lib.all (program: packages ? ${program}) (lib.attrNames parts.${part});
  written = lib.filter isThere (lib.attrNames parts);

  # The Haskell programs, with the commands of these parts answered from here.
  islandWith =
    chosen:
    let
      commands = lib.zipAttrsWith (_: lib.concatLists) (map (part: parts.${part}) chosen);
      dispatch =
        program: names:
        pkgs.writeShellScript program ''
          case "''${1-}" in
            ${lib.concatStringsSep "|" names}) exec ${packages.${program}}/bin/${program} "$@" ;;
            *) exec ${haskell}/bin/${program} "$@" ;;
          esac
        '';
    in
    pkgs.runCommandLocal "island" { meta.mainProgram = "island"; } ''
      mkdir -p "$out/bin"
      ln -s ${haskell}/bin/* "$out/bin/"
      ${lib.concatStrings (
        lib.mapAttrsToList (program: names: ''
          ln -sf ${dispatch program names} "$out/bin/${program}"
        '') commands
      )}
    '';

  run =
    test: chosen:
    let
      checks =
        (import "${private-island}/nix/${test.file}" {
          inherit lib;
          pkgs = pkgs // {
            testers = pkgs.testers // {
              runNixOSTest =
                module:
                pkgs.testers.runNixOSTest (
                  module
                  // {
                    testScript =
                      lib.replaceStrings
                        [ "assert handshake(edge, laptop_key) >= since" ]
                        [ ''print(f"CLOCKS driver {time.time():.3f} edge {edge.succeed('date +%s.%N').strip()} laptop {laptop.succeed('date +%s.%N').strip()} since {since} handshake {handshake(edge, laptop_key)}"); assert handshake(edge, laptop_key) >= since'' ]
                        module.testScript;
                  }
                );
            };
          };
          inherit (private-island.inputs) protocol;
          self = private-island // {
            packages.${system}.island = islandWith chosen;
          };
        }).flake.output.checks;
    in
    (checks.content or checks).${test.check};
in
lib.optionalAttrs
  (lib.all isThere [
    "coordinator"
    "home"
    "commands"
  ])
  {
    install = import ./install-vm-test.nix { inherit packages pkgs private-island; };
  }
// lib.concatMapAttrs (
  name: test:
  let
    there = lib.intersectLists test.parts written;
  in
  lib.genAttrs' there (part: lib.nameValuePair "${part}-${name}" (run test [ part ]))
  // lib.optionalAttrs (lib.length there > 1) { "all-${name}" = run test there; }
  # Without anything from here, to tell a difference from chance.
  // {
    "haskell-${name}" = run test [ ];
  }
) tests
