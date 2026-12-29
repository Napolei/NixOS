# Aggregator module for security tools: encrypted secrets (sops)

{ config, pkgs, lib, ... }:

{
  imports = [
    ./sops
    ./vault
  ];
}
