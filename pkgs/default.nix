{ pkgs, ... }:
with pkgs;
{
  wechat-uos = pkgs.callPackage ./wechat-uos { };
  bluelock = pkgs.callPackage ./bluelock { };
  spotbugs = pkgs.callPackage ./spotbugs { };
  "@colbymchenry/codegraph" = pkgs.callPackage ./codegraph { };
  x3-ui = pkgs.callPackage ./3x-ui { };
  x3-ui-v3 = pkgs.callPackage ./3x-ui/v3.nix { };
  sunlogin = pkgs.callPackage ./sunlogin { };
  yunshu = pkgs.callPackage ./yunshu { };
  pinentry-howdy = pkgs.callPackage ./pinentry-howdy { };
  pinentry-gaze = pkgs.callPackage ./pinentry-gaze { };
  orca-ide = pkgs.callPackage ./orca-ide { };
  multica-desktop = pkgs.callPackage ./multica-desktop { };
}
