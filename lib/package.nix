{ lib, ... }:

{
  # @author dnf
  # Wrap public executables without changing the underlying package.
  wrapPackageEnvironment =
    pkgs:
    {
      name,
      package,
      binary,
      unset ? [ ],
    }:
    pkgs.symlinkJoin {
      inherit name;
      inherit (package) meta;
      paths = [ package ];
      nativeBuildInputs = [ pkgs.makeWrapper ];
      postBuild = ''
        wrapProgram "$out/bin/${binary}" ${
          lib.escapeShellArgs (
            lib.concatMap (variable: [
              "--unset"
              variable
            ]) unset
          )
        }
      '';
    };
}
