{ nixpkgs, lib, ... }:

final: prev:
let
  mpkgs = import ../pkgs {
    inherit nixpkgs;
    pkgs = prev;
    lib = prev.lib;
  };

  wrapPackageEnvironment = lib.wrapPackageEnvironment final;

in
{
  inherit mpkgs;
  # 不稳定版才有 Node 24 / pnpm 11。Nixpkgs 的打包 PR 尚未合并。
  deepseek-harness = final.unstable.callPackage ../pkgs/deepseek-harness { };

  feishu = final.callPackage ../pkgs/feishu { feishu = prev.feishu; };

  waveterm = wrapPackageEnvironment {
    name = "waveterm-wayland-im";
    package = prev.waveterm;
    binary = "waveterm";
    unset = [ "XMODIFIERS" ];
  };
  warp-terminal = wrapPackageEnvironment {
    name = "warp-terminal-wayland-im";
    package = final.unstable.warp-terminal;
    binary = "warp-terminal";
    unset = [ "XMODIFIERS" ];
  };
} // mpkgs
