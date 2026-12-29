# Aggregator module for programming languages and their package managers

{ config, pkgs, lib, ... }:

{
  imports = [
    ./libpostal
    ./nodejs
    ./python
  ];
}
