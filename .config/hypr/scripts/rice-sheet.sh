#!/usr/bin/env bash
# rice-sheet.sh [--all-themes] [--only a,b,…] — hoja de contactos de todos los paneles (2026-11-14).
# Abre cada panel, lo captura y monta una hoja por tema en ~/Pictures/rice-sheet/<tema>.png, para
# cazar de un vistazo lo que solo falla en un tema (contraste, bordes, alineación).
#   --all-themes  también dark, light, wall-dark y wall-light (cambia el tema y al final vuelve al de antes)
#   --only LIST   solo esos paneles (p.ej. --only control-menu,battery-menu,hub-wifi)
#   --baseline    guarda estas capturas como referencia (~/Pictures/rice-sheet/baseline/<tema>/)
#   --compare     compara con la referencia: % de píxeles distintos por panel (tolerancia de color 6%),
#                 hoja de diferencias <tema>-diff.png y sale con 1 si alguno pasa del umbral (0.1%: una palabra
#                 distinta en un panel ya son ~0.2%, el ruido entre dos capturas iguales ≤0.04%;
#                 más en los que se mueven solos: ver threshold())
# Con el hub (ui.hub, por defecto) los menús que son pestañas se capturan como hub-<pestaña>.
# Captura en un workspace vacío (97) con el widget de escritorio oculto: los paneles son translúcidos y
# lo que haya detrás (un vídeo, el reloj) contaría como cambio. Al acabar vuelve al workspace de antes.
# Ocupa la pantalla mientras corre (~2 s por panel): no lo lances mientras trabajas.
set -uo pipefail
WS="$HOME/.config/waybar/scripts"
OUT="$HOME/Pictures/rice-sheet"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$OUT"

# nombre:lado — los paneles-cajón (qs-menu.sh); el lanzador y el centro de notificaciones van aparte
PANELS=(control-menu:right wifi-menu:right bt-menu:right audio-menu:right battery-menu:right
        calendar-menu:center music-menu:left power-menu:left privacy-menu:right setups-menu:left
        keys-menu:center sysmon-menu:center)

all=0 only="" mode=sheet
while [[ $# -gt 0 ]]; do
  case "$1" in
    --all-themes) all=1 ;;
    --only) only="${2:-}"; shift ;;
    --baseline) mode=baseline ;;
    --compare) mode=compare ;;
    *) sed -n 2,14p "$0"; exit 2 ;;
  esac
  shift
done
want() { [[ -z $only || ",$only," == *",$1,"* ]]; }

# cut = hueco transparente de arriba de los paneles-cajón (16 px bajo la barra, ver DropPanel.qml)
geom() { hyprctl layers -j | jq -r --arg n "$1" --argjson c "${2:-0}" '[.[].levels[][] | select(.namespace == $n)][0] | select(.) | "\(.x),\(.y + $c) \(.w)x\(.h - $c)"'; }

# Espera a que el panel deje de animarse/crecer (3 lecturas iguales seguidas, máx. ~5 s) y da su geometría
settle() {
  local last="" same=0 g
  for _ in $(seq 1 25); do
    g=$(geom "$@")
    if [[ -n $g && $g == "$last" ]]; then (( ++same >= 2 )) && { sleep 0.2; echo "$g"; return; }; else same=0; fi
    last=$g; sleep 0.2
  done
  echo "$last"
}

# Hub (2026-11-14): pestañas visibles y los menús que van a ellas (como qs-menu.sh)
declare -A HUB_TAB=([calendar-menu]=today [control-menu]=today [wifi-menu]=wifi [bt-menu]=bt
                    [audio-menu]=sound [battery-menu]=battery [privacy-menu]=privacy [sysmon-menu]=system)
S="$HOME/.config/hypr/settings.json"
hub=0
[[ "$(jq -r '.ui.hub' "$S" 2>/dev/null)" != false ]] && systemctl --user is-active -q rice.service && hub=1
mapfile -t HIDDEN < <(jq -r '(.hub.hidden // [])[]' "$S" 2>/dev/null)
hidden() { printf '%s\n' "${HIDDEN[@]}" | grep -qx "$1"; }
in_hub() { local t="${HUB_TAB[$1]:-}"; (( hub )) && [[ -n $t ]] && { [[ $t == today ]] || ! hidden "$t"; }; }

