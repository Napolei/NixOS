{ config, pkgs, lib, ... }:

{
  programs.git = {
    enable = true;

    # Repositories on the Windows drives are shared with Git for Windows, which
    # checks files out with CRLF (core.autocrlf = true). The same setting here
    # keeps those line endings, and both sides show the same git status.
    # Repositories on the Linux disk keep LF, CRLF would break shell scripts.
    # System-wide, so it also applies to `sudo git`.
    config.includeIf."gitdir:/mnt/".path = toString (pkgs.writeText "gitconfig-windows-drives" ''
      [core]
        autocrlf = true
    '');
  };
}
