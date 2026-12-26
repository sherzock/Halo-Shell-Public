-- Migrated from hyprland.conf: the .conf (hyprlang) format is removed in Hyprland 0.57.
-- Reference: /usr/share/hypr/hyprland.lua (stock example)
--            /usr/share/hypr/stubs/hl.meta.lua (full API / autocomplete)
--            https://wiki.hypr.land/Configuring/Start/
--
-- One copy for both themes: the colours come from the active theme's palette
-- (~/.config/hypr/theme → themes/<theme>/palette, a link that apply-theme.sh moves).
-- Without the link (a fresh install, before the first apply-theme.sh) the dark palette is used.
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
-- Settings from the settings panel (Super+I, ~/.config/quickshell/settings-menu):
-- halo/backends/settings-backend.sh builds settings.lua from settings.json. Without it, the values here.
local function user_settings()
    local ok, s = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/settings.lua")
    return ok and type(s) == "table" and s or {}
end

-- Game mode (Super+G or on its own, halo/backends/game-mode.sh): while this file exists, no animations,
-- blur, shadows or transparency (apply_settings). game-mode.sh creates/deletes the file and applies it live
-- (2026-12-20: no reload, no refresh-rate change).
local function game_mode()
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/game-mode")
    if f then f:close() end
    return f ~= nil
end
-- the style it was turned on with (third field of the file, 2026-12-17): "auto", "cool" or "full" (2026-12-20)
local function game_style()
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/game-mode")
    if not f then return nil end
    local line = f:read("l") or ""
    f:close()
    return line:match("\t[^\t]*\t(%a+)") or "full"
end

-- Focus mode (Super+D, halo/backends/focus-mode.sh, also the pomodoro): while the file exists
-- and it isn't a pomodoro break, unfocused windows are dimmed. focus-mode.sh
-- calls apply_settings() with hyprctl eval (no reload, which would wake the NVIDIA GPU).
local function focus_mode()
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/focus-mode")
    if not f then return false end
    local st = f:read("a"); f:close()
    return not st:find('"break":true', 1, true)
end

-- Machine profile (2026-11-15): hosts/<DMI product in lowercase with dashes>.lua or hosts/default.lua.
-- The only hardware-bound part (the laptop screen) lives there, so the same config works on another machine.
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
-- picked 2 for it and squeezed the bar into ~500 px. HALO_TRY_INTERNAL=<output> (2026-12-24, tests): that
-- output plays the laptop screen, so the external-screen options can be tried with a headless output.
host = os.getenv("HALO_TRY") and { name = "try", file = "none" } or load_host()   -- global: hyprctl eval 'print(host.file)' says which profile was loaded
if os.getenv("HALO_TRY_INTERNAL") then
    host.internal = { output = os.getenv("HALO_TRY_INTERNAL"), mode = "preferred", scale = 1, hz_ac = "", hz_battery = "" }
end

-- ---------------------------------------------------------------- screens (2026-12-24: Settings → Screens)
-- settings.json → display (all optional):
--   external      what a connected screen does: "extend" (default) · "mirror" (a copy of the laptop) ·
--                 "external" (only the external one: the laptop screen goes dark) · "laptop" (the external off)
--   ext_position  where it sits: "right" (default) · "left" · "above" · "below"; ext_align "start" | "center"
--   ext_workspaces "6-10" (default: Super+6..0 live on it) · "none" (all start on the laptop; move them yourself)
--   lid_external  the lid closed with a screen connected: "off" (default: the laptop screen goes dark, you
--                 work on the external) · "on" (stays as it is)
--   screens       per screen, by its model (description, the same on any port): { res = "2560x1080",
--                 hz = 74.99, scale = "auto"|number, rotate = 0|90|180|270, vrr = 0|1|2, bits = 8|10 }
-- The laptop screen is never turned off unless an external one is really on (and not a mirror).
local function display() return user_settings().display or {} end
local function lid_closed()
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/halo-lid")   -- scripts/lid.sh
    local v = f and f:read("l"); if f then f:close() end
    return v == "closed"
