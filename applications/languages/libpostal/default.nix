# libpostal, address parsing and normalization, with its trained data (about
# 2 GB), and what the Python package needs: `pip install postal`.
# Optional, off by default: enabled per user in vars.nix (libpostal.users). The
# version is pinned there too (packageVersions.libpostal).
# https://github.com/openvenues/libpostal
# https://github.com/openvenues/pypostal

{ config, pkgs, lib, vars ? import ../../../vars.nix { }, ... }:

let
  users = lib.attrNames (lib.filterAttrs (_: enabled: enabled) vars.libpostal.users);

  # nixpkgs' libpostal (1.1) lacks functions that postal's current release
  # calls, so postal doesn't compile with it. The data is part of the package,
  # no `libpostal_data download` is needed. The source tag follows the version.
  libpostal = pkgs.libpostalWithData.overrideAttrs (old: {
    inherit (vars.packageVersions.libpostal) version;
    src = old.src.override { inherit (vars.packageVersions.libpostal) hash; };
  });
in
lib.mkIf (users != [ ]) {
  users.users = lib.genAttrs users (_: {
    packages = [
      libpostal
      # postal has no wheels for Linux on PyPI, it's compiled when it's installed
      pkgs.gcc
    ];
  });

  # - C_INCLUDE_PATH, LIBRARY_PATH: postal's build only looks in /usr/local for
  #   libpostal's header and library; gcc also looks here
  #   https://gcc.gnu.org/onlinedocs/gcc/Environment-Variables.html
  # - LD_LIBRARY_PATH: finds libpostal.so.1 when postal is imported, also after
  #   an update removed the libpostal it was compiled with
  environment.extraInit = ''
    case "$(${pkgs.coreutils}/bin/id -un)" in
      ${lib.concatStringsSep "|" users})
        export C_INCLUDE_PATH="${lib.getDev libpostal}/include''${C_INCLUDE_PATH:+:$C_INCLUDE_PATH}"
        export LIBRARY_PATH="${lib.getLib libpostal}/lib''${LIBRARY_PATH:+:$LIBRARY_PATH}"
        export LD_LIBRARY_PATH="${lib.getLib libpostal}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        ;;
    esac
  '';
}
