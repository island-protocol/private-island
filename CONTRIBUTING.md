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

## Writing the backend

`nix develop .#backend` gives a shell with `kelp`, Go and the files that the
tests read; `cd backend` and use `kelp check`, `kelp test Island` and `kelp fmt .`
as you write. Everything in `backend/Island/` compiles on a Mac as well;
`backend/Linux/` and the programs there do not. How the code is written is in
[DESIGN.md](DESIGN.md#how-the-backend-is-written), and what Kelp made hard goes
to [backend/FINDINGS.md](backend/FINDINGS.md).

A machine test is `nix build .#checks.x86_64-linux.island-vm`. The workflow
`Machines` runs them with the everyday build of the programs
(`.#legacyPackages.x86_64-linux.everyday.island-vm`), beside the programs before
Kelp (`mixed`), or many times over.

By contributing you agree that your work is released under the
[MIT License](LICENSE).
