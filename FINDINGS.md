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

**An import list cannot go on in the next line.** Five names from one module make a
line too long, and a line break inside the parentheses is a syntax error, "unclosed
(". The module had to be written before each name instead.

**A test cannot have a file of the project beside it.** Files from outside come
through `testFiles` and the variable `KELP_TEST_FILES`, which outside the project's
shell has to be set by hand.

**A guard cannot use a function that was passed in.** With `byteAt` of type
`Option<Byte> fn[r](Int)`, `Some(b) if isEnd(byteAt) -> ...` is refused, since a
guard must be pure and `r` could be anything. That is right, and the note says what
to do, but every reader that is given to a function meets it.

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
