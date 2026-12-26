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

  # The programs are installed as release builds.
  releaseParts = 8;
  # The first two take as long as a part may, and have one to themselves. Each of the others begins one.
  largeTests = map (module: "release-Island.${module}") [
    "Member.NeighboursTest"
    "Member.StepTest"
    "Commands.EdgeCommandsTest"
    "Commands.JoinTest"
    "Commands.SigningTest"
    "Coordinator.ServerTest"
    "Coordinator.StepTest"
    "Home.StepTest"
  ];
  releasePart =
    part:
    let
      others = lib.subtractLists largeTests (lib.attrNames releaseTests);
      shared = lib.drop 2 largeTests ++ others;
    in
    if part <= 2 then
      [ (lib.elemAt largeTests (part - 1)) ]
    else
      lib.concatLists (
        lib.imap0 (at: name: lib.optional (lib.mod at (releaseParts - 2) == part - 3) name) shared
      );
  releaseTests = lib.listToAttrs (
    map
      (
        module:
        lib.nameValuePair "release-${module}" (
          lib.getAttrFromPath (lib.splitString "." module) project.legacyPackages.${system}.test.release
        )
      )
      (
        lib.unique (
          map (
            name:
            lib.concatStringsSep "." (
              lib.filter (word: lib.match "[A-Z].*" word != null) (
                lib.splitString "." (lib.removeSuffix "-other" name)
              )
            )
          ) (lib.filter (name: lib.match "[A-Z].*" name != null) (lib.attrNames project.checks.${system}))
        )
      )
  );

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

  # Each release test is a build of a whole program, so they are spread over several jobs.
  ci.parts = lib.mkIf isLinux (
    lib.listToAttrs (
      map (part: lib.nameValuePair "release-${toString part}" (releasePart part)) (
        lib.range 1 releaseParts
      )
    )
  );

  flake.output.checks = lib.mkIf isLinux (
    releaseTests
    // {
      # Every test, the types of every module, and the layout.
      backend-check = pkgs.linkFarm "backend-check" (
        lib.filterAttrs (name: _: !lib.hasPrefix "program-" name) project.checks.${system}
      );
      vectors-check = project.checks.${system}."Island.VectorsTest-other";
      # Go builds for a Mac anywhere. The release builds and packs the program on a Mac.
      island-cli-for-mac =
        pkgs.runCommandLocal "island-cli-for-mac" { nativeBuildInputs = [ pkgs.file ]; }
          ''
            file ${config.flake.packages.island-cli-for-mac}/bin/island | grep 'Mach-O 64-bit arm64'
            touch $out
          '';
    }
  );

  flake.devShells.backend = project.devShells.${system}.default;

  tasks.deps = {
    description = "Bring the backend's go.mod, go.sum and vendor.hash up to date with its imports";
    body = ''
      cd "$(${pkgs.git}/bin/git rev-parse --show-toplevel)/backend"
      exec ${project.apps.${system}.deps.program}
    '';
  };
}
