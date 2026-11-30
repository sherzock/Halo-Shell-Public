-- Migrated from hyprland.conf: the .conf (hyprlang) format is removed in Hyprland 0.57.
-- Reference: /usr/share/hypr/hyprland.lua (stock example)
--            /usr/share/hypr/stubs/hl.meta.lua (full API / autocomplete)
--            https://wiki.hypr.land/Configuring/Start/
--
-- Única copia para los dos temas: los colores salen de la paleta del tema activo
-- (~/.config/hypr/theme → themes/<tema>/palette, enlace que mueve apply-theme.sh).
-- Sin el enlace (instalación nueva, antes del primer apply-theme.sh) se usa la paleta oscura.
local ok, theme = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/theme/hypr.lua")
if not ok then theme = dofile(os.getenv("HOME") .. "/.config/hypr/themes/dark/palette/hypr.lua") end

------------------
---- XWAYLAND ----
------------------
hl.config({
    xwayland = {
        force_zero_scaling = true,
    },
})

------------------
---- MONITORS ----
------------------
-- Ajustes del panel de configuración (Super+I, ~/.config/quickshell/settings-menu):
-- waybar/scripts/settings-backend.sh genera settings.lua desde settings.json. Sin él, los valores de aquí.
local function user_settings()
    local ok, s = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/settings.lua")
    return ok and type(s) == "table" and s or {}
end

-- Modo juego (Super+G, waybar/scripts/game-mode.sh): mientras exista este fichero, sin animaciones,
-- desenfoque, sombras ni transparencias y la pantalla a 240 Hz aunque vaya con batería.
-- game-mode.sh crea/borra el fichero y recarga el config.
local function game_mode()
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/game-mode")
    if f then f:close() end
    return f ~= nil
end

-- Modo focus (Super+D, waybar/scripts/focus-mode.sh, también el pomodoro): mientras exista el
-- fichero y no sea un descanso del pomodoro, las ventanas sin foco se oscurecen. focus-mode.sh
-- llama a apply_settings() con hyprctl eval (sin reload, que despertaría la NVIDIA).
local function focus_mode()
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/focus-mode")
    if not f then return false end
    local st = f:read("a"); f:close()
    return not st:find('"break":true', 1, true)
end

-- Perfil de la máquina (2026-11-15): hosts/<producto DMI en minúsculas con guiones>.lua o hosts/default.lua.
-- Lo único atado al hardware (la pantalla del portátil) vive ahí, así el mismo config sirve en otro equipo.
local function load_host()
    local dir = os.getenv("HOME") .. "/.config/hypr/hosts/"
    local f = io.open("/sys/class/dmi/id/product_name")
    local product = f and f:read("l") or ""
    if f then f:close() end
    local slug = product:lower():gsub("[^%w]+", "-"):gsub("^-+", ""):gsub("-+$", "")
    for _, name in ipairs({ slug, "default" }) do
        if name ~= "" then
            local ok, h = pcall(dofile, dir .. name .. ".lua")
            if ok and type(h) == "table" then h.file = name; return h end
        end
    end
    return { name = "generic", file = "none" }
end
-- try.sh (2026-11-30): the window is the only "monitor" and gets no host profile; scale 1, because "auto"
-- picked 2 for it and squeezed the bar into ~500 px
host = os.getenv("HALO_TRY") and { name = "try", file = "none" } or load_host()   -- global: hyprctl eval 'print(host.file)' dice qué perfil se cargó

-- Pantalla del portátil (host.internal): hz_ac enchufado, hz_battery con batería (ahorra varios vatios), salvo que el panel de
-- configuración fije una frecuencia. Global para que scripts/power-mode.sh la llame con
-- `hyprctl eval 'apply_monitor()'` al enchufar/desenchufar; aquí se aplica también en cada recarga del config.
function apply_monitor()
    local p = host.internal
    if not p then   -- sin pantalla interna conocida: cada monitor a su modo preferido (apply_external)
        hl.monitor({ output = "", mode = "preferred", position = "auto", scale = os.getenv("HALO_TRY") and 1 or "auto" })
        return
    end
    -- any charger name (scripts/ac.sh, 2026-11-27; was …/AC/online)
    -- the charger's file, any name (scripts/ac.sh path, 2026-11-27; was …/AC/online). io.popen, not
    -- os.execute: inside Hyprland the latter gives nil. No charger (a desktop) = on AC.
    local pp = io.popen(os.getenv("HOME") .. "/.config/hypr/scripts/ac.sh path")
    local acfile = pp and pp:read("l") or ""
    if pp then pp:close() end
    local f = acfile ~= "" and io.open(acfile) or nil
    local on_ac = not f or f:read("l") ~= "0"
    if f then f:close() end
    local refresh = tostring((user_settings().display or {}).refresh or "auto")
    if refresh == "auto" then refresh = tostring(on_ac and p.hz_ac or p.hz_battery) end
    if game_mode() then refresh = tostring(p.hz_ac) end
    hl.monitor({
        output   = p.output,
        mode     = p.mode .. "@" .. refresh,
        position = "0x0",
        scale    = p.scale,
    })
end
apply_monitor()

