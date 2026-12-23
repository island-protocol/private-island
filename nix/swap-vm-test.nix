# The swap, as a host does it: an island that has run on the Haskell programs gets those
# in Kelp, server after server, each on the state that the other left. Then it goes back.
# A NixOS configuration switches the package, and nothing else.
{
  before-kelp,
  lib,
  module,
  pkgs,
  programs,
  ...
}:
let
  fixtures = import ./test-fixtures.nix { inherit pkgs; };
  inherit (fixtures)
    hubKey
    edgeKey
    linkKey
    lockFiles
    lockKeys
    trustFile
    ;

  haskell = before-kelp;
  kelp = programs.edge;

  builderPrivate = "MMU7SGVy+qsSkTrbajNp32ZqtcF3c1vUG06k4Fik038=";
  builderKey = "VP+pg0wkMLZpMtY6QedzJET/2I6+hc6sNZMDgIdd1jI=";
  builderLink = toString (
    pkgs.writeText "island-builder-psk" "CwiFBZYYBrpEkbg+y57uF2+NAnEz9j2qPQRpnNs4+7k="
  );

  # `island` in the search path is the one that the machine runs.
  join = fixtures.joinWith "island";

  common =
    { config, ... }:
    {
      imports = [ module ];
      options.island = lib.mkOption {
        type = lib.types.package;
        default = haskell;
      };
      config = {
        system.switch.enable = true;
        specialisation.kelp.configuration.island = lib.mkForce kelp;
        networking.firewall.enable = false;
        environment.systemPackages = [
          pkgs.wireguard-tools
          pkgs.jq
          pkgs.sqlite
          config.island
        ];
      };
    };

  wireguard = address: privateKey: peers: {
    networking.wireguard.interfaces.island = {
      ips = [ "${address}/24" ];
      listenPort = 51820;
      privateKeyFile = toString (pkgs.writeText "island-key" privateKey);
      inherit peers;
    };
  };

  certified =
    users:
    { config, ... }:
    {
      services.island.ssh = {
        enable = true;
        package = config.island;
        hub = "10.20.0.1";
        inherit users;
      };
    };

  device = {
    imports = [
      common
      (certified [ "alice" ])
    ];
    users.users.alice.isNormalUser = true;
  };

  pool = {
    first = "10.20.0.10";
    last = "10.20.0.20";
  };
  edge = {
    address = "10.20.0.3";
    publicKey = edgeKey;
  };
  builder = {
    address = "10.20.0.2";
    publicKey = builderKey;
  };
