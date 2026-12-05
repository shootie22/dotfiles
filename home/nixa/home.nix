# home-manager configuration for nixa.
{ config, lib, pkgs, inputs, ... }:

{
  imports = [ inputs.noctalia.homeModules.default ];

  home.stateVersion = "26.05";

  # The editable checkout used by package/cookie helpers and nh.
  home.sessionVariables = {
    NIXOS_CONFIG = "${config.home.homeDirectory}/git/dotfiles";
    NH_FLAKE = "${config.home.homeDirectory}/git/dotfiles#workstation";
  };

  # Plain packages live in packages.txt so `nix-addpkg` can manage them.
  # Anything needing an override or a wrapper is spelled out here instead.
  home.packages = (import ../../lib/read-packages.nix {
    inherit lib pkgs;
    file = ./packages.txt;
  }) ++ (with pkgs; [
    # Matrix client. Electron can't auto-detect the keyring under "Hyprland",
    # so point it at the gnome-keyring (libsecret) backend explicitly.
    (element-desktop.override { commandLineArgs = "--password-store=gnome-libsecret"; })

    # tidal-hifi's "disable sandbox" setting turns it off from inside the app,
    # which is too late on Linux: the renderer for Tidal's device check
    # crashes on /dev/shm and the window stays grey. Upstream's own packages
    # start it with --no-sandbox; nixpkgs' doesn't.
    (symlinkJoin {
      name = "tidal-hifi";
      paths = [ tidal-hifi ];
      nativeBuildInputs = [ makeWrapper ];
      postBuild = "wrapProgram $out/bin/tidal-hifi --add-flags --no-sandbox";
    })

    # AI plan quota (Claude, Codex, ...): `ai-usagebar` prints/serves the
    # numbers, `ai-usagebar-tui` is the full-screen dashboard. Comes from a
    # flake input rather than nixpkgs, so it cannot live in packages.txt.
    # nixpkgs' cargo hook makes rusqlite link the system SQLite instead of its
    # bundled copy, and upstream's package doesn't list it.
    (inputs.ai-usagebar.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkg-config ];
      buildInputs = (old.buildInputs or [ ]) ++ [ sqlite ];
    }))
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.codex
    # pi terminal coding agent; models.json below points it at the local model.
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.pi
    # Twintail Launcher — anime game launcher (Genshin, HSR, etc.)
    # The flake predates two nixpkgs changes (2026-11): pnpm's update moved
    # the deps hash, and the cargo hook makes the -sys crates link system
    # libraries instead of their bundled copies. Drop once upstream catches up.
    (inputs.twintail.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
      pnpmDeps = old.pnpmDeps.overrideAttrs {
        outputHash = "sha256-lpqberANUFYlPKn83WeK2H5owlODjxEKxgU8aw1q6to=";
      };
      buildInputs = (old.buildInputs or [ ]) ++ [ aws-lc libgit2 sqlite zstd zlib ];
    }))
    # Cube Calendar — native GTK CalDAV calendar
    inputs.cube-calendar.packages.${pkgs.stdenv.hostPlatform.system}.default
    # Tonearm — music player
    inputs.tonearm.packages.${pkgs.stdenv.hostPlatform.system}.tonearm
    # Claude Desktop (chat, Cowork, Claude Code), repackaged from Anthropic's APT repo.
    # Electron doesn't recognise XDG_CURRENT_DESKTOP=Hyprland and falls back to no
    # keyring, so the sign-in isn't kept; point it at gnome-keyring explicitly.
    (inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.claude-desktop.override {
      commandLineArgs = "--password-store=gnome-libsecret";
    })
    # Helium browser, not in nixpkgs; wraps upstream's AppImage (pkgs/helium-browser).
    (callPackage ../../pkgs/helium-browser { })

    (writeShellApplication {
      name = "screenrecord-toggle";
      runtimeInputs = [ slurp wl-screenrec wl-clipboard libnotify util-linux coreutils ];
      text = builtins.readFile ./hypr/screenrecord.sh;
    })
    (writeShellApplication {
      name = "cookie-allow";
      runtimeInputs = [ gnugrep coreutils git ];
      text = builtins.readFile ../../scripts/cookie-allow.sh;
    })
    (writeShellApplication {
      name = "nix-addpkg";
      runtimeInputs = [ nix gnugrep gnused gawk coreutils git ];
      text = builtins.readFile ../../scripts/nix-addpkg.sh;
    })
    # Battle.net (Diablo III) under GE-Proton via umu; see scripts/battlenet.sh.
    (writeShellApplication {
      name = "battlenet";
      runtimeInputs = [ umu-launcher curl coreutils ];
      runtimeEnv.PROTONPATH = "${proton-ge-bin.steamcompattool}";
      text = builtins.readFile ../../scripts/battlenet.sh;
    })
    # `proton game.exe` for any Windows game, same GE-Proton; see scripts/proton.sh.
    (writeShellApplication {
      name = "proton";
      runtimeInputs = [ umu-launcher coreutils ];
      runtimeEnv.PROTONPATH = "${proton-ge-bin.steamcompattool}";
      text = builtins.readFile ../../scripts/proton.sh;
    })


  ]);

  # Pictures/Videos live on the media drive (~/localstorage). Point XDG straight
  # at them, and symlink ~/Pictures + ~/Videos there too so apps that hardcode
  # those paths also write to the drive. No auto-create: if the drive isn't
  # mounted, writes fail loudly instead of making a stray local copy.
  xdg.userDirs = {
    enable = true;
    createDirectories = false;
    pictures = "${config.home.homeDirectory}/localstorage/Media/Pictures";
    videos   = "${config.home.homeDirectory}/localstorage/Media/Videos";
  };
  home.file."Pictures".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/localstorage/Media/Pictures";
  home.file."Videos".source =
    config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/localstorage/Media/Videos";

  # Skills from ~/git/agent-skills (git.yeetus.net/radu/agent-skills, private),
  # linked one folder each into ~/.claude/skills so Claude Code finds them. A
  # link per skill rather than the whole folder, since ~/.claude/skills also
  # holds the skills Claude syncs itself (synced/). Links to skills that were
  # removed go away; a folder that isn't our link is left alone; nothing
  # happens if the checkout isn't there.
  home.activation.agentSkills = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    src="${config.home.homeDirectory}/git/agent-skills/skills"
    dest="${config.home.homeDirectory}/.claude/skills"
    if [ -d "$src" ]; then
      run mkdir -p "$dest"
      for skill in "$src"/*/; do
        skill="''${skill%/}"
        name=$(basename "$skill")
        [ -f "$skill/SKILL.md" ] || continue
        if [ -e "$dest/$name" ] && [ ! -L "$dest/$name" ]; then
          echo "agent-skills: $dest/$name is not a link, leaving it alone"
          continue
        fi
        run ln -sfn "$skill" "$dest/$name"
      done
      for link in "$dest"/*; do
        if [ -L "$link" ] && [ ! -e "$link" ] && [[ "$(readlink "$link")" == "$src"/* ]]; then
          run rm "$link"
        fi
      done
    fi
  '';

  # pi: the local models from modules/nixos/local-llm.nix as a provider. Only
  # models.json is managed here; settings.json stays writable for /model and
  # Ctrl+S. Switching models, or the first request after 30 idle minutes,
  # waits while the server loads it.
  home.file.".pi/agent/models.json".text = builtins.toJSON {
    providers.local = {
      baseUrl = "http://127.0.0.1:8080/v1";
      api = "openai-completions";
      apiKey = "local";   # unchecked, but pi only lists models that have one
      models = [{
        id = "qwen3.6-35b-a3b";
        name = "Qwen3.6 35B-A3B (local)";
        reasoning = true;
        input = [ "text" ];
        contextWindow = 131072;
        maxTokens = 32768;
        cost = { input = 0; output = 0; cacheRead = 0; cacheWrite = 0; };
        # enable_thinking + preserve_thinking via the chat template.
        compat.thinkingFormat = "qwen-chat-template";
        # Qwen's recommendations: precise coding when thinking, instruct otherwise.
        samplingParams = { temperature = 0.6; top_p = 0.95; top_k = 20; min_p = 0; };
        samplingParamsByThinkingLevel.off = { temperature = 0.7; top_p = 0.8; presence_penalty = 1.5; };
      } {
        id = "qwen3.6-35b-a3b-abliterated";
        name = "Qwen3.6 35B-A3B abliterated (local)";
        reasoning = true;
        input = [ "text" ];
        contextWindow = 131072;
        maxTokens = 32768;
        cost = { input = 0; output = 0; cacheRead = 0; cacheWrite = 0; };
        compat.thinkingFormat = "qwen-chat-template";
        samplingParams = { temperature = 0.6; top_p = 0.95; top_k = 20; min_p = 0; };
        samplingParamsByThinkingLevel.off = { temperature = 0.7; top_p = 0.8; presence_penalty = 1.5; };
      } {
        id = "qwen3-coder-next";
        name = "Qwen3-Coder-Next 80B-A3B (local)";
        reasoning = false;   # instruct only, no thinking mode
        input = [ "text" ];
        contextWindow = 131072;
        maxTokens = 32768;
        cost = { input = 0; output = 0; cacheRead = 0; cacheWrite = 0; };
        samplingParams = { temperature = 1.0; top_p = 0.95; top_k = 40; min_p = 0.01; };
      }];
    };
  };



  # grimblast reads XDG_SCREENSHOTS_DIR (via user-dirs.dirs). Point it at
  # ~/Pictures/Screenshots so shots land on the media drive. (recordings ->
  # Videos/Recordings is handled in screenrecord.sh)
  xdg.userDirs.extraConfig.SCREENSHOTS =
    "${config.home.homeDirectory}/Pictures/Screenshots";

  # Terminal ----------------------------------------------------------------
  programs.kitty = {
    enable = true;
    font = { name = "JetBrainsMono Nerd Font"; size = 11; };
    settings = {
      background_opacity = "0.80";
      confirm_os_window_close = 0;      # no close-confirmation prompt
      window_padding_width = 6;
    };
  };

  programs.bash = {
    enable = true;

    # Opt into Kitty's terminfo and shell integration on full remote systems.
    # Keep plain ssh available for minimal environments such as the initrd,
    # which lack the tools required by Kitty's remote setup.
    shellAliases.kssh = "kitten ssh";
  };

  # Prompt — Starship. One line, dot separators, segments appear only when
  # relevant: user · path · git(branch*↑↓, rebase state) · ❄nix · duration ·
  # ✗code · ❯ (green ok / red fail). SSH host shown only when remote.
  programs.starship = {
    enable = true;
    settings = {
      add_newline = false;

      format = lib.concatStrings [
        "$username" "$hostname" "$directory"
        "$git_branch" "$git_status" "$git_state"
        "$nix_shell" "$cmd_duration" "$jobs" "$status" "$character"
      ];

      username = {
        show_always = true;
        format = "[$user]($style)";
        style_user = "bold cyan";
        style_root = "bold red";
      };

      hostname = {
        ssh_only = true;
        format = "[ · ](dimmed)[$hostname]($style)";
        style = "bold yellow";
      };

      directory = {
        format = "[ · ](dimmed)[$path]($style)[$read_only]($read_only_style)";
        style = "bold blue";
        truncation_length = 3;
        truncation_symbol = "…/";
        truncate_to_repo = false;
        read_only = " ";
        read_only_style = "yellow";
      };

      git_branch = {
        format = "[ · ](dimmed)[$branch]($style)";
        style = "bold magenta";
      };
      git_status = {
        format = "( [$all_status$ahead_behind]($style))";
        style = "yellow";
        conflicted = "[=\${count}](bold red)";
        untracked  = "[?\${count}](blue)";
        modified   = "[*\${count}](yellow)";
        staged     = "[+\${count}](green)";
        renamed    = "[»\${count}](yellow)";
        deleted    = "[✘\${count}](red)";
        stashed    = "[≡\${count}](dimmed)";
        ahead      = "[↑\${count}](cyan)";
        behind     = "[↓\${count}](cyan)";
        diverged   = "[↑\${ahead_count}↓\${behind_count}](bold red)";
      };
      git_state = {
        format = "[ · ](dimmed)[\\($state $progress_current/$progress_total\\)]($style)";
        style = "bold yellow";
      };

      nix_shell = {
        format = "[ · ](dimmed)[$symbol$state]($style)";
        symbol = "❄ ";
        style = "bold blue";
        impure_msg = "impure";
        pure_msg = "pure";
        unknown_msg = "nix";
      };

      cmd_duration = {
        format = "[ · ](dimmed)[$duration]($style)";
        style = "yellow";
        min_time = 2000;
      };

      jobs = {
        format = "[ · ](dimmed)[$symbol$number]($style)";
        symbol = "✦";
        style = "bold blue";
        number_threshold = 1;
      };

      status = {
        disabled = false;
        format = "[ · ](dimmed)[$symbol$status]($style)";
        symbol = "✗";
        style = "bold red";
      };

      character = {
        format = "[ · ](dimmed)[$symbol]($style) ";
        success_symbol = "[❯](bold green)";
        error_symbol = "[❯](bold red)";
      };
    };
  };

  programs.btop.enable = true;

  # Browser -------------------------------------------------------------
  programs.librewolf = {
    enable = true;
    # Sites allowed to keep cookies (stay logged in past a restart). The list
    # lives in ./librewolf-cookie-allow.txt — add entries with `cookie-allow <url>`.
    policies.Cookies.Allow =
      lib.filter (lib.hasPrefix "https://")
        (lib.splitString "\n" (builtins.readFile ./librewolf-cookie-allow.txt));
  };

  # Cursor — dark, classic pointer shapes --------------------------------
  home.pointerCursor = {
    enable = true;
    name = "Vanilla-DMZ-AA";
    package = pkgs.vanilla-dmz;
    size = 24;
    gtk.enable = true;
    x11.enable = true;
  };

  # Unified dark theme across toolkits ---------------------------------
  # GTK 2/3/4 + libadwaita
  gtk = {
    enable = true;
    theme = { name = "Adwaita-dark"; package = pkgs.gnome-themes-extra; };
    iconTheme = { name = "Papirus-Dark"; package = pkgs.papirus-icon-theme; };
  };
  dconf.settings."org/gnome/desktop/interface" = {
    color-scheme = "prefer-dark";
    gtk-theme = "Adwaita-dark";
  };

  # Qt 5/6 — KDE platform theme + Breeze Dark KColorScheme so KDE apps
  # (Dolphin) get a readable dark palette, not just a dark widget style.
  qt = {
    enable = true;
    platformTheme.name = "kde";
    style.name = "breeze";
  };
  xdg.configFile."kdeglobals".text = ''
    ${builtins.readFile "${pkgs.kdePackages.breeze}/share/color-schemes/BreezeDark.colors"}

    [Icons]
    Theme=Papirus-Dark

    [General]
    TerminalApplication=kitty
  '';

  # Noctalia shell ------------------------------------------------------
  programs.noctalia = {
    enable = true;
    systemd.enable = true;            # started with the graphical session
    settings = {
      theme.mode = "dark";
      # Halloween/autumn orange palette (./noctalia/palettes/Halloween.json).
      theme.source = "custom";
      theme.custom_palette = "Halloween";

      # External monitor brightness over DDC/CI (needs ddcutil + i2c access,
      # set up in the host config).
      brightness.enable_ddcutil = true;

      shell = {
        corner_radius_scale = 0.0;    # square corners everywhere
        font_family = "Inter";
        launch_apps_as_systemd_services = true;
        setup_wizard_enabled = false;
      };

      # Top bar: swap the numbered workspace switcher for a per-workspace
      # app-icon taskbar; scroll anywhere on the bar to change workspace.
      bar.default = {
        position = "top";
        start    = [ "launcher" "wallpaper" "taskbar" ];
        # Noctalia's stock `end` list, with the AI-usage capsule in front of it.
        # Spelled out because setting `end` replaces the default rather than
        # extending it — keep the tail in sync if upstream adds a widget.
        end = [
          "ai_usage" "ai_usage_agy" "ai_usage_codex"
          "media" "tray" "notifications" "clipboard" "network" "bluetooth"
          "volume" "brightness" "battery" "control-center" "session"
        ];
        actions.scroll_up   = "workspace-switch prev";
        actions.scroll_down = "workspace-switch next";
        dead_zone.actions.scroll_up   = "workspace-switch prev";
        dead_zone.actions.scroll_down = "workspace-switch next";
      };

      # AI plan quota in the bar. The plugin only runs `ai-usagebar usage
      # --json` and draws it; credentials stay with the CLI (see
      # ~/.config/ai-usagebar/config.toml, deliberately not managed here so
      # keys never land in the nix store).
      plugins.enabled = [ "felipeartur/ai-usagebar" ];
      plugin_settings."felipeartur/ai-usagebar".refresh_minutes = 5;

      # One named instance per plan, rather than a single "auto" capsule that
      # silently swaps which plan it is showing. Names are on because two
      # pinned capsules otherwise look identical.
      #
      # Antigravity has no credential of its own: ai-usagebar reads the quota
      # off whatever Antigravity process is running locally (`agy`, or the
      # IDE). With nothing running there is no server to ask, so this capsule
      # sits in its error state between sessions — expected, not a misconfig.
      widget.ai_usage = {
        type = "felipeartur/ai-usagebar:bar";
        vendor = "anthropic";
        show_name = true;
        visualization = "gauge";   # quota bar over a thinner window-elapsed bar
        extras = "countdown";      # time left in the window
      };
      widget.ai_usage_agy = {
        type = "felipeartur/ai-usagebar:bar";
        vendor = "antigravity";
        show_name = true;
        visualization = "gauge";
        extras = "countdown";
      };
      widget.ai_usage_codex = {
        type = "felipeartur/ai-usagebar:bar";
        vendor = "codex";
        show_name = true;
        visualization = "gauge";
        extras = "countdown";
      };

      widget.taskbar = {
        group_by_workspace        = true;
        workspace_group_content   = "icons";
        group_single_icon_per_app = true;
        show_workspace_label      = false;   # icons, not "1 2 3 4"
        hide_empty_workspaces     = false;
        show_active_indicator     = true;
        actions.scroll_up   = "workspace-switch prev";
        actions.scroll_down = "workspace-switch next";
      };

      # Render the live palette into a Hyprland colour file and reload.
      theme.templates.user.hyprland = {
        input_path  = "$XDG_CONFIG_HOME/noctalia/templates/hyprland.lua";
        output_path = "$XDG_CONFIG_HOME/hypr/noctalia-colors.lua";
        post_hook   = "hyprctl reload";
      };
    };
  };

  # The plugin itself. Noctalia scans ~/.local/share/noctalia/plugins as its
  # "local" source, so linking the tree there installs it without the shell's
  # plugin browser (which would need to write to config.toml — a read-only
  # store symlink here). Pinned by the noctalia-plugins flake input.
  xdg.dataFile."noctalia/plugins/ai-usagebar".source =
    "${inputs.noctalia-plugins}/ai-usagebar";

  # Autostart Steam minimised to the tray (Valve's -silent flag).
  xdg.configFile."autostart/steam.desktop".text = ''
    [Desktop Entry]
    Type=Application
    Name=Steam
    Comment=Start Steam minimised to the system tray
    Exec=steam -silent
    Icon=steam
    Terminal=false
    Categories=Game;
  '';

  # Launcher entries for the battlenet wrapper. "Diablo III" opens Battle.net
  # and starts the game in one go (Battle.net's own --exec, product code D3).
  xdg.desktopEntries.battlenet = {
    name = "Battle.net";
    exec = "battlenet";
    icon = "applications-games";
    categories = [ "Game" ];
  };
  xdg.desktopEntries.diablo3 = {
    name = "Diablo III";
    exec = ''battlenet --exec="launch D3"'';
    icon = "applications-games";
    categories = [ "Game" ];
  };

  # GameVault (AppImage) launches Windows games with umu-run, looking in
  # ~/.local/bin first. Without it, it downloads the upstream zipapp, which
  # needs a python3 on PATH that NixOS doesn't have. GE-Proton goes where
  # GameVault lists Proton builds, so it can be picked per game.
  home.file.".local/bin/umu-run".source = "${pkgs.umu-launcher}/bin/umu-run";
  home.file.".local/share/umu/compatibilitytools.d/GE-Proton".source =
    pkgs.proton-ge-bin.steamcompattool;

  # Hyprland — hand-written Lua config + Noctalia colour template ---------
  xdg.configFile."hypr/hyprland.lua".source = ./hypr/hyprland.lua;
  xdg.configFile."noctalia/templates/hyprland.lua".source = ./noctalia/templates/hyprland.lua;
  xdg.configFile."noctalia/palettes/Halloween.json".source = ./noctalia/palettes/Halloween.json;
}