-- Cualquier otro monitor (HDMI, USB-C...): resolución preferida. settings.json → display.external:
--   "extend" (por defecto): a la derecha del portátil, con los workspaces 6-10 (Super+6..0) en él
--   "mirror": copia del portátil (proyectores, presentaciones)
-- Se reaplica al enchufar/desenchufar (monitor.added / monitor.removed) y desde Ajustes → Display.
-- Global para poder llamarla con `hyprctl eval 'apply_external()'`.
function apply_external()
    local main = host.internal and host.internal.output
    if not main then return end   -- sin portátil: no hay "externo", apply_monitor ya los puso todos
    local mode = tostring((user_settings().display or {}).external or "extend")
    local ext = {}
    for _, m in ipairs(hl.get_monitors() or {}) do
        if m.name ~= main then ext[#ext + 1] = m.name end
    end
    hl.monitor({ output = "", mode = "preferred", position = "auto-right", scale = "auto",
                 mirror = mode == "mirror" and main or nil })
    for i = 6, 10 do
        hl.workspace_rule({ workspace = tostring(i), monitor = (mode == "extend" and ext[1]) or main })
    end
end
apply_external()
hl.on("monitor.added", function()
    apply_external()
    hl.exec_cmd("~/.config/hypr/scripts/sound.sh open")
end)
hl.on("monitor.removed", function() apply_external() end)

-- Saltar a otro monitor / llevar la ventana: al workspace activo del siguiente monitor
local function next_monitor_ws()
    local mons = hl.get_monitors() or {}
    if #mons < 2 then return nil end
    for i, m in ipairs(mons) do
        if m.focused then
            local n = mons[i % #mons + 1]
            return n.active_workspace and n.active_workspace.id or nil
        end
    end
end

---------------------
---- MY PROGRAMS ----
---------------------
-- Apps por defecto (2026-11-14): las elige Settings → Apps (settings.json apps.*); scripts/app.sh las lanza
local terminal    = "~/.config/hypr/scripts/app.sh terminal"
local fileManager = "~/.config/hypr/scripts/app.sh files"
local menu        = "~/.config/hypr/scripts/launcher.sh"   -- Quickshell (launcher part of halo.service); rofi ya no se usa

-------------------
---- AUTOSTART ----
-------------------
hl.on("hyprland.start", function()
    -- try.sh (2026-11-30): HALO in a window, from a downloaded repo, with its own home. Only the shell (run
    -- directly: halo.service and every other unit belong to the user's real session) and the wallpaper; no
    -- idle/lock, privacy watchers, power or fan changes, no session restore.
    if os.getenv("HALO_TRY") then
        hl.exec_cmd("~/.config/quickshell/halo/tools/qs-run.sh")
        hl.exec_cmd("awww-daemon")
        hl.exec_cmd("~/.config/hypr/scripts/wallpaper.sh restore")
        return
    end
    -- La barra (Quickshell, ~/.config/quickshell/bar), hypridle y los scripts de energía van como
    -- servicios de usuario: systemd los reinicia si se caen (~/.config/systemd/user y /usr/lib/systemd/user)
    -- Sesión: lo guardado en la anterior pasa a "previous" (la bienvenida ofrece restaurarlo) y se vuelve
    -- a guardar cada 2 min (scripts/session.py, session-save.timer)
    hl.exec_cmd("sh -c '~/.config/hypr/scripts/session.py rotate; systemctl --user start session-save.timer'")
    -- halo.service (2026-11-25, cut-over; was rice.service): the HALO shell, every always-on part in one
    -- Quickshell process (~/.config/quickshell/halo). rice.service stays installed as the rescue fallback.
    hl.exec_cmd("systemctl --user start halo.service hypridle.service screensaver-filter.service battery-alert.service power-mode.service")
    -- Paneles residentes sueltos (waybar/scripts/qs-residents.sh): solo los que el hub no cubre
    hl.exec_cmd("sh -c 'sleep 6; ~/.config/waybar/scripts/qs-residents.sh sync'")
    hl.exec_cmd("awww-daemon")
    hl.exec_cmd("~/.config/hypr/scripts/wallpaper.sh restore")
    hl.exec_cmd("systemctl --user start hyprpolkitagent")
    -- Privacidad: quién usa micro/cámara/pantalla y portapapeles con contraseñas. Super+O = menú de privacidad
    hl.exec_cmd("systemctl --user start privacy-watch.service clip-guard.service usb-watch.service privacy-blocklist.timer nightlight-auto.timer")
    -- historial del portapapeles (Super+Shift+V): lo arranca scripts/startup.sh con su límite (Settings → Apps)
    hl.exec_cmd("~/.config/hypr/scripts/sound.sh startup")   -- campanilla Y2K al entrar
    -- USB drives mount by themselves: scripts/usb-watch.py (usb-watch.service), not udiskie since 2026-11-27
    -- luz nocturna y brillo (los dos con hyprsunset) con el estado guardado
    hl.exec_cmd("sh -c '~/.config/waybar/scripts/nightlight.sh apply; ~/.config/waybar/scripts/brightness.sh apply'")
    -- Tras restaurar el sistema (arch-restore/install.sh): aplica el tema una vez y se borra
    hl.exec_cmd("sh -c '[ -x ~/.config/hypr/first-login.sh ] && ~/.config/hypr/first-login.sh'")
    -- Bienvenida (~/.config/quickshell/welcome-menu) y restaurar la sesión anterior, según Settings → Apps →
    -- Startup (scripts/startup.sh); también el portapapeles con su límite y la zona horaria automática
    hl.exec_cmd("~/.config/hypr/scripts/startup.sh")
    hl.exec_cmd("~/.config/waybar/scripts/settings-backend.sh apply power")   -- tapa (lid-inhibit si hace falta)
end)

-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------
hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
-- ssh-agent.socket (systemd user): passphrase once per session (terminals, repo viewer). Also in environment.d.
-- ssh-agent's socket (2026-11-27: only when the ssh-agent.socket unit is enabled — otherwise this would point
-- elsewhere's SSH_AUTH_SOCK, e.g. GNOME Keyring's, at a socket that doesn't exist)
do
    local home = os.getenv("HOME")
    for _, d in ipairs({ home .. "/.config/systemd/user/sockets.target.wants/", "/etc/systemd/user/sockets.target.wants/" }) do
        local f = io.open(d .. "ssh-agent.socket")
        if f then
            f:close()
            hl.env("SSH_AUTH_SOCK", (os.getenv("XDG_RUNTIME_DIR") or "/run/user/1000") .. "/ssh-agent.socket")
            break
        end
    end
end

-----------------------
---- LOOK AND FEEL ----
-----------------------
hl.config({
    general = {
        gaps_in  = 4,
        gaps_out = 16,

        border_size = 1,

        col = {
            active_border   = theme.border_active,
            inactive_border = theme.border_inactive,
        },

        resize_on_border = false,
        allow_tearing    = false,

        layout = "dwindle",
    },

    decoration = {
        rounding       = 0,
        rounding_power = 2,

        -- Ventanas translúcidas (kitty, vídeo y pantalla completa: ver reglas abajo)
        active_opacity     = 0.85,
        inactive_opacity   = 0.75,
        fullscreen_opacity = 1.0,

        shadow = {
            enabled      = false,
            range        = 4,
            render_power = 3,
            color        = 0xee1a1a1a,
        },

        blur = {
            enabled    = true,
            size       = 8,
            passes     = 3,
            noise      = 0.015,
            contrast   = 0.9,
            brightness = theme.blur_brightness,
            vibrancy   = 0.1696,
            popups     = true,
            xray       = false,
        },
    },

    animations = {
        enabled = true,
    },
})

-- Curves
hl.curve("easeOutQuint",   { type = "bezier", points = { {0.23, 1},    {0.32, 1}   } })
hl.curve("easeOutExpo",    { type = "bezier", points = { {0.16, 1},    {0.3, 1}    } })
hl.curve("easeInOutCubic", { type = "bezier", points = { {0.65, 0.05}, {0.36, 1}   } })
hl.curve("md3_decel",      { type = "bezier", points = { {0.05, 0.7},  {0.1, 1}    } })
hl.curve("overshot",       { type = "bezier", points = { {0.05, 0.9},  {0.1, 1.08} } })
hl.curve("linear",         { type = "bezier", points = { {0, 0},       {1, 1}      } })
hl.curve("almostLinear",   { type = "bezier", points = { {0.5, 0.5},   {0.75, 1}   } })
hl.curve("quick",          { type = "bezier", points = { {0.15, 0},    {0.1, 1}    } })
-- Inversas en el tiempo de easeOutExpo y almostLinear: la salida es la entrada al revés
hl.curve("easeInExpo",     { type = "bezier", points = { {0.7, 0},     {0.84, 0}   } })
hl.curve("almostLinearRev",{ type = "bezier", points = { {0.25, 0},    {0.5, 0.5}  } })
-- HALO's motion (docs/DESIGN.md, 2026-11-25): entrances cubic-bezier(.2,.8,.2,1); a soft settle for things that
-- land (windows opening, tiles moving) — a hair of overshoot, far less than the island's; exits accelerate
-- away (ease-in) instead of braking at the end, so closing never feels like it lingers
hl.curve("haloEnter",      { type = "bezier", points = { {0.2, 0.8},   {0.2, 1}    } })
hl.curve("haloSettle",     { type = "bezier", points = { {0.22, 1},    {0.36, 1.04} } })
hl.curve("haloExit",       { type = "bezier", points = { {0.55, 0},    {0.85, 0.35} } })
hl.curve("haloSwap",       { type = "bezier", points = { {0.3, 0.9},   {0.25, 1}   } })

-- Animations
-- Ritmo común con Quickshell (common/Theme.qml m*/e*): speed = ms / 100 → 1.6 rápido · 3.2 entrar/salir ·
-- 4.8 mover · 5.6 cajón; los desplazamientos con easeOutQuint (= Easing.OutQuint).
hl.animation({ leaf = "global",           enabled = true, speed = 10,  bezier = "default" })
hl.animation({ leaf = "border",           enabled = true, speed = 6,   bezier = "easeOutQuint" })
-- Ventanas con el mismo criterio que los menús: entran/se mueven con easeOutExpo (como
-- workspaces y menús, sin rebote) y se cierran rápido (~200 ms) encogiéndose mientras se funden
hl.animation({ leaf = "windows",          enabled = true, speed = 4.8, bezier = "easeOutQuint" })
hl.animation({ leaf = "windowsIn",        enabled = true, speed = 4.8, bezier = "easeOutQuint",  style = "popin 90%" })
hl.animation({ leaf = "windowsOut",       enabled = true, speed = 2.4, bezier = "easeOutQuint", style = "popin 90%" })
hl.animation({ leaf = "windowsMove",      enabled = true, speed = 4.8, bezier = "easeOutQuint" })
hl.animation({ leaf = "fadeIn",           enabled = true, speed = 3.2, bezier = "md3_decel" })
hl.animation({ leaf = "fadeOut",          enabled = true, speed = 1.6, bezier = "quick" })
hl.animation({ leaf = "fade",             enabled = true, speed = 3.2, bezier = "quick" })
hl.animation({ leaf = "layers",           enabled = true, speed = 3.2, bezier = "easeOutQuint" })
-- Capas con la misma curva/velocidad que los workspaces. Los menús (y la barra, las notificaciones)
-- entran deslizando desde arriba; las capas que no deben deslizar tienen su layer rule
-- (anim-popin, anim-fade). Una layer rule fija el estilo de entrada Y de salida, por eso
-- los menús no la usan: así pueden cerrarse con otro estilo que el de entrada.
-- 2026-11-12: los paneles-cajón (DropPanel, música) se animan solos saliendo de debajo de la barra
-- (layer rule anim-drop = solo fundido); el resto de capas aparece en su sitio con un leve zoom,
-- más lento, sin deslizar (deslizando desde arriba atravesaban la barra translúcida)
hl.animation({ leaf = "layersIn",         enabled = true, speed = 5.6, bezier = "easeOutQuint",  style = "popin 94%" })
-- Al cerrar: corto (~200 ms) y con curva que arranca rápido, para que se note al instante.
-- Se encoge en su sitio mientras se funde (no sube: Hyprland dibuja las capas que se
-- cierran por encima de todo y pasaría sobre la barra)
hl.animation({ leaf = "layersOut",        enabled = true, speed = 3.2, bezier = "easeOutQuint", style = "popin 96%" })
hl.animation({ leaf = "fadeLayersIn",     enabled = true, speed = 5.6, bezier = "almostLinear" })  -- fundido más visible que el deslizamiento
hl.animation({ leaf = "fadeLayersOut",    enabled = true, speed = 1.6, bezier = "quick" })
hl.animation({ leaf = "workspaces",       enabled = true, speed = 4.8, bezier = "easeOutQuint",  style = "slidefade 15%" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4.8, bezier = "easeOutQuint",  style = "slidefadevert 20%" })
hl.animation({ leaf = "zoomFactor",       enabled = true, speed = 7,   bezier = "quick" })

hl.config({
    dwindle = {
        preserve_split = true,
    },
    master = {
        new_status = "master",
    },
    misc = {
        force_default_wallpaper = -1,
        disable_hyprland_logo   = false,
        -- a lock client that dies while locked can be replaced (lock.sh falls back to hyprlock)
        allow_session_lock_restore = true,
    },
})

---------------
---- INPUT ----
---------------
-- keyboard layout (2026-11-26, for people installing HALO): the system's, as `localectl set-x11-keymap` wrote
-- it, else "us"; Settings → Input → Layout (hypr.input.kb_layout) overrides it, empty = this one again.
local function system_layout()
    local f = io.open("/etc/X11/xorg.conf.d/00-keyboard.conf")
    if not f then return "us" end
    local txt = f:read("a"); f:close()
    return txt:match('"XkbLayout"%s+"([^"]+)"') or "us"
end

hl.config({
    input = {
        kb_layout  = system_layout(),
        kb_variant = "",
        kb_model   = "",
        kb_options = "",
        kb_rules   = "",

        follow_mouse  = 1,
        scroll_factor = 1.5,
        sensitivity   = 0,

        touchpad = {
            natural_scroll = false,
        },
    },
})

-- Gesto de workspaces (2026-11-14): lo fija apply_settings() según Settings → Input → Touchpad gestures
-- (settings.json gestures.swipe / gestures.fingers; el sentido va en hypr.gestures.workspace_swipe_invert)
local gesture_fingers = nil
function apply_gestures(s)
    local g = type(s.gestures) == "table" and s.gestures or {}
    local want = g.swipe ~= false and (tonumber(g.fingers) or 3) or nil
    if gesture_fingers == want then return end
    if gesture_fingers then pcall(hl.gesture, { fingers = gesture_fingers, direction = "horizontal", action = "unset" }) end
    if want then hl.gesture({ fingers = want, direction = "horizontal", action = "workspace" }) end
    gesture_fingers = want
end

hl.device({
    name        = "epic-mouse-v1",
    sensitivity = -0.5,
})

-- Lo del panel de configuración (huecos, bordes, opacidad, desenfoque, animaciones, teclado,
-- ratón, touchpad) va encima de lo anterior. Global: el panel la llama en vivo con
-- `hyprctl eval 'apply_settings()'` tras regenerar settings.lua.
-- Reducir movimiento (Settings → Display, settings.json ui.reduce_motion, 2026-11-15): las ventanas y capas
-- aparecen a su tamaño (popin 100% = solo el fundido), los workspaces funden en vez de deslizar y mover
-- ventanas es instantáneo. Siempre se fija, así al apagarlo vuelve lo de arriba.
local function apply_motion(s)
    local r = type(s.ui) == "table" and s.ui.reduce_motion == true
    -- HALO (2026-11-25): windows pop in from 86 % with a soft settle (.42 s) and fall back to 94 % while
    -- fading out, accelerating away (.24 s); tiles glide to their new place; workspaces slide a short
    -- way and cross-fade (the new one arrives with the entrance curve, the old one leaves faster); the
    -- special workspace drops in from above. Reduce motion: fades only, nothing moves.
    hl.animation({ leaf = "windowsIn",  enabled = true, speed = 4.2, bezier = "haloSettle", style = r and "popin 100%" or "popin 86%" })
    hl.animation({ leaf = "fadeIn",     enabled = true, speed = 3.0, bezier = "haloEnter" })
    hl.animation({ leaf = "windowsOut", enabled = true, speed = 2.4, bezier = "haloExit", style = r and "popin 100%" or "popin 94%" })
    hl.animation({ leaf = "fadeOut",    enabled = true, speed = 2.4, bezier = "haloExit" })
    hl.animation({ leaf = "windowsMove", enabled = not r, speed = 4.4, bezier = "haloSettle" })
    hl.animation({ leaf = "fadeSwitch", enabled = true, speed = 3.0, bezier = "haloEnter" })
    hl.animation({ leaf = "layersIn",   enabled = true, speed = 5.6, bezier = "easeOutQuint", style = r and "fade" or "popin 94%" })
    hl.animation({ leaf = "layersOut",  enabled = true, speed = 3.2, bezier = "easeOutQuint", style = r and "fade" or "popin 96%" })
    hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 5.0, bezier = "haloSwap", style = r and "fade" or "slidefade 12%" })
    hl.animation({ leaf = "workspacesOut", enabled = true, speed = 4.0, bezier = "haloSwap", style = r and "fade" or "slidefade 12%" })
    hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 4.6, bezier = "haloEnter", style = r and "fade" or "slidefadevert 16%" })
