# island in Kelp

The backend of [private island](https://github.com/island-protocol/private-island),
a self-hosted, post-quantum mesh network, being rewritten in
[Kelp](https://github.com/purplenoodlesoop/kelp). It is designed from
[the island protocol](https://github.com/island-protocol/island), not translated
from the Haskell backend: a Kelp server is meant to take the place of a Haskell
one on the same machine, and back.

**It is not finished, and nothing here runs a network yet.** To use island, use
private island.

| Part | State |
|---|---|
| The rules of the protocol: rosters, invitations, links, pairs, sealing, recovery, SSH access | written, with tests on the protocol's vectors |
| Comparison with the Haskell core on random inputs | written, in `Differential/` |
| The filter for packets from and to the edge | its rules are written; nothing puts them in place yet |
| The servers for home and the edge, the desktop helper, the command line | designed, not written |
| The Go code inside the apps | designed, not written |

- [`DESIGN.md`](DESIGN.md): how the code is written, the shape of the programs, and what is still open.
- [`FINDINGS.md`](FINDINGS.md): what Kelp made hard, for the language to learn from.
- `Island/`: the modules, each with its tests beside it.

## Building

    nix develop          # Kelp, Go and the protocol's vectors
    kelp test            # every test, in a few seconds
    kelp fmt .
    nix flake check      # what CI runs
    nix run .#messages   # Island/Wire.kelp again, when the protocol's messages change
    nix run .#deps       # go.mod, go.sum and vendor.hash, after an import that needs a Go module

Kelp is young and changes along with this code, so a version of the compiler that
builds one commit may not build the next. MIT licensed.
