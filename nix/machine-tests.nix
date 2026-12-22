# Private island's own machine tests, unchanged, with the programs that are
# written here in the place of the Haskell ones.
{
  private-island,
  programs,
  system,
}:
let
  pkgs = private-island.inputs.nixpkgs.legacyPackages.${system};

  islandWith =
    programs:
    pkgs.runCommandLocal "island" { meta.mainProgram = "island"; } ''
      mkdir -p "$out/bin"
      ln -s ${private-island.packages.${system}.island}/bin/* "$out/bin/"
      ${pkgs.lib.concatMapStrings (program: ''
        ln -sf ${program}/bin/* "$out/bin/"
      '') programs}
    '';

  testsIn =
    file: programs:
    (import "${private-island}/nix/${file}" {
      inherit pkgs;
      inherit (pkgs) lib;
      inherit (private-island.inputs) protocol;
      self = private-island // {
        packages.${system}.island = islandWith programs;
      };
    }).flake.output.checks;
in
{
  machine-test-island = (testsIn "vm-test.nix" programs).island-vm;
  # The same without anything from here, to tell a difference from chance.
  machine-test-island-haskell = (testsIn "vm-test.nix" [ ]).island-vm;
}
