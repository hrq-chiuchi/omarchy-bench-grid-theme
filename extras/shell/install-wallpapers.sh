#!/bin/bash
# Bench Grid wallpapers at every monitor's native resolution.
# 1. Clones Omarchy's background service into ~/.config/omarchy/plugins/<user>.background and patches
#    it so each screen shows its own rendering of the current background when one is listed in
#    ~/.local/state/omarchy/background-variants.json (any other background shows as stock).
# 2. Installs the theme-set hook that renders mat/night/graphite at each connected monitor's size
#    with tools/wallpaper.py and writes that index (and empties it on other themes).
# Safe to re-run. Written against Omarchy 4.6.0's shell; after an Omarchy background update, delete
# <user>.background and run this again to re-clone.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
plugins="$HOME/.config/omarchy/plugins"
user="${USER:-$(id -un)}"

[[ -d $plugins/$user.background ]] || omarchy plugin clone omarchy.background
if patch -s -f --dry-run -R -p1 -d "$plugins/$user.background" <"$here/background-variants.patch" >/dev/null 2>&1; then
  echo "background: already patched"
else
  patch -s -p1 -d "$plugins/$user.background" <"$here/background-variants.patch"
  echo "background: patched $plugins/$user.background"
fi

omarchy hook install theme-set "$here/../hooks/bench-grid-wallpapers.sh"
"$HOME/.config/omarchy/hooks/theme-set.d/bench-grid-wallpapers.sh"

cat <<'EOF'
Restart the shell once to load the background clone: omarchy restart shell

To re-render when monitors or modes change, add to ~/.config/hypr/hyprland.lua:

local function bench_grid_wallpapers()
  hl.exec_cmd("$HOME/.config/omarchy/hooks/theme-set.d/bench-grid-wallpapers.sh")
end
hl.on("hyprland.start", bench_grid_wallpapers)
hl.on("monitor.added", bench_grid_wallpapers)
hl.on("config.reloaded", bench_grid_wallpapers)
EOF
