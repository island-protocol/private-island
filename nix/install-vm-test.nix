# The programs on machines without island's NixOS module: `install` brings up the
# edge and home, and a device joins with the command line. Private island has the
# same test for its bundles; this one takes the programs as they are built, since
# they need no bundle.
{
  packages,
  pkgs,
  private-island,
}:
let
  fixtures = import "${private-island}/nix/test-fixtures.nix" { inherit pkgs; };
  inherit (fixtures)
    hubKey
    edgeKey
    linkKey
    lockFiles
    trustFile
    ;
  join = fixtures.joinWith "/root/island";
  wg = "${pkgs.wireguard-tools}/bin/wg";
  drainConfig = pkgs.writeText "drain.json" (
    builtins.toJSON {
      host = "127.0.0.1";
      port = 7500;
      keys = "/root/drain";
      members = "/var/lib/island-names/members";
      loki = "http://127.0.0.1:3100/loki/api/v1/push";
    }
  );
  plain.networking.firewall.enable = false;
in
pkgs.testers.runNixOSTest {
  name = "island-install";
  globalTimeout = 1200;

  nodes = {
    edge = plain;
    hub = plain;
    member = {
      imports = [ plain ];
      environment.systemPackages = [
        pkgs.wireguard-tools
        pkgs.jq
      ];
    };
  };

  testScript =
    { nodes, ... }:
    let
      edgeIp = nodes.edge.networking.primaryIPAddress;
    in
    ''
      start_all()
      for machine in [edge, hub, member]:
          machine.wait_for_unit("multi-user.target", timeout=300)
          machine.succeed("cp ${packages.island}/bin/island ${packages.island-agent}/bin/island-agent ${packages.island-coordinator}/bin/island-coordinator /root/ && chmod 755 /root/island*")

      def running(machine, unit):
          """The process of the unit is the program that install placed."""
          pid = machine.succeed(f"systemctl show -p MainPID --value {unit}").strip()
          machine.succeed(f"[ \"$(readlink /proc/{pid}/exe)\" = /usr/local/bin/{unit} ]")

      with subtest("install brings up the coordinator and its interface"):
          edge.succeed("mkdir -p /etc/island && cp ${linkKey} /etc/island/link.psk && cp ${pkgs.writeText "edge-key" fixtures.edgePrivate} /etc/island/coordinator.key && chmod 600 /etc/island/*")
          edge.succeed(
              "/root/island-coordinator install"
              " --hub-address 10.20.0.1 --hub-key ${hubKey}"
              " --edge-address 10.20.0.3 --edge-key ${edgeKey} --edge-host ${edgeIp}"
              " --pool-first 10.20.0.10 --pool-last 10.20.0.20 --dns 10.20.0.1 --no-tls"
              " --hub-psk-file /etc/island/link.psk --lock-key ${lockFiles}"
              " --tunnel-address 10.20.0.3/24"
              " --peer key=${hubKey},allowed=10.20.0.1/32,psk=/etc/island/link.psk --runtime < /dev/null"
          )
          edge.wait_for_unit("island-coordinator.service", timeout=60)
          edge.wait_until_succeeds("[ \"$(${wg} show island public-key)\" = '${edgeKey}' ]", timeout=30)
          edge.succeed("${wg} show island allowed-ips | grep -F '${hubKey}' | grep -q '10.20.0.1/32'")
          edge.succeed("systemctl show -p ProtectSystem --value island-coordinator | grep -qx strict")
          edge.succeed("systemctl show -p NoNewPrivileges --value island-coordinator | grep -qx yes")
          edge.succeed("systemctl show -p LimitCORE --value island-coordinator | grep -qx 0")
          edge.succeed("[ \"$(stat -c %a /var/lib/island)\" = 700 ] && [ \"$(stat -c %a /etc/island/coordinator.json)\" = 600 ]")
          edge.wait_for_file("/var/lib/island/enrolment-kem/kem.pub", timeout=30)
          running(edge, "island-coordinator")

      with subtest("install says what is missing, and that it needs root"):
          edge.fail("/root/island-coordinator install --hub-address 10.20.0.1 < /dev/null")
          out = edge.succeed("/root/island-coordinator install --hub-address 10.20.0.1 < /dev/null 2>&1 || true")
          assert "--hub-key is needed" in out, out

      with subtest("install brings up the agent, which dials the edge"):
          hub.succeed("mkdir -p /etc/island /run/island-test && cp ${linkKey} /etc/island/link.psk && cp ${pkgs.writeText "hub-key" fixtures.hubPrivate} /etc/island/agent.key && chmod 600 /etc/island/*")
          hub.succeed("ip -4 -o addr show eth1 | awk '{print $4}' | cut -d/ -f1 > /run/island-test/address")
          hub.succeed(
              "/root/island-agent install"
              " --coordinator 10.20.0.3 --hub-address 10.20.0.1"
              " --edge-address 10.20.0.3 --edge-key ${edgeKey}"
              " --pool-first 10.20.0.10 --pool-last 10.20.0.20 --rotate-every 10"
              " --public-address-source file:///run/island-test/address"
              " --edge-psk-file /etc/island/link.psk --lock-key ${lockFiles} --machine 10.20.0.3=${edgeKey}"
              " --tunnel-address 10.20.0.1/24"
              " --peer key=${edgeKey},allowed=10.20.0.3/32,endpoint=${edgeIp}:51820,psk=/etc/island/link.psk,keepalive=1 --runtime < /dev/null"
          )
          hub.wait_for_unit("island-agent.service", timeout=60)
          hub.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=60)
          edge.wait_until_succeeds("journalctl -u island-coordinator | grep -q 'the hub moved'", timeout=60)
          hub.wait_for_file("/var/lib/island-agent/signing/ml-dsa.pub", timeout=30)
          hub.wait_until_succeeds("[ \"$(stat -c %a /var/lib/island-names)\" = 755 ]", timeout=30)
          hub.succeed("[ \"$(stat -c %a /var/lib/island-agent)\" = 700 ] && [ \"$(stat -c %a /etc/island/agent.json)\" = 600 ]")
          hub.succeed("systemctl show -p MemoryMax --value island-agent | grep -qx 536870912")
          running(hub, "island-agent")

      with subtest("a member joins with the command line, is approved and reaches the hub"):
          kem = edge.succeed("base64 -w0 /var/lib/island/enrolment-kem/kem.pub").strip()
          code = edge.succeed("/usr/local/bin/island-coordinator invite | awk '/^code/ {print $2}'").strip()
          member.succeed("wg genkey > /root/key && chmod 600 /root/key")
          member.succeed(f"${join} /root/key member --edge-kem {kem} --code {code} > /root/membership.json")
          member.succeed("${fixtures.bring} /root/membership.json /root/key")
          member.wait_until_succeeds("ping -c1 -W1 10.20.0.3", timeout=60)
          member.succeed("mkdir -p /root/signing")
          for part in ["ed25519", "ml-dsa"]:
              value = hub.succeed(f"base64 -w0 /var/lib/island-agent/signing/{part}.pub").strip()
              member.succeed(f"echo {value} | base64 -d > /root/signing/{part}.pub")
          member.succeed("systemd-run --unit island-follow /root/island follow --host 10.20.0.3 --port 7400 --interface island --hub-key ${hubKey} --edge-key ${edgeKey} --rotate-every 10 --hub-signing /root/signing --trust ${trustFile} --edge-base $(jq -r .edge.presharedKey /root/membership.json)")
          key = member.succeed("wg pubkey < /root/key").strip()
          address = member.succeed("jq -r .address /root/membership.json").strip()
          hub.succeed(f"echo yes | /root/island roster --trust ${trustFile} --lock ${lockFiles} approve --public-key '{key}' --name member --address {address}")
          hub.wait_until_succeeds(f"${wg} show island peers | grep -qF '{key}'", timeout=30)
          member.wait_until_succeeds("ping -c1 -W1 10.20.0.1", timeout=150)
          member.wait_until_succeeds("journalctl -u island-follow | grep -q 'paired with the hub'", timeout=90)
          hub.wait_until_succeeds("grep -q ' member.island$' /var/lib/island-names/members", timeout=30)

      with subtest("the log drain makes its keys, and refuses what no member sealed"):
          hub.succeed("mkdir -m 700 /root/drain && cp ${drainConfig} /root/drain.json")
          hub.succeed("systemd-run --unit island-drain /usr/local/bin/island-agent drain /root/drain.json")
          hub.wait_for_open_port(7500, "127.0.0.1", timeout=60)
          hub.succeed("[ \"$(stat -c %a /root/drain/x25519.key /root/drain/kem.key | sort -u)\" = 600 ]")
          hub.succeed("[ $(stat -c %s /root/drain/x25519.pub) = 32 ] && [ $(stat -c %s /root/drain/kem.pub) = 1184 ]")
          answer = hub.succeed("${pkgs.curl}/bin/curl -s -H 'content-type: application/json' -d '{}' http://127.0.0.1:7500/island.v1.Logs/Ship")
          assert '"permission_denied"' in answer, answer
          hub.succeed("timeout 8 systemctl stop island-drain")

      with subtest("the services stop on SIGTERM within seconds and start again"):
          for machine, unit in [(hub, "island-agent"), (edge, "island-coordinator")]:
              machine.succeed(f"timeout 8 systemctl stop {unit}")
              machine.succeed(f"systemctl show -p Result --value {unit} | grep -qx success")
          edge.succeed("systemctl start island-coordinator")
          hub.succeed("systemctl start island-agent")
          member.wait_until_succeeds("ping -c1 -W2 10.20.0.1", timeout=60)
    '';
}
