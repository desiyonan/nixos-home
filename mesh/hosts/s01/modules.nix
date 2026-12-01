# 按 host 启用 modules/ 下可复用模块（options.modules.<name>.enable）
{ lib, pkgs, ... }:

{
  modules.network.enable = true;
  modules.network.enableIPv6 = true;
  modules.network.networkManager.enable = false;
  modules.network.resolved.enable = false;
  modules.network.proxy.enable = false;

  modules.openssh.enable = true;
  modules.vlan = {
    enable = true;
    tailscale.enable = false;
    zerotier.joinNetworks = lib.mkAfter [ "958563d1c2000001" ];
  };
  modules.graphical.enable = false;
  modules.devops.enable = false;
  modules.devops.k3s = {
    cluster = "cosmos";
    role = "server";
    server.bootstrap = true;
  };
  services.k3s = {
    nodeLabel = [ "cosmos.dnfn.tech/gateway=true" ];
    nodeTaint = [ "cosmos.dnfn.tech/gateway=true:NoSchedule" ];
  };
  modules.develop.enable = false;

  # 网关使用固定时区，避免依赖桌面定位服务。
  services.automatic-timezoned.enable = lib.mkForce false;
  time.timeZone = "Asia/Shanghai";
  nixpkgs.config.allowUnfree = true;

  environment.systemPackages = with pkgs; [
    conntrack-tools
    ethtool
    hostapd
    iw
    tcpdump
    wpa_supplicant
  ];

  services.journald.extraConfig = ''
    SystemMaxUse=50M
    RuntimeMaxUse=30M
    MaxRetentionSec=7day
  '';

  networking.wireless.enable = lib.mkForce false;
  networking.modemmanager.enable = false;
  security.polkit.enable = false;

  users.users.dnf.extraGroups = lib.mkForce [
    "users"
    "wheel"
  ];

  # 仍去掉桌面字体包，但保留 kmscon 中文 TTY 所需最小集
  fonts.packages = lib.mkForce (
    with pkgs;
    [
      sarasa-gothic
      noto-fonts-cjk-sans
      wqy_microhei
    ]
  );
  fonts.fontconfig.enable = true;
  fonts.fontDir.enable = lib.mkForce false;
}
