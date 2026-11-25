# 按 host 启用 modules/ 下可复用模块（options.modules.<name>.enable）
# Development tools are on by default (options.modules.develop); e.g. modules.develop.rust.enable = false;
{ config, lib, pkgs, ... }:

{
  modules.network.enable = true;
  modules.network.enableIPv6 = false;
  modules.network.proxy.enable = true;

  modules.graphical.enable = true;
  modules.graphical.nvidia.enable = true;
  # HP ZBook Studio G5：Lite-On HP HD Camera（04ca:706d）。
  # 仅 video0=capture、video1=metadata，无独立 IR 节点；by-id 避免 videoN 漂移。
  # irEmitter.device 必须是内核名 video0（systemd After=dev-video0.device）。
  modules.graphical.howdy.devicePath =
    "/dev/v4l/by-id/usb-DHCNL019IBT8VB_HP_HD_Camera-video-index0";
  modules.graphical.howdy.irEmitter.device = "video0";
  # 停用 Howdy 的 PAM、红外灯和 pinentry-howdy。包和模块留着，重新打开即可退回。
  modules.graphical.howdy.enable = false;

  # sudo / polkit 走 pam_gaze。锁屏用 kde-fingerprint，出现即扫。
  # SDDM 没有提前启动的接口，提交登录框时才扫。
  # 登录栈保持串行：KWallet 交接要求 sufficient、非 simultaneous。
  # mutableConfig 关掉后，/etc/gaze/config.toml 由这里生成，图形界面不能再改它。
  services.gaze = {
    enable = true;
    gui.enable = true;
    mutableConfig = false;
    pam.defaultServices = [
      "sudo"
      "polkit-1"
    ];
    kde.lockScreen = true;
    kde.loginScreen = true;
    kde.unlockKwallet = true;
    settings = {
      cameras.rgb = "usb:04ca:706d";
      storage.unlock_kwallet = true;
    };
  };
  security.pam.services.sudo.gaze.simultaneous = true;

  # pinentry-howdy 不启用。Gaze 用独立 schema 和套接字，已登记的 Howdy keygrip 要重新 enroll。
  programs.gnupg.agent.pinentryPackage = pkgs.pinentry-gaze;
  environment.systemPackages = [ pkgs.pinentry-gaze ];
  systemd.packages = [ pkgs.pinentry-gaze ];
  systemd.sockets.pinentry-gaze.wantedBy = [ "sockets.target" ];
  systemd.services.pinentry-gaze-secrets.wantedBy = [ "multi-user.target" ];
  systemd.services."pinentry-gaze@".environment.PINENTRY_GAZE_BIN = lib.getExe config.services.gaze.package;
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
