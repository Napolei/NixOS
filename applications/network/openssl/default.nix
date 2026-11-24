# OpenSSL command-line tool: certificates, keys, TLS connections
# (openssl s_client, x509, genpkey, ...)
# https://www.openssl.org

{ config, pkgs, lib, ... }:

{
  environment.systemPackages = [
    pkgs.openssl
  ];
}