end
local function externals(all)
    local main, out = host.internal and host.internal.output, {}
    for _, m in ipairs(hl.get_monitors({ all = all }) or {}) do
        -- FALLBACK: the stand-in Hyprland makes when no screen is left; it is not a screen to work on
        if m.name ~= main and m.name ~= "FALLBACK" and not m.name:match("^HEADLESS") then out[#out + 1] = m end
    end
    return out
end
-- the internal screen goes dark: "external only", or the lid closed with "off" — and only with an external on
local function internal_off(d)
    if not host.internal then return false end
    local layout = tostring(d.external or "extend")
    -- every connected one (all: a screen just un-mirrored or turned back on isn't listed as active yet)
    if layout == "mirror" or layout == "laptop" or #externals(true) == 0 then return false end
    return layout == "external" or (lid_closed() and tostring(d.lid_external or "off") == "off")
end

-- ---------------------------------------------------------------- scale (2026-12-24, the user: sizes and scale that
-- fit each screen, with Windows 11 as the reference). Windows recommends a scale from the screen's density and how
-- far you sit from it: a laptop is close, a monitor at arm's length, a TV across the room. So: pixels per inch
-- from the EDID's physical size, then a table per kind (the steps Windows uses: 100, 125, 150, 175, 200, 250, 300):
--   laptop  (the internal screen, or under 18")  < 125 ppi 100 % · < 150 125 % · < 200 150 % · < 240 175 % · < 280 200 % · < 320 250 % · else 300 %
--   monitor (18" to 42")                        < 120 ppi 100 % · < 135 125 % · < 175 150 % · < 210 175 % · < 250 200 % · else 250 %
--   TV      (over 42")                          its height / 1080 (a 4K TV like 1080p from the sofa), in 25 % steps
--   no usable size in the EDID                   by its height: ≤ 1200 px 100 % · ≤ 1600 125 % · ≤ 2160 150 % · else 200 %
-- e.g. 16" 2560×1600 (189 ppi) 150 %, 15.6" 1080p 125 %, 24" 1080p 100 %, 27" 1440p 100 %, 27" 4K 150 %, 34" ultrawide 100 %.
-- Then the nearest scale Hyprland can draw cleanly (a whole number of logical pixels, in 1/120 steps): 150 % on
-- 2560×1600 would be 1706.67 px, so it gets 160 % (1600×1000) — Hyprland would pick that itself, and say nothing.
local LAPTOP  = { { 125, 1 }, { 150, 1.25 }, { 200, 1.5 }, { 240, 1.75 }, { 280, 2 }, { 320, 2.5 }, { math.huge, 3 } }
local MONITOR = { { 120, 1 }, { 135, 1.25 }, { 175, 1.5 }, { 210, 1.75 }, { 250, 2 }, { math.huge, 2.5 } }
function recommended_scale(w, h, mm_w, mm_h, internal)
    local diag = math.sqrt((mm_w or 0) ^ 2 + (mm_h or 0) ^ 2) / 25.4
    local sane = diag >= 7 and diag <= 120 and mm_w > 0 and mm_h > 0
             and math.abs((w / h) - (mm_w / mm_h)) / (w / h) < 0.25     -- some EDIDs give 160×90 cm or the ratio only
    if not sane then
        return (h <= 1200 and 1) or (h <= 1600 and 1.25) or (h <= 2160 and 1.5) or 2, "by resolution", 0, 0
    end
    local ppi = math.sqrt(w * w + h * h) / diag
    local kind = (internal or diag < 18) and "laptop" or (diag > 42 and "tv") or "monitor"
    if kind == "tv" then return math.max(1, math.floor(h / 1080 * 4 + 0.5) / 4), kind, ppi, diag end
    for _, t in ipairs(kind == "laptop" and LAPTOP or MONITOR) do
        if ppi < t[1] then return t[2], kind, ppi, diag end
    end
end
function clean_scale(w, h, target)
    local best, bd = target, math.huge
    for k = 60, 360 do   -- from 50 % (2026-12-24: below 100 % for low-density screens; Windows stops at 100)
        local sc = k / 120
        local lw, lh = w / sc, h / sc
        if math.abs(lw - math.floor(lw + 0.5)) < 0.01 and math.abs(lh - math.floor(lh + 0.5)) < 0.01 then
            local dd = math.abs(sc - target)
            if dd < bd - 1e-9 then best, bd = sc, dd end
        end
    end
    return best
end
-- what each screen got, for Settings → Screens: $XDG_RUNTIME_DIR/halo-screens.json
local screen_info = {}
local function write_screen_info()
    local parts = {}
    for desc, i in pairs(screen_info) do
        parts[#parts + 1] = string.format('%q:{"name":%q,"recommended":%s,"clean":%s,"kind":%q,"ppi":%d,"inches":%.1f}',
            desc, i.name, i.recommended, i.clean, i.kind, math.floor(i.ppi + 0.5), i.diag)
    end
    local f = io.open((os.getenv("XDG_RUNTIME_DIR") or "/tmp") .. "/halo-screens.json", "w")
    if f then f:write("{" .. table.concat(parts, ",") .. "}"); f:close() end
end
-- a screen's scale: its own choice (display.screens[model].scale: a number, or "auto" = recommended), else
-- `default` (the host profile's for the laptop; recommended for the others) — always a clean one
local function scale_for(m, w, h, pref, default)
    local rec, kind, ppi, diag = recommended_scale(w, h, m.physical_width or 0, m.physical_height or 0, m.name == (host.internal or {}).output)
    local want = pref.scale
    local target = (want == nil and default) or (want ~= "auto" and tonumber(want)) or rec
    local sc = clean_scale(w, h, target)
    screen_info[m.description ~= "" and m.description or m.name] = { name = m.name, recommended = rec, clean = clean_scale(w, h, rec), kind = kind, ppi = ppi, diag = diag }
    return sc
end
local function mode_size(m, mode)
    local w, h = tostring(mode):match("^(%d+)x(%d+)")
    if w then return tonumber(w), tonumber(h) end
    for _, md in ipairs(type(m.available_modes) == "table" and m.available_modes or {}) do
        if md.preferred then return md.width, md.height end
    end
    return m.width, m.height
end

-- Laptop screen (host.internal): hz_ac on AC, hz_battery on battery (saves a few watts), unless the settings
-- panel fixes a refresh rate. Global so that scripts/power-mode.sh can call it with
-- `hyprctl eval 'apply_monitor()'` when the charger is plugged/unplugged; it's also applied on every config reload.
function apply_monitor()
    local p = host.internal
    if not p then   -- no known internal screen: every monitor at its preferred mode (apply_external)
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
    local d = display()
    local refresh = tostring(d.refresh or "auto")
    if refresh == "auto" then refresh = tostring(on_ac and p.hz_ac or p.hz_battery) end
    -- game mode no longer touches the refresh rate (2026-12-20): the switch (a modeset) while a game started left it
    -- black.
    local scale = p.scale
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if m.name == p.output then
            local w, h = mode_size(m, p.mode)
            local prefs = type(d.screens) == "table" and d.screens or {}
            scale = scale_for(m, w, h, type(prefs[m.description]) == "table" and prefs[m.description] or {}, p.scale)
        end
    end
    if internal_off(d) then
        hl.monitor({ output = p.output, disabled = true })
        write_screen_info()
        return
    end
    hl.monitor({
        output   = p.output,
        disabled = false,   -- back on when it was off (nil would leave it off)
        mode     = refresh ~= "" and p.mode .. "@" .. refresh or p.mode,
        position = "0x0",
        scale    = scale,
    })
    write_screen_info()
end

-- an external screen's mode: its chosen resolution at the chosen rate (the nearest it has), else its preferred one
local function ext_mode(m, pref)
    local modes = type(m.available_modes) == "table" and m.available_modes or {}
    local res = pref.res and tostring(pref.res)
    if not res then return "preferred" end
    local best, want = nil, tonumber(pref.hz)
    for _, md in ipairs(modes) do
        if md.width .. "x" .. md.height == res then
            local r = md.refresh_rate or 0
            if not best or (want and math.abs(r - want) < math.abs(best - want)) or (not want and r > best) then best = r end
        end
    end
    if not best then return "preferred" end
    return string.format("%s@%.3f", res, best)
end

-- Any other monitor (HDMI, USB-C...). Re-applied on plug/unplug (monitor.added / monitor.removed), when the lid
-- closes or opens (scripts/lid.sh) and from Settings → Screens. Global: `hyprctl eval 'apply_external()'`.
function apply_external()
    local main = host.internal and host.internal.output
    if not main then return end   -- no laptop: there is no "external", apply_monitor already set them all
    local d = display()
    local layout = tostring(d.external or "extend")
    local side = ({ right = "right", left = "left", above = "up", below = "down" })[tostring(d.ext_position or "right")] or "right"
    local pos = (tostring(d.ext_align or "start") == "center" and "auto-center-" or "auto-") .. side
    local prefs = type(d.screens) == "table" and d.screens or {}
    local ext = externals(true)
    for _, m in ipairs(ext) do
        local p = type(prefs[m.description]) == "table" and prefs[m.description] or {}
        local rot = ({ [0] = 0, [90] = 1, [180] = 2, [270] = 3 })[tonumber(p.rotate) or 0] or 0
        local mode = ext_mode(m, p)
        local w, h = mode_size(m, mode)   -- (rotation swaps them: the same clean scales)
        local scale = scale_for(m, w, h, p, nil)   -- nothing chosen: the recommended one (was Hyprland's "auto")
        hl.monitor({
            output    = m.name,
            disabled  = layout == "laptop",          -- false, not nil: nil leaves a screen turned off as it was
            mode      = mode,
            position  = pos,
            scale     = scale,
            transform = rot,
            vrr       = tonumber(p.vrr) or 0,
            bitdepth  = tonumber(p.bits) == 10 and 10 or nil,
            mirror    = layout == "mirror" and main or "",   -- "" undoes a mirror (nil leaves it)
        })
    end
    apply_monitor()   -- the laptop screen on or off (internal_off) after the externals settled
    local first = nil
    for _, m in ipairs(ext) do if not first then first = m.name end end
    local pinned = layout ~= "laptop" and layout ~= "mirror" and tostring(d.ext_workspaces or "6-10") == "6-10" and first
    for i = 6, 10 do
        hl.workspace_rule({ workspace = tostring(i), monitor = pinned or (internal_off(d) and first) or main })
    end
end
apply_monitor()
apply_external()
hl.on("monitor.added", function()
    apply_external()
    if tostring(display().ext_sound or "on") ~= "off" then hl.exec_cmd("~/.config/hypr/scripts/sound.sh open") end
end)
hl.on("monitor.removed", function() apply_external() end)

-- Jump to another monitor / take the window: to the next monitor's active workspace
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
-- Default apps (2026-11-14): chosen in Settings → Apps (settings.json apps.*); scripts/app.sh launches them
local terminal    = "~/.config/hypr/scripts/app.sh terminal"
local fileManager = "~/.config/hypr/scripts/app.sh files"
local menu        = "~/.config/hypr/scripts/launcher.sh"   -- Quickshell (launcher part of halo.service); rofi is no longer used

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
    -- The bar (Quickshell, ~/.config/quickshell/bar), hypridle and the power scripts run as
    -- user services: systemd restarts them if they crash (~/.config/systemd/user and /usr/lib/systemd/user)
    -- Session: what was saved in the last one becomes "previous" (the welcome offers to restore it) and is saved
    -- again every 2 min (scripts/session.py, session-save.timer)
    hl.exec_cmd("sh -c '~/.config/hypr/scripts/session.py rotate; systemctl --user start session-save.timer'")
    -- halo.service (2026-11-25, cut-over; was rice.service): the HALO shell, every always-on part in one
    -- Quickshell process (~/.config/quickshell/halo). The old rice (rice.service) was removed on 2026-11-30.
    hl.exec_cmd("systemctl --user start halo.service hypridle.service screensaver-filter.service battery-alert.service power-mode.service")
    -- wallpaper (2026-12-25): a unit, so systemd brings awww back if it aborts on a monitor hotplug; the unit
    -- re-applies the saved wallpaper itself (~/.config/systemd/user/awww.service)
    hl.exec_cmd("systemctl --user start awww.service")
    hl.exec_cmd("systemctl --user start hyprpolkitagent")
    -- Privacy: who uses the mic/camera/screen, and clipboard entries with passwords. Super+O = privacy menu
    hl.exec_cmd("systemctl --user start privacy-watch.service clip-guard.service usb-watch.service privacy-blocklist.timer nightlight-auto.timer")
    -- battery history for the hub (2026-12-03, tools/power-log.py; its service skips machines without a battery)
    hl.exec_cmd("systemctl --user start halo-power-log.timer")
    -- clipboard history (Super+Shift+V): scripts/startup.sh starts it with its limit (Settings → Apps)
    hl.exec_cmd("~/.config/hypr/scripts/sound.sh startup")   -- Y2K chime on login
    -- USB drives mount by themselves: scripts/usb-watch.py (usb-watch.service), not udiskie since 2026-11-27
    -- night light and brightness (both through hyprsunset) with the saved state
    hl.exec_cmd("sh -c '~/.config/quickshell/halo/backends/nightlight.sh apply; ~/.config/quickshell/halo/backends/brightness.sh apply'")
    -- Welcome (~/.config/quickshell/welcome-menu) and restoring the previous session, per Settings → Apps →
    -- Startup (scripts/startup.sh); also the clipboard with its limit and the automatic time zone
    hl.exec_cmd("~/.config/hypr/scripts/startup.sh")
    hl.exec_cmd("~/.config/quickshell/halo/backends/settings-backend.sh apply power")   -- lid (lid-inhibit if needed)
end)

-------------------------------
---- ENVIRONMENT VARIABLES ----
-------------------------------
-- the pointer's size (2026-12-24, Settings → Display → Pointer size, display.cursor_size; 24 by default): for the
-- apps started from here; settings-backend.sh "cursor" changes the running ones (hyprctl setcursor, GTK)
local cursor_size = tostring(tonumber((user_settings().display or {}).cursor_size) or 24)
hl.env("XCURSOR_SIZE", cursor_size)
hl.env("HYPRCURSOR_SIZE", cursor_size)
-- NVIDIA alone (2026-12-03, desktops whose only GPU is an NVIDIA on NVIDIA's driver): the variables the Hyprland
-- wiki asks for. Not with an Intel / AMD GPU beside it (laptops like this one): there the NVIDIA sleeps and these
-- would send VA-API / GLX to it. Not on nouveau. HALO_NO_NVIDIA_ENV=1 (environment.d) skips it.
do
    local p = io.popen([[for c in /sys/class/drm/card[0-9]*; do case $c in *-*) continue ;; esac
        printf '%s %s\n' "$(cat "$c/device/vendor" 2>/dev/null)" "$(basename "$(readlink "$c/device/driver")" 2>/dev/null)"; done]])
    local nv, other = false, false
    if p then
        for line in p:lines() do
            local v, d = line:match("^(%S*) (%S*)")
            if v == "0x10de" and d == "nvidia" then nv = true elseif v and v ~= "" then other = true end
        end
        p:close()
    end
    if nv and not other and not os.getenv("HALO_NO_NVIDIA_ENV") then
        hl.env("LIBVA_DRIVER_NAME", "nvidia")
        hl.env("__GLX_VENDOR_LIBRARY_NAME", "nvidia")
        hl.env("NVD_BACKEND", "direct")
    end
end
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

        -- Translucent windows (kitty, video and fullscreen: see the rules below)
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
-- Time inverses of easeOutExpo and almostLinear: the exit is the entry reversed
hl.curve("easeInExpo",     { type = "bezier", points = { {0.7, 0},     {0.84, 0}   } })
hl.curve("almostLinearRev",{ type = "bezier", points = { {0.25, 0},    {0.5, 0.5}  } })
-- HALO's motion (docs/DESIGN.md, 2026-11-25): entrances cubic-bezier(.2,.8,.2,1); a soft settle for things that
-- land (windows opening, tiles moving) — a hair of overshoot, far less than the island's; exits accelerate
-- away (ease-in) instead of braking at the end, so closing never feels like it lingers
hl.curve("haloEnter",      { type = "bezier", points = { {0.2, 0.8},   {0.2, 1}    } })
hl.curve("haloSettle",     { type = "bezier", points = { {0.22, 1},    {0.36, 1.04} } })
hl.curve("haloExit",       { type = "bezier", points = { {0.55, 0},    {0.85, 0.35} } })
hl.curve("haloSwap",       { type = "bezier", points = { {0.3, 0.9},   {0.25, 1}   } })
-- 2026-12-11: the bar's workspace orb glide (Theme.easeGlide) — the new workspace lands with the orb's overshoot
hl.curve("haloGlide",      { type = "bezier", points = { {0.3, 1.3},   {0.4, 1}    } })

-- Animations
-- Shared rhythm with Quickshell (common/Theme.qml m*/e*): speed = ms / 100 → 1.6 fast · 3.2 enter/leave ·
-- 4.8 move · 5.6 drawer; movements with easeOutQuint (= Easing.OutQuint).
hl.animation({ leaf = "global",           enabled = true, speed = 10,  bezier = "default" })
hl.animation({ leaf = "border",           enabled = true, speed = 6,   bezier = "easeOutQuint" })
-- Windows follow the same rule as the menus: they enter/move with easeOutExpo (like
-- workspaces and menus, no bounce) and close quickly (~200 ms), shrinking while they fade
hl.animation({ leaf = "windows",          enabled = true, speed = 4.8, bezier = "easeOutQuint" })
hl.animation({ leaf = "windowsIn",        enabled = true, speed = 4.8, bezier = "easeOutQuint",  style = "popin 90%" })
hl.animation({ leaf = "windowsOut",       enabled = true, speed = 2.4, bezier = "easeOutQuint", style = "popin 90%" })
hl.animation({ leaf = "windowsMove",      enabled = true, speed = 4.8, bezier = "easeOutQuint" })
hl.animation({ leaf = "fadeIn",           enabled = true, speed = 3.2, bezier = "md3_decel" })
hl.animation({ leaf = "fadeOut",          enabled = true, speed = 1.6, bezier = "quick" })
hl.animation({ leaf = "fade",             enabled = true, speed = 3.2, bezier = "quick" })
hl.animation({ leaf = "layers",           enabled = true, speed = 3.2, bezier = "easeOutQuint" })
-- Layers with the same curve/speed as workspaces. Menus (and the bar, notifications)
-- slide in from the top; layers that must not slide have their own layer rule
-- (anim-popin, anim-fade). A layer rule sets both the entry AND the exit style, which is why
-- menus don't use one: that way they can close with a different style than they opened with.
-- 2026-11-12: drawer panels (DropPanel, music) animate themselves out from under the bar
-- (layer rule anim-drop = fade only); other layers appear in place with a slight zoom,
-- slower, without sliding (sliding from the top went through the translucent bar)
hl.animation({ leaf = "layersIn",         enabled = true, speed = 5.6, bezier = "easeOutQuint",  style = "popin 94%" })
-- On close: short (~200 ms), with a curve that starts fast so it's felt at once.
-- It shrinks in place while it fades (it doesn't rise: Hyprland draws closing layers
-- above everything and it would pass over the bar)
hl.animation({ leaf = "layersOut",        enabled = true, speed = 3.2, bezier = "easeOutQuint", style = "popin 96%" })
hl.animation({ leaf = "fadeLayersIn",     enabled = true, speed = 5.6, bezier = "almostLinear" })  -- a fade that shows more than the slide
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

-- Workspace gesture (2026-11-14): apply_settings() sets it from Settings → Input → Touchpad gestures
-- (settings.json gestures.swipe / gestures.fingers; the direction is hypr.gestures.workspace_swipe_invert)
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

-- What the settings panel sets (gaps, borders, opacity, blur, animations, keyboard,
-- mouse, touchpad) goes on top of the above. Global: the panel calls it live with
-- `hyprctl eval 'apply_settings()'` after rebuilding settings.lua.
-- Reduce motion (Settings → Display, settings.json ui.reduce_motion, 2026-11-15): windows and layers
-- appear at full size (popin 100% = fade only), workspaces fade instead of sliding, and moving
-- windows is instant. Always set, so turning it off brings back the above.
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
    -- 2026-12-11: the new workspace slides in further (20 %) and lands with the orb's overshoot (haloGlide,
    -- .42 s), so the bar's orb and the screen move as one; the old one still leaves on haloSwap
    hl.animation({ leaf = "workspacesIn",  enabled = true, speed = 4.2, bezier = "haloGlide", style = r and "fade" or "slidefade 20%" })
    hl.animation({ leaf = "workspacesOut", enabled = true, speed = 3.6, bezier = "haloSwap", style = r and "fade" or "slidefade 20%" })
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
    -- always set (not only when turning it on): so leaving focus mode brings it back to false
    hl.config({ decoration = { dim_inactive = focus_mode(), dim_strength = 0.45 } })
    -- game mode (2026-12-20): game-mode.sh applies it live with `hyprctl eval 'apply_settings()'` — no reload, which
    -- in the middle of a game's start (with a modeset) left Cookie Clicker black, and wakes the NVIDIA GPU. So both
    -- ways are set here every time: leaving brings back the user's values.
    local hy = type(s.hypr) == "table" and s.hypr or {}
    local function val(t, k, d) if type(t) == "table" and t[k] ~= nil then return t[k] end return d end
    if game_mode() then
        hl.config({
            animations = { enabled = false },
            -- tearing only in "full" and only for windows with the "game-tearing" rule (immediate): less latency;
            -- "auto" and "cool" keep vsync (fewer frames, less heat; 2026-12-20: the governor handles the rest)
            general    = { allow_tearing = game_style() == "full" },
            decoration = { active_opacity = 1.0, inactive_opacity = 1.0,
                           blur = { enabled = false }, shadow = { enabled = false } },
        })
    else
        hl.config({
            animations = { enabled = val(hy.animations, "enabled", true) },
            general    = { allow_tearing = val(hy.general, "allow_tearing", false) },
            decoration = { active_opacity = val(hy.decoration, "active_opacity", 0.85),
                           inactive_opacity = val(hy.decoration, "inactive_opacity", 0.75) },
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
-- Plugins (2026-12-03): ~/.config/hypr/plugins.lua, written by quickshell/halo/tools/plugins.py sync from the
-- installed + enabled HALO plugins: their keys (bound here like ours, editable in Settings → Keys), their window
-- rules and their panels' layers (closed on a click outside, below). apply_plugins() reads it again (plugins.py
-- runs `hyprctl eval 'apply_plugins()'` after any change); an uninstalled plugin leaves nothing bound.
local plugin_cfg = { binds = {}, rules = {}, layers = {} }
local function load_plugins()
    local ok, t = pcall(dofile, os.getenv("HOME") .. "/.config/hypr/plugins.lua")
    plugin_cfg = { binds = {}, rules = {}, layers = {} }
    if ok and type(t) == "table" then
        for _, k in ipairs({ "binds", "rules", "layers" }) do
            if type(t[k]) == "table" then plugin_cfg[k] = t[k] end
        end
    end
end
load_plugins()
local function all_binds()
    local all = {}
    for _, b in ipairs(bind_list) do all[#all + 1] = b end
    for _, b in ipairs(plugin_cfg.binds) do
        if type(b.keys) == "string" and type(b.cmd) == "string" and type(b.desc) == "string" then
            all[#all + 1] = { keys = b.keys, action = hl.dsp.exec_cmd(b.cmd), opts = { desc = b.desc } }
        end
    end
    return all
end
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
    local list = all_binds()
    for _, b in ipairs(list) do
        local d = b.opts.desc
        if d then count[d] = (count[d] or 0) + 1 end
    end
    for _, h in ipairs(bind_live) do pcall(function() h:remove() end) end
    bind_live = {}
    local out = {}
    for _, b in ipairs(list) do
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
-- Super+M opens the power menu (log out with confirmation); Shift logs out directly
bind(mainMod .. " + M", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/power-menu.sh"), { desc = "System: Power menu" })
bind(mainMod .. " + SHIFT + M", hl.dsp.exit(), { desc = "System: Log out (no confirmation)" })
bind(mainMod .. " + E", hl.dsp.exec_cmd(fileManager), { desc = "Apps: File manager" })
bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }), { desc = "Windows: Toggle floating" })
bind(mainMod .. " + SPACE", hl.dsp.exec_cmd(menu), { desc = "Apps: Launcher" })
bind(mainMod .. " + W", hl.dsp.exec_cmd("~/.config/hypr/scripts/app.sh browser"), { desc = "Apps: Browser" })
bind(mainMod .. " + U", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/setups-menu.sh"), { desc = "Apps: Setups (open a set of apps across workspaces)" })
bind(mainMod .. " + F", hl.dsp.window.fullscreen(), { desc = "Windows: Fullscreen" })
bind(mainMod .. " + B", hl.dsp.exec_cmd("hyprpicker -a"), { desc = "Tools: Color picker" })
-- Clipboard history (cliphist, in the Quickshell launcher)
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
-- Screenshots (HALO, 2026-11-25): halo/capture frame + popup; by default it only copies to the clipboard
bind(mainMod .. " + S", hl.dsp.exec_cmd(
    "sh -lc '~/.config/quickshell/halo/tools/screenshot.sh'"
), { desc = "Tools: Screenshot (copies it)" })

-- Focus with mainMod + arrows
bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }),  { desc = "Windows: Focus" })
bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }), { desc = "Windows: Focus" })
bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }),    { desc = "Windows: Focus" })
bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }),  { desc = "Windows: Focus" })

