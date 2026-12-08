#!/bin/bash
# Bench Grid: render the cutting-mat wallpapers at every connected monitor's native resolution
# and publish them in ~/.local/state/omarchy/background-variants.json, which the background
# plugin clone (hrq.background) reads to give each screen its own image instead of one image
# cropped to fit. Theme slug arrives in $1 (theme-set hook); with no argument (Hyprland
# monitor/config events) the active theme is read from Omarchy's state.
# Renders are cached per resolution and grid density, and only redone when tools/wallpaper.py changes.
# Grid density (squares per screen height, theme default 30) can be set per machine in
# ~/.config/bench-grid/wallpaper-cells, e.g. `echo 45 > ~/.config/bench-grid/wallpaper-cells`.
set -euo pipefail

theme=${1:-$(cat "$HOME/.local/state/omarchy/current/theme.name" 2>/dev/null || true)}
src="$HOME/.config/omarchy/themes/bench-grid"
state="${XDG_STATE_HOME:-$HOME/.local/state}"
index="$state/omarchy/background-variants.json"
cache="$state/bench-grid/wallpapers"
cells=$(cat "${XDG_CONFIG_HOME:-$HOME/.config}/bench-grid/wallpaper-cells" 2>/dev/null || true)
[[ $cells =~ ^[1-9][0-9]*$ ]] || cells=30

publish() { # atomically replace the index so the shell's file watcher sees one change
  mkdir -p "$(dirname "$index")"
  local tmp; tmp=$(mktemp "$index.XXXXXX")
  cat >"$tmp"; mv -f "$tmp" "$index"
}

mkdir -p "$state"
exec 9>"$state/bench-grid-wallpapers.lock"
flock 9

if [[ $theme != bench-grid || ! -f $src/tools/wallpaper.py ]]; then
  # Another theme: drop Bench Grid's variants so its backgrounds show as shipped.
  if [[ -s $index && $(cat "$index") != "{}" ]]; then echo '{}' | publish; fi
  exit 0
fi

command -v rsvg-convert >/dev/null || { echo "bench-grid-wallpapers: rsvg-convert missing (librsvg)" >&2; exit 1; }
monitors=$(hyprctl monitors -j 2>/dev/null) || exit 0

# Physical pixel size per monitor; a 90°/270° rotation (odd transform) swaps the axes.
mapfile -t sizes < <(jq -r '.[] | if (.transform % 2) == 1 then "\(.height)x\(.width)" else "\(.width)x\(.height)" end' <<<"$monitors" | sort -u)
(( ${#sizes[@]} )) || exit 0

entries=()
for bg in "$src"/backgrounds/*-*.png; do
  name=$(basename "$bg"); variant=${name#*-}; variant=${variant%.png}
  for size in "${sizes[@]}"; do
    out="$cache/${size}-${cells}/$name"
    if [[ ! -s $out || $out -ot $src/tools/wallpaper.py ]]; then
      mkdir -p "$(dirname "$out")"
      svg=$(mktemp --suffix=.svg "$out.XXXXXX")
      if python3 -I "$src/tools/wallpaper.py" "$variant" "${size%x*}" "${size#*x}" "$cells" >"$svg" &&
        rsvg-convert "$svg" -o "$out.tmp"; then
        mv -f "$out.tmp" "$out"
      fi
      rm -f "$svg" "$out.tmp"
    fi
    [[ -s $out ]] || continue
    # Key every path the shell may name for this background: the theme's own file and
    # Omarchy's staged copy of the active theme.
    for key in "$bg" "$state/omarchy/current/theme/backgrounds/$name"; do
      entries+=("$(jq -cn --arg k "$key" --arg s "$size" --arg p "$out" \
        '{($k): {($s): {path: $p, width: ($s|split("x")[0]|tonumber), height: ($s|split("x")[1]|tonumber)}}}')")
    done
  done
done

new=$(printf '%s\n' "${entries[@]}" | jq -s 'reduce .[] as $e ({}; . * $e)')
if [[ -f $index ]] && [[ $(jq -S . "$index" 2>/dev/null) == $(jq -S . <<<"$new") ]]; then exit 0; fi
publish <<<"$new"
