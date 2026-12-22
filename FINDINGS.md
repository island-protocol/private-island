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

**A file cannot be built into a program.** The first plan for Protocol Buffers
needed the compiled `.proto` at run time. Generated types made it unnecessary, but
a word list, a web page or a schema will need it. Wished for: a constant,
`Bytes schema = File.embedded("schema.bin")`, read when the program is built.

**Bytes cannot be given to Go as a string.** Go's `crypto/hkdf` takes its info as
a `string` that holds any bytes, here two raw keys. A Kelp `String` is always valid
UTF-8, so nothing can be passed. The wrapper uses the older `x/crypto/hkdf`, which
takes bytes. Wished for: `Go.bytesAsString`, usable only as an argument to Go.

**Go functions whose error never comes need the same four lines each time.** Every
wrapper has a private helper that turns such an error into a crash with a reason.
Wished for in `Std.Go`: `a Go.sure[r](String reason, a fn[Fail<Go.Error>, r]() action)`.

**`kelp deps` gave advice that did not work.** It said `go get`, which leaves out
what a module needs in turn; Go's own hint, `go mod tidy`, then dropped every
requirement when run before `kelp deps`. Fixed on `s2-lib`: it says `go mod tidy`.

**One missing Go package gives many errors.** Each use of the package adds its own
"the type of this value is not known", which buries the first, useful one.

**Effects as a type argument cannot be written.** `type Route<r>(String path,
String fn[Go, Async, r](String) answer)` works, also in `Array<Route<r>>` and with
`Store` inferred for `r`. A signature cannot say it, so a function that returns
routes needing `Store` has no type:

```
Array<Route<[Store]>> routes() { ... }     // E0100: expected a type, found "["
```

**A lambda cannot take a tuple apart in its parameters.** `Array.indexed`,
`Map.toArray` and `Array.zip` give tuples, so every lambda over them starts with a
line that only unpacks:

```
Functor.map(Array.indexed(limits), (entry) -> {      Functor.map(
  (index, isLimited) = entry                           Array.indexed(limits),
  Device(number = index, isLimited)                    ((index, isLimited)) -> Device(number = index, isLimited)
})                                                   )
```

**`None` sorts after every `Some`.** The order follows the declaration,
`Some(a) | None`, so `None < Some(1)` is false. Haskell and Rust have it the other
way round, and "no handshake yet" reads as the earliest. A test found the mistake.
Wished for: `None` first, or a sentence in the documentation of `Option`.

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