end

function apply_settings()
    local s = user_settings()
    if type(s.hypr) == "table" then
        -- an empty layout means "the system's" (see system_layout), not Hyprland's empty default
        local inp = type(s.hypr.input) == "table" and s.hypr.input or nil
        local empty = inp and inp.kb_layout == ""
        if empty then inp.kb_layout = system_layout() end
        hl.config(s.hypr)
    end
    apply_motion(s)
    apply_gestures(s)
    -- lite mode (Settings → Display → Look, ui.lite, 2026-11-26): no blur, no shadows (the shell also stops
    -- cava and its decorative motion). Always set, so turning it off brings back the user's own values.
    local lite = type(s.ui) == "table" and s.ui.lite == true
    local deco = type(s.hypr) == "table" and type(s.hypr.decoration) == "table" and s.hypr.decoration or {}
    local function on(t) return type(t) == "table" and t.enabled ~= nil and t.enabled or nil end
    local blur_on, shadow_on = on(deco.blur), on(deco.shadow)
    if blur_on == nil then blur_on = true end
    if shadow_on == nil then shadow_on = false end
    hl.config({ decoration = { blur = { enabled = blur_on and not lite }, shadow = { enabled = shadow_on and not lite } } })
    -- siempre se fija (no solo al activarlo): así al salir del modo focus vuelve a false
    hl.config({ decoration = { dim_inactive = focus_mode(), dim_strength = 0.45 } })
    if game_mode() then
        hl.config({
            animations = { enabled = false },
            -- tearing solo para las ventanas con la regla "game-tearing" (immediate): menos latencia
            general    = { allow_tearing = true },
            decoration = { active_opacity = 1.0, inactive_opacity = 1.0,
                           blur = { enabled = false }, shadow = { enabled = false } },
        })
    end
