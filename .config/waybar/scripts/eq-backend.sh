#!/usr/bin/env bash
# Ecualizador de 10 bandas para todo el sistema (sección "Equalizer" del panel de audio,
# ~/.config/quickshell/audio-menu). Es un filter-chain de PipeWire en modo "smart filter" de
# WirePlumber: se mete solo delante de la salida por defecto, así que cambiar de salida sigue igual.
#   state              → JSON: on, preset, gains[10], bands, presets {nombre: gains}, open
#   on | off | toggle  → arranca/para hypr-eq.service (y lo deja habilitado o no al iniciar sesión)
#   band I DB          → ganancia de la banda I (0-9) en dB, -12..12 (preset pasa a "Custom")
#   preset NOMBRE      → aplica un preset (y enciende el ecualizador)
#   open 0|1           → recuerda si la sección está desplegada en el panel
# Estado en ~/.local/state/hypr-eq/state.json; ~/.config/pipewire/hypr-eq.conf se GENERA desde él
# (así al arrancar el servicio ya tiene las ganancias guardadas). En vivo: pw-cli set-param.
# 2026-11-25 (HALO): "off" ya no para el servicio — al desaparecer el sink del filtro las apps se quedaban sin
# salida y Spotify se pausaba. Off = el filtro sigue, con todas las bandas y el previo a 0 dB (un biquad a 0 dB
# deja pasar la señal tal cual); "on" se guarda en state.json. Y el previo es la MITAD de la mayor subida, no
# toda: con +6 dB en agudos bajaba 6 dB todo lo demás y sonaba a la mitad de fuerte.
# 2026-11-26 (HALO): limitador si está instalado (swh-plugins, fastLookaheadLimiter, LADSPA). Entonces el previo es
# solo 1/4 de la mayor subida y el limitador frena los picos a -0,5 dB (apagado: límite 0 dB, no toca nada).
# Ese plugin es estéreo, así que el grafo pasa a tener las bandas de cada canal explícitas (_l / _r) en vez del
# grafo mono que filter-chain copia por canal. Qué forma tiene el filtro EN MARCHA se mira en sus mapas de
# memoria (¿ha cargado el plugin?); si no coincide con la que toca, se reinicia una vez (la primera vez tras
# instalar el plugin). Si con el limitador no arranca, se apunta en limiter-broken y vuelve al grafo mono.
set -uo pipefail

STATE_DIR="$HOME/.local/state/hypr-eq"
STATE="$STATE_DIR/state.json"
CONF="$HOME/.config/pipewire/hypr-eq.conf"
UNIT="hypr-eq.service"
NODE="hypr_eq_input"

FREQS=(31 63 125 250 500 1000 2000 4000 8000 16000)
BANDS='["31","63","125","250","500","1k","2k","4k","8k","16k"]'
# Ganancias en dB por banda (31 Hz … 16 kHz)
PRESETS='{
  "Flat":         [0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  "Bass Boost":   [7, 6, 5, 3, 1, 0, 0, 0, 0, 0],
  "Bass Cut":     [-6, -5, -4, -2, -1, 0, 0, 0, 0, 0],
  "Treble Boost": [0, 0, 0, 0, 0, 1, 2, 4, 5, 6],
  "Vocal":        [-2, -2, -1, 1, 3, 4, 3, 2, 0, -1],
  "Rock":         [5, 4, 2, -1, -2, -1, 1, 3, 4, 5],
  "Pop":          [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2],
  "Jazz":         [3, 2, 1, 2, -1, -1, 0, 1, 2, 3],
  "Classical":    [4, 3, 2, 1, -1, -1, 0, 2, 3, 4],
  "Electronic":   [5, 4, 1, 0, -2, 1, 0, 1, 4, 5],
  "Loudness":     [6, 4, 1, 0, -1, 0, 0, 1, 4, 5],
  "Podcast":      [-4, -3, -1, 1, 3, 4, 3, 1, -1, -3]
}'

mkdir -p "$STATE_DIR"
[[ -s "$STATE" ]] || echo '{"preset":"Flat","gains":[0,0,0,0,0,0,0,0,0,0],"open":true}' > "$STATE"

running() { systemctl --user is-active --quiet "$UNIT"; }

