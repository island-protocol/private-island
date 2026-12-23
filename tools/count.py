"""Counts this code beside private island's Haskell, part by part, for DESIGN.md.

    python3 tools/count.py PRIVATE-ISLAND

A line counts unless it is an import, a comment, blank, or holds only closing
brackets, commas and semicolons. Tests and generated code do not count. Every file
belongs to exactly one part, and one that is in none stops the count.
"""

import re
import sys
from pathlib import Path

# Part, the Haskell's modules, this code's. A folder stands for all of its files that
# no other part names.
PARTS = [
    (
        "Rosters, network descriptors, invitations",
        "Core/Roster Core/Address Core/Invite Core/Mesh Core/Enum Server/Network Server/Roster "
        "Server/Trust Server/Locks",
        "Approval Chain Code Deployment Destination Digest Invitations InviteLink Limited Name Network "
        "NetworkChange Pin Pool Roster RosterChange RosterMessage Words",
    ),
    (
        "Keys, seals and signatures",
        "Core/Keys Core/Rejoin Core/Phrase Core/Words Server/Lock Server/Kem Server/Random cbits/pq",
        "EdgeLink HomeSignature LockKey Pair Recovery Sealed Statement",
    ),
    (
        "Kernel: netlink, WireGuard, filter",
        "Core/Netlink Core/WireGuard Core/Route Core/EdgeFilter Core/Dump Core/Peers Server/Netlink "
        "Server/Kernel Server/Wg Server/Tunnel Server/NetworkEvents",
        "EdgeFilter Interface OwnTunnel Linux/OwnInterface Linux/Sources",
    ),
    (
        "Calls, streams, readings, the log",
        "Core/Streams Core/Sampler Server/Sampler Server/Env Server/Tagged Server/Pinned "
        "Server/IslandService Server/HubService Server/MachineService Server/LogsService",
        "Calls EdgeCall Journal Links Methods Serving Streams Trouble Watching",
    ),
    (
        "Coordinator",
        "Core/Authority Core/Hub Core/Offers Server/Caller Server/Certificate Server/Coordinator "
        "Server/Edge Server/Enrol Server/Lockdown Server/Messages Server/Relay Server/Rotation "
        "Server/Serve Server/Served Server/Store cbits/certificate",
        "Coordinator/",
    ),
    (
        "Home and its log drain",
        "Core/Drain Core/News Server/Agent Server/Answer Server/Delivery Server/Dial Server/Directory "
        "Server/Drain Server/DrainFiles Server/Fetch Server/History Server/Hub Server/Pairs Server/Ship "
        "Server/Sightings Server/Watch",
        "Home/ HomeDialling LogPush",
    ),
    (
        "Member and machine",
        "Server/Machine Server/MachineEvents Server/MachinePairs Server/Member Server/MemberEvents "
        "Server/Neighbours Server/Reach",
        "Member/ Ladder Linux/Member",
    ),
    (
        "What home and a member share",
        "Core/Candidate Server/Catchup Server/Link",
        "Candidates Directory DirectoryMessage EdgeKeys Listing PairMessage",
    ),
    (
        "SSH",
        "Core/Ssh Core/Principals Server/SshAuthority Server/SshHub Server/SshKeygen Server/SshMachine "
        "Server/Cli/Ssh",
        "Ssh/ SshAccess SshIdentity Home/Certificates",
    ),
    (
        "Desktop helper",
        "Core/Links Core/Quick Server/Tunneld/ Server/Cli/Tunneld",
        "Desktop/ TunnelConfig TunnelReport Linux/Desktop Linux/DesktopSystem",
    ),
    (
        "Configuration, commands, install",
        "Server/Admin Server/Cli/ Server/Config Server/Install Server/Join Server/NetworkChange "
        "Server/Offline Server/Qr app/",
        "Commands/ Coordinator/Config Home/Config ./",
    ),
]

