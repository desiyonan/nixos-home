{ lib, mesh, ... }@args:
let
  mkHost = path: lib.mkHost ([ (import path args) ] ++ mesh.users.defaults);
in
{
  s01 = mkHost ./s01;
  ws = mkHost ./ws;
  s51 = mkHost ./s51;
  s61 = mkHost ./s61;
  s62 = mkHost ./s62;
  s71 = mkHost ./s71;
  s72 = mkHost ./s72;
}