LIMITER_SO=/usr/lib/ladspa/fast_lookahead_limiter_1913.so
want_limiter() { [[ -r $LIMITER_SO && ! -e $STATE_DIR/limiter-broken ]]; }
# la forma del filtro que está sonando: stereo si ha cargado el limitador, mono si no
running_graph() {
  local pid; pid=$(systemctl --user show -p MainPID --value "$UNIT" 2>/dev/null)
  [[ $pid =~ ^[1-9][0-9]*$ ]] || { echo none; return; }
  grep -q fast_lookahead "/proc/$pid/maps" 2>/dev/null && echo stereo || echo mono
}
wanted_graph() { want_limiter && echo stereo || echo mono; }
is_on() { running && [[ $(jq -r '.on // false' "$STATE") == true ]]; }

# Las ganancias que suenan: las del preset si está encendido, 0 dB si no
EFFECTIVE='(if (.on // false) then .gains else [.gains[] | 0] end)'
# Previo negativo = la mitad de la mayor subida (algo de margen sin hundir el volumen)
# (con limitador, 1/4: el limitador se ocupa de los picos que queden)
preamp() {
  local div=2; want_limiter && div=4
  jq -r "[${EFFECTIVE}[] | select(. > 0)] | (max // 0) / $div | if . == 0 then 0 else -. end" "$STATE"
}
limit_db() { [[ $(jq -r '.on // false' "$STATE") == true ]] && echo -0.5 || echo 0; }

