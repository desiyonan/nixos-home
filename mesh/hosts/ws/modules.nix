# 按 host 启用 modules/ 下可复用模块（options.modules.<name>.enable）
# Development tools are on by default (options.modules.develop); e.g. modules.develop.rust.enable = false;
{ lib, pkgs, ... }:

{
  modules.network.enable = true;
  modules.network.enableIPv6 = false;
  modules.network.proxy.enable = true;

  modules.graphical.enable = true;
  # 停用 Howdy 的 PAM、红外灯和 pinentry-howdy。包和模块留着，重新打开即可退回。
  modules.graphical.howdy.enable = false;

  i18n.defaultLocale = "zh_CN.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "zh_CN.UTF-8";
    LC_IDENTIFICATION = "zh_CN.UTF-8";
    LC_MEASUREMENT = "zh_CN.UTF-8";
    LC_MONETARY = "zh_CN.UTF-8";
    LC_NAME = "zh_CN.UTF-8";
    LC_NUMERIC = "zh_CN.UTF-8";
    LC_PAPER = "zh_CN.UTF-8";
    LC_TELEPHONE = "zh_CN.UTF-8";
    LC_TIME = "zh_CN.UTF-8";
  };

  nixpkgs.config.allowUnfree = true;
  environment.systemPackages = with pkgs; [
    pinentry-gaze
    git
    openssh
    sops
  ];
  # 保留 pinentry-gaze 在工作站 systemd 包列表中的合并顺序。
  systemd.packages = [ pkgs.pinentry-gaze ];

  secret-hub.legacyUsersPrefix = true;
  secret-hub.extraSecrets = [
    "programs"
    "account"
  ];
  modules.vlan.enable = true;
  modules.vlan.zerotier.joinNetworks = lib.mkAfter [ "958563d1c2000001" ];

  modules.devops.enable = true;
  modules.devops.cloudflare.enable = true;
  modules.devops.waydroid.enable = true;
  modules.devops.k3s = {
    cluster = "cosmos";
    role = "server";
    headscale.acceptRoutes = true;
    server.etcd = false;
  };
  services.k3s = {
    nodeLabel = [ "cosmos.dnfn.tech/workstation=true" ];
    nodeTaint = [ "cosmos.dnfn.tech/workstation=true:NoSchedule" ];
  };

  modules.game.enable = true;
}
