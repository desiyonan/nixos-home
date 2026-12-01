{
  description = "DnF's NixOS configuration";

  inputs = {
    # https://status.nixos.org/
    # NixOS 26.05 stable (pinned)
    nixpkgs.url = "github:nixos/nixpkgs/f4f698677b11021a8f84f452e23ae9ef2427bec3";
    nixpkgs-unstable.url = "github:nixos/nixpkgs/nixos-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    # nixos-cn = {
    #   url = "github:nixos-cn/flakes";
    #   # 强制 nixos-cn 和该 flake 使用相同版本的 base_pkgs
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };

    home-manager = {
      # keep HM aligned with nixos-26.05
      url = "github:nix-community/home-manager/release-26.05";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix.url = "github:Mic92/sops-nix";
    # with secrets by base on sops-nix;
    secret-hub = {
      # 子模块 secrets/ → github.com/desiyonan/secret-hub
      url = "git+ssh://git@github.com/desiyonan/secret-hub.git";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-anywhere = {
      url = "github:nix-community/nixos-anywhere";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixos-images = {
      url = "github:nix-community/nixos-images";
      inputs.nixos-unstable.follows = "nixpkgs";
    };
    mt7927 = {
      url = "github:cmspam/MT7927-Nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # 路由 API 和执行器固定到已验证提交，使用本仓库的 pkgs 构建。
    nixos-router = {
      url = "github:dnfn-tech/nixos-router/1a1de5bfa1a7d7f3285d3185b7e4c8b8dc909cf8";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-utils.follows = "flake-utils";
    };
    # 自带 nixpkgs：Gaze 需要较新的 rustc / ONNX Runtime，不跟随本仓库的 26.05 pin。
    gaze.url = "github:GunduLabs/gaze";
  };

  outputs =
    { self, nixpkgs, ... }@inputs:
    let
      flakeArgs = inputs // {
        inherit self nixpkgs;
      };
      lib = import ./lib flakeArgs;
      mesh = import ./mesh (flakeArgs // { inherit lib; });
    in
    {
      inherit lib;
      nixosConfigurations = mesh.hosts;

      checks = import ./checks { inherit inputs mesh; };

      devShells = import ./devshells { inherit nixpkgs; };
    };
}
