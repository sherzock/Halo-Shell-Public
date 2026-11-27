#!/usr/bin/env bash
# settings-backend.sh — backend del panel de configuración (~/.config/quickshell/settings-menu).
# Los ajustes viven en ~/.config/hypr/settings.json (lo escribe el panel); desde aquí se aplican:
#   apply hypr     → genera ~/.config/hypr/settings.lua (lo carga hyprland.lua encima de sus valores)
#                    y lo aplica en vivo: apply_settings() + apply_monitor() (frecuencia)
#   apply idle     → reescribe ~/.config/hypr/hypridle.conf con los tiempos y reinicia hypridle
#   apply night    → vuelve a aplicar la luz nocturna (temperatura) si está encendida
#   info           → JSON con datos del equipo (sistema, CPU, memoria, disco, paquetes)
#   updates        → número de actualizaciones pendientes (checkupdates + AUR con yay)
#   brightness [N] → brillo actual en % (o fijarlo a N %)
#   profile [P]    → perfil de energía actual (o fijarlo: power-saver / balanced / performance)
#   nightlight     → on/off
# 2026-11-14 (más opciones):
#   apply apps     → navegador / archivos / editor por defecto en xdg-mime (los atajos usan hypr/scripts/app.sh)
#   apply power    → lid-inhibit.service si alguna opción de la tapa no es "suspend" (hypr/scripts/lid.sh)
#   apply clip     → reinicia el historial del portapapeles con su límite (hypr/scripts/startup.sh clip)
#   apply weather  → tiempo de nuevo (ciudad / unidades)
# 2026-11-26 (HALO): apply keys → settings.lua again + apply_binds() in Hyprland (keybindings, live, no reload)
#   export         → copia settings.json a ~/Documents/hypr-settings-FECHA.json (imprime la ruta)
#   import         → elige un .json con zenity, lo valida y lo pone como settings.json (y aplica todo)
#   reset-all      → settings.json vacío (todo por defecto) y aplica todo; guarda antes una copia como export
set -uo pipefail
HYPR="$HOME/.config/hypr"
JSON="$HYPR/settings.json"

# JSON → tabla de Lua (claves con guion entre corchetes)
to_lua() {
  jq -r 'def lua: if type == "object" then "{ " + ([to_entries[] | (if (.key | test("^[A-Za-z_][A-Za-z0-9_]*$")) then .key else "[\(.key | tojson)]" end) + " = " + (.value | lua)] | join(", ")) + " }"
                  elif type == "array" then "{ " + (map(lua) | join(", ")) + " }"
                  elif type == "string" then tojson
                  else tostring end;
         "-- Generado por waybar/scripts/settings-backend.sh desde settings.json: no editar a mano\nreturn " + (lua)' "$JSON"
}

apply_hypr() {
  to_lua > "$HYPR/settings.lua.tmp" && mv "$HYPR/settings.lua.tmp" "$HYPR/settings.lua"
  hyprctl eval 'apply_settings()' >/dev/null
  hyprctl eval 'apply_monitor()' >/dev/null
  hyprctl eval 'apply_external()' >/dev/null
}

