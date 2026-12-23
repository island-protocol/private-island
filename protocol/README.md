<h1 align="center">island</h1>

<p align="center">The protocol of a small, private WireGuard network that its owner runs entirely themselves.</p>

island connects a handful of machines and one person's devices into one
network, with no hosted coordinator and no account with anyone. Every key that
protects traffic is post-quantum and short-lived, and the one public machine
it needs, the *edge*, is treated as hostile: it helps devices find each other
but can neither read nor redirect their traffic.

This repository is the protocol itself:

- [SPEC.md](SPEC.md): what the hub, the edge, members and machines do, and
  what each may trust;
- [proto/island/v1/island.proto](proto/island/v1/island.proto): the wire
  format, as gRPC services;
- [vectors/vectors.json](vectors/vectors.json): test vectors that every
  implementation must reproduce byte for byte.

## Implementations

- [private island](https://github.com/island-protocol/private-island): the
  coordinator and the hub's agent in Haskell, and the app for Android, macOS
  and Linux in Flutter.

An implementation takes the wire format and the vectors from this flake:

```nix
inputs.island.url = "github:island-protocol/island";
# island.lib.proto is the directory holding island/v1/island.proto
# island.lib.vectors is vectors/vectors.json
```

## Checks

`nix flake check` lints and formats the protobuf with buf and checks the Nix
formatting; `nix run .#fmt` formats both in place.

## License

MIT, see [LICENSE](LICENSE).