# The Go inside the apps that is island's own. `api-apple.go` beside it is WireGuard's.
APPS = [
    "mobile/packages/island_tunnel/go/dns.go",
    "mobile/packages/island_tunnel/go/edge.go",
    "mobile/packages/island_tunnel/go/android/edge_android.go",
    "mobile/macos/WireGuardKit/Sources/WireGuardKitGo/edge.go",
    "mobile/macos/WireGuardKit/Sources/WireGuardKitGo/bind.go",
]


def without(patterns, text):
    for pattern in patterns:
        text = re.sub(pattern, "", text, flags=re.S | re.M)
    return text


def haskell(text):
    text = without([r"\{-.*?-\}", r"^\s*--.*?$"], text)
    # An import may go on in lines that are indented.
    return without([r"^import .*?\n(?=\S|\Z)", r"^import .*?$"], text)


def kelp(text):
    return without([r"^\s*//.*?$", r"^import .*?$"], text)


def braces(text):
    # C and Go.
    comments = [r"/\*.*?\*/", r"^\s*//.*?$"]
    return without(comments + [r"^import \(.*?^\)$", r"^import .*?$", r"^\s*#include.*?$"], text)


LANGUAGES = {".hs": haskell, ".kelp": kelp, ".c": braces, ".go": braces}


def size(path):
    """Lines, and characters without the indentation."""
    lines = [line.strip() for line in LANGUAGES[path.suffix](path.read_text()).splitlines()]
    kept = [line for line in lines if line.strip(")]},; \t")]
    return len(kept), sum(map(len, kept))


def sorted_in(files, column):
    """The files by part: a file by its own name first, and otherwise by its folder."""
    names = {name: i for i, part in enumerate(PARTS) for name in part[column].split()}
    parts = [[] for _ in PARTS]
    for name, path in files.items():
        owner = names.pop(name, None)
        folder = name
        while owner is None and "/" in folder:
            folder = folder.rpartition("/")[0]
            owner = names.get(folder + "/")
        if owner is None:
            owner = names.get("./")
        if owner is None:
            sys.exit(f"{path} is in no part")
        parts[owner].append(path)
    missing = [name for name in names if not name.endswith("/")]
    if missing:
        sys.exit(f"no such files: {' '.join(missing)}")
    return parts


def total(paths):
    sizes = [size(path) for path in paths]
    return sum(lines for lines, _ in sizes), sum(characters for _, characters in sizes)


def haskell_files(root):
    files = {}
    for path in sorted((root / "backend").rglob("*")):
        inside = path.relative_to(root / "backend").as_posix()
        if path.suffix in (".hs", ".c") and "/test/" not in f"/{inside}":
            files[re.sub(r"^(core|server)/(src/Island/)?|\.\w+$", "", inside)] = path
    return files


def kelp_files(root):
    files = {}
    for path in [*root.glob("*.kelp"), *root.glob("Island/**/*.kelp"), *root.glob("Linux/*.kelp")]:
        if re.search(r"Test$|^Test[A-Z]|^Wire$|^Vectors$", path.stem):
            continue
        name = path.relative_to(root).with_suffix("").as_posix()
        files[name.removeprefix("Island/") if "/" in name else f"main/{name}"] = path
    return files


def row(name, theirs, ours):
    (hl, hc), (kl, kc) = theirs, ours
    print(f"| {name} | {hl:,} | {kl:,} | {hc:,} | {kc:,} | {kc / hc:.2f} |")


def main():
    theirs = Path(sys.argv[1])
    ours = Path(__file__).resolve().parent.parent
    counted = [
        (part[0], total(h), total(k))
        for part, h, k in zip(
            PARTS, sorted_in(haskell_files(theirs), 1), sorted_in(kelp_files(ours), 2)
        )
    ]
    print("| Part | Haskell, lines | Kelp, lines | Haskell, characters | Kelp, characters | Kelp : Haskell |")
    print("|---|---|---|---|---|---|")
    for name, h, k in counted:
        row(name, h, k)
    sums = [tuple(sum(part[i][j] for part in counted) for j in (0, 1)) for i in (1, 2)]
    row("**Backend**", *sums)
    lines, characters = total([theirs / path for path in APPS])
    print(f"| Go inside the apps | {lines:,} | not begun | {characters:,} | | |")


main()
