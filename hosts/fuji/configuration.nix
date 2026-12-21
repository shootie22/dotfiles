# Headless NixOS server (Fujitsu Esprimo Q958).
{ config, lib, pkgs, ... }:

{
  imports = [
    ../../modules/nixos/ssh-pq.nix
    ./hardware-configuration.nix
    ./raw-edge.nix
    ../../modules/nixos/k3s-tailnet-guard.nix
    ../../modules/nixos/failover-checker
    ../../modules/nixos/k3s-dns.nix
    ../../modules/nixos/e1000e-guard
    ../../modules/nixos/k3s-eviction.nix
    ../../modules/nixos/front-door.nix
    ../../modules/nixos/initrd-dhcp-handover.nix
    ../../modules/nixos/server-housekeeping.nix
    ../../modules/nixos/comin.nix
    ../../modules/nixos/nebula-mesh.nix
    ../../modules/nixos/infra-facts.nix
    ../../modules/nixos/edge-tunnel.nix
    ../../modules/nixos/weekly-update
    ../../modules/nixos/tofu-apply
    ../../modules/nixos/standby-copy.nix
    ../../modules/nixos/borg-metrics.nix
    ../../modules/nixos/site-failover
    ../../modules/nixos/kata.nix
    ../../modules/nixos/data-delete.nix
    ../../modules/nixos/tailnet-https.nix
  ];

  # The servers' own overlay, next to tailscale (lib/nebula.nix, infrastructure #141).
  dotfiles.nebulaMesh.enable = true;

  # CI jobs run in Kata VMs (modules/nixos/kata.nix, infrastructure
  # kubernetes/services/ci-runner).
  dotfiles.kata = { enable = true; rootlessVmm = true; };

  # Services with files that move between here and the thinkcentre when a
  # site is gone (site-failover, infrastructure decisions 6 Oct). DK's copies
  # sit on the standby SSD and become the live folder here when needed.
  # The front door (modules/nixos/front-door.nix): 80, 443 and 2022 go to a
  # Traefik that has its routes loaded, this node's or thinkcentre's.
  dotfiles.frontDoor = { enable = true; peer = "thinkcentre"; };

  dotfiles.siteFailover.services = {
    # The Matrix bot's session and encryption keys (moved off minima, #150).
    steamhappy = { data = "/home/fuji/services/steamhappy"; peer = "thinkcentre"; initial = true; };
    # yeetus.net's Synapse: its media, copied every minute instead of every 10
    # (uploads never change once written, so each copy only sends what's
    # new). Other servers' media and URL previews are caches. Its Postgres
    # primary follows it here (infrastructure docs/matrix/architecture.md).
    matrix = {
      data = "/home/fuji/services/matrix";
      peer = "thinkcentre";
      initial = true;
      copyEvery = "minutely";
      exclude = [ "/media/remote_content" "/media/remote_thumbnail" "/media/url_cache" "/media/url_cache_thumbnails" ];
      cnpg = { namespace = "matrix"; clusters = [ "synapse-db" "mas-db" ]; };
    };
    # Stateless game servers: only the label moves (and the relay with it).
    bopl2d = { stateless = true; peer = "thinkcentre"; };
    crosty = { stateless = true; peer = "thinkcentre"; };
    megabopl3d = { stateless = true; peer = "thinkcentre"; };
    maec = { stateless = true; peer = "thinkcentre"; };
    privatebin = { data = "/srv/standby/thinkcentre/privatebin"; peer = "thinkcentre"; };
    send-uploads = { data = "/srv/standby/thinkcentre/send-uploads"; peer = "thinkcentre"; };
    audiobookshelf = {
      data = "/srv/standby/thinkcentre/audiobookshelf";
      peer = "thinkcentre";
      sqlite = [ "config/absdatabase.sqlite" ];
      exclude = [ "/metadata/cache" ];
    };
    gitea = {
      data = "/srv/standby/thinkcentre/gitea";
      peer = "thinkcentre";
      exclude = [ "/postgres" "/gitea/indexers" "/gitea/queues" ];
      # Its primary follows it, as Matrix's: after 2026-10-20's failover it
      # stayed on fuji, and every Gitea query crossed the WAN.
      cnpg = { namespace = "gitea"; clusters = [ "gitea-pg" ]; };
    };
    # cook.yeetus.net (Mealie): recipe photos and its own backups; its
    # Postgres primary follows it, as Gitea's.
    mealie = {
      data = "/srv/standby/thinkcentre/mealie";
      peer = "thinkcentre";
      cnpg = { namespace = "mealie"; clusters = [ "mealie-pg" ]; };
    };
    # games.yeetus.net (GameVault); on the root disk for now, which holds
    # about 150 GB of games (infrastructure docs/ha/decisions.md, 2026-11-04).
    gamevault = {
      data = "/srv/standby/thinkcentre/gamevault";
      peer = "thinkcentre";
      cnpg = { namespace = "gamevault"; clusters = [ "gamevault-pg" ]; };
      # The games inbox's uploads and its state (infrastructure
      # kubernetes/services/games-inbox): a waiting room, not copied.
      exclude = [ "/tmp" "/inbox" "/.inbox-state" ];
    };
    # The new GameVault's server (infrastructure kubernetes/services/games).
    games = {
      data = "/srv/standby/thinkcentre/games";
      peer = "thinkcentre";
      cnpg = { namespace = "games"; clusters = [ "games-pg" ]; };
      exclude = [ "/blobs/tmp" ];
    };
    # cats.yeetus.net (infrastructure kubernetes/services/cats).
    cats = {
      data = "/srv/standby/thinkcentre/cats";
      peer = "thinkcentre";
      cnpg = { namespace = "cats"; clusters = [ "cats-pg" ]; };
      exclude = [ "/incoming" ];
    };
    rybbit-clickhouse = {
      data = "/srv/standby/thinkcentre/rybbit-clickhouse";
      peer = "thinkcentre";
      clickhouse = { namespace = "rybbit"; app = "rybbit-clickhouse"; };
    };
    # Home here since 2026-11-08: with honest requests the thinkcentre has no
    # room for all three Minecraft servers next to its services (2.5 GiB of
    # 26 GiB too many, infrastructure #451), and fuji has.
    minecraft-hc = {
      data = "/srv/standby/thinkcentre/minecraft-hc";
      peer = "thinkcentre";
      initial = true;
      minecraft = { namespace = "minecraft-hc"; app = "minecraft-hc"; };
    };
    minecraft-skyblock = {
      data = "/srv/standby/thinkcentre/minecraft-skyblock";
      peer = "thinkcentre";
      minecraft = { namespace = "minecraft-skyblock"; app = "minecraft-skyblock"; };
    };
    hytale = { data = "/srv/standby/thinkcentre/hytale"; peer = "thinkcentre"; };
    baikal = {
      data = "/home/fuji/services/baikal";
      peer = "thinkcentre";
      initial = true;
      sqlite = [ "Specific/db/db.sqlite" ];
    };
    # local-path volumes: pvc-<id>_<namespace>_<claim>
    headscale = {
      data = "/var/lib/rancher/k3s/storage/pvc-*_headscale_headscale-data";
      peer = "thinkcentre";
      initial = true;
      sqlite = [ "db.sqlite" ];
    };
    legacy-web = {
      data = "/var/lib/rancher/k3s/storage/pvc-*_legacy-web_legacy-api-data";
      peer = "thinkcentre";
      initial = true;
    };
    # hub: crosty-hc
    crosty-hc = { data = "/srv/standby/thinkcentre/crosty-hc"; peer = "thinkcentre"; minecraft = { namespace = "crosty-hc"; app = "crosty-hc"; secret = "crosty-hc-env"; key = "RCON_PASSWORD"; }; };
    # hub: hub-test
    hub-test = { data = "/srv/standby/thinkcentre/hub-test"; peer = "thinkcentre"; minecraft = { namespace = "hub-test"; app = "hub-test"; secret = "hub-test-env"; key = "RCON_PASSWORD"; }; };
  };

  # The receiving side for DK's copies (infrastructure #142).
  dotfiles.standbyCopy.receive = {
    enable = true;
    dir = "/srv/standby";
    from = [ "thinkcentre" ];
    requireMount = "/srv/standby";
  };

  # New DNS records from the infrastructure repo get applied by themselves
  # (modules/nixos/tofu-apply); its deploy key is secrets/tofu-apply.yaml.
  dotfiles.tofuApply.enable = true;

  # Boot ----------------------------------------------------------------------
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Nix -------------------------------------------------------------------
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nixpkgs.config.allowUnfree = true;

  # Networking ------------------------------------------------------------
  networking.hostName = "fuji";
  networking.networkmanager.enable = true;

  # Infrastructure DNS must not depend on DHCP or Tailscale state.
  networking.networkmanager.dns = "none";
  networking.nameservers = [
    "1.1.1.1"
    "9.9.9.9"
    "8.8.8.8"
  ];

  # tailscale
  services.tailscale = {
    enable = true;

    extraSetFlags = [
      # Keep Fuji's host DNS independent from the tailnet control plane.
      "--accept-dns=false"

      # The API server stays advertised on the LAN address, so Fuji's own
      # pods (Traefik -> Headscale) never need the tailnet to reach it. Remote
      # nodes reach that one address through the tailnet instead.
      "--advertise-routes=192.168.100.136/32"
    ];
  };

  # Keep the wired NIC armed for magic packets, including after shutdown.
  networking.networkmanager.connectionConfig."ethernet.wake-on-lan" = 64; # magic

  # Remote disk decryption: unlock over Ethernet with
  # ssh -t -p 2222 root@<LAN-IP> systemctl default
  #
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
  # Deployed by comin from this repo. No automatic kernel reboots: the disk
  # has to be unlocked by hand after a reboot.
  dotfiles.comin.rebootAt = null;

  # A way in through the edge that doesn't need the tailnet (infrastructure
  # #103).
  dotfiles.edgeTunnel = {
    enable = true;
    initrd = true;
  };

  # Every Saturday night: propose a flake.lock update as a pull request
  # (infrastructure #84).
  dotfiles.weeklyUpdate.enable = true;

  # Hand eno1 over cleanly from the initrd to NetworkManager.
  dotfiles.lanInterface = "eno1";

  boot.initrd.network.ssh = {
    enable = true;
    port = 2222; # Separate port avoids conflicts with the normal SSH host key.
    # Dedicated key: copied into the unencrypted boot image.
    hostKeys = [ "/etc/secrets/initrd/ssh_host_ed25519_key" ];
    authorizedKeys = map
      (key: ''restrict,pty,command="systemctl default" ${key}'')
      config.users.users.fuji.openssh.authorizedKeys.keys;
  };

  services.openssh = {
    enable = true;
    # No RSA host key: Ed25519, plus the ML-DSA hybrid for clients that
    # support it (the NixOS default minus RSA).
    hostKeys = [
      { path = "/etc/ssh/ssh_host_ed25519_key"; type = "ed25519"; }
      { path = "/etc/ssh/ssh_host_mldsa44_ed25519_key"; type = "mldsa44-ed25519"; }
    ];
    openFirewall = false;
    # Logins are granted only by lib/admin-ssh-keys.nix, never by hand.
    authorizedKeysInHomedir = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      AllowUsers = [ "fuji" ];
    };
  };
  networking.firewall.interfaces.eno1.allowedTCPPorts = [
    22
    80
    443
    # Git over SSH, forwarded by the RO router (Traefik's gitssh).
    2022
    8443
    # LiveKit's media over TCP, when UDP doesn't get through (see below).
    50881
  ];

  # Pods need to reach the Kubernetes API, including through the
  # kubernetes.default ClusterIP. Keep access limited to the API rather than
  # trusting the CNI interfaces and exposing every host service to workloads.
  networking.firewall.interfaces.cni0.allowedTCPPorts = [
    6443
    # LiveKit on the host network (infrastructure kubernetes/services/matrix/
    # livekit.yaml): signalling for Traefik here, metrics for Prometheus here.
    # From the other nodes they come over Nebula (trusted).
    7880
    6789
  ];
  # LiveKit's media, forwarded by the RO router (50881/tcp, 50882/udp).
  # Deliberately not LiveKit's default ports.
  networking.firewall.interfaces.eno1.allowedUDPPorts = [ 50882 ];
  networking.firewall.interfaces.flannel-wg.allowedTCPPorts = [ 6443 ];

  # Flannel uses the node external addresses on Tailscale for its native
  # WireGuard overlay. IPv4 pod networking uses UDP/51820 between nodes.
  networking.firewall.interfaces.tailscale0.allowedUDPPorts = [ 51820 ];

  # Tailnet HTTPS to the private tools proxy (modules/nixos/tailnet-https.nix).
  # One of three votes on whether Cloudflare's DNS is down (infrastructure
  # #77). Dry run until it has been watched for a while.
  dotfiles.nsChecker.enable = true;

  # Moves Element Web to RO while the edge can't serve it (infrastructure #160).
  dotfiles.frontChecker.enable = true;

  dotfiles.tailnetHttps = { enable = true; address = "100.64.0.1"; };

  # Locale ------------------------------------------------------------------
  time.timeZone = "Europe/Bucharest";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = {
    LC_ADDRESS = "ro_RO.UTF-8";
    LC_IDENTIFICATION = "ro_RO.UTF-8";
    LC_MEASUREMENT = "ro_RO.UTF-8";
    LC_MONETARY = "ro_RO.UTF-8";
    LC_NAME = "ro_RO.UTF-8";
    LC_NUMERIC = "ro_RO.UTF-8";
    LC_PAPER = "ro_RO.UTF-8";
    LC_TELEPHONE = "ro_RO.UTF-8";
    LC_TIME = "ro_RO.UTF-8";
  };
  services.xserver.xkb = { layout = "us"; variant = ""; };

  # Users -----------------------------------------------------------------
  users.users.fuji = {
    isNormalUser = true;
    description = "fuji";
    extraGroups = [ "wheel" "networkmanager" ];
    openssh.authorizedKeys.keys = builtins.attrValues (import ../../lib/admin-ssh-keys.nix);
  };

  # Sys packages ----------------------------------------------------------
  environment.systemPackages = with pkgs; [
    git
    vim
    wget
    claude-code
    age
    sops
    borgbackup
    sqlite
    codex
  ];

  # Kubernetes ------------------------------------------------------------
  services.k3s = {
    enable = true;
    role = "server";
    # etcd instead of SQLite (Phase 3, infrastructure docs/ha/runbooks/
    # etcd-migration.md), on the Nebula mesh (lib/nebula.nix): the tailnet
    # needs Headscale, which needs this cluster, so the cluster can't need
    # the tailnet.
    clusterInit = true;

    extraFlags = [
      "--node-ip=10.99.0.2"
      "--node-external-ip=10.99.0.2"
      "--advertise-address=10.99.0.2"
      # Agents not moved yet still connect at the old addresses.
      "--tls-san=k3s-api"
      "--tls-san=100.64.0.1"
      "--tls-san=192.168.100.136"
      "--egress-selector-mode=disabled"
      "--flannel-backend=wireguard-native"
      # flannel's WireGuard inside Nebula, sized to fit it. External IPs stay
      # on: until an agent moves, flannel has to use its tailnet address.
      "--flannel-iface=nebula.mesh"
      # etcd across the WAN (infrastructure #25): about 50 ms between RO and DK,
      # so heartbeats every 250 ms and an election after 2.5 s, instead of the
      # LAN defaults (100 ms, 1 s) that a short spike could trip. Metrics for
      # Prometheus (#49).
      "--etcd-arg=heartbeat-interval=250"
      "--etcd-arg=election-timeout=2500"
      "--etcd-expose-metrics"
      "--node-label=topology.kubernetes.io/zone=ro"
      "--node-label=db=true"
      "--flannel-external-ip"
    ];
  };

  systemd.tmpfiles.rules = [
    "v /var/lib/rancher/k3s/storage 0700 root root -"
    "d /var/lib/rancher/k3s/backup-staging 0700 root root -"
    # Hourly Postgres dumps from the cluster (infrastructure #32); 26 is the
    # postgres user in the CNPG images.
    "d /var/lib/pg-dumps 0700 26 26 -"
  ];

  # sops -------------------------------------------------------------------
  sops.age.keyFile = "/var/lib/sops-nix/key.txt";

  sops.defaultSopsFile = ../../secrets/fuji.yaml;

  # borg backup private ssh key
  sops.secrets.borg_ssh_private_key = {
    owner = "root";
    mode = "0400";
  };

  sops.secrets.borg_repo_passphrase = {
    owner = "root";
    mode = "0400";
  };

  # k3s server token
  sops.secrets.k3s_server_token = {
    owner = "root";
    mode = "0400";
  };

  # Keyfile for the standby SSD (infrastructure #143): opened after the root
  # disk is unlocked, so it needs no passphrase of its own.
  sops.secrets.fuji_standby_key = {
    sopsFile = ../../secrets/fuji-standby-key.bin;
    format = "binary";
    owner = "root";
    mode = "0400";
  };
  # The standby SSD (Crucial BX500, formatted 6 Oct): opened with that key
  # once the system is up. nofail: a problem with it never stops fuji from
  # booting, only the standby copies are missing then.
  environment.etc.crypttab.text = ''
    standby UUID=2e6749b5-95fe-4173-a9d2-7af1b4082075 ${config.sops.secrets.fuji_standby_key.path} luks,nofail,discard
  '';
  fileSystems."/srv/standby" = {
    device = "/dev/mapper/standby";
    fsType = "btrfs";
    options = [ "nofail" "noatime" "compress=zstd" ];
  };

  sops.secrets.nut_upsmon_password = {
    owner = "root";
    mode = "0400";
  };

  services.k3s.tokenFile = "/run/secrets/k3s_server_token";

  # M4 ssh key -------------------------------------------------------------
  programs.ssh.knownHosts."m4-borg" = {
    hostNames = [ "100.64.0.3" ];
    publicKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIPGMOJiwYgSQmZiK1qEAueUK1DWUruOa0yByKkOgzfwu";
  };

  # borg backup setup ------------------------------------------------------
  # Hub's backups view reads when it last ran (infra-hub #16).
  dotfiles.borgMetrics.jobs = [ "k3s" ];

    services.borgbackup.jobs.k3s = {
    paths = [
      "/var/lib/rancher/k3s/backup-staging/storage"
      # The cluster: etcd snapshots k3s takes every 12 hours (5 kept). Since
      # Phase 3; before, it was a copy of the SQLite database.
      "/var/lib/rancher/k3s/server/db/snapshots"
      # Hourly dumps of the CNPG databases (infrastructure #32).
      "/var/lib/pg-dumps"
      # hostPath data for Keycloak and Baikal, which isn't in a k3s volume.
      # Keycloak's Postgres is copied live, so this is crash-consistent only;
      # proper dumps come with CNPG (infrastructure #32).
      "/home/fuji/services"
      # Archives of retired machines (Komodo, the OVH VPS).
      "/home/fuji/migration-safety"
    ];

    repo = "ssh://borgworker@100.64.0.3/Volumes/Expansion/borg_repos/fuji-k3s";

    # Existing repository: never initialize/replace it.
    doInit = false;

    # We'll enable the timer after the manual test.
    startAt = "03:30";
    persistentTimer = true;

    prune.keep = {
      daily = 7;
      weekly = 4;
      monthly = 6;
    };

    archiveBaseName = "FUJI---K3s";
    compression = "zlib";

    # Only relevant when initializing a repo; ours already exists and is repokey-encrypted.
    encryption = {
      mode = "repokey";
      passCommand = "cat /run/secrets/borg_repo_passphrase";
    };

    environment.BORG_RSH =
      "ssh -i /run/secrets/borg_ssh_private_key -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes";

    extraArgs = [
      "--remote-path=/opt/homebrew/bin/borg"
    ];

    extraCreateArgs = [
      "--stats"
    ];

    readWritePaths = [
      "/var/lib/rancher/k3s/backup-staging"
    ];

    preHook = ''
      staging="/var/lib/rancher/k3s/backup-staging"

      if ${pkgs.btrfs-progs}/bin/btrfs subvolume show "$staging/storage" >/dev/null 2>&1; then
        ${pkgs.btrfs-progs}/bin/btrfs subvolume delete "$staging/storage"
      fi

      ${pkgs.btrfs-progs}/bin/btrfs subvolume snapshot -r \
        /var/lib/rancher/k3s/storage \
        "$staging/storage"

      # At least one etcd snapshot to back up.
      ls /var/lib/rancher/k3s/server/db/snapshots/etcd-snapshot-* >/dev/null
    '';

    postHook = ''
      staging="/var/lib/rancher/k3s/backup-staging"

      if ${pkgs.btrfs-progs}/bin/btrfs subvolume show "$staging/storage" >/dev/null 2>&1; then
        ${pkgs.btrfs-progs}/bin/btrfs subvolume delete "$staging/storage"
      fi
    '';
  };

  # UPS -------------------------------------------------------------------
  power.ups = {
    enable = true;
    mode = "standalone";

    ups.cyberpower = {
      driver = "usbhid-ups";
      port = "auto";
      description = "CyberPower CP900EPFCLCD";

      directives = [
        "vendorid = 0764"
        "productid = 0501"
        "serial = CX7RQ2000038"

        # Treat either <30% charge or <5 min runtime as low battery.
        "ignorelb"
        "override.battery.charge.low = 30"
        "override.battery.runtime.low = 300"
      ];
    };

    users.upsmon = {
      passwordFile = config.sops.secrets.nut_upsmon_password.path;
      upsmon = "primary";
    };

    upsmon = {
      enable = true;

      monitor.cyberpower = {
        system = "cyberpower@localhost";
        powerValue = 1;
        user = "upsmon";
        type = "primary";
      };
    };
  };

  # Keep the version from the machine's original installation. Changing it
  # can alter defaults for stateful services and data formats.
  # Staged deploys (modules/nixos/deploy-stages): RO's entrance: after both DK hosts have run a commit for 30 minutes.
  dotfiles.deployStages.upstream = [ "thinkcentre" "mixi" ];

  # Memory: 4 GiB for the OS, k3s and etcd; 6 GiB for builds and Borg
  # (the 2026-11-03 update build peaked at 12 GiB outside pods); the rest for
  # pods (modules/nixos/node-budget.nix).
  dotfiles.nodeBudget = { coreMiB = 4096; hostWorkMiB = 6144; evictionMiB = 1024; };

  system.stateVersion = "26.05";
}
