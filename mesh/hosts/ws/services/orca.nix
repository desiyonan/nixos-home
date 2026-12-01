{ config, ... }:
{
  # Orca mobile pairing over the tailnet.
  networking.firewall.interfaces.${config.services.tailscale.interfaceName}.allowedTCPPorts = [
    6770
  ];
}
