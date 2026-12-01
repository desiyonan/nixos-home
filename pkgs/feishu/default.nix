# @author dnf
{
  feishu,
  makeWrapper,
  runCommand,
}:

runCommand "feishu-wayland-im"
  {
    inherit (feishu) meta;
    passthru = feishu.passthru or { };
    nativeBuildInputs = [ makeWrapper ];
  }
  ''
    mkdir -p $out/bin $out/share/applications
    # The upstream launcher resolves its own directory; keep it in place.
    # Use Wayland for Chromium and GTK, with one text-input channel.
    makeWrapper ${feishu}/bin/bytedance-feishu $out/bin/bytedance-feishu \
      --unset XMODIFIERS \
      --unset QT_IM_MODULE \
      --unset GTK_IM_MODULE \
      --set GDK_BACKEND "wayland" \
      --add-flags "--ozone-platform=wayland --enable-wayland-ime --wayland-text-input-version=3"
    substitute ${feishu}/share/applications/bytedance-feishu.desktop \
      $out/share/applications/bytedance-feishu.desktop \
      --replace-fail ${feishu}/opt/bytedance/feishu/bytedance-feishu $out/bin/bytedance-feishu
    for directory in icons appdata doc man menu; do
      ln -s ${feishu}/share/$directory $out/share/$directory
    done
  ''