end
apply_settings()

---------------------
---- KEYBINDINGS ----
---------------------
-- Editable keybindings (2026-11-26, Settings → Keys). Every bind below goes through bind(), which only
-- records it; apply_binds() binds them all and can re-run live (`hyprctl eval 'apply_binds()'`, no reload,
-- which would wake the NVIDIA GPU). settings.json:
--   keys.mod   = "SUPER" | "ALT"                    the main modifier, "$MOD" below
--   keys.binds = { "Apps: Terminal": "SUPER + RETURN", "Tools: Color picker": "none" }
-- Only a bind whose description is unique can be changed on its own (arrows, workspace numbers… follow
-- keys.mod). Keys that Hyprland refuses fall back to the defaults, so a bad value never leaves a hole.
-- Not in the list, so never changed or removed: the two emergency binds (fixed SUPER + CTRL + ALT + L / R).
-- apply_binds() also writes $XDG_RUNTIME_DIR/halo-binds.json (description, default keys, current keys,
-- editable) for the Settings panel; the keys menu (Super+H) reads `hyprctl binds`, so it shows the change.
local mainMod = "$MOD"
local bind_list, bind_live = {}, {}
local FIXED = { ["Privacy: Panic (mute mic, unplug camera, wipe clipboard, lock)"] = true }
local function bind(keys, action, opts)
    bind_list[#bind_list + 1] = { keys = keys, action = action, opts = opts or {} }
end
local function json_str(v) return '"' .. tostring(v):gsub('[%c"\\]', function(c) return string.format("\\u%04x", c:byte()) end) .. '"' end
function apply_binds()
    local s = user_settings()
    local k = type(s.keys) == "table" and s.keys or {}
    local mod = k.mod == "ALT" and "ALT" or "SUPER"
    local over = type(k.binds) == "table" and k.binds or {}
    local count = {}
    for _, b in ipairs(bind_list) do
        local d = b.opts.desc
        if d then count[d] = (count[d] or 0) + 1 end
    end
    for _, h in ipairs(bind_live) do pcall(function() h:remove() end) end
    bind_live = {}
    local out = {}
    for _, b in ipairs(bind_list) do
        local d = b.opts.desc
        local default = b.keys:gsub("%$MOD", mod)
        local editable = d ~= nil and count[d] == 1 and not FIXED[d]
        local o = editable and over[d] or nil
        local cur = default
        if o == "none" then
            cur = "none"
        else
            local h
            if type(o) == "string" and o ~= "" then
                cur = o:gsub("%$MOD", mod)
                h = hl.bind(cur, b.action, b.opts)
            end
            if not h then cur = default; h = hl.bind(default, b.action, b.opts) end
            if h then bind_live[#bind_live + 1] = h end
        end
        if d then
            out[#out + 1] = "{" .. '"desc":' .. json_str(d) .. ',"default":' .. json_str(default) .. ',"keys":' .. json_str(cur)
                         .. ',"editable":' .. tostring(editable) .. "}"
        end
    end
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/halo-binds.json", "w")
    if f then f:write('{"mod":' .. json_str(mod) .. ',"binds":[' .. table.concat(out, ",") .. "]}\n"); f:close() end
end


bind(mainMod .. " + Q", hl.dsp.exec_cmd(terminal), { desc = "Apps: Terminal" })
bind(mainMod .. " + C", hl.dsp.window.close(), { desc = "Windows: Close" })
-- Super+M abre el menú de apagado (cerrar sesión con confirmación); salir directo con Shift
bind(mainMod .. " + M", hl.dsp.exec_cmd("~/.config/waybar/scripts/power-menu.sh"), { desc = "System: Power menu" })
bind(mainMod .. " + SHIFT + M", hl.dsp.exit(), { desc = "System: Log out (no confirmation)" })
bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager), { desc = "Apps: File manager" })
bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }), { desc = "Windows: Toggle floating" })
bind(mainMod .. " + SPACE", hl.dsp.exec_cmd(menu), { desc = "Apps: Launcher" })
bind(mainMod .. " + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/app.sh browser"), { desc = "Apps: Browser" })
bind(mainMod .. " + U", hl.dsp.exec_cmd("~/.config/waybar/scripts/setups-menu.sh"), { desc = "Apps: Setups (code, gaming, study, chill)" })
bind(mainMod .. " + F", hl.dsp.window.fullscreen(), { desc = "Windows: Fullscreen" })
bind(mainMod .. " + B", hl.dsp.exec_cmd("hyprpicker -a"), { desc = "Tools: Color picker" })
-- Historial del portapapeles (cliphist, en el lanzador de Quickshell)
bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("~/.config/hypr/scripts/launcher.sh clip"), { desc = "Tools: Clipboard history" })
bind(mainMod .. " + L", hl.dsp.exec_cmd("~/.config/quickshell/halo/tools/lock.sh"), { desc = "System: Lock screen" })
-- emergency (2026-11-17): if the lock screen stops taking keys, swap it for hyprlock. SIGKILL never unlocks
-- (ext-session-lock stays locked; allow_session_lock_restore lets hyprlock take over, lock.sh starts it).
-- HALO lock since 2026-11-25 (halo/lock/shell.qml); the old one's pattern stays for the fallback shell
hl.bind("SUPER + CTRL + ALT + L", hl.dsp.exec_cmd("pkill -KILL -f 'quickshell -n -(p .*/halo/lock/shell.qml|c lock$)'"), { locked = true, desc = "System: Lock screen not responding → hyprlock" })
-- emergency (2026-11-16, HALO since 2026-11-25): restarts the shell even after systemd gave up on a crash
-- loop; if it still won't stay up, the rescue screen (halo/rescue) offers safe mode or the old shell.
hl.bind("SUPER + CTRL + ALT + R", hl.dsp.exec_cmd("~/.config/quickshell/halo/tools/halo.sh rescue"), { desc = "System: Restart the shell (rescue)" })
-- Caps Lock (2026-11-26): a flash in the bar's island. Non-consuming, so Caps Lock still works as itself;
-- not in the Keys list (a fixed helper, not a shortcut).
-- 2026-11-28: the plain Caps_Lock bind never fired on a real press — Caps Lock itself is the CAPS modifier, so the
-- press arrives with CAPS in the mask (and its keysym can differ by layout). Bound by keysym and by keycode (66),
-- with and without CAPS; the bar debounces (capsDelay), so a press that matches twice still flashes once.
for _, k in ipairs({ "Caps_Lock", "CAPS + Caps_Lock", "code:66", "CAPS + code:66" }) do
    hl.bind(k, hl.dsp.exec_cmd("quickshell ipc -c halo call bar caps"), { non_consuming = true })
