{
  stdenv,
  fetchurl,
  writeShellScript,
  writeText,
  sarasa-gothic,
  fontconfig,
  steam,
  scrot,
  lib,
  makeWrapper,
  xdg-utils,
  runCommand,
}:

################################################################################
# Pulled from nixos-cn/flakes packages/wechat-uos, adapted for local use.
################################################################################

let
  version = "4.1.13.26";

  license = stdenv.mkDerivation {
    pname = "wechat-uos-license";
    version = "0.0.1";
    src = ./license.tar.gz;
    phases = [
      "unpackPhase"
      "installPhase"
    ];
    installPhase = ''
      mkdir -p $out
      cp -r etc var $out/
    '';
  };

  resource = stdenv.mkDerivation rec {
    pname = "wechat-uos-resource";
    inherit version;
    src = fetchurl {
      url = "https://dldir1v6.qq.com/weixin/Universal/Linux/WeChatLinux_x86_64.deb";
      # Upstream reuploads at the same URL; update when hash mismatches.
      hash = "sha256-oNuMru6NHmz+CqXOWHECcPjXSpD/SSD1Oj/CKqCVb+k=";
    };

    unpackPhase = ''
      ar x ${src}
    '';

    installPhase = ''
      mkdir -p $out
      data_tar="$(ls data.tar.* | head -n 1)"
      tar xf "$data_tar" -C $out
      mv $out/usr/* $out/
      rm -rf $out/usr
    '';
  };

  pureXDGOpen = lib.hiPrio (
    runCommand "xdg" { nativeBuildInputs = [ makeWrapper ]; } ''
      mkdir -p $out/bin
      makeWrapper ${xdg-utils}/bin/xdg-open $out/bin/xdg-open \
        --set LD_LIBRARY_PATH "" \
        --set LD_PRELOAD ""
    ''
  );

  # Qt enumerates families before matching them. Publish aliases on private
  # Sarasa faces so WeChat's explicit Noto request also uses the system UI font.
  # Unlike -stylesheet, FONTCONFIG_FILE survives WeChat's language restart.
  wechatFonts = runCommand "wechat-sarasa-fonts" { } ''
    mkdir -p $out/share/fonts/truetype
    for style in Regular Bold Italic BoldItalic; do
      ln -s ${sarasa-gothic}/share/fonts/truetype/Sarasa-$style.ttc \
        $out/share/fonts/truetype/Sarasa-$style.ttc
    done
  '';

  scanRules = writeText "wechat-font-aliases.conf" ''
    <fontconfig>
      <match target="scan">
        <test name="file" compare="contains"><string>${wechatFonts}/share/fonts/truetype/</string></test>
        <test name="family"><string>Sarasa UI SC</string></test>
        <edit name="family" mode="append" binding="strong">
          <string>Noto Sans CJK SC</string>
          <string>Noto Sans SC</string>
        </edit>
      </match>
    </fontconfig>
  '';

  # Cache after the font directory has its final store timestamp. Never modify
  # system caches: only these private copies receive the additional family names.
  wechatFontCache = runCommand "wechat-font-cache" { nativeBuildInputs = [ fontconfig ]; } ''
    mkdir -p $out
    cat > fonts.conf <<EOF
    <fontconfig>
      <include>${scanRules}</include>
      <dir>${wechatFonts}/share/fonts/truetype</dir>
      <cachedir>$out</cachedir>
    </fontconfig>
    EOF
    FONTCONFIG_FILE=$PWD/fonts.conf fc-cache --force ${wechatFonts}/share/fonts/truetype
  '';

  wechatFontsConf = writeText "wechat-fonts.conf" ''
    <?xml version="1.0"?>
    <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
    <fontconfig>
      <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
      <include>${scanRules}</include>
      <dir>${wechatFonts}/share/fonts/truetype</dir>
      <cachedir>${wechatFontCache}</cachedir>
      <selectfont>
        <rejectfont>
          <glob>*/NotoSansCJK*</glob>
        </rejectfont>
      </selectfont>
    </fontconfig>
  '';

  steam-run =
    (steam.override {
      extraPkgs =
        p:
        [
          license
          resource
        ]
        ++ (with p; [
          cups
          alsa-lib
          at-spi2-atk
          at-spi2-core
          atk
          cairo
          dbus
          expat
          ffmpeg
          fontconfig
          freetype
          gdk-pixbuf
          glib
          gtk3
          krb5
          libGL
          libdrm
          libgbm
          libice
          libnotify
          libsm
          libuuid
          libva
          libx11
          libxcb
          libxcomposite
          libxcursor
          libxdamage
          libxext
          libxfixes
          libxft
          libxi
          libxrandr
          libxrender
          libxshmfence
          libxscrnsaver
          libxt
          libxtst
          libxml2
          libxcb-image
          libxcb-keysyms
          libxcb-render-util
          libxcb-wm
          nss
          nspr
          pango
          pulseaudio
          scrot
          stdenv.cc.cc
          stdenv.cc.libc
          systemd
          vulkan-loader
          wayland
          zlib
          pureXDGOpen
        ]);
    }).run;

  startScript = writeShellScript "wechat-uos" ''
    # 进程名 wechat 才是正在跑的客户端；wechat-uos 是包着它的脚本。
    # pidof 也会匹配到当前脚本，不排除自己的话第二次启动会把自己杀掉。
    for pid in $(pidof wechat wechat-uos || true); do
      if test "$pid" != "$$"; then
        kill -9 "$pid" || true
      fi
    done
    # WeChat screenshot fallback uses external scrot binary.
    export PATH="${scrot}/bin:${xdg-utils}/bin:$PATH"
    # 先只留 Wayland text-input，和飞书、Orca 同一条前端。
    # 自带的 fcitx Qt 插件会占住按键并走 D-Bus，这里不再设置 QT_IM_MODULE。
    # 会话里的 XMODIFIERS 会再开一条 XIM；steam-run 会把 GTK_IM_MODULE 设成 xim。两处都清掉。
    export QT_QPA_PLATFORM=wayland
    ${steam-run}/bin/steam-run bash -c ${lib.escapeShellArg ''
      unset QT_IM_MODULE
      unset GTK_IM_MODULE
      unset XMODIFIERS
      # 4.1.1.8 在工作线程第一次延迟绑定 SECMOD_GetDefaultModuleListLock 时，
      # glibc 的 _dl_runtime_resolve_xsavec 会段错误。启动时完成绑定，避开这条路径。
      export LD_BIND_NOW=1
      export FONTCONFIG_FILE=${wechatFontsConf}
      exec ${resource}/opt/wechat/wechat
    ''}
  '';
in
stdenv.mkDerivation {
  pname = "wechat-uos";
  inherit version;
  phases = [ "installPhase" ];
  installPhase = ''
    mkdir -p $out/bin $out/share/applications
    ln -s ${startScript} $out/bin/wechat-uos
    # 4.1.13 的窗口 desktopFileName 是 wechat，KWin 只认 wechat.desktop。
    ln -s ${./wechat-uos.desktop} $out/share/applications/wechat.desktop
    ln -s ${resource}/share/icons $out/share/icons
  '';

  passthru = {
    fonts = wechatFonts;
    fontCache = wechatFontCache;
    fontconfig = wechatFontsConf;
    tests.font-aliases =
      runCommand "wechat-font-aliases-test"
        {
          nativeBuildInputs = [ fontconfig ];
        }
        ''
          export FONTCONFIG_FILE=${wechatFontsConf}
          export XDG_CACHE_HOME=$TMPDIR/cache
          # Qt uses enumeration, not just fc-match: both explicit names must list
          # the private Sarasa UI SC faces, including real Regular and Bold styles.
          for family in 'Noto Sans CJK SC' 'Noto Sans SC'; do
            fc-list "$family" --format '%{family}|%{style}|%{file}|%{index}\n' > faces
            test "$(wc -l < faces)" -eq 4
            grep -F 'Sarasa UI SC' faces
            grep -F '|Regular|${wechatFonts}/share/fonts/truetype/Sarasa-Regular.ttc|7' faces
            grep -F '|Bold|${wechatFonts}/share/fonts/truetype/Sarasa-Bold.ttc|7' faces
            # A fresh process must see the same aliases from the immutable cache.
            fc-list "$family" --format '%{family}|%{style}|%{file}|%{index}\n' > again
            cmp faces again
          done
          if fc-list --format '%{file}\n' | grep -q '/NotoSansCJK'; then
            echo 'Unexpected original Noto CJK face' >&2
            exit 1
          fi
          touch $out
        '';
  };

  meta = with lib; {
    description = "WeChat desktop";
    homepage = "https://weixin.qq.com/";
    platforms = [ "x86_64-linux" ];
    license = licenses.unfreeRedistributable;
    mainProgram = "wechat-uos";
  };
}
