
{
  description = "Vault CLI and SSH certificate signing environment";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
      ];

      forAllSystems = nixpkgs.lib.genAttrs systems;
    in
    {
      devShells = forAllSystems (system:
        let
          pkgs = import nixpkgs {
            inherit system;
          };
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              vault
              bash
              coreutils
              gnugrep
              gnused
              gawk
              openssh
            ];

            shellHook = ''
              export VAULT_SSH_SCRIPT="${./vault-sign.sh}"

              alias vault-sign='bash "$VAULT_SSH_SCRIPT"'

              echo
              echo "Vault SSH environment loaded"
              echo "Vault version: $(vault version)"
              echo
              echo "Available command:"
              echo "  vault-sign"
              echo
            '';
          };
        }
      );
    };
}