end
-- Capturas (HALO, 2026-11-25): halo/capture frame + popup; por defecto solo copia al portapapeles
bind(mainMod .. " + S", hl.dsp.exec_cmd(
    "sh -lc '~/.config/quickshell/halo/tools/screenshot.sh'"
), { desc = "Tools: Screenshot (copies it)" })

-- Focus with mainMod + arrows
bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }),  { desc = "Windows: Focus" })
bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }), { desc = "Windows: Focus" })
bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }),    { desc = "Windows: Focus" })
bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }),  { desc = "Windows: Focus" })

-- Mover ventana con mainMod + SHIFT + flechas, redimensionar con mainMod + CTRL + flechas
-- Lista ordenada (no pairs): así salen ← → ↑ ↓ en ese orden en la chuleta de atajos (Super+H)
local dirs = { { "left", -40, 0 }, { "right", 40, 0 }, { "up", 0, -40 }, { "down", 0, 40 } }
for _, d in ipairs(dirs) do
    local dir = d[1]
    bind(mainMod .. " + SHIFT + " .. dir, hl.dsp.window.move({ direction = dir }), { desc = "Windows: Move" })
    bind(mainMod .. " + CTRL + " .. dir,  hl.dsp.window.resize({ x = d[2], y = d[3], relative = true }), { repeating = true, desc = "Windows: Resize" })
end

-- Dwindle: pseudotile y girar la división
bind(mainMod .. " + P", hl.dsp.window.pseudo(), { desc = "Windows: Pseudotile" })
bind(mainMod .. " + J", hl.dsp.layout("togglesplit"), { desc = "Windows: Rotate split" })

-- Workspaces 1-10 (0 = 10). Con CTRL la ventana se va sin seguirla
for i = 1, 10 do
    local key = i % 10
    bind(mainMod .. " + " .. key,          hl.dsp.focus({ workspace = i }),                           { desc = "Workspaces: Go to workspace" })
    bind(mainMod .. " + SHIFT + " .. key,  hl.dsp.window.move({ workspace = i }),                     { desc = "Workspaces: Move window and follow" })
    bind(mainMod .. " + CTRL + " .. key,   hl.dsp.window.move({ workspace = i, follow = false }),     { desc = "Workspaces: Move window and stay" })
end

-- Varios monitores: Super+. = ir al siguiente, Super+Shift+. = llevar la ventana (sin nada que hacer con uno)
bind(mainMod .. " + period", function()
    local ws = next_monitor_ws(); if ws then hl.dispatch(hl.dsp.focus({ workspace = ws })) end
end, { desc = "Monitors: Focus next monitor" })
bind(mainMod .. " + SHIFT + period", function()
    local ws = next_monitor_ws(); if ws then hl.dispatch(hl.dsp.window.move({ workspace = ws })) end
end, { desc = "Monitors: Move window to next monitor" })

-- Scratchpad: Super+X lo muestra/oculta, Super+Shift+S manda la ventana allí
bind(mainMod .. " + X",         hl.dsp.workspace.toggle_special("magic"),            { desc = "Workspaces: Show/hide scratchpad" })
bind(mainMod .. " + SHIFT + S", hl.dsp.window.move({ workspace = "special:magic" }), { desc = "Workspaces: Send window to scratchpad" })

bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }), { desc = "Workspaces: Next / previous" })
bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }), { desc = "Workspaces: Next / previous" })

bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true, desc = "Windows: Drag" })
bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true, desc = "Windows: Resize with the mouse" })

-- Media / brightness keys
bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true, desc = "Media: Volume up / down" })
bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true, desc = "Media: Volume up / down" })
bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true, desc = "Media: Mute" })
bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true, desc = "Media: Mute microphone" })
-- Brillo por software (gamma de hyprsunset, ver brightness.sh: la retroiluminación del OMEN no responde)
-- El OSD (quickshell/osd) ve solo los cambios de volumen; el de brillo se le pide por IPC
local brightness = "~/.config/waybar/scripts/brightness.sh"
local osd_brightness = " && quickshell ipc -c halo call osd brightness"
bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd(brightness .. " up 5" .. osd_brightness),   { locked = true, repeating = true, desc = "Media: Brightness up / down" })
bind("XF86MonBrightnessDown",hl.dsp.exec_cmd(brightness .. " down 5" .. osd_brightness), { locked = true, repeating = true, desc = "Media: Brightness up / down" })

-- Tapa (2026-11-14): solo actúa si Settings → Power → Lid no es "suspend" (lid-inhibit.service; ver scripts/lid.sh)
bind("switch:on:Lid Switch",  hl.dsp.exec_cmd("~/.config/hypr/scripts/lid.sh close"), { locked = true })
bind("switch:off:Lid Switch", hl.dsp.exec_cmd("~/.config/hypr/scripts/lid.sh open"),  { locked = true })
bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true, desc = "Media: Next / previous track" })
bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, desc = "Media: Play / pause" })
bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, desc = "Media: Play / pause" })
bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true, desc = "Media: Next / previous track" })

