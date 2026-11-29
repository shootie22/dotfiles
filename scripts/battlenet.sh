# Battle.net under GE-Proton via umu, in its own prefix on the NVMe. The first
# run downloads Blizzard's installer and runs it (log in when it opens); after
# that it starts the launcher with any arguments passed along, so
# `battlenet --exec="launch D3"` goes straight into Diablo III.
# PROTONPATH comes from the wrapper (nixpkgs' GE-Proton, the one Steam uses).

prefix="${BATTLENET_PREFIX:-$HOME/Games/battlenet}"
export WINEPREFIX="$prefix"
export GAMEID=umu-default
launcher="$prefix/drive_c/Program Files (x86)/Battle.net/Battle.net Launcher.exe"

if [ ! -f "$launcher" ]; then
  mkdir -p "$prefix"
  setup="$prefix/Battle.net-Setup.exe"
  curl -fL --retry 3 -o "$setup" \
    "https://downloader.battle.net/download/getInstallerForGame?os=win&gameProgram=BATTLENET_APP&version=Live"
  umu-run "$setup"
  rm -f "$setup"
  exit 0
fi

exec umu-run "$launcher" "$@"
