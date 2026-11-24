# sops: edits encrypted secrets files (e.g. *.sops.env, *.sops.yaml), with
# age for the keys and ssh-to-age for the age key of an SSH key
# (`ssh-to-age < ~/.ssh/id_ed25519.pub`)
# https://github.com/getsops/sops
# https://github.com/FiloSottile/age
# https://github.com/Mic92/ssh-to-age

{ config, pkgs, lib, ... }:

{
  environment.systemPackages = [
    pkgs.sops
    pkgs.age
    pkgs.ssh-to-age
  ];
}