-- Centro de temas y fondos (quickshell theme-center): claro/oscuro + fondos
bind("SUPER + SHIFT + T", hl.dsp.exec_cmd("~/.config/hypr/scripts/theme-center.sh"), { desc = "System: Themes and wallpapers" })
-- Panel de configuración del sistema (pantalla, ventanas, entrada, energía, notificaciones, barra)
bind(mainMod .. " + I", hl.dsp.exec_cmd("~/.config/waybar/scripts/settings-menu.sh"), { desc = "System: Settings" })
bind(mainMod .. " + K", hl.dsp.exec_cmd("~/.config/quickshell/halo/tools/repo.sh"), { desc = "Tools: Repo viewer (repo of the focused terminal)" })
-- Centro de control: interruptores, volumen, brillo, música y batería en un panel (quickshell/control-menu)
bind(mainMod .. " + N", hl.dsp.exec_cmd("~/.config/waybar/scripts/control-menu.sh"), { desc = "System: Control center" })
bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd("quickshell ipc -c halo call notif reply"), { desc = "Notifications: Reply to latest message" })

-- Grabar pantalla (otra vez para parar; también clic en "REC" de la barra)
bind(mainMod .. " + R",         hl.dsp.exec_cmd("~/.config/waybar/scripts/record.sh"),        { desc = "Tools: Record screen (again to stop)" })
bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("~/.config/waybar/scripts/record.sh region"), { desc = "Tools: Record a region" })

-- Vista general: todos los workspaces con sus ventanas en miniatura (clic para ir, arrastrar para mover)
bind(mainMod .. " + TAB", hl.dsp.exec_cmd("~/.config/waybar/scripts/qs-menu.sh overview"), { desc = "Workspaces: Overview" })
-- Chuleta de atajos: lee las descripciones (desc) de estos binds con hyprctl binds
bind(mainMod .. " + H", hl.dsp.exec_cmd("~/.config/waybar/scripts/qs-menu.sh keys-menu"), { desc = "System: Keyboard shortcuts" })
-- Modo juego (ver game_mode() arriba): otra vez para salir
bind(mainMod .. " + G", hl.dsp.exec_cmd("~/.config/waybar/scripts/game-mode.sh"), { desc = "System: Game mode" })
-- Modo focus (ver focus_mode() arriba) y modo awake (sin atenuar, bloquear ni apagar la pantalla)
bind(mainMod .. " + D", hl.dsp.exec_cmd("~/.config/waybar/scripts/focus-mode.sh"), { desc = "System: Focus mode" })
bind(mainMod .. " + A", hl.dsp.exec_cmd("~/.config/waybar/scripts/awake-mode.sh"), { desc = "System: Awake mode (screen stays on)" })
-- Modo lofi: focus + luz cálida + radio lofi + lluvia en el escritorio (waybar/scripts/lofi-mode.sh)
bind(mainMod .. " + SHIFT + D", hl.dsp.exec_cmd("~/.config/waybar/scripts/lofi-mode.sh"), { desc = "System: Lofi mode (focus, warm light, lofi radio, rain)" })
-- Balda del borde izquierdo (~/.config/quickshell/shelf): también se abre arrastrando algo al borde
bind(mainMod .. " + Y", hl.dsp.exec_cmd("quickshell ipc -c halo call shelf toggle"), { desc = "Tools: Shelf (drag files to the left edge)" })
bind(mainMod .. " + SHIFT + Y", hl.dsp.exec_cmd("quickshell ipc -c halo call shelf paste"), { desc = "Tools: Add clipboard to shelf" })
bind(mainMod .. " + SHIFT + X", hl.dsp.exec_cmd("~/.config/quickshell/halo/tools/screensaver.sh preview"), { desc = "System: Screensaver" })
bind(mainMod .. " + O", hl.dsp.exec_cmd("~/.config/waybar/scripts/privacy-menu.sh"), { desc = "Privacy: Menu (mic, camera, DNS shield)" })
bind(mainMod .. " + SHIFT + G", hl.dsp.exec_cmd("~/.config/hypr/scripts/ghost-mode.sh"), { desc = "Privacy: Ghost mode (VPN, encrypted DNS, new MAC/hostname)" })
bind(mainMod .. " + Escape", hl.dsp.exec_cmd("~/.config/hypr/scripts/panic.sh"), { desc = "Privacy: Panic (mute mic, unplug camera, wipe clipboard, lock)" })
bind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("~/.config/waybar/scripts/qs-menu.sh sysmon-menu center"), { desc = "System: System monitor" })

-- Selector de ventanas con miniaturas: Alt+Tab abre/avanza, Alt+Shift+Tab retrocede,
-- soltar Alt salta a la elegida (también Enter / clic)
bind("ALT + TAB",         hl.dsp.exec_cmd("~/.config/waybar/scripts/window-switcher.sh"),      { desc = "Windows: Switch window" })
bind("ALT + SHIFT + TAB", hl.dsp.exec_cmd("~/.config/waybar/scripts/window-switcher.sh prev"), { desc = "Windows: Switch window (back)" })
bind("ALT + ALT_L",       hl.dsp.exec_cmd("~/.config/waybar/scripts/window-switcher.sh confirm"), { release = true, transparent = true })

apply_binds()

-- Key capture for Settings → Keys (2026-11-26): while the panel waits for a new combination, every listed bind
-- is switched off so the keys reach the panel instead of running (Super+Q would open a terminal). The panel
-- calls bind_capture(false) when it gets the keys, on Esc and when it closes; if it never does (it crashed),
-- a 20 s timer switches them back on. The two emergency binds are not listed, so they always work.
local capture_timer = nil
function bind_capture(on)
    if capture_timer then pcall(function() capture_timer:set_enabled(false) end); capture_timer = nil end
    for _, h in ipairs(bind_live) do pcall(function() h:set_enabled(not on) end) end
    if on then
        capture_timer = hl.timer(function() bind_capture(false) end, { timeout = 20000, type = "oneshot" })
    end
end

--------------------------------
---- WINDOWS AND WORKSPACES ----
--------------------------------
hl.window_rule({
    name  = "suppress-maximize-events",
    match = { class = ".*" },
    suppress_event = "maximize",
})

hl.window_rule({
    name  = "fix-xwayland-drags",
    match = {
        class      = "^$",
        title      = "^$",
        xwayland   = true,
        float      = true,
        fullscreen = false,
        pin        = false,
    },
    no_focus = true,
})

-- Kitty ya hace su fondo translúcido (background_opacity): el texto queda nítido
hl.window_rule({
    name    = "kitty-own-opacity",
    match   = { class = "^(kitty)$" },
    opacity = "1.0 override 1.0 override",
})

-- Navegador un poco más opaco para que se lean bien las webs
hl.window_rule({
    name    = "browser-opacity",
    match   = { class = "^(zen|zen-browser|firefox|chromium|google-chrome)$" },
    opacity = "0.92 override 0.85 override",
})

-- Juegos: presentación inmediata (tearing). Solo surte efecto con allow_tearing, que activa el modo juego
hl.window_rule({
    name      = "game-tearing",
    match     = { class = "^(steam_app_.*|gamescope)$" },
    immediate = true,
})

