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
| The filter for packets from and to the edge | written; the desktop helper puts it in place |
| The coordinator on the edge | written, with its commands; private island's machine tests pass with it |
| The desktop helper, `island tunneld` | written; private island's machine test passes with it |
| The command line: joining, rosters, networks, recovery, the operator's commands, `install` | written; private island's machine tests pass with it |
| SSH by identity, a machine's side | written; private island's SSH test passes with it |
| Home's agent, the member and the machine | written; private island's machine tests pass with them |
| The Go code inside the apps | written; the Go tests of the apps pass with it; not yet in the apps |

- [`DESIGN.md`](DESIGN.md): how the code is written, the shape of the programs, and what is still open.
- [`FINDINGS.md`](FINDINGS.md): what Kelp made hard, for the language to learn from.
- `Island/`: the modules, each with its tests beside it.

What still differs or is missing is listed in `DESIGN.md`, "Differences in behaviour"
and "Missing in the member and the machine".

## Building

    nix develop          # Kelp, Go and the protocol's vectors
    kelp test Island     # every test
    kelp fmt .
    nix flake check      # what CI runs, on Linux; the programs need its network interfaces
    nix run .#messages   # Island/Wire.kelp again, when the protocol's messages change
    nix run .#deps       # go.mod, go.sum and vendor.hash, after an import that needs a Go module

Kelp is young and changes along with this code, so a version of the compiler that
builds one commit may not build the next. MIT licensed.
