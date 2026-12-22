# What Kelp made hard

Written while writing island in Kelp, for the language and its library to learn
from. Each entry has what was written and what should have been. *The Haskell* is
[private island](https://github.com/island-protocol/private-island)'s backend.

## Open

**Go cannot call Kelp.** Island's code inside wireguard-go needs it. Decided, and
being built: a library is the handler of an effect, whose operations Go calls
(`DESIGN.md`, "The Go inside the apps").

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

**One missing Go package gives many errors.** Each use of the package adds its own
"the type of this value is not known", which buries the first, useful one.

**A note sends the reader the wrong way.** A module that uses `Array.filterMap`
without importing `Std.Array` is told "Array is a type, not a module: write
filterMap", which does not compile either. Wished for: "import Std.Array first".

**A variant cannot state its name in JSON.** `String id as "user_id"` names a field, and
a variant has no such thing. The desktop app's protocol has a call, an answer and a piece
of news named `state`, and two types of one module cannot both have a `State`. Each got a
module of its own, which reads well: `Reply.State`, `News.State`. The code `nolock` had
to become a variant `Nolock`. With `VariantAsField`, the three hundred lines of JSON of
the Haskell helper became the types themselves.

**Asking whether something is there needs it to be comparable.** `helper.tunnel != None`
is refused when the tunnel holds a private key, which has no `Eq`. The question is not
about the key. A `match` with two arms does it.

**A name that two imported types share is ambiguous even where the type is known.**
`match request { Handshakes -> ... }` is refused when another imported type has a
`Handshakes` too, although `request` can only be of one of them.

**An import list cannot go on in the next line.** Five names from one module make a
line too long, and a line break inside the parentheses is a syntax error, "unclosed
(". The module had to be written before each name instead.

**Closing brackets take a fifth of the lines.** Of the coordinator's first 1,694 lines, 370
were only `)`, `}` or `),`. Each comes from a call whose arguments do not fit in 100
characters, which then has a line for each argument and one for the bracket. Code
that builds messages is mostly that. Worth trying: filling lines with arguments, or
ending the last argument's line with the brackets.

**A type that is a text has to say so to every library.** `Ip` has `parse` and
`format`. JSON, a message's field, a database column and a command-line option each
want an instance of their own class, and a program cannot write one for a type and a
class that are both the library's. JSON has it now for addresses and public keys;
`Lib.Sqlite` and `Lib.Protobuf` have not. A proposal, not built:

- One class in `Std`, `Textual<a>`, with `Option<a> parse(String)` and
  `String format(a)`. JSON, columns and options take a type that has it.
- A field of a message gets its type in a file beside the `.proto`, which stays as it
  is, one line for each: `island.v1.Peer.address = Lib.Ip.Ip`. `protoc-gen-kelp` then
  writes `Ip address as "2"`. For `bytes` the type has `Binary<a>`, with `fromBytes`
  and `toBytes`; numbers of 32 bits may be `UInt16`, and `int64` an `Instant`.
- A field that does not read makes `decode` fail with the field's name. A server
  answers `InvalidArgument`, unless the method says how it refuses: joining the island
  has to refuse everything alike, so the method needs that choice.
- An empty text is what a missing field gives, so a field is either required or an
  `Option`, and the file has to say which.

What it would save here, judged by reading every conversion (126 lines have
one in the core and the coordinator):

| Where | Lines gone |
|---|---|
| Messages in the coordinator, 1,741 lines with its configuration | 40 |
| Its database, with columns | 33 |
| Rosters and the network descriptor in the core | 54 |

That is 4 % of the coordinator. Most conversions stand in a line that stays:
`address = Ip.format(device.address)` becomes `address = device.address`. For the
other servers I expect the same share, about 200 lines in all. The better reason is
that no server could forget to check a field.

**Other patterns, counted in the coordinator.** `State.update((edge) -> Edge(...edge,
field = change(edge.field)))` stands in 20 places and takes 47 lines. A field that can
be named, `State.change(Edge.streams, (streams) -> ...)`, would leave about 20. No
other pattern of the code came to more than ten lines; the brackets above are the only
large one.

**Two kinds of failure in one action.** `try(() -> ...)` takes the first `Fail` of
the action's row, and which that is does not show in the code. With `Fail<A>` and
`Fail<B>` in play, an annotation of the result did not choose the other one. The way
out was one error type for the function.

**An unused parameter needs a name.** `(Call _, Request request)` is refused, and so
is `toJson(value, _)`, while a lambda takes `(_, request)`.

**A name for the value of before.** `State.update((edge) -> ...)` is refused where
`edge` is bound already, usually to `State.get()`, so the parameter is `before` or
`current`, whichever reads less wrong.

**A test cannot have a file of the project beside it.** Files from outside come
through `testFiles` and the variable `KELP_TEST_FILES`, which outside the project's
shell has to be set by hand.

**A test cannot have a program beside it.** The tests of SSH run `ssh-keygen`, which
Nix does not have in its sandbox. It comes as one of the `testFiles` now, and the test
puts its path in the place of the name. Wished for: `testPrograms`, on the tests'
search path.

**A guard cannot use a function that was passed in.** With `byteAt` of type
`Option<Byte> fn[r](Int)`, `Some(b) if isEnd(byteAt) -> ...` is refused, since a
guard must be pure and `r` could be anything. That is right, and the note says what
to do, but every reader that is given to a function meets it.

**Whether an `Option` has a value cannot be asked of every value.** `key != None` needs
`Eq` of what is inside, which a secret and a type holding one do not have, though the
question never looks inside. `Island/Member` has three functions of four lines each for
it. Wished for: `Option.isSome`, or a test of a pattern as an expression.

**A task cannot be told to stop.** A member that wakes ends the calls it made before the
sleep. `Task` has no `cancel`, so each call races with a channel of its own that is
closed to end it, and a map of those channels has to be kept (`Island.Member.Away`).
Wished for: `Task.cancel(task)`.

**An array of functions takes only functions of one type.** A function that performs
less fits wherever one that performs more is expected, but an array of them does not:
`[network, (send) -> work(send)]` and `[calls] ++ others` are refused, until each is
wrapped in `(send) -> network(send)`. Arrays never change, so it would be safe.

**An import that nothing uses stays unnoticed.** After one change of types 23 of them
were left, found by a script that removed each and checked again. Wished for: a
warning, and `kelp fmt` or a fix that removes them.

## Compiler bugs

**A constant takes the value of its namesake.** Under Nix, where each module is
compiled by itself, a constant has the value of one with the same name in a module
that is imported. `kelp test` is right, so only CI showed it: home waited a minute,
the `retry` of another module, where its own said 30 seconds. Mended in Kelp
the same day.

**A private variant type breaks builds one module at a time.** A type such as
`type _Letter = _Happened(Event event) | _TimeToLook` compiles with `kelp build` and
`kelp test`, and not under Nix: Go does not export names that begin with `_`, and
the implementation is another Go package than the interface. Variants without the
`_` get around it.

## Settled while writing

- A Go buffer had no length and no access by position: `Go.bytesLength` and
  `Go.bytesGet`.
- Go's `runtime/secret` could not be reached: `Go.erasing`.
- A function that returns routes needing an effect had no type: `Route<[Store]>`.
- `None` sorted after every `Some`; it comes first now, as "no handshake yet" should.
- A lambda takes a tuple apart in its parameters, `((index, item)) -> ...`. It could
  before too, and nothing said so.
- `kelp deps` named a command that left out what a module needs in turn.
- A wrapper could not be pure: `Go.pure(reason, action)`.
- An opaque type wrote its own `Eq`, six lines each: an instance without a body.
- The formatter took patterns apart: its new layout made these files 100 lines
  shorter.

## Good

- An opaque type without `Show` keeps a secret out of logs at compile time.
- `Random.runSeeded` makes a test of drawing at random one line.
- Exhaustive matches and opaque types moved mistakes to the compiler. Of the
  mistakes that only tests found, one was the order of `None`, and one was a rule
  copied without the time it depends on.
- Derived JSON read `deployment.json` and wrote the log store's format on the
  first run.
- 150,000 random cases agree with the Haskell core.
- Checking an unchanged module takes 0.03 s; the first tests ran in under 2 s.
