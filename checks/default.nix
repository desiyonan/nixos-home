{ inputs, mesh }:
{
  x86_64-linux.s62-vps-switch = import ./s62-vps-switch.nix {
    inherit (inputs) disko home-manager;
    inherit mesh;
    pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
    s62 = mesh.hosts.s62;
  };
}