-- Move a window with mainMod + SHIFT + arrows, resize with mainMod + CTRL + arrows
-- Ordered list (not pairs): so ← → ↑ ↓ come out in that order in the keybinding sheet (Super+H)
local dirs = { { "left", -40, 0 }, { "right", 40, 0 }, { "up", 0, -40 }, { "down", 0, 40 } }
for _, d in ipairs(dirs) do
    local dir = d[1]
    bind(mainMod .. " + SHIFT + " .. dir, hl.dsp.window.move({ direction = dir }), { desc = "Windows: Move" })
    bind(mainMod .. " + CTRL + " .. dir,  hl.dsp.window.resize({ x = d[2], y = d[3], relative = true }), { repeating = true, desc = "Windows: Resize" })
end

-- Dwindle: pseudotile and rotate the split
bind(mainMod .. " + P", hl.dsp.window.pseudo(), { desc = "Windows: Pseudotile" })
bind(mainMod .. " + J", hl.dsp.layout("togglesplit"), { desc = "Windows: Rotate split" })

-- Workspaces 1-10 (0 = 10). With CTRL the window goes without following it
for i = 1, 10 do
    local key = i % 10
    bind(mainMod .. " + " .. key,          hl.dsp.focus({ workspace = i }),                           { desc = "Workspaces: Go to workspace" })
    bind(mainMod .. " + SHIFT + " .. key,  hl.dsp.window.move({ workspace = i }),                     { desc = "Workspaces: Move window and follow" })
    bind(mainMod .. " + CTRL + " .. key,   hl.dsp.window.move({ workspace = i, follow = false }),     { desc = "Workspaces: Move window and stay" })
