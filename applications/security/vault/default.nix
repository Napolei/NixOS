
{ config, lib, pkgs, ... }:

let
  vaultSign = pkgs.writeShellScriptBin "vault-sign" ''
    exec ${pkgs.bash}/bin/bash ${./vault-sign.sh} "$@"
  '';
in
{
  environment.systemPackages = with pkgs; [
    vault
    openssh
    bash
    coreutils
    gnugrep
    gnused
    gawk
    vaultSign
  ];
}
