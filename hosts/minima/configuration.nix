{ lib, pkgs, ... }:

{
  imports = [
    ./lima-vm.nix
    ./vm-backup.nix
    ./borg-prune.nix
    ./gitea-runner.nix
  ];

  nixpkgs.hostPlatform = "aarch64-darwin";

  system.primaryUser = "radu";

  # Admin devices log in with keys (served to sshd from /etc/ssh); Borg's
  # purpose-limited keys for borgworker stay in that user's own file.
  users.users.radu.openssh.authorizedKeys.keys =
    builtins.attrValues (import ../../lib/admin-ssh-keys.nix);
  # Keys only, like the NixOS hosts: sshd offered passwords (macOS's PAM)
  # on the Mac that holds every machine's Borg backups. Unlocking FileVault
  # over SSH after a reboot happens before the data volume (and this file) is
  # there, so it shouldn't be affected; check it at the next reboot.
  # No RSA host key (plan-crypto-sweep.md): Ed25519, which the servers' Borg
  # jobs pin, plus ECDSA. macOS keeps the RSA key file; sshd stops offering it.
  services.openssh.hostKeys = [
    { type = "ecdsa"; path = "/etc/ssh/ssh_host_ecdsa_key"; }
    { type = "ed25519"; path = "/etc/ssh/ssh_host_ed25519_key"; }
  ];
  services.openssh.extraConfig = ''
    PasswordAuthentication no
    KbdInteractiveAuthentication no
    PermitRootLogin no
  '';
  # Post-quantum key exchange only, like the NixOS hosts (modules/nixos/ssh-pq.nix).
  # A file of its own that sorts before macOS's 100-macos.conf: that one
  # includes /etc/ssh/crypto.conf, which puts classical ECDH P-256 first, and
  # sshd keeps the first value it reads for each setting.
  environment.etc."ssh/sshd_config.d/050-pq-kex.conf".text = ''
    KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512,sntrup761x25519-sha512@openssh.com
  '';
  networking.hostName = "minima";

  nix.enable = true;
  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  homebrew = {
    enable = true;

    # Don't remove any existing unmanaged Homebrew packages.
    onActivation.cleanup = "none";

    taps = [
      {
        name = "libkrun/krun";
        trusted = true;
      }
    ];

    brews = [
      "lima"
      "krunkit"
    ];
  };

  # The same Starship prompt as the Linux machines (home/shared), for zsh.
  environment.systemPackages = [ pkgs.starship ];
  environment.variables.STARSHIP_CONFIG = toString
    ((pkgs.formats.toml { }).generate "starship.toml"
      (import ../../home/shared/starship-settings.nix { inherit lib; }));

  programs.zsh = {
    enable = true;
    promptInit = ''eval "$(${lib.getExe pkgs.starship} init zsh)"'';
  };

  # nix-darwin compatibility version; don't change after initial setup.
  system.stateVersion = 6;
}
