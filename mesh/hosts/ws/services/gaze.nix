{
  config,
  lib,
  pkgs,
  ...
}:
{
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
  programs.gnupg.agent = {
    enable = true;
    enableExtraSocket = true;
    enableSSHSupport = true;
    enableBrowserSocket = true;
    pinentryPackage = pkgs.pinentry-gaze;
    settings.default-cache-ttl = 2 * 60 * 60;
  };
  systemd.sockets.pinentry-gaze.wantedBy = [ "sockets.target" ];
  systemd.services.pinentry-gaze-secrets.wantedBy = [ "multi-user.target" ];
  systemd.services."pinentry-gaze@".environment.PINENTRY_GAZE_BIN =
    lib.getExe config.services.gaze.package;
}
