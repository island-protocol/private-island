# The programs in backend/, built by Kelp.
{
  config,
  kelp,
  lib,
  pkgs,
  protocol,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isDarwin isLinux system;

  # Only Linux has what the edge and home need. A Mac gets the commands of `island`.
  programs =
    if isDarwin then
      { island = "IslandOnMac"; }
    else
      {
        island-coordinator = "Coordinator";
        island-agent = "HomeAgent";
        island = "Island";
      };

  projectWith =
    settings:
    kelp.lib.project (
      {
        src = ../backend;
        systems = [ system ];
      }
      // settings
    );

  project = projectWith {
    main = programs // lib.optionalAttrs isLinux { trial-ship-logs = "Trial.ShipLogs"; };
    testFiles = pkgs: {
      "vectors.json" = protocol.vectors;
      # Home certifies with it, and the tests do so for real.
      "ssh-keygen" = lib.getExe' pkgs.openssh "ssh-keygen";
    };
  };

  # The commands of a Mac, made on Linux.
  mac = "aarch64-darwin";
  forMac = projectWith {
    systems = [
      system
      mac
    ];
    main.island = "IslandOnMac";
  };

  built = project.packages.${system};

  inherit (kelp.inputs.nixpkgs.legacyPackages.${system}) go;

  # A program holds the paths of Go's own sources, for the lines of a crash. A host would download
  # all of Go for them.
  alone =
    name:
    built."${name}-release".overrideAttrs (old: {
      nativeBuildInputs = old.nativeBuildInputs ++ [ pkgs.removeReferencesTo ];
      postFixup = ''
        remove-references-to -t ${go} "$out/bin/${name}"
      '';
      disallowedReferences = [ go ];
    });

  together =
    paths:
    pkgs.symlinkJoin {
      name = "island";
      inherit paths;
      meta.mainProgram = "island";
    };

  island = together (map alone (lib.attrNames programs));

  # The same programs as Kelp makes them every day, module by module.
  everyday = together (map (name: built.${name}) (lib.attrNames programs));
in
{
  flake.packages = {
    inherit island;
    island-everyday = everyday;
    island-cli = alone "island";
    default = island;
  }
  // lib.optionalAttrs isLinux {
    inherit (built) trial-ship-logs;
    island-cli-for-mac = forMac.legacyPackages.${system}.cross.${mac}.island;
  };

  # Some modules need Linux to compile.
  # nix build .#check, .#test.<Module> and .#doc, as in every project of Kelp.
  flake.output.legacyPackages = project.legacyPackages.${system};

  flake.output.checks = lib.mkIf isLinux {
    # Every test, the types of every module, and the layout.
    backend-check = pkgs.linkFarm "backend-check" (
      lib.filterAttrs (name: _: !lib.hasPrefix "program-" name) project.checks.${system}
    );
    vectors-check = project.checks.${system}."Island.VectorsTest-other";
  };

  flake.devShells.backend = project.devShells.${system}.default;

  tasks.deps = {
    description = "Bring the backend's go.mod, go.sum and vendor.hash up to date with its imports";
    body = ''
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)/backend"
      exec ${project.apps.${system}.deps.program}
    '';
  };
}
