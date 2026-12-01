{ lib, ... }:
{
  services.xserver.xkb = {
    layout = "cn";
    variant = "";
  };

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;

    # Intel 9460/9560: classic audio works, but this host has no usable BAP/ISO.
    wireplumber.extraConfig.bluetoothEnhancements."monitor.bluez.properties"."bluez5.roles" =
      lib.mkForce
        [
          "a2dp_sink"
          "a2dp_source"
          "hfp_hf"
          "hfp_ag"
        ];
  };
}
