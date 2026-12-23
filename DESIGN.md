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
8. **Say it plainly.** Match on an `Option` when both cases say something. When
   `None` means nothing, `None`, a default, a failure or `False`, use
   `Foldable.forEach`, `Functor.map` or `Monad.flatMap`, `getOr`, `orFail`,
   `Foldable.any`. Where that would need a lambda inside a lambda, match, and so
   does a function that calls itself for `Some`. Compare what identifies a thing, not the
   whole of it. Several values that belong together are a record.
9. **No layer that only passes on**, no option nobody uses.
10. **Tests are the rules, one each**, named as sentences, through the public
    functions. A property where a rule covers many values; exact bytes only for
    the protocol's vectors.

## Shape

Every long-running program has the same three parts. The coordinator is the first
(`Island/Coordinator/`).

- **The core** is one function, `step`: from the state, the moment and an event to
  the next state and what the callers are told. It asks for what it cannot know,
  such as an unguessable number or the operator's file, through small effects that a
  test answers.
- **One owner task** holds the state. It takes one event after the other and runs
  `step`. **The state is the truth**: what to write to disk and what to change in
  WireGuard is the difference between the state before and after, worked out in one
  place for each. Only then does anybody get an answer, so what a reply promises is
  on disk and in the kernel.
- **Sources** are tasks that only send events: the calls, netlink, logind, file
  changes.
- **Work that takes long** runs beside the owner, a call to another machine or
  `ssh-keygen`. It is begun in the core with what the owner does with its result:
  `Beside.begin(duty, () -> Outside.publish(...), (outcome, now) -> ...)`. So a call
  and what follows from its answer stand in one place, and a test answers for the
  others (`Island/Home/Beside.kelp`, `Island/Member/Beside.kelp`).

**An event may be a function.** What happens to home, a member or a machine besides a
call is a `Turn`, what the owner does about it. Three rules keep that honest:

- Only `step` runs a turn, so what follows goes to the disk and the kernel first, as
  for any event.
- The function gets the answer and reads the rest from the state of that moment. What
  has to be as it was when the work began, such as a key, it compares.
- Each piece of work has a name, its duty, and goes once at a time. The duties are the
  list of what a program has others do. At home a duty under way is left to end; on a
  device, which may have slept, the new work ends the old.

**Time is an event too.** WireGuard announces nothing about handshakes, so its
interface is read once a second, and everything that waits for a moment is looked at
then. Nothing else keeps a clock.

A call from outside is an event with a ticket, answered to that ticket, now or
later; a stream is a ticket that gets several messages, the next only once its
caller took the last. So nobody waits for a slow caller, and a slow one gets the
state of now and not every one in between. **The methods of the protocol are one
table**: the message types, who may call, and the function that answers.

What every server needs is written once: `Island.Calls` (tickets and what comes back
to them), `Island.Methods` (the table), `Island.Streams` (what an audience was last
shown, and when it hears again), `Island.Serving` (the owner task, the calls around it,
the sources, and the look once a second) and `Island.Interface` (WireGuard in line with
the state, and nobody told that all is well when it is not). A server brings its state, its `step`, who its callers
are, and how the disk and the kernel follow the state.

`Linux/` has the modules that need Linux to compile, because they use `Lib.Network` or
`Lib.Firewall`. Everything in `Island/` compiles and is tested on a Mac as well.

Nothing else is shared, so there are no locks, no retry loops and no "changed"
flags. Tests send events and compare states; time is an argument.

## Commands

A command is a function around the pure rules, and a line of the program's own. What
it does to the world goes through small effects: `Operator` says and asks, `Rosters`
and `Enrolment` are the calls to home and to the edge, `Commands` runs `ssh-keygen` and
`systemctl`. So a test plays the operator with a list of answers, and home with the
real rules.

