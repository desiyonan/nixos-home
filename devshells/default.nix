{ nixpkgs }:
let
  pkgs = nixpkgs.legacyPackages.x86_64-linux;
in
{
  x86_64-linux.maintenance = pkgs.mkShell {
    packages = with pkgs; [
      git
      nixfmt
      prettier
      ruff
      rustfmt
      shfmt
      taplo
    ];
  };
}