in
{
  island-swap-vm = pkgs.testers.runNixOSTest {
    name = "island-swap";
    globalTimeout = 2400;

    nodes = {
      edge =
        { config, nodes, ... }:
        {
          imports = [
            common
            (wireguard "10.20.0.3" fixtures.edgePrivate [
              {
                publicKey = hubKey;
                presharedKeyFile = linkKey;
                allowedIPs = [ "10.20.0.1/32" ];
              }
            ])
          ];
          services.island.coordinator = {
            enable = true;
            package = config.island;
            hub = {
              address = "10.20.0.1";
              publicKey = hubKey;
            };
            inherit edge pool lockKeys;
            edgeHost = nodes.edge.networking.primaryIPAddress;
            machines = [ builder ];
            dns = "10.20.0.1";
            enrolment.tls = false;
            hubPresharedKeyFile = linkKey;
          };
        };

      hub =
        { config, nodes, ... }:
        {
          imports = [
            common
            (wireguard "10.20.0.1" fixtures.hubPrivate [
              {
                publicKey = edgeKey;
                presharedKeyFile = linkKey;
                allowedIPs = [ "10.20.0.3/32" ];
                endpoint = "${nodes.edge.networking.primaryIPAddress}:51820";
                persistentKeepalive = 1;
              }
              {
                publicKey = builderKey;
                presharedKeyFile = builderLink;
                allowedIPs = [ "10.20.0.2/32" ];
              }
            ])
            (certified [ "root" ])
          ];
          boot.kernel.sysctl."net.ipv4.ip_forward" = 1;
          services.island.agent = {
            enable = true;
            package = config.island;
            coordinator = "10.20.0.3";
            hubAddress = "10.20.0.1";
            rotateEvery = 10;
            publicAddressSources = [
              "file://${pkgs.writeText "address" nodes.hub.networking.primaryIPAddress}"
            ];
            edgePresharedKeyFile = linkKey;
            inherit edge pool lockKeys;
            machines = [
              edge
              (builder // { name = "builder"; })
            ];
            name = "gateway";
            # Its log store is not there: only its keys matter here.
            drain = {
              enable = true;
              url = "http://${nodes.hub.networking.primaryIPAddress}:8470";
              loki = "http://127.0.0.1:3100/loki/api/v1/push";
            };
          };
        };

      builder =
        { nodes, ... }:
        {
          imports = [
            common
            (wireguard "10.20.0.2" builderPrivate [
              {
                publicKey = hubKey;
                presharedKeyFile = builderLink;
                allowedIPs = [ "10.20.0.0/24" ];
                endpoint = "${nodes.hub.networking.primaryIPAddress}:51820";
                persistentKeepalive = 1;
              }
            ])
            (certified [ ])
          ];
          users.users.alice.isNormalUser = true;
          services.openssh = {
            enable = true;
            settings.PasswordAuthentication = false;
          };
          services.island.ssh.access.alice = map (principal: { inherit principal; }) [
            "member"
            "guest"
            "tablet"
          ];
        };

      member = device;
      guest = device;
    };

    testScript = ''
      import json

      program = {"haskell": "${haskell}", "kelp": "${kelp}"}
      ssh_state = "/var/lib/island-ssh"
      user = f"{ssh_state}/users/alice/id_ed25519"
      ledger = "/var/lib/island-agent/ssh/issued.json"

      def switch(machine, to, units):
          """What a host does: the same configuration with the other package."""
          inside = "/specialisation/kelp" if to == "kelp" else ""
          machine.succeed(f"/run/booted-system{inside}/bin/switch-to-configuration test >&2", timeout=300)
          for unit in units:
              machine.wait_for_unit(unit, timeout=60)
              runs = machine.succeed(f"systemctl show -p ExecStart --value {unit}")
              assert program[to] in runs, runs

      def said(machine, unit, words):
          """Whether the program that runs now has said so, and not the one before."""
          run = machine.succeed(f"systemctl show -p InvocationID --value {unit}").strip()
          machine.wait_until_succeeds(f"journalctl _SYSTEMD_INVOCATION_ID={run} | grep -qE '{words}'", timeout=90)

      def follow(machine):
          machine.succeed("systemd-run --unit island-follow --setenv=PATH=/run/current-system/sw/bin island follow --host 10.20.0.3 --port 7400 --interface island --hub-key ${hubKey} --edge-key ${edgeKey} --rotate-every 10 --hub-signing /root/signing --trust ${trustFile} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")

      def enrol(machine, name):
          """A device joins as a person would have it join, and is not approved yet."""
          code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
          machine.succeed("rm -f /root/key && wg genkey > /root/key && chmod 600 /root/key")
          machine.succeed(f"${join} /root/key {name} --edge-kem {kem} --code {code} > /root/membership.json")
          machine.succeed("${fixtures.bring} /root/membership.json /root/key")
          machine.succeed("mkdir -p /root/signing")
          for part in ["ed25519", "ml-dsa"]:
              value = hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip()
              machine.succeed(f"echo {value} | base64 -d > /root/signing/{part}.pub")
          follow(machine)
          key = machine.succeed("wg pubkey < /root/key").strip()
          return key, machine.succeed("jq -r .address /root/membership.json").strip()

      def waiting(name):
          """A key that joined and that nobody approves."""
          code = edge.succeed("island-coordinator invite | awk '/^code/ {print $2}'").strip()
          member.succeed(f"wg genkey > /root/{name} && chmod 600 /root/{name}")
          member.succeed(f"${join} /root/{name} {name} --edge-kem {kem} --code {code} > /root/{name}.json")
          return member.succeed(f"wg pubkey < /root/{name}").strip()

      def gone(key):
          edge.fail(f"wg show island peers | grep -qF '{key}'")
          assert key not in members()

      version = 0

      def roster(change):
          """The operator changes the roster, and the hub, the edge and the member take it."""
          global version
          version += 1
          hub.succeed(f"echo yes | island roster --trust ${trustFile} --lock /root/lock {change}")
          said(hub, "island-agent", f"roster version {version} accepted")
          said(edge, "island-coordinator", f"roster version {version} admits")
          said(member, "island-follow", f"roster version {version} accepted")

      def logs_in():
          return "runuser -u alice -- ssh -n -o ConnectTimeout=10 -o ServerAliveInterval=5 -o BatchMode=yes -o StrictHostKeyChecking=yes alice@10.20.0.2 whoami | grep -qx alice"

      def certificate_anew(machine):
          """The device asks for another certificate, and gets one with a serial that was never used."""
          used = max(one["serial"] for one in json.loads(hub.succeed(f"cat {ledger}")))
          machine.succeed(f"rm {user}-cert.pub && systemctl restart island-ssh")
          machine.wait_until_succeeds(f"test -s {user}-cert.pub", timeout=60)
          serial = int(machine.succeed(f"ssh-keygen -L -f {user}-cert.pub | awk '/Serial:/ {{print $2}}'"))
          assert serial > used, f"serial {serial} after {used}"
          serials = [one["serial"] for one in json.loads(hub.succeed(f"cat {ledger}"))]
          assert len(serials) == len(set(serials)) and serial in serials, serials
          machine.wait_until_succeeds(logs_in(), timeout=60)

      def revoked_anew():
          """The builder takes the list of revoked certificates from the hub again."""
          builder.succeed(f"rm -f {ssh_state}/revoked.krl && systemctl restart island-ssh")
          builder.wait_until_succeeds(f"test -s {ssh_state}/revoked.krl", timeout=60)
          listed = builder.execute(f"ssh-keygen -Q -f {ssh_state}/revoked.krl /root/carried/id_ed25519-cert.pub")[1]
          assert "REVOKED" in listed, listed

      def whole(*devices):
          """From now on every link gets another handshake, and what goes over it arrives."""
          for machine, peers in [(hub, ["${edgeKey}"])] + [(one, ["${hubKey}", "${edgeKey}"]) for one in devices]:
              since = int(machine.succeed("date +%s"))
              for peer in peers:
                  machine.wait_until_succeeds(f"[ $(wg show island latest-handshakes | grep -F '{peer}' | cut -f2) -ge {since} ]", timeout=120)
          for one in devices:
              one.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=60)
              one.wait_until_succeeds("ping -c1 -W1 10.20.0.2", timeout=60)
              one.wait_until_succeeds(logs_in(), timeout=60)

      def members():
          """Who joined, and when: a device that joined again would have another time."""
          return edge.succeed("sqlite3 -cmd '.timeout 5000' /var/lib/island/members.db 'SELECT public_key, address, joined, edge_base FROM members ORDER BY public_key'")

      def lasting():
          """What the servers are known by. None of it may change with the program."""
          return (
              edge.succeed("sha256sum /var/lib/island/enrolment-kem/*")
              + hub.succeed("sha256sum /var/lib/island-agent/signing/* /var/lib/island-agent/ssh/ca /var/lib/island-agent/ssh/ca.pub")
              + hub.succeed("sha256sum /var/lib/island-drain/*.key /var/lib/island-drain/*.pub")
              + builder.succeed(f"sha256sum {ssh_state}/authority.pub")
          )

      def kept(machine, to, units, *devices):
          """The machine changes its programs, and nobody has to do anything."""
          before = (members(), lasting(), hub.succeed("sha256sum /var/lib/island-agent/roster"))
          switch(machine, to, units)
          whole(*devices)
          after = (members(), lasting(), hub.succeed("sha256sum /var/lib/island-agent/roster"))
          assert before == after, f"{before}\n{after}"

      start_all()
      edge.wait_for_unit("island-coordinator.service", timeout=300)
      hub.wait_for_unit("island-agent.service", timeout=300)
      hub.wait_for_unit("island-drain.service", timeout=60)
      edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)
      hub.wait_for_file("/var/lib/island-agent/signing/ml-dsa.pub", timeout=120)
      hub.succeed("cp -r ${lockFiles} /root/lock && chmod -R u+w /root/lock")
      kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()

      with subtest("an island runs on the Haskell programs: two devices, a chain of rosters, certificates"):
          for machine, unit in [(edge, "island-coordinator"), (hub, "island-agent"), (hub, "island-drain"), (builder, "island-ssh")]:
              assert program["haskell"] in machine.succeed(f"systemctl show -p ExecStart --value {unit}")
          member_key, address = enrol(member, "member")
          roster(f"approve --public-key '{member_key}' --name member --address {address}")
          guest_key, address = enrol(guest, "guest")
          roster(f"approve --public-key '{guest_key}' --name guest --address {address}")
          whole(member, guest)
          certificate_anew(member)
          first = waiting("first")
          builder.succeed("install -d -m 700 /root/carried")
          for suffix in ["", "-cert.pub"]:
              carried = guest.succeed(f"base64 -w0 {user}{suffix}").strip()
              builder.succeed(f"echo {carried} | base64 -d > /root/carried/id_ed25519{suffix} && chmod 600 /root/carried/id_ed25519{suffix}")

      with subtest("the edge changes to Kelp"):
          kept(edge, "kelp", ["island-coordinator.service"], member, guest)

      with subtest("the hub changes to Kelp, with the SSH authority and the log drain"):
          kept(hub, "kelp", ["island-agent.service", "island-drain.service", "island-ssh.service"], member, guest)
          certificate_anew(member)

      with subtest("the machine with sshd and the devices change to Kelp"):
          kept(builder, "kelp", ["island-ssh.service"], member, guest)
          for machine in [member, guest]:
              machine.succeed("systemctl stop island-follow")
              switch(machine, "kelp", ["island-ssh.service"])
              follow(machine)
          whole(member, guest)
          certificate_anew(guest)

      with subtest("on Kelp, a device that the Haskell admitted is removed, and its certificate with it"):
          roster(f"remove --public-key '{guest_key}'")
          hub.wait_until_fails(f"wg show island peers | grep -qF '{guest_key}'", timeout=30)
          revoked_anew()
          gone(guest_key)
          assert first in members()
          edge.succeed(f"island-coordinator revoke --public-key '{first}'")
          gone(first)
          guest.succeed("systemctl stop island-follow && ip link del island")

      with subtest("on Kelp, a new device joins an island that the Haskell began"):
          tablet_key, address = enrol(guest, "tablet")
          roster(f"approve --public-key '{tablet_key}' --name tablet --address {address}")
          second = waiting("second")
          guest.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
          certificate_anew(guest)
          whole(member, guest)

      with subtest("the edge and the hub go back to the Haskell"):
          kept(edge, "haskell", ["island-coordinator.service"], member, guest)
          kept(hub, "haskell", ["island-agent.service", "island-drain.service", "island-ssh.service"], member, guest)
          certificate_anew(member)
          revoked_anew()

      with subtest("the other machine and the devices go back too"):
          kept(builder, "haskell", ["island-ssh.service"], member, guest)
          for machine in [member, guest]:
              machine.succeed("systemctl stop island-follow")
              switch(machine, "haskell", ["island-ssh.service"])
              follow(machine)
          whole(member, guest)
          certificate_anew(guest)

      with subtest("back on the Haskell, a device that Kelp admitted is removed"):
          roster(f"remove --public-key '{tablet_key}'")
          hub.wait_until_fails(f"wg show island peers | grep -qF '{tablet_key}'", timeout=30)
          gone(tablet_key)
          assert second in members()
          edge.succeed(f"island-coordinator revoke --public-key '{second}'")
          gone(second)
          whole(member)
    '';
  };
}