end

-- Several monitors: Super+. = go to the next one, Super+Shift+. = take the window (does nothing with one)
bind(mainMod .. " + period", function()
    local ws = next_monitor_ws(); if ws then hl.dispatch(hl.dsp.focus({ workspace = ws })) end
end, { desc = "Monitors: Focus next monitor" })
bind(mainMod .. " + SHIFT + period", function()
    local ws = next_monitor_ws(); if ws then hl.dispatch(hl.dsp.window.move({ workspace = ws })) end
end, { desc = "Monitors: Move window to next monitor" })

-- Scratchpad: Super+X shows/hides it, Super+Shift+S sends the window there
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
-- Software brightness (hyprsunset gamma, see brightness.sh: the OMEN's backlight doesn't respond)
-- The OSD (quickshell/osd) only sees volume changes; brightness is asked for over IPC
local brightness = "~/.config/quickshell/halo/backends/brightness.sh"
local osd_brightness = " && quickshell ipc -c halo call osd brightness"
bind("XF86MonBrightnessUp",  hl.dsp.exec_cmd(brightness .. " up 5" .. osd_brightness),   { locked = true, repeating = true, desc = "Media: Brightness up / down" })
bind("XF86MonBrightnessDown",hl.dsp.exec_cmd(brightness .. " down 5" .. osd_brightness), { locked = true, repeating = true, desc = "Media: Brightness up / down" })

