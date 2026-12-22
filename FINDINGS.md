# What Kelp made hard

Written while rewriting island. Each entry has what was written and what should
have been.

## Open

**A wrapper cannot be pure.** HMAC, base64 decoding or `netip` give the same
result for the same input, yet need `Go`. Agreed: `Go.pure(reason, action)` in
`Std` and `Lib`.

**An opaque type writes its own `Eq`.** Agreed: an instance without a body.

```
instance Eq<Pin> {                   instance Eq<Pin>
  eq(left, right) {
    Pin(a) = left
    Pin(b) = right
    a == b
  }
}
```

**`kelp fmt` breaks a long guard and a tuple arm inside the pattern.**

```
Reserved(                            Reserved(address)
  address                              if Foldable.any(current, (other) -> other.place == place) -> {
) if Foldable.any(                     fail(AlreadyReserved(address))
  current,                           },
  (other) -> other.place == place
) -> { fail(AlreadyReserved(address)) },

(                                    (Some(used), _) -> {
  Some(used),                          (Some(used.place), Invitations(rest))
  _                                  },
) -> {
  (Some(used.place), Invitations(rest))
},
```

**A Go buffer cannot be read in place.** `Go.Bytes` has no length and no access
by position, only copies, which a packet filter cannot afford. Wanted:
`Go.bytesGet` and `Go.bytesLength`.

**Go cannot call Kelp.** Island's code inside wireguard-go needs it; the proposal
is in `DESIGN.md`, "The Go inside the apps".

**`runtime/secret` cannot be reached.** The package exists only when an experiment
is on, and a wrapper has no way to import it conditionally. Wanted:
`a Go.erasing[Go, r](a fn[Go, r]() action)`, which runs the action as it is where
the experiment is off.

## Compiler bugs

**A type named like an effect crashes the compiler** (E0009, "row tail is not a
variable"), after the right error. Fixed on `s2-testing`, by its commit message;
not checked here.

```
type Test(Int size)
decides[Test]() { () }
```

## Good

- An opaque type without `Show` keeps a secret out of logs at compile time.
- `Random.runSeeded` makes a test of drawing at random one line.
- Checking an unchanged module takes 0.03 s; the first tests ran in under 2 s.