-- Vídeo, imágenes y juegos siempre opacos
hl.window_rule({
    name   = "media-opaque",
    match  = { class = "^(mpv|vlc|imv|feh|org.gnome.Loupe|gimp|krita|steam_app_.*|gamescope)$" },
    opaque = true,
})
-- Picture-in-Picture (Zen/Firefox/Chromium): flotante, opaco, en todos los workspaces,
-- abajo a la derecha, sin robar el foco y manteniendo la proporción al redimensionar
hl.window_rule({
    name              = "pip",
    match             = { title = "^(Picture-in-Picture|Picture in picture|Imagen en imagen)$" },
    float             = true,
    pin               = true,
    opaque            = true,
    keep_aspect_ratio = true,
    no_initial_focus  = true,
    size              = "480 270",
    move              = "monitor_w-window_w-32 monitor_h-window_h-32",
})

-- Sin bloqueo ni apagado de pantalla mientras haya una ventana a pantalla completa (vídeo, juegos)
hl.window_rule({
    name         = "idle-inhibit-fullscreen",
    match        = { class = ".*" },
    idle_inhibit = "fullscreen",
})

-- Diálogos (abrir/guardar archivo, permisos...) flotantes y centrados en vez de en el mosaico
hl.window_rule({
    name   = "dialogs-modal",
    match  = { modal = true },
    float  = true,
    center = true,
})
hl.window_rule({
    name   = "dialogs-title",
    match  = { title = "^(Open File|Open Folder|Save As|Save File|File Upload|Select a File|Abrir archivo|Abrir carpeta|Guardar como|Guardar archivo|Seleccionar archivo).*" },
    float  = true,
    center = true,
})

-- btop flotante (clic en CPU/RAM de la barra) y el inicio de sesión de Proton VPN (menú Wi-Fi)
hl.window_rule({
    name   = "btop-float",
    match  = { class = "^(btop-float|proton-signin)$" },
    float  = true,
    size   = "1200 750",
    center = true,
})

-- Visor de repos (Super+K, quickshell/repo, scripts/repo.sh): flotante y grande, centrado
hl.window_rule({
    name   = "repo-viewer",
    match  = { class = "^(org.quickshell)$", title = "^(Repo( — .*)?)$" },
    float  = true,
    size   = "1760 1060",
    center = true,
})

-- Captura fijada (botón Pin del aviso de captura, quickshell/shot-pin): flotante, en todos
-- los workspaces, opaca y abajo a la derecha
hl.window_rule({
    name    = "shot-pin",
    match   = { title = "^(Pinned screenshot)$" },
    float   = true,
    pin     = true,
    opacity = "1.0 override 1.0 override",
    move    = "monitor_w-window_w-32 monitor_h-window_h-32",
})

-- Thunar (Super+E) flotante y centrado, fuera del mosaico
hl.window_rule({
    name   = "thunar-float",
    match  = { class = "^([Tt]hunar)$" },
    float  = true,
    size   = "1200 750",
    center = true,
})

-- Paneles de ajustes y utilidades: flotantes y centrados, no tiene sentido teselarlos
hl.window_rule({
    name   = "settings-float",
    match  = { class = "^(blueman-manager|\\.blueman-manager-wrapped|blueman-adapters|nm-connection-editor|kvantummanager|qt5ct|qt6ct|nwg-look|com\\.github\\.wwmm\\.easyeffects|timeshift-gtk|protonvpn-app)$" },
    float  = true,
    size   = "1000 680",
    center = true,
})

-- Selector de archivos del portal (cuando el título no coincide con dialogs-title)
hl.window_rule({
    name   = "portal-file-chooser",
    match  = { class = "^(xdg-desktop-portal-gtk|org\\.freedesktop\\.impl\\.portal\\..*)$" },
    float  = true,
    size   = "1000 640",
    center = true,
})

-- Pedir contraseña de administrador (polkit): centrado, oscurece el resto y no pierde el foco
hl.window_rule({
    name         = "polkit-dialog",
    match        = { class = "^(hyprpolkitagent|org\\.hyprland\\.polkitagent|polkit-.*)$" },
    float        = true,
    center       = true,
    dim_around   = true,
    stay_focused = true,
})

-- Ventanas pequeñas del navegador (biblioteca, descargas, popups de extensiones como Proton Pass)
hl.window_rule({
    name   = "browser-popups",
    match  = { class = "^(zen|zen-browser|firefox)$", title = "^(Library|Biblioteca|Extension: .*|Extensión: .*)" },
    float  = true,
    center = true,
})

-- Steam: la ventana principal se tesela; amigos, ajustes y avisos flotan
hl.window_rule({
    name  = "steam-small",
    match = { class = "^(steam)$", title = "^(Friends List|Lista de amigos|Steam Settings|Parámetros de Steam|Steam - News.*|Special Offers)$" },
    float = true,
})
hl.window_rule({
    name             = "steam-toasts",
    match            = { class = "^(steam)$", title = "^(notificationtoasts_.*)$" },
    float            = true,
    no_initial_focus = true,
    no_focus         = true,
})

-- Visor de fotos y vídeos de Telegram: pantalla completa sobre lo demás, sin animación de mosaico
hl.window_rule({
    name   = "telegram-viewer",
    match  = { class = "^(org\\.telegram\\.desktop|TelegramDesktop)$", title = "^(Media viewer|Visor multimedia)$" },
    float  = true,
    opaque = true,
    no_anim = true,
})

-- Los demás menús entran deslizando desde arriba: son los estilos por
-- defecto de layersIn/layersOut (ver Animations). Estas capas no deben deslizar:
hl.layer_rule({ name = "anim-popin", match = { namespace = "^window-switcher$" }, animation = "popin 90%" })
hl.layer_rule({ name = "anim-fade",  match = { namespace = "^awww-daemon$" },     animation = "fade" })
hl.layer_rule({ name = "anim-osd",   match = { namespace = "^osd$" },             animation = "slide right" })
hl.layer_rule({ name = "anim-overview", match = { namespace = "^overview$" },     animation = "fade" })
-- Paneles-cajón: salen desde debajo de la barra animándose ellos mismos (common/DropPanel.qml);
-- Hyprland solo funde la capa (con slide top atravesaban la barra translúcida)
hl.layer_rule({ name = "anim-drop", match = { namespace = "^((music|wifi|bt|audio|battery|calendar|power|keys|sysmon|privacy|setups|control)-menu|hub)$" }, animation = "fade" })
hl.layer_rule({ name = "anim-welcome", match = { namespace = "^welcome-menu$" },  animation = "popin 90%" })   -- centrada: no baja desde arriba
-- Salvapantallas (scripts/screensaver.sh): por encima de la barra (order más bajo = más arriba), sin animación de entrada (hace su fundido)
hl.layer_rule({ name = "screensaver", match = { namespace = "^(screensaver|boot-intro)$" }, order = -20, no_anim = true })
hl.layer_rule({ name = "anim-shot-popup", match = { namespace = "^shot-popup$" },  animation = "slide right" })

-- Blur detrás de la barra, paneles y notificaciones
hl.layer_rule({ name = "blur-waybar", match = { namespace = "^(bar|waybar)$" }, blur = true, blur_popups = true, ignore_alpha = 0, order = -10 })  -- la barra por encima de los menús (ver abajo)
hl.layer_rule({ name = "blur-panels", match = { namespace = "^(launcher|window-switcher|theme-center|[a-z]+-menu|hub|osd|overview|shot-popup|shelf)$" }, blur = true, ignore_alpha = 0 })
hl.layer_rule({ name = "blur-notifications", match = { namespace = "^notifications$" }, blur = true, ignore_alpha = 0.1 })
-- Notas adhesivas del escritorio: capa a pantalla completa, solo se difumina bajo las notas
hl.layer_rule({ name = "blur-desktop-notes", match = { namespace = "^desktop-notes$" }, blur = true, ignore_alpha = 0.05 })
-- Los avisos entran desde la derecha (las tarjetas animan dentro de la capa, que solo se funde)
hl.layer_rule({ name = "anim-notifications", match = { namespace = "^notifications$" }, animation = "fade" })