write_conf() {
  local gains i type
  mapfile -t gains < <(jq -r "${EFFECTIVE}[]" "$STATE")
  mkdir -p "${CONF%/*}"
  {
    cat <<'EOF'
# GENERADO por ~/.config/waybar/scripts/eq-backend.sh (no editar: se reescribe al cambiar el ecualizador)
context.properties = { log.level = 0 }
context.spa-libs = {
    audio.convert.* = audioconvert/libspa-audioconvert
    support.*       = support/libspa-support
}
context.modules = [
    { name = libpipewire-module-rt args = { } flags = [ ifexists nofail ] }
    { name = libpipewire-module-protocol-native }
    { name = libpipewire-module-client-node }
    { name = libpipewire-module-adapter }
    { name = libpipewire-module-filter-chain
        args = {
            node.description = "Equalizer"
            media.name       = "Equalizer"
            filter.graph = {
                nodes = [
EOF
    # mono: one chain, copied by filter-chain for each channel. stereo: one chain per channel (_l, _r) into the
    # stereo limiter.
    local sufs=("") n last=$(( ${#FREQS[@]} ))
    want_limiter && sufs=(_l _r)
    for n in "${sufs[@]}"; do
      printf '                    { type = builtin name = preamp%s label = bq_highshelf control = { "Freq" = 0.0 "Q" = 1.0 "Gain" = %s } }\n' "$n" "$(preamp)"
      for i in "${!FREQS[@]}"; do
        type=bq_peaking
        (( i == 0 )) && type=bq_lowshelf
        (( i == ${#FREQS[@]} - 1 )) && type=bq_highshelf
        printf '                    { type = builtin name = eq_band_%d%s label = %s control = { "Freq" = %s.0 "Q" = %s "Gain" = %s } }\n' \
          "$((i + 1))" "$n" "$type" "${FREQS[i]}" "$([[ $type == bq_peaking ]] && echo 1.41 || echo 0.71)" "${gains[i]}"
      done
    done
    want_limiter && printf '                    { type = ladspa name = limiter plugin = "%s" label = fastLookaheadLimiter control = { "Input gain (dB)" = 0 "Limit (dB)" = %s "Release time (s)" = 0.08 } }\n' "$LIMITER_SO" "$(limit_db)"
    echo '                ]'
    echo '                links = ['
    for n in "${sufs[@]}"; do
      printf '                    { output = "preamp%s:Out" input = "eq_band_1%s:In" }\n' "$n" "$n"
      for i in $(seq 1 $(( last - 1 ))); do
        printf '                    { output = "eq_band_%d%s:Out" input = "eq_band_%d%s:In" }\n' "$i" "$n" "$((i + 1))" "$n"
      done
    done
    if want_limiter; then
      printf '                    { output = "eq_band_%d_l:Out" input = "limiter:Input 1" }\n' "$last"
      printf '                    { output = "eq_band_%d_r:Out" input = "limiter:Input 2" }\n' "$last"
      echo '                ]'
      echo '                inputs  = [ "preamp_l:In" "preamp_r:In" ]'
      echo '                outputs = [ "limiter:Output 1" "limiter:Output 2" ]'
    else
      echo '                ]'
    fi
    cat <<'EOF'
            }
            audio.channels = 2
            audio.position = [ FL FR ]
            capture.props = {
                node.name         = "hypr_eq_input"
                media.class       = Audio/Sink
                filter.smart      = true
                filter.smart.name = "hypr-eq"
            }
            playback.props = {
                node.name         = "hypr_eq_output"
                node.passive      = true
                filter.smart      = true
                filter.smart.name = "hypr-eq"
            }
        }
    }
]
EOF
  } > "$CONF.tmp" && mv "$CONF.tmp" "$CONF"
}

# Ganancias al filtro en marcha (si no está encendido, basta con el conf para la próxima vez)
apply_live() {
  running || return 0
  local g sufs=("") n params="" pre
  g=$(running_graph)
  # the filter running has the other shape (the limiter was just installed / removed): restart it once
  if [[ $g != "$(wanted_graph)" ]]; then restart_filter; return; fi
  [[ $g == stereo ]] && sufs=(_l _r)
  pre=$(preamp)
  for n in "${sufs[@]}"; do
    params+=" \"preamp$n:Gain\" $pre "
    params+=$(jq -r --arg n "$n" "[${EFFECTIVE} | to_entries[] | \"\\\"eq_band_\\(.key + 1)\\(\$n):Gain\\\" \\(.value)\"] | join(\" \")" "$STATE")
  done
  [[ $g == stereo ]] && params+=" \"limiter:Limit (dB)\" $(limit_db)"
  pw-cli set-param "$NODE" Props "{ params = [ $params ] }" >/dev/null 2>&1
}

# restart with the conf on disk; if the limiter graph doesn't come up, note it and go back to the plain one
restart_filter() {
  systemctl --user restart "$UNIT"
  sleep 1.5
  if want_limiter && ! running; then
    touch "$STATE_DIR/limiter-broken"
    logger -t eq-backend "the EQ didn't start with the limiter: back to the plain graph (rm $STATE_DIR/limiter-broken to retry)"
    write_conf; systemctl --user restart "$UNIT"
  fi
}

save() { jq "$@" "$STATE" > "$STATE.tmp" && mv "$STATE.tmp" "$STATE"; write_conf; apply_live; }

turn_on() {
  save '.on = true'
  running || systemctl --user enable --now "$UNIT"
}
turn_off() { save '.on = false'; }   # the filter stays, flat: the apps keep their output

cmd="${1:-state}"; shift || true
# Clics/rueda seguidos lanzan varios procesos a la vez: uno tras otro para no perder cambios
[[ "$cmd" == state ]] || { exec 9>"$STATE_DIR/lock"; flock 9; }
case "$cmd" in
  state)
    jq -c --argjson on "$(is_on && echo true || echo false)" --argjson bands "$BANDS" --argjson presets "$PRESETS" \
      '{on: $on, preset, gains, open: (.open // true), bands: $bands, presets: $presets}' "$STATE" ;;
  limiter) echo "installed: $([[ -r $LIMITER_SO ]] && echo yes || echo "no (sudo pacman -S swh-plugins)") · wanted: $(wanted_graph) · running: $(running_graph)" ;;
  on) turn_on ;;
  off) turn_off ;;
  toggle) if is_on; then turn_off; else turn_on; fi ;;
  band)
    [[ "$1" =~ ^[0-9]$ && "$2" =~ ^-?[0-9]+$ ]] || exit 1
    db=$(( $2 > 12 ? 12 : $2 < -12 ? -12 : $2 ))
    save --argjson i "$1" --argjson db "$db" '.gains[$i] = $db | .preset = "Custom"'
    turn_on ;;
  preset)
    jq -e --arg p "$1" 'has($p)' <<<"$PRESETS" >/dev/null || exit 1
    save --arg p "$1" --argjson presets "$PRESETS" '.gains = $presets[$p] | .preset = $p'
    turn_on ;;
  open) save --argjson o "$([[ "$1" == 1 ]] && echo true || echo false)" '.open = $o' ;;
  *) echo "uso: $0 state|limiter|on|off|toggle|band I DB|preset NOMBRE|open 0|1" >&2; exit 1 ;;
esac
