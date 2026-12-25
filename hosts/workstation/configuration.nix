# System configuration. User-level settings live in home.nix.
{ config, lib, pkgs, ... }:

{
  imports = [
    ../../modules/nixos/ssh-pq.nix
    ./hardware-configuration.nix
    ../../modules/nixos/initrd-dhcp-handover.nix
    ../../modules/nixos/key-debounce
    ../../modules/nixos/dotfiles-sync.nix
    ../../modules/nixos/game-streaming.nix
    ../../modules/nixos/gc.nix
    ../../modules/nixos/desktop-prebuild.nix
    ../../modules/nixos/local-llm.nix
  ];

  # Keep ~/git/dotfiles in step with GitHub (fetch, fast-forward when clean).
  dotfiles.sync = { enable = true; user = "nixa"; path = "/home/nixa/git/dotfiles"; };

  # Builds this machine's and nixpad's systems from main in the background,
  # so rebuilding after an update is quick (fuji no longer builds desktops).
  dotfiles.desktopPrebuild.enable = true;

  # Boot ----------------------------------------------------------------------
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # CachyOS kernel: BORE scheduler + LTO, fetched from the chaotic cache.
  boot.kernelPackages = pkgs.linuxPackages_cachyos;

  # Graphical boot: Plymouth splash + graphical LUKS password prompt.
  boot.plymouth.enable = true;
  boot.initrd.kernelModules = [ "amdgpu" ];   # native-resolution splash on the AMD GPU
  boot.kernelParams = [ "quiet" "splash" ];
  boot.consoleLogLevel = 0;

  boot.initrd.luks.devices."luks-b7687213-f176-4061-9b7e-ffabdec4f615".device =
    "/dev/disk/by-uuid/b7687213-f176-4061-9b7e-ffabdec4f615";

  # Encrypted 2TB media HDD: unlocked post-boot with a keyfile on the encrypted
  # root, then mounted. `nofail` so a missing/failed disk never blocks boot.
  environment.etc.crypttab.text = ''
    media  UUID=85cf6af8-c4f9-4aad-bd47-94dc0a5b7e3c  /root/.keys/media.key  luks,nofail
  '';
  fileSystems."/home/nixa/localstorage" = {
    device  = "/dev/mapper/media";
    fsType  = "ext4";
    options = [ "nofail" "x-systemd.device-timeout=20s" ];
  };

  # Nix ---------------------------------------------------------------------
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store = true;
    # noctalia, and llm-agents.nix (claude-code, codex), which would otherwise
    # compile codex from source on every update.
    extra-substituters = [ "https://noctalia.cachix.org" "https://cache.numtide.com" ];
    extra-trusted-public-keys = [
      "noctalia.cachix.org-1:pCOR47nnMEo5thcxNDtzWpOxNFQsBRglJzxWPp3dkU4="
      "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
    ];
  };
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 7d";
  };
  nixpkgs.config.allowUnfree = true;

  # Networking ------------------------------------------------------------
  networking.hostName = "workstation";
  networking.networkmanager.enable = true;

  # Keep the wired NIC armed for magic packets, including after shutdown.
  networking.networkmanager.connectionConfig."ethernet.wake-on-lan" = 64; # magic

  services.openssh = {
    enable = true;
    # No RSA host key: Ed25519, plus the ML-DSA hybrid for clients that
    # support it (the NixOS default minus RSA).
    hostKeys = [
      { path = "/etc/ssh/ssh_host_ed25519_key"; type = "ed25519"; }
      { path = "/etc/ssh/ssh_host_mldsa44_ed25519_key"; type = "mldsa44-ed25519"; }
    ];
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ "nixa" ];
    };
  };
  networking.firewall.interfaces.eno1.allowedTCPPorts = [ 22 ];

  # On the tailnet like the other machines, so it's reachable as
  # nixa@workstation.tail.radunenu.com from anywhere. SSH only there and on
  # the LAN. First login: sudo tailscale up --login-server=https://hs.radunenu.com
  services.tailscale.enable = true;
  networking.firewall.interfaces.tailscale0.allowedTCPPorts = [ 22 ];

  # Hand eno1 over cleanly from the initrd to NetworkManager.
  dotfiles.lanInterface = "eno1";

  # Early boot has its own network stack; NetworkManager starts after unlock.
  boot.initrd.availableKernelModules = [ "e1000e" ];
  boot.initrd.systemd = {
    network = {
      enable = true;
      networks."10-eno1" = {
        matchConfig.Name = "eno1";
        networkConfig.DHCP = "ipv4";
        dhcpV4Config.ClientIdentifier = "mac";
        linkConfig.RequiredForOnline = "no";
      };
    };
  };
  boot.initrd.network.ssh = {
    enable = true;
    port = 2222;
    # Separate from the normal SSH identity; copied into /boot at rebuild time.
    hostKeys = [ "/etc/secrets/initrd/ssh_host_ed25519_key" ];
    authorizedKeys = map
      (key: ''restrict,pty,command="systemctl default" ${key}'')
      config.users.users.nixa.openssh.authorizedKeys.keys;
  };

  # Locale --------------------------------------------------------------
  time.timeZone = "Europe/Oslo";
  i18n.defaultLocale = "en_US.UTF-8";
  services.xserver.xkb = { layout = "us"; variant = ""; };

  # Desktop: Hyprland + auto-login ------------------------------------------
  programs.hyprland = {
    enable = true;
    withUWSM = true;
  };
  programs.dconf.enable = true;

  # Secret Service for Electron/Chromium apps (Element, etc.).
  services.gnome.gnome-keyring.enable = true;
  services.dbus.packages = [ pkgs.gcr_3 ];   # unlock/create-keyring prompt
  security.pam.services.greetd.enableGnomeKeyring = true;
  security.pam.services.login.enableGnomeKeyring = true;

  # Tap Super = F13 (Noctalia launcher in hyprland.lua); hold Super = modifier.
  services.keyd = {
    enable = true;
    keyboards.default = {
      ids = [ "*" ];
      settings.main.leftmeta = "overload(meta, f13)";
    };
  };
  # keyd must grab the keyboards before the compositor opens them.
  systemd.services.keyd.wantedBy = [ "graphical.target" ];
  systemd.services.greetd.after = [ "keyd.service" ];

  # The G815's N switch chatters (types nn); filter it until it's fixed.
  dotfiles.keyDebounce = {
    enable = true;
    keyboards = [ "046d:c33f" ];
  };

  services.greetd = {
    enable = true;
    settings = rec {
      initial_session = { command = "uwsm start hyprland-uwsm.desktop"; user = "nixa"; };
      default_session = initial_session;
    };
  };

  environment.sessionVariables.NIXOS_OZONE_WL = "1";

  xdg.portal = {
    enable = true;
    extraPortals = [ pkgs.xdg-desktop-portal-gtk ];
  };

  # Noctalia shell — pulls in NetworkManager / Bluetooth / UPower / power-profiles.
  programs.noctalia = {
    enable = true;
    recommendedServices.enable = true;
  };

  # Virtual machines -----------------------------------------------------
  virtualisation.libvirtd.enable = true;
  programs.virt-manager.enable = true;

  # Audio -------------------------------------------------------------
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    # Let the DAC follow the source rate instead of resampling everything to 48k.
    # Each device only uses rates it actually supports (FiiO E17K: up to 96k;
    # Behringer UMC404HD: up to 192k).
    extraConfig.pipewire."10-clock-rates"."context.properties" = {
      "default.clock.rate" = 48000;
      "default.clock.allowed-rates" = [ 44100 48000 88200 96000 176400 192000 ];
    };
  };

  # Graphics (AMD RDNA4) --------------------------------------------------
  hardware.graphics.enable = true;
  hardware.graphics.enable32Bit = true;   # needed by Steam / Proton

  # Gaming --------------------------------------------------------------
  programs.steam = {
    enable = true;
    extraCompatPackages = [ pkgs.proton-ge-bin ];   # select "GE-Proton" in Steam Play
    remotePlay.openFirewall = true;
  };
  programs.gamemode.enable = true;

  # Hytale: Hypixel only ships the Linux launcher as a Flatpak bundle from
  # their own server (not Flathub or nixpkgs). Its GNOME runtime comes from
  # Flathub. Installed once; the launcher updates the game itself.
  # xdg.portal is already enabled below, which flatpak requires.
  services.flatpak.enable = true;
  systemd.services.flatpak-hytale = {
    description = "Install the Hytale launcher Flatpak";
    wantedBy = [ "multi-user.target" ];
    after = [ "network-online.target" ];
    wants = [ "network-online.target" ];
    path = [ pkgs.flatpak pkgs.curl ];
    script = ''
      flatpak remote-add --system --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
      flatpak info --system com.hypixel.HytaleLauncher >/dev/null 2>&1 && exit 0
      bundle=$(mktemp --suffix=.flatpak)
      trap 'rm -f "$bundle"' EXIT
      curl -fsSL -o "$bundle" https://launcher.hytale.com/builds/release/linux/amd64/hytale-launcher-latest.flatpak
      flatpak install --system --noninteractive --bundle "$bundle"
    '';
    serviceConfig.Type = "oneshot";
  };

  # AppImages run directly (binfmt → appimage-run), so Cubitrix in
  # ~/Applications can update itself and restart.
  programs.appimage = {
    enable = true;
    binfmt = true;
  };

  # Run ARM programs through QEMU, so this machine can build REACTOR's
  # Raspberry Pi (reactor0) system and disk.
  boot.binfmt.emulatedSystems = [ "aarch64-linux" ];

  # Sunshine, for Moonlight on nixpad over the tailnet (workstation-stream).
  dotfiles.gameStreaming.enable = true;

  # Fonts -----------------------------------------------------------
  fonts.packages = with pkgs; [
    noto-fonts
    noto-fonts-color-emoji
    inter
    nerd-fonts.jetbrains-mono
  ];

  # DDC/CI over i2c so Noctalia can set the external monitor's brightness
  # (loads i2c-dev and creates the i2c group).
  hardware.i2c.enable = true;

  # Users -----------------------------------------------------------
  users.users.nixa = {
    isNormalUser = true;
    description = "nixa";
    extraGroups = [ "networkmanager" "wheel" "libvirtd" "i2c" ];
    # The admin devices only, like every other machine. Remote unlock goes
    # through mixi as a jump host with an admin key (infrastructure #106), so
    # no server holds a key for this machine.
    openssh.authorizedKeys.keys = builtins.attrValues (import ../../lib/admin-ssh-keys.nix);
  };

  # Managed by `nix-addpkg --system`; see system-packages.txt.
  environment.systemPackages = import ../../lib/read-packages.nix {
    inherit lib pkgs;
    file = ./system-packages.txt;
  };

  system.stateVersion = "26.05";
}