# Un listener por tiempo; 0 = nunca (no se escribe)
apply_idle() {
  local dim lock off susp onac saver
  # each missing value takes its default (settings.schema.json); an empty settings.json broke this (2026-11-26)
  read -r dim lock off susp onac saver < <(jq -r '(.idle // {}) | "\(.dim // 270) \(.lock // 300) \(.screen_off // 600) \(.suspend // 900) \(.suspend_on_ac // false) \(.screensaver // 120)"' "$JSON")
  {
    cat <<'EOF'
# hypridle — bloqueo por inactividad (no depende del tema)
# Generado por waybar/scripts/settings-backend.sh desde settings.json (panel de configuración, Super+I)
general {
    lock_cmd = ~/.config/quickshell/halo/tools/lock.sh                # loginctl lock-session (HALO lock)
    before_sleep_cmd = loginctl lock-session                          # bloquear antes de suspender
    after_sleep_cmd = hyprctl dispatch 'hl.dsp.dpms({action = "on"})' # encender pantalla al despertar
    inhibit_sleep = 3                                                 # esperar a que hyprlock esté listo antes de suspender
    ignore_dbus_inhibit = true                                        # lo atiende screensaver-filter.py (llega por logind)
}
EOF
    # 2026-11-26: back after ≥ 15 s idle → the lock clears the keys that woke the screen (halo/tools/idle-resume.sh)
    printf '\n# Vuelta tras inactividad: el bloqueo borra las teclas que despertaron la pantalla\nlistener {\n    timeout = 15\n    on-timeout = true\n    on-resume = ~/.config/quickshell/halo/tools/idle-resume.sh\n}\n'
    (( saver > 0 )) && printf '\n# Salvapantallas (HALO): el eclipse sobre el grano (halo/tools/screensaver.sh)\nlistener {\n    timeout = %s\n    on-timeout = ~/.config/quickshell/halo/tools/screensaver.sh start\n    on-resume = ~/.config/quickshell/halo/tools/screensaver.sh stop\n}\n' "$saver"
    (( dim > 0 )) && printf '\n# Atenuar la pantalla como aviso\nlistener {\n    timeout = %s\n    on-timeout = ~/.config/waybar/scripts/brightness.sh dim\n    on-resume = ~/.config/waybar/scripts/brightness.sh restore\n}\n' "$dim"
    (( lock > 0 )) && printf '\n# Bloquear\nlistener {\n    timeout = %s\n    on-timeout = loginctl lock-session\n}\n' "$lock"
    (( off > 0 )) && printf '\n# Apagar pantalla\nlistener {\n    timeout = %s\n    on-timeout = hyprctl dispatch '"'"'hl.dsp.dpms({action = "off"})'"'"'\n    on-resume = hyprctl dispatch '"'"'hl.dsp.dpms({action = "on"})'"'"'\n}\n' "$off"
    if (( susp > 0 )); then
      if [[ "$onac" == true ]]; then
        printf '\n# Suspender\nlistener {\n    timeout = %s\n    on-timeout = systemctl suspend\n}\n' "$susp"
      else
        printf '\n# Suspender, solo con batería (enchufado se queda con la pantalla apagada)\nlistener {\n    timeout = %s\n    on-timeout = ~/.config/hypr/scripts/ac.sh || systemctl suspend\n}\n' "$susp"
      fi
    fi
  } > "$HYPR/hypridle.conf.tmp" && mv "$HYPR/hypridle.conf.tmp" "$HYPR/hypridle.conf"
  systemctl --user restart hypridle.service
}

# .desktop de una orden (su Exec empieza por ella)
desktop_of() {   # primero la que ejecuta solo la orden (thunar, no thunar --bulk-rename)
  local d f re
  for re in "^Exec=(/usr/bin/)?$1( %[a-zA-Z])*\$" "^Exec=(/usr/bin/)?$1( |\$)"; do
    for d in "$HOME/.local/share/applications" /usr/share/applications; do
      for f in "$d"/*.desktop; do
        grep -qE "$re" "$f" 2>/dev/null && { basename "$f"; return; }
      done
    done
  done
}
apply_apps() {   # solo lo elegido en Settings (sin elegir, se queda lo que hubiera en mimeapps.list)
  local b fm ed
  b="$(jq -r '.apps.browser // empty' "$JSON")"; [[ -n "$b" ]] && b="$(desktop_of "$b")"
  [[ -n "$b" ]] && { xdg-settings set default-web-browser "$b" 2>/dev/null
                     xdg-mime default "$b" x-scheme-handler/http x-scheme-handler/https text/html; }
  fm="$(jq -r '.apps.files // empty' "$JSON")"; [[ -n "$fm" ]] && fm="$(desktop_of "$fm")"
  [[ -n "$fm" ]] && xdg-mime default "$fm" inode/directory
  ed="$(jq -r '.apps.editor // empty' "$JSON")"; [[ -n "$ed" ]] && ed="$(desktop_of "$ed")"
  [[ -n "$ed" ]] && xdg-mime default "$ed" text/plain text/markdown application/x-shellscript
  return 0
}
apply_power() {
  if [[ "$(jq -r '[.power.lid_battery // "suspend", .power.lid_ac // "suspend"] | all(. == "suspend")' "$JSON" 2>/dev/null)" == true ]]; then
    systemctl --user stop lid-inhibit.service
  else
    systemctl --user start lid-inhibit.service
  fi
}
apply_all() { apply_hypr; hyprctl eval 'apply_binds()' >/dev/null; apply_idle; apply_apps; apply_power; "$HOME/.config/hypr/scripts/startup.sh" clip; }
export_cfg() {
  local out="$HOME/Documents/hypr-settings-$(date +%Y-%m-%d_%H%M).json"
  mkdir -p "$HOME/Documents"; cp "$JSON" "$out" && echo "$out"
}

info() {
  local mem disk
  read -r -a mem < <(free -b | awk '/^Mem:/{print $2, $3}')
  read -r -a disk < <(df -B1 --output=size,used / | tail -n1)
  jq -cn \
    --arg host "$(uname -n)" \
    --arg os "$(. /etc/os-release; echo "${PRETTY_NAME:-Linux}")" \
    --arg kernel "$(uname -r)" \
    --arg uptime "$(uptime -p | sed 's/^up //')" \
    --arg cpu "$(awk -F': ' '/model name/{print $2; exit}' /proc/cpuinfo | sed 's/([^)]*)//g; s/  */ /g')" \
    --arg gpu "$(lspci 2>/dev/null | sed -n 's/.*\(VGA\|3D\)[^:]*: //p' | sed 's/Corporation //; s/ (rev .*//' | grep -v " Device " | paste -sd '|' -)" \
    --arg hypr "$(hyprctl version -j 2>/dev/null | jq -r '.tag // .version // ""')" \
    --arg pkgs "$(pacman -Qq | wc -l)" \
    --argjson memTotal "${mem[0]:-0}" --argjson memUsed "${mem[1]:-0}" \
    --argjson diskTotal "${disk[0]:-0}" --argjson diskUsed "${disk[1]:-0}" \
    '{host: $host, os: $os, kernel: $kernel, uptime: $uptime, cpu: $cpu, gpu: ($gpu | split("|")),
      hyprland: $hypr, packages: ($pkgs | tonumber),
      mem: {total: $memTotal, used: $memUsed}, disk: {total: $diskTotal, used: $diskUsed}}'
}

