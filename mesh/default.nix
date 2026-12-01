flake:
let
  mesh = {
    dotfs = import ./dotfs flake;
    hosts = import ./hosts (flake // { inherit mesh; });
    networks = import ./networks;
    profiles = import ./profiles;
    users = import ./users flake;
  };
in
mesh
