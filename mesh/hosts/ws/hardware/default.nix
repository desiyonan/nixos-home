{
  imports = [ ./hardware-configuration.nix ];

  boot.loader = {
    efi = {
      canTouchEfiVariables = true;
      efiSysMountPoint = "/boot/efi";
    };
    systemd-boot = {
      enable = true;
      configurationLimit = 5;
    };
  };

  hardware.enableAllFirmware = true;
  modules.graphical.nvidia.enable = true;

  # HP ZBook Studio G5：Lite-On HP HD Camera（04ca:706d）。
  # 仅 video0=capture、video1=metadata，无独立 IR 节点；by-id 避免 videoN 漂移。
  # irEmitter.device 必须是内核名 video0（systemd After=dev-video0.device）。
  modules.graphical.howdy.devicePath = "/dev/v4l/by-id/usb-DHCNL019IBT8VB_HP_HD_Camera-video-index0";
  modules.graphical.howdy.irEmitter.device = "video0";
}