# Umbral de cambio (% de píxeles) por panel: los que se mueven solos (gráficas, reloj, música) más alto
# (medido 2026-11-15 en fondo quieto: estáticos 0–0.07%, hub-system ~5% por las gráficas, wifi/lanzador ~0.13%)
threshold() {
  case "$1" in
    sysmon-menu|hub-system|music-menu) echo 10 ;;        # gráficas de CPU/RAM, lo que suena (carátula, barras)
    hub-today|notifications) echo 2.5 ;;                 # reloj, avisos nuevos
    hub-wifi|launcher) echo 0.5 ;;                       # señal y lista de redes, recientes del lanzador
    *) echo 0.1 ;;
  esac
}

shoot() {   # tema
  local t=$1 shots=()
  local dir="$OUT/$t"; rm -rf "$dir"; mkdir -p "$dir"
  if (( hub )); then
    quickshell ipc -c rice call panel close >/dev/null 2>&1; sleep 0.6   # goto on the open tab would close it
    for tab in today wifi bt sound battery privacy system settings; do
      [[ $tab != today ]] && hidden "$tab" && continue
      want "hub-$tab" || continue
      quickshell ipc -c rice call hub goto "$tab" >/dev/null 2>&1; sleep 0.6
      local g; g=$(settle hub 16)
      [[ -n $g ]] && grim -g "$g" "$dir/hub-$tab.png" && shots+=("$dir/hub-$tab.png")
    done
    quickshell ipc -c rice call panel close >/dev/null 2>&1; sleep 0.8
  fi
  for p in "${PANELS[@]}"; do
    local n=${p%%:*} side=${p##*:}
    want "$n" || continue
    in_hub "$n" && continue
    "$WS/qs-menu.sh" "$n" "$side" >/dev/null 2>&1 &
    sleep 0.8
    local g; g=$(settle "$n" 16)
    [[ -n $g ]] && grim -g "$g" "$dir/$n.png" && shots+=("$dir/$n.png")
    timeout 1 quickshell ipc -c "$n" call panel close >/dev/null 2>&1 || pkill -f "[q]uickshell -n -c $n\$"
    sleep 0.8
  done
  if want launcher; then
    "$HOME/.config/hypr/scripts/launcher.sh" apps; sleep 0.4
    g=$(settle launcher); [[ -n $g ]] && grim -g "$g" "$dir/launcher.png" && shots+=("$dir/launcher.png")
    quickshell ipc -c rice call launcher close; sleep 0.5
  fi
  if want notifications-menu; then
    quickshell ipc -c rice call notif toggleCenter; sleep 0.4
    g=$(settle notifications-menu); [[ -n $g ]] && grim -g "$g" "$dir/notifications.png" && shots+=("$dir/notifications.png")
    quickshell ipc -c rice call notif closeCenter; sleep 0.5
  fi
  [[ ${#shots[@]} -gt 0 ]] || return
  # cada captura con su nombre debajo, en filas de 4, sobre gris neutro (ni claro ni oscuro)
  magick montage -label '%t' "${shots[@]}" -font DejaVu-Sans-Mono -pointsize 18 -fill '#ddd' \
         -background '#3a3a3a' -geometry '+24+24' -tile 4x "$OUT/$t.png" 2>/dev/null \
    || magick montage "${shots[@]}" -background '#3a3a3a' -geometry '+24+24' -tile 4x "$OUT/$t.png"
  echo "$OUT/$t.png"
  case $mode in
    sheet)    return 0 ;;
    baseline) rm -rf "$OUT/baseline/$t"; mkdir -p "$OUT/baseline"; cp -r "$dir" "$OUT/baseline/$t"
              echo "baseline: ${#shots[@]} panels → $OUT/baseline/$t" ;;
    compare)  compare_ "$t" ;;
  esac
}

# Diferencias con la referencia: tabla + hoja con las imágenes de diferencias (rojo = cambiado)
compare_() {
  local t=$1 base="$OUT/baseline/$1" dir="$OUT/$1" diffs=() bad=0
  [[ -d $base ]] || { echo "no baseline for $t (rice sheet --baseline first)"; return 1; }
  mkdir -p "$TMP/diff"
  printf '%-22s %s\n' panel result
  for f in "$dir"/*.png; do
    local n; n=$(basename "$f" .png)
    if [[ ! -f $base/$n.png ]]; then printf '%-22s new\n' "$n"; continue; fi
    local s1 s2 note=""; s1=$(magick identify -format '%wx%h' "$base/$n.png"); s2=$(magick identify -format '%wx%h' "$f")
    # otra anchura = el diseño cambió; otra altura puede ser contenido (más redes, más avisos): se avisa y
    # se compara la parte común de arriba
    if [[ ${s1%x*} != "${s2%x*}" ]]; then printf '%-22s WIDTH %s → %s\n' "$n" "$s1" "$s2"; bad=1; continue; fi
    local a="$base/$n.png" b="$f"
    if [[ $s1 != "$s2" ]]; then
      local h=$(( ${s1#*x} < ${s2#*x} ? ${s1#*x} : ${s2#*x} ))
      magick "$a" -crop "${s1%x*}x$h+0+0" +repage "$TMP/a.png"; magick "$b" -crop "${s1%x*}x$h+0+0" +repage "$TMP/b.png"
      a="$TMP/a.png" b="$TMP/b.png" note="  (height $s1 → $s2, compared the top ${h}px)" s1="${s1%x*}x$h"
    fi
    local px; px=$(magick compare -metric AE -fuzz 6% "$a" "$b" "$TMP/diff/$n.png" 2>&1 >/dev/null | cut -d' ' -f1)
    local pct; pct=$(awk -v a="$px" -v s="$s1" 'BEGIN { split(s, d, "x"); printf "%.2f", 100 * a / (d[1] * d[2]) }')
    local lim; lim=$(threshold "$n")
    if awk -v p="$pct" -v l="$lim" 'BEGIN { exit !(p > l) }'; then
      printf '%-22s CHANGED %s%% (limit %s%%)%s\n' "$n" "$pct" "$lim" "$note"; bad=1; diffs+=("$TMP/diff/$n.png")
    else
      printf '%-22s ok %s%%%s\n' "$n" "$pct" "$note"
    fi
  done
  for f in "$base"/*.png; do want "$(basename "$f" .png)" || continue; [[ -f $dir/$(basename "$f") ]] || { printf '%-22s MISSING\n' "$(basename "$f" .png)"; bad=1; }; done
  if (( ${#diffs[@]} )); then
    magick montage -label '%t' "${diffs[@]}" -pointsize 18 -background '#3a3a3a' -geometry '+24+24' -tile 4x "$OUT/$t-diff.png" 2>/dev/null \
      && echo "diff sheet: $OUT/$t-diff.png"
  fi
  return $bad
}

cur=$(cat "$HOME/.config/hypr/.current_theme" 2>/dev/null || echo dark)
rc=0
ws0=$(hyprctl activeworkspace -j | jq -r '.id')
restore() {
  quickshell ipc -c rice call desktop setHidden false >/dev/null 2>&1
  hyprctl dispatch "hl.dsp.focus({workspace=$ws0})" >/dev/null 2>&1
  rm -rf "$TMP"
}
trap restore EXIT
hyprctl dispatch 'hl.dsp.focus({workspace=97})' >/dev/null 2>&1
quickshell ipc -c rice call desktop setHidden true >/dev/null 2>&1
sleep 0.8
if (( all )); then
  for t in dark light wall-dark wall-light; do
    "$HOME/.config/hypr/scripts/apply-theme.sh" "$t" >/dev/null 2>&1; sleep 3
    shoot "$t" || rc=1
  done
  "$HOME/.config/hypr/scripts/apply-theme.sh" "$cur" >/dev/null 2>&1
else
  shoot "$cur" || rc=1
fi
exit $rc
