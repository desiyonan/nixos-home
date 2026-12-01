{
  pkgs,
  lib,
  modulesPath,
  ...
}:
{
  imports = [
    (modulesPath + "/profiles/minimal.nix")
    (modulesPath + "/profiles/headless.nix")
  ];

  networking.firewall = {
    enable = true;
    allowedTCPPorts = [ 22 ];
  };

  environment.systemPackages = with pkgs; [
    curl
    git
    vim
  ];

  services.journald.extraConfig = lib.mkDefault ''
    SystemMaxUse=100M
    RuntimeMaxUse=50M
    MaxRetentionSec=7day
  '';

  networking.wireless.enable = lib.mkForce false;
  networking.modemmanager.enable = false;
  security.polkit.enable = false;

  networking.networkmanager.enable = lib.mkForce false;
  networking.useNetworkd = true;

  home-manager.users = lib.mkForce { };

  systemd.services.nix-daemon-idle-stop = {
    description = "Stop idle nix-daemon after boot (socket stays for on-demand)";
    wantedBy = [ "multi-user.target" ];
    after = [ "multi-user.target" ];
    serviceConfig.Type = "oneshot";
    script = ''
      sleep 120
      if systemctl is-active --quiet nix-daemon.service; then
        systemctl stop nix-daemon.service
      fi
    '';
  };
}
