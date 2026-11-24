{ config, lib, ... }:

let
  cfg = config.modules.bluetooth;
in
{
  options.modules.bluetooth = {
    enable = lib.mkEnableOption "Bluetooth (BlueZ)";
  };

  config = lib.mkIf cfg.enable {
    hardware.bluetooth = {
      enable = true;
      powerOnBoot = true;
      settings.General = {
        # Stable HID and classic audio do not need experimental GATT profiles.
        Experimental = lib.mkDefault false;
        ControllerMode = "dual";
      };
    };
  };
}
