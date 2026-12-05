{ lib, pkgs, modulesPath, ... }:

{
  imports = [
    ../../modules/nixos/ssh-pq.nix
    (modulesPath + "/profiles/qemu-guest.nix")
    ../../modules/nixos/k3s-tailnet-guard.nix
    ../../modules/nixos/k3s-dns.nix
    ../../modules/nixos/k3s-eviction.nix
    ../../modules/nixos/comin.nix
    ../../modules/nixos/server-housekeeping.nix
    ../../modules/nixos/nebula-mesh.nix
    ../../modules/nixos/infra-facts.nix
  ];

  # The servers' own overlay, next to tailscale (lib/nebula.nix, infrastructure #141).
  dotfiles.nebulaMesh.enable = true;

  networking.hostName = "minima";
  # Reach Gitea through Traefik over Nebula, like mixi and the thinkcentre, not
  # through Cloudflare: minima has no IPv6 route, and git.radunenu.com resolves
  # to Cloudflare's IPv6 addresses first, so image pulls failed with "network is
  # unreachable" (radunenu.com's pods stuck in ImagePullBackOff here).
  networking.hosts = let mesh = (import ../../lib/nebula.nix).hosts; in {
    ${mesh.thinkcentre.ip} = [ "git.radunenu.com" ];
    ${mesh.fuji.ip} = [ "git.radunenu.com" ];
  };
  # The flake output is minima-vm, not the hostname.
  services.comin.hostname = "minima-vm";

  # Lima creates/manages the login user at boot.
  users.mutableUsers = true;
  services.lima.enable = true;

  nix.settings.experimental-features = [
    "nix-command"
    "flakes"
  ];

  # Reachable from the LAN (lan0): keys only.
  services.openssh = {
    enable = true;
    # No RSA host key: Ed25519, plus the ML-DSA hybrid for clients that
    # support it (the NixOS default minus RSA).
    hostKeys = [
      { path = "/etc/ssh/ssh_host_ed25519_key"; type = "ed25519"; }
      { path = "/etc/ssh/ssh_host_mldsa44_ed25519_key"; type = "mldsa44-ed25519"; }
    ];
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };
  };
  security.sudo.wheelNeedsPassword = false;

  # Admin devices may log in as the Lima-managed user (not declared here), next
  # to Lima's own key in ~/.ssh/authorized_keys.
  environment.etc."ssh/authorized_keys.d/radu" = {
    text = builtins.concatStringsSep "\n"
      (builtins.attrValues (import ../../lib/admin-ssh-keys.nix)) + "\n";
    mode = "0444";
  };
  # sshd reads the file as the user; the directory must be traversable.
  systemd.tmpfiles.rules = [ "z /etc/ssh/authorized_keys.d 0755 root root -" ];

  # Network ---------------------------------------------------------------
  # eth0 is Lima's user-mode NAT (host <-> guest). The LAN NIC is bridged onto
  # the Mac's Ethernet (hosts/minima/lima.yaml) so Tailscale gets direct paths
  # instead of relays; name it by MAC and prefer it for the default route.
  systemd.network.links."10-lan0" = {
    matchConfig.MACAddress = "52:55:55:4d:4e:01";
    linkConfig.Name = "lan0";
  };
  networking.dhcpcd.extraConfig = ''
    interface lan0
    metric 100
  '';

  # 2026-10-29 the guest lost both default routes at 03:40 UTC and nothing got
  # them back: k3s couldn't reach the cluster for hours, and Argo's controller,
  # which was running here, stopped with it. dhcpcd runs --quiet, so it left
  # no trace. Every minute: no IPv4 default route for 3 checks in a row means
  # log what the network looks like and restart dhcpcd, at most 3 times an hour.
  systemd.services.default-route-guard = {
    description = "Restart dhcpcd when the default route is gone";
    path = with pkgs; [ iproute2 coreutils gawk systemd ];
    serviceConfig = { Type = "oneshot"; RuntimeDirectory = "default-route-guard"; RuntimeDirectoryPreserve = true; };
    script = ''
      state=/run/default-route-guard
      if [ -n "$(ip -4 route show default)" ]; then
        rm -f "$state/missing"
        exit 0
      fi
      echo x >> "$state/missing"
      missing=$(wc -l < "$state/missing")
      echo "no IPv4 default route ($missing check(s) in a row)"
      [ "$missing" -ge 3 ] || exit 0
      now=$(date +%s)
      touch "$state/restarts"
      awk -v cutoff=$((now - 3600)) '$1 > cutoff' "$state/restarts" > "$state/restarts.new"
      mv "$state/restarts.new" "$state/restarts"
      if [ "$(wc -l < "$state/restarts")" -ge 3 ]; then
        echo "still no default route, but dhcpcd was restarted 3 times in the last hour; leaving it"
        exit 0
      fi
      echo "addresses:"; ip -br addr
      echo "routes:"; ip route; ip -6 route show default
      echo "restarting dhcpcd"
      echo "$now" >> "$state/restarts"
      rm -f "$state/missing"
      systemctl restart dhcpcd.service
    '';
  };
  systemd.timers.default-route-guard = {
    wantedBy = [ "timers.target" ];
    timerConfig = { OnBootSec = "3min"; OnUnitActiveSec = "1min"; };
  };

  # Match the nixos-lima disk image layout.
  boot.loader.grub = {
    device = "nodev";
    efiSupport = true;
    efiInstallAsRemovable = true;
    # The 250 MB ESP holds a kernel+initrd pair (~99 MB on arm64, uncompressed)
    # per distinct kernel, so two at most, and GRUB copies the new kernel before
    # it removes old ones. With 2 entries, two older kernels plus the new one
    # didn't fit (stuck 2026-11-19 to 2026-12-04). Keep 1: the running kernel
    # plus the new one always fit. No boot-menu rollback; roll back with comin.
    configurationLimit = 1;
  };

  fileSystems."/boot" = {
    device = lib.mkForce "/dev/vda1";
    fsType = "vfat";
    # FAT has no journal: unflushed metadata lost to a VM crash or hard stop
    # once left grub.cfg unreadable and the VM unbootable. Write synchronously;
    # /boot is only written during bootloader installs.
    #
    # Not an automount: containers that mount the host root keep it busy, so
    # it never idles out. Changing mount types needs `nixos-rebuild boot` and
    # a reboot; `switch` drops the system into emergency mode.
    options = [
      "sync"
      "fmask=0077"
      "dmask=0077"
    ];
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/nixos";
    fsType = "ext4";
    autoResize = true;
    options = [ "noatime" "nodiratime" "discard" ];
  };

  # Apple Silicon hosts use 16 KiB pages. Venus/krunkit needs the
  # guest to use 16 KiB pages too for GPU blob mappings.
  # Never compiles anything: its 16K-page kernel comes from the build cache.
  dotfiles.buildCache.neverBuild = true;

  boot.kernelPackages = pkgs.linuxPackages_latest;
  boot.kernelPatches = [
    {
      name = "arm64-16k-pages";
      patch = null;
      structuredExtraConfig = with lib.kernel; {
        ARM64_4K_PAGES = lib.mkForce no;
        ARM64_16K_PAGES = lib.mkForce yes;
        ARM64_64K_PAGES = lib.mkForce no;
        ARM64_VA_BITS_47 = lib.mkForce yes;
      };
    }
  ];

  # Mesa includes the Venus virtio-gpu Vulkan driver.
  hardware.graphics.enable = true;

  environment.systemPackages = with pkgs; [
    gitMinimal
    vulkan-tools
  ];

  services.tailscale = {
    enable = true;
    # Accept Fuji's route to its LAN API address (the kubernetes Service
    # endpoint); loosens reverse-path filtering for routed replies.
    useRoutingFeatures = "client";
    extraSetFlags = [
      "--accept-dns=false"
      "--accept-routes"
    ];
  };

  # k3s node traffic over the tailnet.
  networking.firewall.interfaces.tailscale0 = {
    allowedTCPPorts = [ 10250 ];
    allowedUDPPorts = [ 51820 51821 ];
  };

  # Secrets
  sops.age.keyFile = "/var/lib/sops-nix/key.txt";
  sops.defaultSopsFile = ../../secrets/minima.yaml;
  sops.secrets.k3s_agent_token = {
    owner = "root";
    mode = "0400";
  };

  # Kubernetes worker
  services.k3s = {
    enable = true;
    role = "agent";
    # On the Nebula mesh since Phase 3 (lib/nebula.nix), like the other
    # nodes: it learns the other servers from fuji by itself, and flannel
    # runs inside the mesh.
    serverAddr = "https://k3s-api:6443";
    tokenFile = "/run/secrets/k3s_agent_token";
    extraFlags = [
      "--node-ip=10.99.0.5"
      "--node-external-ip=10.99.0.5"
      "--flannel-iface=nebula.mesh"
      "--node-label=topology.kubernetes.io/zone=ro"
    ];
  };

  systemd.services.k3s = {
    wants = [ "tailscaled.service" ];
    after = [ "tailscaled.service" ];
  };

  # Staged deploys (modules/nixos/deploy-stages): RO: after both DK hosts have run a commit for 30 minutes.
  dotfiles.deployStages.upstream = [ "thinkcentre" "mixi" ];

  # Memory: 1.25 GiB for the OS and k3s, 1.5 GiB for builds, the rest for
  # pods (modules/nixos/node-budget.nix). The kernel build goes on into
  # compressed swap past its 1.5 GiB instead of failing.
  dotfiles.nodeBudget = { coreMiB = 1280; hostWorkMiB = 1536; evictionMiB = 300; };
  zramSwap.enable = true;

  system.stateVersion = "26.05";
}