- **The command line is a type** (`Lib.Flags`). Reading it gives a value,
  `CommandLine.Request`, and nothing happens before the whole line is understood. Where
  every option reads by itself, that value is what the command takes. What both
  `install`s are told is one type inside theirs (`ServerOptions`).
- **`install` writes the type that `run` reads** (`Config.Written`), so the two cannot
  drift apart.
- **SSH is in two halves.** Home's owner decides about a certificate and enters it in
  the ledger (`Island.Ssh.Certifying`, pure); a worker has `ssh-keygen` sign it
  (`Island.Ssh.Authority`). A machine keeps its own certificates in rounds
  (`Island.Ssh.Machine`).

## Programs

| Program | State | Events | What follows |
|---|---|---|---|
| `island-coordinator`, on the edge | members and their link keys, invitations, rosters, proposal, offers, rotations, attempts per source, last readings, open streams | a call, a WireGuard reading, a stream closed | store, set or remove a peer, send, reply, log |
| `island-agent`, on the hub | roster history, members, pair keys (confirmed, pending), reported candidates, public address, edge link, open streams, SSH ledger | a call, a message or the end of `WatchPeers`, a reading, a network change, an address answer, drain keys changed | save, set, remove or restart a peer, call the edge, ask the address services, sign and send, reply, log |
| `island follow`, `island machine` | roster, neighbours (key, ladder, trial), links to home and the edge, streams | a directory, a members message, a reading, a network change, a wake, a call answered or failed | set a peer, route or endpoint, open a stream, pair, rotate, rejoin, log |
| `island tunneld`, the desktop helper | the tunnel as last applied, its interface and links, whose resolvers are used, the work under way, watchers, last error | a request, some seconds passed, a network change, a wake, an endpoint found, a confirmation, work done | configure, filter, DNS, reply, news, log |
| `island` commands | none | none | read, sign, deliver, print |

`follow` and `machine` are one core with two configurations: a machine has no
link to the edge, and its link to home is its operator's.

