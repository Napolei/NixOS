# Classic network tools: ifconfig, netstat, route, arp
# https://net-tools.sourceforge.io/

{ config, pkgs, lib, ... }:

{
  environment.systemPackages = [ pkgs.net-tools ];
}
