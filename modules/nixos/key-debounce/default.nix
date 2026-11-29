# Filters switch chatter (one keypress typed twice) on the listed keyboards.
# interception-tools grabs each one and passes its events through
# ./debounce.c to a virtual copy, which keyd then picks up like any other
# keyboard. The originals are excluded from keyd so the two don't race for
# the grab.
#
# Enable per-host with:
#   dotfiles.keyDebounce.enable = true;
#   dotfiles.keyDebounce.keyboards = [ "046d:c33f" ];
{ config, lib, pkgs, ... }:

let
  cfg = config.dotfiles.keyDebounce;

  debounce = pkgs.runCommandCC "debounce" { } ''
    mkdir -p $out/bin
    $CC -O2 -Wall -Werror -o $out/bin/debounce ${./debounce.c}
  '';

  # What the virtual copy overrides from the original: its own name and id,
  # so keyd can tell it apart.
  copy = pkgs.writeText "debounced.yaml" (builtins.toJSON {
    NAME = "Debounced keyboard";
    VENDOR = lib.fromHexString "1209";
    PRODUCT = lib.fromHexString "db15";
  });

  job = id:
    let ids = lib.splitString ":" id; in {
      JOB = "intercept -g $DEVNODE | debounce ${toString cfg.windowMs} | uinput -d $DEVNODE -c ${copy}";
      DEVICE = {
        # udevmon compares these in decimal.
        VENDOR = toString (lib.fromHexString (lib.elemAt ids 0));
        PRODUCT = toString (lib.fromHexString (lib.elemAt ids 1));
        # Only the keyboard interfaces, not the mouse one alongside.
        EVENTS.EV_KEY = [ "KEY_A" ];
      };
    };
in
{
  options.dotfiles.keyDebounce = {
    enable = lib.mkEnableOption "the key chatter filter";

    keyboards = lib.mkOption {
      type = lib.types.listOf (lib.types.strMatching "[0-9a-f]{4}:[0-9a-f]{4}");
      default = [ ];
      example = [ "046d:c33f" ];
      description = "vendor:product ids (lsusb) of the keyboards to filter.";
    };

    windowMs = lib.mkOption {
      type = lib.types.ints.positive;
      # Bounces measured on the G815 came 22-25 ms after the release; real
      # taps of the same key were 100 ms or more apart.
      default = 35;
      description = "A press this soon after the same key's release is dropped.";
    };
  };

  config = lib.mkIf cfg.enable (lib.mkMerge [
    {
      services.interception-tools = {
        enable = true;
        plugins = [ debounce ];
        # JSON is YAML.
        udevmonConfig = builtins.toJSON (map job cfg.keyboards);
      };

      services.keyd.keyboards.default.ids = map (id: "-${id}") cfg.keyboards;

      # Like keyd: in place before the session opens the keyboards.
      systemd.services.interception-tools.wantedBy = [ "graphical.target" ];
    }
    (lib.mkIf config.services.greetd.enable {
      systemd.services.greetd.after = [ "interception-tools.service" ];
    })
  ]);
}
