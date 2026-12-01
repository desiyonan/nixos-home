{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  assets = {
    aarch64-linux = {
      arch = "arm64";
      hash = "sha256-DIbbuViEmpLwyAIDJnt0BVyxeDBm+6VXB4SrMLgtEMM=";
    };
    armv5tejl-linux = {
      arch = "armv5";
      hash = "sha256-UBEbEfIi/b6BSgtxDom3CRzhk82IGR70RPE5UkabAcM=";
    };
    armv6l-linux = {
      arch = "armv6";
      hash = "sha256-G+Henle8FDVHp05ZqI+jTr15SrXQjBrQ+H0s8rUb2FE=";
    };
    armv7l-linux = {
      arch = "armv7";
      hash = "sha256-KMwDrf9XvfPKoC8U6f+V99Fk7qZzz+syUhC0Tj5/Sdw=";
    };
    i686-linux = {
      arch = "386";
      hash = "sha256-+nLgmdkM/3DEtM0zuEtTI0H1tuOotsYg6YWVf6xXQZU=";
    };
    s390x-linux = {
      arch = "s390x";
      hash = "sha256-Cr96VcOhK4lpA4M6QigIDWDjcauTb+tTCEuNT3af47A=";
    };
    x86_64-linux = {
      arch = "amd64";
      hash = "sha256-HsZiupM5yX6Cfo9t3280h0ISA9yVFRu1h/aDmUFrr9I=";
    };
  };
  asset = assets.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "3x-ui";
  version = "3.12.0";

  # The upstream release pairs the panel with Xray and its data files.
  src = fetchurl {
    url = "https://github.com/MHSanaei/3x-ui/releases/download/v${finalAttrs.version}/x-ui-linux-${asset.arch}.tar.gz";
    inherit (asset) hash;
  };

  sourceRoot = "x-ui";
  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 x-ui "$out/bin/3x-ui"
    mkdir -p "$out/lib/3x-ui"
    cp -r bin "$out/lib/3x-ui/bin"

    runHook postInstall
  '';

  passthru.bundlesXray = true;

  meta = {
    description = "Xray panel supporting multi-protocol multi-user";
    homepage = "https://github.com/MHSanaei/3x-ui";
    license = lib.licenses.gpl3Only;
    mainProgram = "3x-ui";
    platforms = builtins.attrNames assets;
  };
})