-- Lid (2026-11-14): only acts if Settings → Power → Lid isn't "suspend" (lid-inhibit.service; see scripts/lid.sh)
bind("switch:on:Lid Switch",  hl.dsp.exec_cmd("~/.config/hypr/scripts/lid.sh close"), { locked = true })
bind("switch:off:Lid Switch", hl.dsp.exec_cmd("~/.config/hypr/scripts/lid.sh open"),  { locked = true })
bind("XF86AudioNext",  hl.dsp.exec_cmd("playerctl next"),       { locked = true, desc = "Media: Next / previous track" })
bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, desc = "Media: Play / pause" })
bind("XF86AudioPlay",  hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, desc = "Media: Play / pause" })
bind("XF86AudioPrev",  hl.dsp.exec_cmd("playerctl previous"),   { locked = true, desc = "Media: Next / previous track" })

-- Themes and wallpapers centre (quickshell theme-center): light/dark + wallpapers
bind("SUPER + SHIFT + T", hl.dsp.exec_cmd("~/.config/hypr/scripts/theme-center.sh"), { desc = "System: Themes and wallpapers" })
-- System settings panel (screen, windows, input, power, notifications, bar)
bind(mainMod .. " + I", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/settings-menu.sh"), { desc = "System: Settings" })
-- Control centre: toggles, volume, brightness, music and battery in one panel (quickshell/control-menu)
bind(mainMod .. " + N", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/control-menu.sh"), { desc = "System: Control center" })
bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd("quickshell ipc -c halo call notif reply"), { desc = "Notifications: Reply to latest message" })

-- Record the screen (again to stop; also click "REC" in the bar)
bind(mainMod .. " + R",         hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/record.sh"),        { desc = "Tools: Record screen (again to stop)" })
bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/record.sh region"), { desc = "Tools: Record a region" })

-- Overview: every workspace with its windows as thumbnails (click to go, drag to move)
bind(mainMod .. " + TAB", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/qs-menu.sh overview"), { desc = "Workspaces: Overview" })
-- Keybinding sheet: reads the descriptions (desc) of these binds with hyprctl binds
bind(mainMod .. " + H", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/qs-menu.sh keys-menu"), { desc = "System: Keyboard shortcuts" })
-- Game mode (see game_mode() above): again to leave
bind(mainMod .. " + G", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/game-mode.sh"), { desc = "System: Game mode" })
-- Focus mode (see focus_mode() above) and awake mode (no dimming, locking or screen off)
bind(mainMod .. " + D", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/focus-mode.sh"), { desc = "System: Focus mode" })
bind(mainMod .. " + A", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/awake-mode.sh"), { desc = "System: Awake mode (screen stays on)" })
-- Lofi mode: focus + warm light + lofi radio + rain on the desktop (halo/backends/lofi-mode.sh)
bind(mainMod .. " + SHIFT + D", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/lofi-mode.sh"), { desc = "System: Lofi mode (focus, warm light, lofi radio, rain)" })
-- Shelf on the left edge (~/.config/quickshell/shelf): also opens by dragging something to the edge
bind(mainMod .. " + Y", hl.dsp.exec_cmd("quickshell ipc -c halo call shelf toggle"), { desc = "Tools: Shelf (drag files to the left edge)" })
bind(mainMod .. " + SHIFT + Y", hl.dsp.exec_cmd("quickshell ipc -c halo call shelf paste"), { desc = "Tools: Add clipboard to shelf" })
bind(mainMod .. " + SHIFT + X", hl.dsp.exec_cmd("~/.config/quickshell/halo/tools/screensaver.sh preview"), { desc = "System: Screensaver" })
bind(mainMod .. " + O", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/privacy-menu.sh"), { desc = "Privacy: Menu (mic, camera, DNS shield)" })
bind(mainMod .. " + SHIFT + G", hl.dsp.exec_cmd("~/.config/hypr/scripts/ghost-mode.sh"), { desc = "Privacy: Ghost mode (VPN, encrypted DNS, new MAC/hostname)" })
bind(mainMod .. " + Escape", hl.dsp.exec_cmd("~/.config/hypr/scripts/panic.sh"), { desc = "Privacy: Panic (mute mic, unplug camera, wipe clipboard, lock)" })
bind("CTRL + SHIFT + Escape", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/qs-menu.sh sysmon-menu center"), { desc = "System: System monitor" })

-- Window switcher with thumbnails: Alt+Tab opens/advances, Alt+Shift+Tab goes back,
-- releasing Alt jumps to the chosen one (also Enter / click)
bind("ALT + TAB",         hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/window-switcher.sh"),      { desc = "Windows: Switch window" })
bind("ALT + SHIFT + TAB", hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/window-switcher.sh prev"), { desc = "Windows: Switch window (back)" })
bind("ALT + ALT_L",       hl.dsp.exec_cmd("~/.config/quickshell/halo/backends/window-switcher.sh confirm"), { release = true, transparent = true })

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

-- Kitty already makes its own background translucent (background_opacity): the text stays sharp
hl.window_rule({
    name    = "kitty-own-opacity",
    match   = { class = "^(kitty)$" },
    opacity = "1.0 override 1.0 override",
})

-- Browser a bit more opaque so web pages read well
hl.window_rule({
    name    = "browser-opacity",
    match   = { class = "^(zen|zen-browser|firefox|chromium|google-chrome)$" },
    opacity = "0.92 override 0.85 override",
})

-- Games: immediate presentation (tearing). Only works with allow_tearing, which game mode turns on
hl.window_rule({
    name      = "game-tearing",
    match     = { class = "^(steam_app_.*|gamescope)$" },
    immediate = true,
})

-- Video, images and games always opaque
hl.window_rule({
    name   = "media-opaque",
    match  = { class = "^(mpv|vlc|imv|feh|org.gnome.Loupe|gimp|krita|steam_app_.*|gamescope)$" },
    opaque = true,
})
-- Picture-in-Picture (Zen/Firefox/Chromium): floating, opaque, on every workspace,
-- bottom right, without stealing focus and keeping its aspect ratio when resized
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

-- No lock or screen off while a window is fullscreen (video, games)
hl.window_rule({
    name         = "idle-inhibit-fullscreen",
    match        = { class = ".*" },
    idle_inhibit = "fullscreen",
})

-- Dialogs (open/save file, permissions...) floating and centred instead of tiled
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

-- btop floating (click CPU/RAM in the bar) and the Proton VPN login (Wi-Fi menu)
hl.window_rule({
    name   = "btop-float",
    match  = { class = "^(btop-float|proton-signin)$" },
    float  = true,
    size   = "1200 750",
    center = true,
})

-- Pinned screenshot (Pin button of the screenshot notice, halo/capture/Pin.qml): floating, on every
-- workspace, opaque and bottom right
hl.window_rule({
    name    = "shot-pin",
    match   = { title = "^(Pinned screenshot)$" },
    float   = true,
    pin     = true,
    opacity = "1.0 override 1.0 override",
    move    = "monitor_w-window_w-32 monitor_h-window_h-32",
})

-- Thunar (Super+E) floating and centred, out of the tiling
hl.window_rule({
    name   = "thunar-float",
    match  = { class = "^([Tt]hunar)$" },
    float  = true,
    size   = "1200 750",
    center = true,
})

-- Settings and utility panels: floating and centred, there's no point tiling them
hl.window_rule({
    name   = "settings-float",
    match  = { class = "^(blueman-manager|\\.blueman-manager-wrapped|blueman-adapters|nm-connection-editor|kvantummanager|qt5ct|qt6ct|nwg-look|com\\.github\\.wwmm\\.easyeffects|timeshift-gtk|protonvpn-app)$" },
    float  = true,
    size   = "1000 680",
    center = true,
})

-- The portal's file chooser (when the title doesn't match dialogs-title)
hl.window_rule({
    name   = "portal-file-chooser",
    match  = { class = "^(xdg-desktop-portal-gtk|org\\.freedesktop\\.impl\\.portal\\..*)$" },
    float  = true,
    size   = "1000 640",
    center = true,
})

-- Admin password prompt (polkit): centred, dims the rest and keeps focus
hl.window_rule({
    name         = "polkit-dialog",
    match        = { class = "^(hyprpolkitagent|org\\.hyprland\\.polkitagent|polkit-.*)$" },
    float        = true,
    center       = true,
    dim_around   = true,
    stay_focused = true,
})

-- Small browser windows (library, downloads, extension popups like Proton Pass)
hl.window_rule({
    name   = "browser-popups",
    match  = { class = "^(zen|zen-browser|firefox)$", title = "^(Library|Biblioteca|Extension: .*|Extensión: .*)" },
    float  = true,
    center = true,
})

-- Steam: the main window tiles; friends, settings and notices float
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

-- Telegram's photo and video viewer: fullscreen over the rest, without the tiling animation
hl.window_rule({
    name   = "telegram-viewer",
    match  = { class = "^(org\\.telegram\\.desktop|TelegramDesktop)$", title = "^(Media viewer|Visor multimedia)$" },
    float  = true,
    opaque = true,
    no_anim = true,
})

-- The other menus slide in from the top: those are the default styles for
-- layersIn/layersOut (see Animations). These layers must not slide:
hl.layer_rule({ name = "anim-popin", match = { namespace = "^window-switcher$" }, animation = "popin 90%" })
hl.layer_rule({ name = "anim-fade",  match = { namespace = "^awww-daemon$" },     animation = "fade" })
hl.layer_rule({ name = "anim-osd",   match = { namespace = "^osd$" },             animation = "slide right" })
hl.layer_rule({ name = "anim-overview", match = { namespace = "^overview$" },     animation = "fade" })
-- Drawer panels: they come out from under the bar animating themselves (common/DropPanel.qml);
-- Hyprland only fades the layer (with slide top they went through the translucent bar)
hl.layer_rule({ name = "anim-drop", match = { namespace = "^((wifi|bt|audio|battery|calendar|power|keys|sysmon|privacy|setups|control)-menu|hub|plugin-[a-z0-9-]+)$" }, animation = "fade" })
hl.layer_rule({ name = "anim-welcome", match = { namespace = "^welcome-menu$" },  animation = "popin 90%" })   -- centred: doesn't drop from the top
-- Screensaver (scripts/screensaver.sh): above the bar (lower order = higher), no entry animation (it does its own fade)
hl.layer_rule({ name = "screensaver", match = { namespace = "^(screensaver|boot-intro)$" }, order = -20, no_anim = true })
-- light ↔ dark crossfade (quickshell themefade/ThemeFade.qml, 2026-12-16): a still of the screen that must be
-- there at once and leave by its own fade, never pop in
hl.layer_rule({ name = "theme-fade", match = { namespace = "^theme-fade$" }, no_anim = true })
hl.layer_rule({ name = "anim-shot-popup", match = { namespace = "^shot-popup$" },  animation = "slide right" })

-- Blur behind the bar, panels and notifications
hl.layer_rule({ name = "blur-waybar", match = { namespace = "^(bar|waybar)$" }, blur = true, blur_popups = true, ignore_alpha = 0, order = -10 })  -- the bar above the menus (see below)
hl.layer_rule({ name = "blur-panels", match = { namespace = "^(launcher|window-switcher|theme-center|[a-z]+-menu|hub|osd|overview|shot-popup|shelf)$" }, blur = true, ignore_alpha = 0 })
hl.layer_rule({ name = "blur-notifications", match = { namespace = "^notifications$" }, blur = true, ignore_alpha = 0.1 })
-- Desktop sticky notes: a fullscreen layer, blurred only under the notes
hl.layer_rule({ name = "blur-desktop-notes", match = { namespace = "^desktop-notes$" }, blur = true, ignore_alpha = 0.05 })
-- Notices come in from the right (the cards animate inside the layer, which only fades)
hl.layer_rule({ name = "anim-notifications", match = { namespace = "^notifications$" }, animation = "fade" })

-- The bar is on the overlay layer (like the menus) and above them (order), so
-- menus come out from under the bar. Overlay layers are drawn above
-- fullscreen windows, so the bar hides itself (the Quickshell bar's setHidden IPC)
-- while the active workspace has a fullscreen window.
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
-- A freshly (re)started bar is always visible
hl.on("layer.opened", function(l)
    if l and l.namespace == "bar" then bar_hidden = false; sync_bar() end
end)

-- Close the dropdown menus (Quickshell panels: audio, wifi, bluetooth, battery, calendar,
-- music...) on a click outside. On Wayland each menu only gets clicks inside
-- its own surface, so Hyprland does it: a mouse bind that doesn't consume the click; if it lands
-- outside the menu, it closes it. If it lands on the bar, it closes after 0.3 s and only if
-- it is still the same process: that way the menu's own module closes it (without reopening it)
-- and the new menu that another module opens isn't killed.
-- Quickshell panels: the layer's namespace is the name of its config (quickshell -n -c NAME)
local qs_panels = { "window-switcher", "theme-center", "wifi-menu", "bt-menu",
                    "audio-menu", "battery-menu", "calendar-menu", "power-menu", "settings-menu", "keys-menu",
                    "welcome-menu", "sysmon-menu", "privacy-menu", "setups-menu", "control-menu", "hub" }
local menus = {
                -- the launcher is a permanent service: it is hidden through IPC
                { namespace = "launcher", close = "quickshell ipc -c halo call launcher close",
                  bar_close = "quickshell ipc -c halo call launcher close" },
                -- the notification centre lives in the notification service: it's closed through IPC,
                -- never by killing its process (bar_close: what happens if the click lands on the bar)
                { namespace = "notifications-menu", close = "quickshell ipc -c halo call notif closeCenter",
                  bar_close = "sh -c 'sleep 0.3; quickshell ipc -c halo call notif closeCenter'" } }
-- Drawer panels (common/DropPanel.qml): asked through IPC to slide up under the bar
-- before leaving; if they don't answer, pkill as always
local drawer_panels = { ["wifi-menu"] = true, ["bt-menu"] = true, ["audio-menu"] = true,
                        ["battery-menu"] = true, ["calendar-menu"] = true, ["power-menu"] = true, ["keys-menu"] = true,
                        ["sysmon-menu"] = true, ["privacy-menu"] = true, ["setups-menu"] = true,
                        ["control-menu"] = true, ["hub"] = true }
-- Parts of the rice shell (rice.service, 2026-11-16): namespace → IPC target. They are ALWAYS closed by
-- IPC: their layer's pid is the whole shell, so the pid-kill below must never see them. If rice isn't
-- running the same panel runs alone (quickshell -c NAME, target "panel") and the fallbacks apply.
-- HALO (2026-11-25): same namespaces, IPC on -c halo; privacy and settings are parts too now.
local rice_parts = { ["hub"] = "hub", ["power-menu"] = "power", ["keys-menu"] = "keys",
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
        -- click on the bar: wait in case the clicked module already closes/replaces it (qs-menu.sh)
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
-- plugin panels (plugins.lua layers): closed through the shell's "plugin" IPC, like the parts
local plugin_menus = {}
local function plugin_menu_list()
    plugin_menus = {}
    for _, l in ipairs(plugin_cfg.layers) do
        if type(l.namespace) == "string" and type(l.close) == "string" then
            plugin_menus[#plugin_menus + 1] = { namespace = l.namespace, close = l.close, bar_close = "sh -c \"sleep 0.25; " .. l.close .. "\"" }
        end
    end
end
plugin_menu_list()
local function close_menus_on_outside_click()
    local p = hl.get_cursor_pos()
    if not p then return end
    local on_bar = false
    for _, l in ipairs(hl.get_layers({ namespace = "bar" })) do if inside(p, l) then on_bar = true end end
    local pids = {}
    local all = {}
    for _, m in ipairs(menus) do all[#all + 1] = m end
    for _, m in ipairs(plugin_menus) do all[#all + 1] = m end
    for _, m in ipairs(all) do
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

-- Plugins (2026-12-03, see load_plugins above): read plugins.lua again and apply it — keys, window rules (each
-- one named plugin-ID-N; a rule of a plugin that is gone is switched off), the panels closed on a click outside
local plugin_rules = {}
local function apply_plugin_rules()
    local want = {}
    for _, r in ipairs(plugin_cfg.rules) do
        if type(r.name) == "string" and type(r.title) == "string" then
            want[r.name] = true
            if plugin_rules[r.name] then
                pcall(function() plugin_rules[r.name]:set_enabled(true) end)
            else
                local spec = { name = r.name, match = { title = r.title } }
                if type(r.class) == "string" then spec.match.class = r.class end
                if r.float then spec.float = true end
                if r.center then spec.center = true end
                if type(r.size) == "string" then spec.size = r.size end
                local ok, h = pcall(hl.window_rule, spec)
                if ok and h then plugin_rules[r.name] = h end
            end
        end
    end
    for name, h in pairs(plugin_rules) do
        if not want[name] then pcall(function() h:set_enabled(false) end) end
    end
end
apply_plugin_rules()
function apply_plugins()
    load_plugins()
    apply_plugin_rules()
    plugin_menu_list()
    apply_binds()
end
