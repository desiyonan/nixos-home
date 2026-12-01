{
  disko,
  home-manager,
  mesh,
  pkgs,
  s62,
}:

pkgs.testers.runNixOSTest {
  name = "s62-vps-switch";
  node.specialArgs = { inherit disko; };
  node.pkgsReadOnly = false;

  nodes = {
    gateway = {
      networking.useNetworkd = true;
      networking.useDHCP = false;
      virtualisation.interfaces = {
        eth1.vlan = 1;
        eth2.vlan = 2;
      };
      networking.firewall.allowedUDPPorts = [ 67 ];

      systemd.network.networks = {
        "50-old-uplink" = {
          matchConfig.Name = "eth1";
          address = [ "192.0.2.1/24" ];
        };
        "50-replacement-uplink" = {
          matchConfig.Name = "eth2";
          address = [ "198.51.100.1/24" ];
          networkConfig.DHCPServer = true;
          dhcpServerConfig = {
            PoolOffset = 50;
            PoolSize = 1;
            EmitDNS = false;
          };
        };
      };
      environment.systemPackages = [ pkgs.openssh ];
    };

    server =
      { lib, ... }:
      {
        imports = [
          home-manager.nixosModules.default
          mesh.profiles.vps-base
          ../mesh/hosts/s62/hardware
          ../mesh/hosts/s62/uplink.nix
        ];

        system.stateVersion = s62.config.system.stateVersion;
        networking.hostName = s62.config.networking.hostName;
        services.openssh.enable = true;

        virtualisation = {
          interfaces = {
            eth1.vlan = 1;
            eth2.vlan = 2;
          };
          useBootLoader = true;
        };

        # Replace the provider's addresses, DNS, and gateway with a private test LAN.
        systemd.network.networks."50-ens17" = {
          matchConfig.Name = lib.mkForce "eth1";
          networkConfig.Address = lib.mkForce [ "192.0.2.62/24" ];
          networkConfig.DNS = lib.mkForce [ ];
          routes = lib.mkForce [
            {
              Destination = "0.0.0.0/0";
              Gateway = "192.0.2.1";
            }
          ];
        };

        specialisation.replacement.configuration.systemd.network.networks = {
          "50-ens17".enable = false;
          "50-replacement" = {
            matchConfig.Name = "eth2";
            networkConfig.DHCP = "ipv4";
          };
        };
      };
  };

  testScript = ''
    start_all()
    profile = "/nix/var/nix/profiles/system"
    marker = "/var/lib/s62-switch-fixture"
    hostname = "${s62.config.networking.hostName}"

    def check_management(address, gateway_address, interface):
        server.wait_until_succeeds(f"ip -4 route show default | grep 'via {gateway_address} dev {interface}'")
        server.succeed(f"ping -c 1 -W 2 {gateway_address}")
        gateway.wait_until_succeeds(f"ssh-keyscan -T 3 -t ed25519 {address} 2>/dev/null | grep ssh-ed25519")
        server.succeed(f"test $(hostnamectl --static) = {hostname}")

    def activate(system):
        server.succeed(f"nix-env --profile {profile} --set {system}")
        server.succeed(f"{system}/bin/switch-to-configuration switch")

    def check_reboot(system):
        boot_id = server.succeed("cat /proc/sys/kernel/random/boot_id").strip()
        server.shutdown()
        server.start()
        server.wait_for_unit("sshd.service")
        server.succeed(f"test $(cat /proc/sys/kernel/random/boot_id) != {boot_id}")
        server.succeed(f"test $(readlink -f /run/booted-system) = {system}")
        server.succeed(f"test $(cat {marker}) = preserved")

    with subtest("Original static uplink starts and accepts SSH"):
        gateway.wait_for_unit("systemd-networkd.service")
        server.wait_for_unit("sshd.service")
        check_management("192.0.2.62", "192.0.2.1", "eth1")
        original = server.succeed("readlink -f /run/booted-system").strip()
        replacement = server.succeed(f"readlink -f {original}/specialisation/replacement").strip()
        server.succeed(f"echo preserved > {marker}")

    with subtest("Switch to the replacement NIC and acquire a DHCP route"):
        activate(replacement)
        check_management("198.51.100.50", "198.51.100.1", "eth2")
        server.succeed("ip -4 route show default | grep 'proto dhcp'")
        server.fail("ip -4 route show default | grep 'via 192.0.2.1'")
        server.fail("ip -4 addr show dev eth1 | grep '192.0.2.62'")

    with subtest("Replacement uplink and machine state persist through reboot"):
        check_reboot(replacement)
        check_management("198.51.100.50", "198.51.100.1", "eth2")

    with subtest("Restore the original profile and reboot"):
        activate(original)
        check_management("192.0.2.62", "192.0.2.1", "eth1")
        server.fail("ip -4 route show default | grep 'via 198.51.100.1'")
        check_reboot(original)
        check_management("192.0.2.62", "192.0.2.1", "eth1")
  '';
}
