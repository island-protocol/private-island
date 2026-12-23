# The island protocol

island connects a handful of machines and one person's devices into one network, with no
hosted coordinator and no account with anyone. The one public machine it needs, the
*edge*, is treated as hostile. This folder is what the programs beside it implement:

- [SPEC.md](SPEC.md): what the hub, the edge, members and machines do, and what each may
  trust;
- [proto/island/v1/island.proto](proto/island/v1/island.proto): the wire format, as gRPC
  services;
- [vectors/vectors.json](vectors/vectors.json): test vectors that every implementation
  must reproduce byte for byte.

Another implementation takes the wire format and the vectors from the flake:

```nix
inputs.island.url = "github:purplenoodlesoop/island";
# island.lib.proto is the directory holding island/v1/island.proto
# island.lib.vectors is protocol/vectors/vectors.json
```
