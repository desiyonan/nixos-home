{
  appimageTools,
  fetchurl,
}:

let
  pname = "multica-desktop";
  version = "0.13.0";
  src = fetchurl {
    url = "https://github.com/multica-ai/multica/releases/download/v${version}/${pname}-${version}-linux-x86_64.AppImage";
    hash = "sha256-nO2//qvg1+jfxr9A0DiJkvXjMCHF3o41SRqRY9xzaWE=";
  };
  contents = appimageTools.extractType2 { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  extraInstallCommands = ''
    install -Dm644 ${contents}/*.desktop "$out/share/applications/multica-desktop.desktop"
    sed -i "s|^Exec=[^[:space:]]*|Exec=$out/bin/multica-desktop|" \
      "$out/share/applications/multica-desktop.desktop"
    cp -r ${contents}/usr/share/icons "$out/share/"
  '';

  meta = {
    description = "Desktop client for Multica";
    homepage = "https://multica.ai/";
    mainProgram = "multica-desktop";
    platforms = [ "x86_64-linux" ];
  };
}
