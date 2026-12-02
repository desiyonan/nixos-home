{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.modules.im;
in
{
  options.modules.im = {
    enable = lib.mkEnableOption "Fcitx5 input method (Chinese/Japanese, Wayland-friendly)";
  };

  config = lib.mkIf cfg.enable {
    i18n.inputMethod = {
      enable = true;
      type = "fcitx5";
      fcitx5 = {
        waylandFrontend = true;
        ignoreUserConfig = true;
        # 微信自带的 fcitx-qt5 会优先连 org.fcitx.Fcitx-%1。这个兼容前端和
        # Wayland text-input 同时提交时，拼音后半截和标点会漏进输入框。
        # 5.1 只认主配置里的 DisabledAddons，插件 conf 的 Enabled=False 不会阻止加载。
        settings.globalOptions."Behavior/DisabledAddons"."0" = "fcitx4frontend";
        settings.addons.pinyin.globalSection = {
          Prediction = "True";
          CloudPinyinEnabled = "True";
        };
        addons = with pkgs; [
          qt6Packages.fcitx5-chinese-addons
          qt6Packages.fcitx5-configtool
          qt6Packages.fcitx5-qt
          fcitx5-mozc
          fcitx5-gtk
          fcitx5-m17n
          fcitx5-nord
        ];
      };
    };

    # waylandFrontend=true 时，nixpkgs 的 fcitx5 模块会设置 XMODIFIERS、QT_PLUGIN_PATH，
    # 并刻意不设 GTK_IM_MODULE / QT_IM_MODULE，让客户端走 Wayland text-input（见 nixpkgs#270432）。
    # 若在此处再强制 *_IM_MODULE，Chromium/Electron 在无 XWayland 时常见无法输入中文。
    # 同时开着 Wayland text-input 和 XIM 的程序在 overlays/pkgs.nix 里去掉 XMODIFIERS。
    environment.sessionVariables = {
      NIX_PROFILES = "${lib.concatStringsSep " " (lib.reverseList config.environment.profiles)}";
      NIXOS_OZONE_WL = "1";
    };
  };
}