**Effects of their own:** `Callers` (what a caller is told), `Jobs` (work that begins
beside), `Outside` (everybody whom a program asks), `Secrets` (what is drawn at random
or takes a key), `Deployment` (the operator's file), `System` and `Files` (the desktop
helper's network and disk). `WireGuard`, `Sqlite`, `Http`, `Commands`, `Clock`, `Random`
and `Log` are the library's.

## The chains of events

Those of private island's `docs/reactive.md`, and what does the work here.

| Chain | Here |
|---|---|
| A device wakes or changes network | one event; `step` begins rejoining, pairing and the streams anew, each result a turn ("Waking", below) |
| `Enrolment.Rejoin` | a call; the proof and the replay rule are pure |
| `WatchDirectory` | the state keeps what each stream was last shown; `step` sends where that differs, or where 20 s have passed |
| The roster changes | the directory names a newer version: one action reads the history |
| A link goes silent or comes back | the sampler's transitions, a pure function of two readings |
| Home's public address | news from the edge or netlink: ask both services, sign when they agree |
| A machine's routes | worked out in `step`, changed only where they differ |
| Backstops, the pairing ladder, key freshness | moments in the state, looked at once a second, each backstop logged when it fires |

### Waking

A member that slept is whole again within five seconds: its links to the edge and to
home have a handshake, and home answers.

- **What a wake is.** logind says so on the system bus. Where there is none, as in a
  container or a machine that was paused, the device sees it by itself: it looks at its
  WireGuard once a second, and a look that comes more than ten seconds after the one
  before, or before it, says that the device slept or that its clock was set. That
  costs up to a second. A clock that is set by more than ten seconds starts the chain
  too, which does no harm.
- **Both at once.** Two signs within five seconds are one wake. When the look came first,
  logind's word starts the two links once more and leaves the calls alone. A machine
  test was whole only after 6.4 s without it: the look saw the wake before the
  kernel had finished going to sleep. Linux then ended the new sessions, and begins no
  handshake within five seconds of the last.
- **The chain.** At once: the link to home starts afresh on its key, or on the one
  before when no handshake ever followed that key; the edge is asked to rejoin; home's
  directory is opened. The edge's stream waits for the rejoin, since it comes over that
  link.
- **A new key comes last.** Home is asked for one five seconds later, when the link has
  settled. The Haskell asks at once. An offer that home takes while the link starts once
  more loses its answer: then home is on the new key and the member on the old one, and
  no handshake succeeds. It happened in two machine tests out of six, for more than five
  seconds. A link that has no handshake after a second may be in that state, so it is
  paired through the edge right then. Not so when its key was only just agreed: that one
  is the same at both ends, and another would end the handshakes on it.
- **What a restarted peer keeps** is what the kernel has at that moment, read again for
  it. The last look may be from before the directory said where home is.
- **A lost packet.** WireGuard repeats a handshake that got lost after five seconds,
  which alone breaks the promise. So a link that was started afresh and has no
  handshake a second later is started again, three times at the most, and is
  WireGuard's own affair after that. Two lost packets on each link still leave the
  device whole in time (`aMemberThatSleptIsWholeWithinFiveSeconds`). The price: on a
  network where a handshake takes longer than a second, the first three are wasted.

**A known fault of the Haskell member.** It starts its link to home afresh once when it
wakes, and not again. When a handshake began just before, the new one follows within 20
ms: WireGuard drops the second of two so close together, and begins the next only after
five seconds, so the device is whole too late. The kernel's log of one failed machine
test shows it, between a Haskell laptop and a Haskell home; two more failed on the same
link, with the decisive lines missing. All ran with the coordinator from here, which
takes no part in it. So a run of `coordinator-island` may fail in the wake test now and
then, and so may one with the Haskell alone. A member from here starts the link again
after a second.

## Who may ask the desktop helper what

`island tunneld` is the one program of a desktop that may change its network, and it
holds the keys. What it is asked is judged by who asks, and the kernel says who that
is, for each connection.

| Rule | Where it is kept | What tests it |
|---|---|---|
| Only root and the group `island` reach it | the socket, `0660` and root's, moved to its place when it has both; its folder, `0750` | the machine test; `Lib.LocalSocket`'s |
| Whose request it is comes from the kernel, never from the request | `Server._connected` | the machine test |
| One user's keys, secrets, log, links and choice are nobody else's | every file and exchange has the user's number in its name | `StepTest`: secrets, exchanges, links and log, choice |
| Its files are root's alone | `Folder`, `0600` and `0700` | `FolderTest`, the machine test |
| No key of the app's leads out of its folder | the file's name is the key in digits | `StepTest.noKeyLeadsOutOfItsUsersFolder` |
| A lock key never leaves it, and signs only what its owner confirmed for the reason shown, each time | `Keys.sign` asks, `Keys.signConfirmed` signs; polkit's `auth_self`, for the process that connected | `StepTest`, `ServerTest`, `InstallTest`, the machine test |
| A recovery phrase signs without a question: the words are the authority | `Keys.signWith` | `StepTest`, the machine test |
| No default route, and no tunnel without the filter against the edge | `TunnelConfig`, `Tunnels.apply`; the filter is in place before the interface | `StepTest`, the machine test |
| Off means off, for that user and across a restart | `Tunnels.start`, `Tunnels.proceed`; a choice that does not read counts as off | `StepTest`, the machine test |
| A message has 8 MiB at most, and 64 connections are open at once | `Message.lengthIn`, `Lib.LocalSocket` | `MessageTest`, `ServerTest` |
| It may change the network and nothing else | the unit: `CAP_NET_ADMIN` alone, no new privileges | `InstallTest` |

The tunnel itself is the machine's: any user of the group may replace it, take it down
and read its state, the age of its handshakes and why it did not start, as today.

## Modules and size

A line counts unless it is an import, a comment, blank, or holds only closing
brackets, commas and semicolons: the formatter gives those lines of their own, and the
Haskell does not. Characters are those of the same lines, without the indentation.
Tests and generated code do not count, nor do the wrappers in Kelp's own `lib/`, which
every Kelp program shares. Both sides are counted by `tools/count.py`, which puts
every file into one part, so that a row compares the same work:

    python3 tools/count.py PRIVATE-ISLAND

| Part | Haskell, lines | Kelp, lines | Haskell, characters | Kelp, characters | Kelp : Haskell |
|---|---|---|---|---|---|
| Rosters, network descriptors, invitations | 788 | 730 | 33,013 | 28,942 | 0.88 |
| Keys, seals and signatures | 598 | 173 | 36,686 | 8,410 | 0.23 |
| Kernel: netlink, WireGuard, filter | 1,115 | 219 | 48,709 | 8,829 | 0.18 |
| Calls, streams, readings, the log | 301 | 368 | 11,315 | 14,045 | 1.24 |
| Coordinator | 1,247 | 989 | 58,749 | 42,016 | 0.72 |
| Home and its log drain | 1,148 | 1,022 | 53,155 | 44,819 | 0.84 |
| Member and machine | 721 | 1,140 | 35,118 | 45,633 | 1.30 |
| What home and a member share | 343 | 275 | 14,313 | 11,828 | 0.83 |
| SSH | 506 | 427 | 22,813 | 17,724 | 0.78 |
| Desktop helper | 1,414 | 1,434 | 58,381 | 58,043 | 0.99 |
| Configuration, commands, install | 1,181 | 1,537 | 52,744 | 62,691 | 1.19 |
| **Backend** | 9,362 | 8,314 | 424,996 | 342,980 | 0.81 |
| Go inside the apps | 196 | 216 | 6,568 | 8,481 | 1.29 |

Everything is written. What goes is what libraries do: OpenSSL's bindings and the list
of words for phrases, and the encoding of netlink, WireGuard and nftables. Without those
two rows the Kelp has 4 % more lines and 4 % fewer characters than the Haskell. The
coordinator and home are smaller by their own design. **The member and the machine, and
the commands, are larger than the Haskell**: a peer that should be otherwise is found by
comparing two states, where the Haskell changes it on the way, and each option is
declared with its type and its help.

An address, a key, a name and a time are types of their own here. The Haskell passes
them as text, and checks them where somebody thought of it.

These were designed twice, and the second time took out a tenth of the coordinator and of
the commands, a fifth of home and a sixth of the member: a change had been written three
times, for the state, the disk and WireGuard, and a call and its result stood in two
places.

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
| `DBus` | `godbus/dbus` | `busctl`, `resolvectl`, `pkcheck` | the desktop helper asks resolved and polkit, and hears logind |
| `LocalSocket` | `tailscale/peercred` | `Lib.Rpc` | the desktop app speaks JSON, and the kernel says who it is |
| `Qr` | `rsc.io/qr` | `skip2/go-qrcode` | small |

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

**One rule, said twice.** The rules are data (`Island.EdgeFilter`, in the types of
`Lib.PacketRules`): each is a list of tests of a number in the packet, and the desktop
helper gives that list to nftables. Asking the list about every packet of a phone is
too slow, 240 to 400 ns a packet in a development build, so `Island/Apps/Filter.kelp`
writes the decision out. That is a second copy of a rule of security: who changes one
changes both, and `Island/Apps/FilterTest.kelp` holds them to each other on random
packets, with fragments, headers of a wrong length, damaged bytes and packets cut
short. The one difference is what a damaged packet is. The rules go by the length
that a packet gives itself, as the kernel does; the filter goes by the length it has,
as today's Go does, and lets no packet from or to the edge pass whose TCP header is
not whole.

**A Kelp library** is the handler of an effect, and the operations of the effect are
what Go calls:

```
effect Tunnel {
  Device guard(Device device),
  Bool setEdge(String address),
  Bool setDns(String resolver, String servers)
}
```

Go sees an ordinary package with `Guard`, `SetEdge` and `SetDns`; `Island/Apps/_go/edge.go`
puts it in the place of today's `edge.go` and `dns.go`. What the operations share is
kept by `runState` around the handler, for as long as the process lives. The files that
export to C and Swift, and the JNI file, stay as they are.

`Differential/Apps/build.sh` puts the library beside today's Go. Today's eleven tests
pass against it, and on 3,000,000 random packets both decide alike.

A packet of 1280 bytes, release build, M-series Mac, in ns. The device of the
benchmark is in every number; reading from it copies the packet. Nothing allocates.

| Packet | Device alone | Today's Go | Kelp |
|---|---|---|---|
| to the edge | 19 | 28 | 69 |
| to others | 19 | 28 | 66 |
| from the edge | 2 | 6 | 31 |
| from others | 2 | 5 | 26 |

At 100,000 packets a second that is 2 to 4 ms of each second more than today. A
program with nothing but the library holds 223 KiB of heap, with today's Go 202, has
12.1 MiB from the system instead of 8.3, and is 0.9 MiB larger.

## How it is checked

- **Vectors:** every value in the protocol's `vectors.json`, read from that file and
  compared byte for byte. A vector that no test knows fails.
- **Rules:** the meaning of every property and unit test that the Haskell has.
- **Differential:** the Haskell core and this one on the same random inputs
  (`Differential/`): labels, addresses, candidates, ladders, links, access lines.
- **Keys:** files written by OpenSSL were read here, and the reverse, by hand ("Old key
  files"). No test repeats it.
- **In place:** the servers keep the Haskell ones' tables and files, and tests read back
  what they wrote. The machine test `swap` changes the programs of a running island and
  changes them back, on the state that each left; `KeptTest` does it for the desktop
  helper's files.
- **Machines:** private island's NixOS tests, unchanged, with each program from here in
  the place of the Haskell one, by itself and together (`nix/machine-tests.nix`), built
  as every day and as released. They measure times, so a test that passed once is not
  yet a test that passes: the workflow `compare` runs any of them many times, with a
  program from here and without. The hardest is a woken laptop that has to be whole
  within 5 s, since Linux starts no handshake within 5 s of the last ("Waking").
- **Security:** constant-time comparison in one function; file modes asserted;
  limits on every input (a message 256 KiB, headers 16 KiB, 256 connections, 16
  offers, 8 candidates); replay rules as properties.

## Differences in behaviour

Each is a recommendation, open to a ruling, unless it says that it is decided.

- A pin that is not four digits does not count as a wrong guess. It can match
  nothing, and the limit per source still counts it.
- The coordinator takes over the database of a Haskell one that ran in its present
  version. The older forms, which the Haskell converts at its start, it does not read.
- The coordinator compares its WireGuard peers with its store every second, not once
  a minute, and puts them right at once.
- An address with leading zeros (`10.20.0.021`) is refused everywhere; the Haskell
  refuses it in a roster and takes it in a configuration.
- A TCP packet from or to the edge whose header is cut off after the fields that the
  rules test passes the desktop helper, as it does in the kernel; the apps drop it, as
  today. Whoever receives such a packet drops it.
- Seven spellings of the apps' two settings are read by today's Go and refused by
  `Island/Apps`, which then keeps the setting it had. What is refused in an address of
  the edge stops the tunnel from starting, as any text that is none does today.

  | Setting | Text | Who could have it |
  |---|---|---|
  | edge | `[10.20.0.3]:7400` | nobody: the app also makes `<address>/32` of it for WireGuard, which does not parse |
  | edge | `::ffff:10.20.0.3` | an operator who gave that as `--edge-address`; home reads four numbers with dots alone and could not make a peer of it, so such an island does not work today |
  | edge | `[::ffff:10.20.0.3]:7400` | nobody, as the first |
  | resolver | `::ffff:10.20.0.1` | nobody: Android gives the address it has read, and writes this one as `10.20.0.1` |
  | servers | `fe80::1%`, a zone without a name | nobody: Android writes a zone with its name or not at all |
  | servers | `192.0.2.53%wlan0`, IPv4 with a zone | nobody: Android writes zones on IPv6 only |
  | servers | `,`, a list of nobody | nobody: the app gives an empty text, which both read as no servers |

  Decided: all seven are refused. One spelling for one address is the rule everywhere
  else here, and no working island has these
  (`TunnelTest.anotherSpellingOfAnAddressIsRefused`).
- Home starts the link to the edge on the key it had last, not on the base key. After
  a restart of home alone the link works at once instead of after three minutes; when
  the edge restarted too, it takes those three minutes.
- Home refuses to start without `edgeKeyFile`, since the edge would refuse all it asks,
  and with a roster on disk that does not read, since it would accept an older one.
- Home puts back within a second what somebody else changed on a member's peer or on
  the key of the link to the edge.
- An SSH serial never comes back: the newest certificate stays in the ledger when it has
  expired. The Haskell starts again at 1 when all have.
- A device has at most four open streams of the directory; a fifth ends the first.
- Home counts a stream from the edge as lost after 75 s without a word. The Haskell
  waits for as long as the connection stands.
- The agent takes over the state of a Haskell one in its present form. Pair keys still
  in `/run/island-agent`, where older versions had them, it does not read.

- A member replaces its key with a neighbour every two minutes while their link is
  direct, as the protocol says. The Haskell member agrees one key and keeps it.
- A member and a machine remove their neighbours' peers when they start and when they
  stop. The Haskell member leaves them, and their addresses then lead nowhere until it
  has paired with each again.
- A directory that the edge relays counts only when home signed it after the last one
  that the device knows, so that the edge cannot bring back where a neighbour was.
- A neighbour whose link fell silent is looked for from the first rung of its ladder.
  The Haskell goes on where it stopped, past the address that worked.
- An offer to home that fails over the link goes through the edge with the time of the
  first try, up to 5 s before. So the clocks of the two may differ by 25 s there, where
  the Haskell allows 30.
- A member rejoins when its link to the edge falls silent, as private island's
  `docs/reactive.md` says.

- The commands ask their questions on standard error, a line for each, so that standard
  output has only the answer. The Haskell writes them to standard output.
- A certificate is in the ledger before it is signed, not after. One that was never
  signed then takes a serial, which harms nobody; one that was signed and not entered
  could not be revoked.
- A ledger that does not read stops home. The Haskell takes it for an empty one, and
  would use serials again and revoke nobody.
- The units of `install` get no core dumps and no swap. `--recovery-key` is still
  taken there and has no effect; the Haskell checks its form and uses it no further.
- `island roster show` needs no lock key.
- Digests and fingerprints are taken in lower case only, as every command prints them.
- The operator's commands wait up to 5 s for the socket of a coordinator that is just
  starting, since systemd calls it started before it serves.
- The desktop helper takes the shapes of the Haskell one's messages, with the kind of an
  object as its first field; the Haskell sorts all fields by name.
- It puts the filter against the edge in place before it brings the interface up, and
  takes a new interface away again when configuring it fails.
- It looks up the names of endpoints when a configuration is applied. An interface that
  it makes again later gets the same addresses; the Haskell looks them up again.
- A resolver that did not switch is asked again after a minute or a network change, not
  every five seconds.
- An app that does not take its news has its connection closed after 256 messages. The
  Haskell keeps them in memory for as long as it takes.
- The log says that a peer is silent also when it never answered.
- `--pkcheck` is read and ignored: polkit is asked over D-Bus.

## Switching a real island

Every server reads what the Haskell one left, and the reverse, so a host only changes its
package. The machine test `swap` does all of this, forth and back
(`nix/swap-vm-test.nix`). Here the edge is `edge.example`, home `home.example`, and a
machine with sshd `builder.example`.

**Before.** Bring private island on every host to a version of today, since only the
present form of its state is read. Take a copy of `/var/lib/island` on the edge and of
`/var/lib/island-agent`, `/var/lib/island-drain` on home, with the services stopped or
from a snapshot. Copies hold keys: keep them as you keep the originals. Note the version
of the roster: `journalctl -u island-agent | grep 'roster version'`.

An island that is years old holds what its older programs wrote. So first start the new
program on a copy of the host's own state, in a network of its own
(`unshare --net --mount`, the copy bound over the folder, an interface of the same name):
it says what it does not read, and nothing live is touched. The first real edge had
offers of lock keys marked in an older way, which `swap` could not show.

**In the host's configuration** set `services.island.<part>.package` to one package with
`island`, `island-agent` and `island-coordinator` from here, and switch, one host after
the other, the next only when the one before is well:

| Step | Host | Parts | It worked when |
|---|---|---|---|
| 1 | `edge.example` | `coordinator` | `systemctl is-active island-coordinator`; its log has `WatchMembers from` for each device that is on; `wg show island latest-handshakes` gives a new time for home within three minutes |
| 2 | `home.example` | `agent` with its drain, `ssh` | `island-agent`, `island-drain` and `island-ssh` are active; the log of `island-agent` has `paired with` for each device that is on, within three minutes; devices reach home |
| 3 | `builder.example`, each such machine | `ssh`, `machine` | a member logs in over SSH without a question |
| 4 | each desktop | `tunnel` | the app shows the tunnel, turned on or off as before, and does not ask for a new lock key |

Then prove the whole: approve or rename a device, which every device has to take
(`roster version N accepted`), and let one device get a new SSH certificate. Phones need
nothing: they speak the same protocol. Nobody joins again.

`systemctl show -p ExecStart island-agent` says which program runs. During a switch the
direct links and the tunnels stay, since they are the kernel's; calls to that host fail
for some seconds.

**Back** is the same switch with the old package, at any time and in any order, or
`nixos-rebuild switch --rollback`. The state goes along: devices and rosters that came
meanwhile stay, and so do SSH serials and revoked certificates. The copies are only for a
disk that is damaged. Do not put them back otherwise: devices admitted since would be
gone, and SSH serials would be given out twice.

## What is not done

- No island runs on these programs yet. Every test is a machine test or smaller.
- The apps are still built with today's Go; `Island/Apps` waits to be put in its place.

**In the member and the machine:**

- Shipping logs. `island follow` does not ship today either; the apps do.
- `Hub.Directory`, which the Haskell asks once when home has no stream for its
  directory. Every home of today has one.
- `island follow` with single pins (`--host` and the rest, no descriptor) cannot
  rejoin, as today: nobody told it where the edge is in public. The keys that the edge
  may hold are tried one after the other instead, three minutes each.

## Limits of the desktop helper

As in the Haskell today, and open to a ruling.

- What it applied is known only while it runs. When it is started again with no app
  there, the interface stays as it was, with its neighbours and its resolver, until an
  app applies its configuration. Keeping the configuration on disk would close that, and
  would put the tunnel's private key there.
- Any user of the group may replace or take down the tunnel of another, and one that
  opens 64 connections keeps the others waiting.

## Questions about the protocol

- **A limited member learns when every other device was last at home.** Home leaves
  the others out of `seen` for it, but `heard` carries everybody's key and last
  handshake, in the Haskell and, as it stands, in Kelp. The protocol says a limited
  member is shown no neighbours on `WatchMembers`, and does not speak of `heard`.
  I would leave them out there too; the apps would then show such a member no
  "heard 20 s ago" for devices it cannot reach anyway.
