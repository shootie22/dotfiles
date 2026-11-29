# Runs a Windows .exe under GE-Proton via umu: `proton game.exe [args]`.
# Each game gets its own prefix in ~/Games/prefixes, named after the folder the
# exe is in, so their saves and settings stay apart. An exe installed inside one
# of those prefixes (by running its setup.exe through here) reuses that prefix.
# PROTON_PREFIX picks a prefix by hand.
# PROTONPATH comes from the wrapper (nixpkgs' GE-Proton, the one Steam uses).

if [ $# -eq 0 ]; then
  echo "usage: proton <game.exe> [args...]" >&2
  exit 1
fi
if [ ! -f "$1" ]; then
  echo "proton: $1: no such file" >&2
  exit 1
fi

exe="$(realpath "$1")"
shift
dir="$(dirname "$exe")"
prefixes="$HOME/Games/prefixes"

if [ -n "${PROTON_PREFIX:-}" ]; then
  prefix="$PROTON_PREFIX"
elif [[ "$exe" == "$prefixes"/*/* ]]; then
  rest="${exe#"$prefixes"/}"
  prefix="$prefixes/${rest%%/*}"
else
  prefix="$prefixes/$(basename "$dir")"
fi

mkdir -p "$prefix"
export WINEPREFIX="$prefix"
export GAMEID="${GAMEID:-umu-default}"
echo "proton: prefix $prefix" >&2

# Games often load files relative to where they are, so start from there.
cd "$dir"
exec umu-run "$exe" "$@"
