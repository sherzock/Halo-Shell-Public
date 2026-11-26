-- Machine profile (hyprland.lua load_host()): HP OMEN MAX 16 (DMI product "OMEN MAX Gaming Laptop 16-ah0xxx").
-- The file name is the DMI product name in lowercase with dashes; a machine without its own file gets default.lua.
return {
    name = "OMEN MAX 16",
    -- the laptop panel: native mode, scale, and the refresh on AC / on battery (Settings → Display can fix one)
    internal = { output = "eDP-1", mode = "2560x1600", scale = 1.25, hz_ac = 240, hz_battery = 60 },
}
