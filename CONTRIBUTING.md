# Contributing

Thanks for taking an interest in island.

- **Bugs and ideas:** open an issue. For anything that touches the security
  model, read "Against the edge" in the protocol's
  [SPEC.md](https://github.com/island-protocol/island/blob/main/SPEC.md) first; a change that
  weakens one of those guarantees is a defect, whatever it adds.
- **Security problems:** please do not open a public issue. Use GitHub's
  private vulnerability reporting on this repository instead.
- **Pull requests:** keep them small and focused, and make sure
  `nix flake check` passes. Run `nix run .#fmt` before committing.
- **Design changes:** update DESIGN.md in the same pull request, so the
  design and the code never disagree.
- **Protocol changes** (the wire format, what a party does or trusts, a test
  vector) go to [island](https://github.com/island-protocol/island) first.
  Work on both at once with the protocol checked out beside this repository:
  `nix build --override-input protocol ../island .#island`. Once the protocol
  change is merged, `nix flake update protocol` takes it here.
- **No private data:** never commit real addresses, keys, hostnames or a
  filled-in `mobile/assets/deployment.json`. Tests and examples use private or
  documentation address ranges and invented names.

## Building the Haskell packages

island-core, island-proto and island-server build without shared libraries,
so GHC compiles each module once instead of also as a `.dyn_o`. GHC's
interpreter still needs dynamic code for whatever a splice runs or imports, so
the build fails unless:

- a module with splices imports no module of its own component (the
  `*Service` modules, the test modules that call `discover`),
- a splice runs no code from island-core or island-proto, and
- `TemplateHaskell` is turned on by a `LANGUAGE` pragma, never in a `.cabal`
  file, where Cabal would compile the whole component dynamically again.

By contributing you agree that your work is released under the
[MIT License](LICENSE).