updates() {
  local repo aur
  repo="$(checkupdates 2>/dev/null | wc -l)"
  # yay -Qua sale con 1 si no hay nada; con pipefail eso añadía un "0" de más (JSON inválido)
  aur=0; command -v yay >/dev/null && aur="$( { yay -Qua 2>/dev/null || true; } | wc -l)"
  jq -cn --argjson r "$repo" --argjson a "$aur" '{repo: $r, aur: $a}'
}

case "${1:-}" in
  apply)
    case "${2:-}" in
      hypr)  apply_hypr ;;
      idle)  apply_idle ;;
      night) [[ "$("$HOME/.config/waybar/scripts/nightlight.sh" status)" == on ]] && \
               hyprctl hyprsunset temperature "$(jq -r '.display.nightlight_temp // 4000' "$JSON")" >/dev/null
             "$HOME/.config/waybar/scripts/nightlight-auto.sh" >/dev/null 2>&1 ;;
      apps)  apply_apps ;;
      power) apply_power ;;
      clip)  "$HOME/.config/hypr/scripts/startup.sh" clip ;;
      keys)  to_lua > "$HYPR/settings.lua.tmp" && mv "$HYPR/settings.lua.tmp" "$HYPR/settings.lua"
             hyprctl eval 'apply_binds()' >/dev/null ;;
      weather) python3 "$HOME/.config/waybar/scripts/weather-backend.py" --force >/dev/null ;;
      all)   apply_all ;;
      *)     echo "uso: settings-backend.sh apply hypr|idle|night|apps|power|clip|keys|weather|all" >&2; exit 1 ;;
    esac ;;
  export)     export_cfg ;;
  import)     f="$(zenity --file-selection --title="Import settings" --filename="$HOME/Documents/" --file-filter="*.json" 2>/dev/null)" || exit 1
              jq -e 'type == "object"' "$f" >/dev/null 2>&1 || { notify-send -a Settings "Import failed" "Not a settings file"; exit 1; }
              export_cfg >/dev/null; cp "$f" "$JSON"; apply_all
              notify-send -a Settings "Settings imported" "${f/#$HOME/\~} (the previous ones were saved to Documents)" ;;
  reset-all)  export_cfg >/dev/null; echo '{}' > "$JSON"; apply_all
              notify-send -a Settings "Settings reset" "A copy of the old ones was saved to Documents" ;;
  info)       info ;;
  updates)    updates ;;
  brightness) if [[ -n "${2:-}" ]]; then "$HOME/.config/waybar/scripts/brightness.sh" set "$2"; fi
              "$HOME/.config/waybar/scripts/brightness.sh" get ;;
  profile)    if [[ -n "${2:-}" ]]; then powerprofilesctl set "$2"; fi
              powerprofilesctl get ;;
  nightlight) "$HOME/.config/waybar/scripts/nightlight.sh" "${2:-status}" ;;
  *) echo "uso: settings-backend.sh apply hypr|idle|night | info | updates | brightness [N] | profile [P] | nightlight [toggle]" >&2; exit 1 ;;
esac
