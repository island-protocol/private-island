# island in Kelp

The backend of [private island](https://github.com/island-protocol/private-island),
designed from [the protocol](https://github.com/island-protocol/island) (its
`SPEC.md`) and from what private island adds to it (its `DESIGN.md` and
`docs/reactive.md`), not from its code. A Kelp server takes the place of a
Haskell one on the same machine, and back.

In this document *the Haskell* and *today* mean private island's backend as it
runs now, and *the apps* its apps for Android, macOS and Linux, which stay. *Home*
is the machine the protocol calls the hub.

## How this code is written

1. **A module is one idea**, and its first lines say it in the words of the
   protocol. Then come its types, then what can be done with them, then its
   private helpers. A type with rules of its own has its own module.
2. **Meaning has a type.** Keys, codes, addresses, versions and endpoints are
   never a bare `String` or `Int`, and a value that breaks a rule cannot be made.
   The field of an opaque type has a name when the module reads it more than once.
3. **Names follow the library.** What reads text and may refuse is `parse`; a
   plain conversion says what it gives, `tokenOf(code)`. A function is never named
   like a parameter beside it. An empty collection is `Empty.empty()`.
4. **A secret has no `Show`.** Printing one does not compile.
5. **A failure says what the caller can act on**, and no more. Where the protocol
   makes every refusal the same, the result is an `Option`.
6. **A rule is a pure function** from the old state to the new, in the shape
   `State.modify` takes: `(result, next)`.
7. **An effect is small and named for the domain.** Its handler is the only place
   that touches the world.
8. **Say it plainly.** No idiom a newcomer must decode: a `match` on an `Option`
   rather than `Foldable.any` over it. Compare what identifies a thing, not the
   whole of it. Several values that belong together are a record.
9. **No layer that only passes on**, no option nobody uses.
10. **Tests are the rules, one each**, named as sentences, through the public
    functions. A property where a rule covers many values; exact bytes only for
    the protocol's vectors.

## Shape

Every long-running program has the same three parts.

- **The core** is pure: `(State, Array<Action>) step(State state, Instant now,
  Event event)`, and `Option<Instant> deadline(State state)`, the next moment at
  which time alone changes something.
- **One owner task** holds the state. It waits in one place, for an event on its
  channel or for the deadline, runs `step` and performs the actions in order, so
  what a reply promises is on disk and in the kernel before the reply goes out.
- **Sources and workers** are tasks that only send events: the RPC server, the
  one WireGuard sampler, netlink, logind, file changes. A slow call to another
  machine runs in a worker, and its result comes back as an event.

A call from outside is an event with a ticket, answered by the action
`Reply(ticket, ...)`; a stream is a ticket that gets several. Nothing else is
shared, so there are no locks, no retry loops and no "changed" flags. Tests feed
events and compare actions; time is an argument.

## Programs

| Program | State | Events | Actions |
|---|---|---|---|
| `island-coordinator`, on the edge | members and their link keys, invitations, rosters, proposal, offers, rotations, attempts per source, last readings, open streams | a call, a WireGuard reading, a stream closed | store, set or remove a peer, send, reply, log |
| `island-agent`, on the hub | roster history, members, pair keys (confirmed, pending), reported candidates, public address, edge link, open streams, SSH ledger | a call, a message or the end of `WatchPeers`, a reading, a network change, an address answer, drain keys changed | save, set, remove or restart a peer, call the edge, ask the address services, sign and send, reply, log |
| `island follow`, `island machine` | roster, neighbours (key, ladder, trial), links to home and the edge, streams | a directory, a members message, a reading, a network change, a wake, a call answered or failed | set a peer, route or endpoint, open a stream, pair, rotate, rejoin, log |
| `island tunneld`, the desktop helper | wanted and applied configuration, watchers, last error | a request, a reading, a network change, a wake, a line logged | configure, filter, DNS, push, reply, log |
| `island` commands | none | none | read, sign, deliver, print |

`follow` and `machine` are one core with two configurations: a machine has no
link to the edge.

**Effects:** `Kernel` (WireGuard, addresses, routes, filter), `Store` (the
coordinator's database), `Files` (state on disk, with modes), `Peers` (calls to
other machines), `Tools` (`ssh-keygen`, `resolvectl`, `pkcheck`, `systemctl`),
and `Clock`, `Random` and `Log` from the library.

## The chains of events

Those of private island's `docs/reactive.md`, and what does the work here.

| Chain | Here |
|---|---|
| A device wakes or changes network | one event; `step` gives rejoin, pair, reopen and ship as actions, each result an event |
| `Enrolment.Rejoin` | a call; the proof and the replay rule are pure |
| `WatchDirectory` | the state keeps what each stream was last shown; `step` sends where that differs, or where 20 s have passed |
| The roster changes | the directory names a newer version: one action reads the history |
| A link goes silent or comes back | the sampler's transitions, a pure function of two readings |
| Home's public address | news from the edge or netlink: ask both services, sign when they agree |
| A machine's routes | worked out in `step`, changed only where they differ |
| Backstops, the pairing ladder, key freshness | entries in `deadline`, each backstop logged when it fires |

## Modules and size

Lines of code without imports, comments, blanks, tests and generated code. The
Haskell is counted; "Kelp" is an estimate, to be replaced by real numbers.

| Part | Haskell | Kelp | What goes, and why |
|---|---|---|---|
| Rules: addresses, invitations, rosters, network | 803 | 950 | nothing; named types and shorter lines make it longer |
| Routes, sampler, news | 385 | 430 | the same |
| Phrases and words | 177 | 25 | a library has BIP39 and its words |
| Keys and crypto, with its C | 520 | 100 | OpenSSL bindings; Go has the algorithms |
| Kernel: netlink, WireGuard, filter | 1,020 | 120 | the wire encoding of netlink and nftables |
| Coordinator | 1,124 | 750 | shared variables, generation counters, table code |
| Agent and log drain | 1,039 | 700 | the same, and the lock around WireGuard |
| Member and machine | 994 | 600 | two sets of loops become one core; retry code |
| SSH | 439 | 380 | the certificate parser |
| Desktop helper | 1,090 | 650 | JSON written by hand, now derived |
| Configuration, commands, install | 1,027 | 750 | flags repeated as records |
| **Backend** | **8,618** | **5,455** | |
| Go inside the apps | 369 | 200 | one packet reader for the filter and the resolver |
| New wrappers in Kelp's own `lib/` | | 1,050 | for every Kelp program |

**Counted so far:** the pure core is 1,610 lines, against about 1,660 for the
Haskell it replaces, 139 of those the word list; the packet filter's rules are 51
more. So pure rules do not shrink, as expected; the saving has to come from what
surrounds them, which is not written yet. The message types are generated.

## Libraries

Each is wrapped once as `Lib.*`, with Kelp types only.

| Wrapper | Go package | Instead of | Why |
|---|---|---|---|
| `Key`, `X25519`, `Ed25519`, `MlKem`, `MlDsa`, `Hash` | `crypto/...` | circl for all | the standard library, where it can |
| `Key`, derivation | `x/crypto/hkdf` | `crypto/hkdf` | the standard one takes its info as text, and ours is keys |
| `Sealing` | `x/crypto/chacha20poly1305` | `crypto/hpke` | the protocol fixes the construction |
| `MlKem` and `MlDsa`, private keys on disk | `cloudflare/circl` | converting the files | below |
| `Ip`, `Hex`, `Base64`, `Query` | `net/netip`, `encoding/...`, `net/url` | | the standard library |
| `Protobuf` | `google.golang.org/protobuf`, `protowire` | `protoc-gen-go` structs | `protoc-gen-kelp` writes Kelp types with the field numbers, and derivation does the rest; no conversion code |
| `Rpc` | `connectrpc.com/connect` | `grpc-go` | serves gRPC, gRPC-Web and Connect on `net/http`, as today's server does |
| `Sqlite` | `modernc.org/sqlite` | `mattn/go-sqlite3` | no C, so one static binary |
| `WireGuard` | `wgctrl` | the `wg` tool | WireGuard's own; last changed December 2024 |
| `Network` | `vishvananda/netlink` | `mdlayher/netlink` | links, addresses, routes and their changes, ready made |
| `Firewall`, `PacketRules` | `google/nftables` | the `nft` tool | no process, atomic batches; the rules are values, for the kernel or for one packet |
| `Bip39` | `cosmos/go-bip39` | `tyler-smith/go-bip39` | the original repository is gone |
| `Ssh` | `x/crypto/ssh` | our parser | reads keys and certificates; `ssh-keygen` still signs, as the protocol says |
| `Flags` | `spf13/pflag` | `kong`, `cobra` | needs no struct tags |
| `DBus`, `Watch`, `Qr` | `godbus/dbus`, `fsnotify`, `rsc.io/qr` | `busctl`, polling, `skip2/go-qrcode` | small |

**Old key files.** OpenSSL wrote the edge's ML-KEM key (2,400 bytes) and the
ML-DSA signing keys (4,032 bytes) in expanded form. Go's packages take only
seeds, which cannot be recovered from it. circl has the expanded form, so
existing keys keep working and going back stays possible. Tried with OpenSSL
3.5.9: circl reads its files and writes them back byte for byte, and OpenSSL uses
keys circl made. Keys that live only in memory use the standard library.

## Secrets in memory

Private and shared keys are opaque, without `Show`. Their bytes leave only as a
`Secret`, so `expose` marks each such place: writing a key file, and handing a key
to the kernel. Generation, encapsulation, derivation and signing run inside
Go 1.27's `runtime/secret` where the build turns it on
(`GOEXPERIMENT=runtimesecret`, Linux on x86-64 and ARM); without it the same code
runs without erasure. A handle is dropped as soon as the protocol allows; a
replaced pre-shared key matters most. The units get no core dumps and no swap
(`LimitCORE=0`, `MemorySwapMax=0`).

What someone holding an image of the memory gets:

| | Haskell today | Kelp | wireguard-go |
|---|---|---|---|
| Keys in use: WireGuard, link bases, ML-KEM, signing, current pre-shared keys and the fallback | yes | yes | yes, its own |
| One-time ML-KEM keys and shared secrets after use | until the memory is reused | erased at a garbage collection, which Go forces every two minutes | zeroed in places; its source calls this "mostly impossible in Go at the moment" |
| Replaced pre-shared keys | until the memory is reused | the same erasure, for copies made inside the wrapper | as above |

Not covered, today or here: SQLite's page cache, disk blocks of replaced files,
and private keys the app sends the desktop helper as text. Whoever reads the
live process gets the keys in use, as with any WireGuard.

## The Go inside the apps

The edge filter and the DNS divert run inside wireguard-go, per packet, on its
buffers. Two things are needed.

**One filter.** The rules are data (`Island.EdgeFilter`, in the types of
`Lib.PacketRules`): each is a list of tests of a number in the packet. The apps ask
them about each packet, and the desktop helper gives the same list to nftables. A
packet too short for a test is dropped. A trial in a
development build allocates nothing and takes 240 to 400 ns a packet on an M-series
Mac; the decision written out takes 38 to 98 ns, today's Go 4 ns. If the list
is too slow on a phone in a release build, the app gets the written-out form,
held equal to the list by a property.

**A Kelp library.** The smallest addition found: next to `main`, an entry function
`library`, whose result is a record of functions.

```
type Edge(
  Tun.Device fn[Go](Tun.Device) guard,
  Bool fn[Go](String) setEdge,
  Bool fn[Go](String, String) setDns
)

Edge library[Go, Async]() { ... }
```

`kelp build --library -o edge Edge.kelp` writes an ordinary Go package with
`Guard`, `SetEdge` and `SetDns`. `library` runs once, on first use, in a scope
that lives as long as the process, so shared state is made there and closed over.
wireguard-go's own `main` calls `edge.Guard(tun)`. With `--c wg`, functions on
text, numbers and `Bool` are also exported to C, as `wgSetEdge`. The JNI file, by
which Android calls the library, stays in C. The filter reads a packet where it
lies, with `Go.bytesGet`.

## How it is checked

- **Vectors:** every value in the protocol's `vectors.json`, read from that file and
  compared byte for byte. A vector that no test knows fails.
- **Rules:** the meaning of every property and unit test that the Haskell has.
- **Differential:** the Haskell core and this one on the same random inputs
  (`Differential/`): labels, addresses, candidates, ladders, links, access lines.
- **Keys:** files written by OpenSSL are read here, and the reverse.
- **In place:** a server's state directory goes from Haskell to Kelp and back.
- **Machines:** private island's NixOS tests, unchanged, with either server on either
  side, the hostile-edge test among them.
- **Security:** constant-time comparison in one function; file modes asserted;
  limits on every input (a message 256 KiB, headers 16 KiB, 256 connections, 16
  offers, 8 candidates); replay rules as properties.

## Order

1. The core and the crypto wrappers.
2. `Protobuf`, `Rpc`, `Sqlite`, then the coordinator beside a Haskell agent.
3. `WireGuard`, `Network`, `Firewall`, then the agent.
4. `follow`, `machine`, SSH and the commands.
5. The desktop helper.
6. The apps' library.

Each step replaces one program and passes the machine tests before the next.

## Differences in behaviour

Each is a recommendation, open to a ruling.

- A pin that is not four digits does not count as a wrong guess. It can match
  nothing, and the limit per source still counts it.
- An address with leading zeros (`10.20.0.021`) is refused everywhere; the Haskell
  refuses it in a roster and takes it in a configuration.
- A TCP packet from or to the edge whose header is cut off after the fields that the
  filter tests passes it, as it does in the kernel; the apps drop it today. Whoever
  receives such a packet drops it.

## Questions about the protocol

- **A limited member learns when every other device was last at home.** Home leaves
  the others out of `seen` for it, but `heard` carries everybody's key and last
  handshake, in the Haskell and, as it stands, in Kelp. The protocol says a limited
  member is shown no neighbours on `WatchMembers`, and does not speak of `heard`.
  I would leave them out there too; the apps would then show such a member no
  "heard 20 s ago" for devices it cannot reach anyway.