-- La barra va en la capa overlay (como los menús) y por encima de ella (order), para que
-- los menús salgan de debajo de la barra. Las capas overlay se dibujan encima de las
-- ventanas a pantalla completa, así que la barra se oculta (IPC setHidden de la barra de
-- Quickshell) mientras el workspace activo tenga una ventana en fullscreen.
local bar_hidden = false
local function sync_bar()
    local ws = hl.get_active_workspace()
    local want = ws ~= nil and ws.has_fullscreen == true
    if want ~= bar_hidden then
        bar_hidden = want
        hl.exec_cmd("quickshell ipc -c halo call bar setHidden " .. tostring(want))
    end
end
for _, ev in ipairs({ "window.fullscreen", "workspace.active", "window.close", "window.destroy", "window.move_to_workspace" }) do
    hl.on(ev, sync_bar)
end
-- La barra recién (re)arrancada siempre está visible
hl.on("layer.opened", function(l)
    if l and l.namespace == "bar" then bar_hidden = false; sync_bar() end
end)

-- Cerrar los menús desplegables (paneles de Quickshell: audio, wifi, bluetooth, batería, calendario,
-- música...) al clicar fuera. En Wayland cada menú solo recibe clics dentro de
-- su superficie, así que lo hace Hyprland: bind de ratón que no consume el clic; si cae
-- fuera del menú lo cierra. Si cae en la barra, se cierra con 0,3 s de retraso y solo si
-- sigue siendo el mismo proceso: así el módulo del propio menú lo cierra (sin reabrirlo)
-- y el menú nuevo que abra otro módulo no se mata.
-- Paneles de Quickshell: el namespace de la capa es el nombre de su config (quickshell -n -c NOMBRE)
local qs_panels = { "window-switcher", "theme-center", "music-menu", "wifi-menu", "bt-menu",
                    "audio-menu", "battery-menu", "calendar-menu", "power-menu", "settings-menu", "keys-menu",
                    "welcome-menu", "sysmon-menu", "privacy-menu", "setups-menu", "control-menu", "hub" }
local menus = {
                -- el lanzador es un servicio permanente: se oculta por IPC
                { namespace = "launcher", close = "quickshell ipc -c halo call launcher close",
                  bar_close = "quickshell ipc -c halo call launcher close" },
                -- el centro de notificaciones vive en el servicio de notificaciones: se cierra por IPC,
                -- nunca matando su proceso (bar_close: lo que se hace si el clic cae en la barra)
                { namespace = "notifications-menu", close = "quickshell ipc -c halo call notif closeCenter",
                  bar_close = "sh -c 'sleep 0.3; quickshell ipc -c halo call notif closeCenter'" } }
-- Paneles-cajón (common/DropPanel.qml y music-menu): se les pide por IPC que suban bajo la barra
-- antes de salir; si no responde, pkill como siempre
local drawer_panels = { ["music-menu"] = true, ["wifi-menu"] = true, ["bt-menu"] = true, ["audio-menu"] = true,
                        ["battery-menu"] = true, ["calendar-menu"] = true, ["power-menu"] = true, ["keys-menu"] = true,
                        ["sysmon-menu"] = true, ["privacy-menu"] = true, ["setups-menu"] = true,
                        ["control-menu"] = true, ["hub"] = true }
-- Parts of the rice shell (rice.service, 2026-11-16): namespace → IPC target. They are ALWAYS closed by
-- IPC: their layer's pid is the whole shell, so the pid-kill below must never see them. If rice isn't
-- running the same panel runs alone (quickshell -c NAME, target "panel") and the fallbacks apply.
-- HALO (2026-11-25): same namespaces, IPC on -c halo; privacy and settings are parts too now.
local rice_parts = { ["hub"] = "hub", ["music-menu"] = "music", ["power-menu"] = "power", ["keys-menu"] = "keys",
                     ["setups-menu"] = "setups", ["welcome-menu"] = "welcome", ["theme-center"] = "themes",
                     ["window-switcher"] = "switcher", ["privacy-menu"] = "privacy", ["settings-menu"] = "settings" }
for _, n in ipairs(qs_panels) do
    local kill = "pkill -f '[q]uickshell -n -c " .. n .. "$'"
    local ipc = "timeout 1 quickshell ipc -c " .. n .. " call panel close >/dev/null 2>&1"
    if rice_parts[n] then
        ipc = "timeout 1 quickshell ipc -c halo call " .. rice_parts[n] .. " close >/dev/null 2>&1 || " .. ipc
    end
    if drawer_panels[n] or rice_parts[n] then
        local close = "sh -c \"" .. ipc .. " || " .. kill .. "\""
        -- clic en la barra: espera por si el módulo pulsado ya lo cierra/sustituye (qs-menu.sh)
        local bar_close = "sh -c \"sleep 0.25; " .. ipc .. "\""
        -- the HALO hub decides itself (2026-11-25): a bar module that switches its tab must not close it
        if n == "hub" then bar_close = "quickshell ipc -c halo call hub barClose" end
        menus[#menus + 1] = { namespace = n, close = close, bar_close = bar_close }
    else
        menus[#menus + 1] = { namespace = n, close = kill }
    end
end
local function inside(p, l) return p.x >= l.x and p.x < l.x + l.w and p.y >= l.y and p.y < l.y + l.h end
-- A DropPanel's surface is taller than what it draws (it never resizes, 2026-11-16): it writes where its
-- frame is inside the surface ("top height", logical px) to $XDG_RUNTIME_DIR/qs-rect-<namespace>.
local function panel_rect(ns, l)
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/qs-rect-" .. ns)
    if not f then return l end
    local top, h = f:read("n", "n")
    f:close()
    if not top or not h then return l end
    return { x = l.x, y = l.y + top, w = l.w, h = h }
end
local function close_menus_on_outside_click()
    local p = hl.get_cursor_pos()
    if not p then return end
    local on_bar = false
    for _, l in ipairs(hl.get_layers({ namespace = "bar" })) do if inside(p, l) then on_bar = true end end
    local pids = {}
    for _, m in ipairs(menus) do
        local layers = hl.get_layers({ namespace = m.namespace })
        local hit = false
        for _, l in ipairs(layers) do if inside(p, panel_rect(m.namespace, l)) then hit = true end end
        if #layers > 0 and not hit then
            if on_bar and m.bar_close then
                hl.exec_cmd(m.bar_close)
            elseif on_bar then
                for _, l in ipairs(layers) do if l.pid and l.pid > 0 then pids[#pids + 1] = l.pid end end
            else
                hl.exec_cmd(m.close)
            end
        end
    end
    if #pids > 0 then hl.exec_cmd("sh -c 'sleep 0.3; kill " .. table.concat(pids, " ") .. " 2>/dev/null'") end
end
hl.bind("mouse:272", close_menus_on_outside_click, { non_consuming = true })
hl.bind("mouse:273", close_menus_on_outside_click, { non_consuming = true })
