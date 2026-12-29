
{ config, lib, pkgs, ... }:

{
  environment.systemPackages = with pkgs; [
    vault
    openssh
    bash
    coreutils
    gnugrep
    gnused
    gawk
  ];

  environment.shellAliases = {
    vault-sign = "bash ${./vault-sign.sh}";
  };
}
