# Mockups

`img/` holds renders of the approved mockups at 1440×900 — use them as the visual reference.
The `.dc.html` files are their source (Claude design-canvas format: HTML + a small logic class);
they need the canvas runtime to run, so read them for exact values (colours, sizes, timings,
behaviour) rather than opening them in a browser. Live, clickable version:
https://claude.ai/artifact/C2sDouTigL6mYZaxcrgu34

| file | image(s) | screen |
|---|---|---|
| Welcome.dc.html  | 01-welcome | boot → welcome |
| Main.dc.html     | 02-desktop, 02b-desktop-lofi-shelf | desktop, bar, island, notifications |
| Launcher.dc.html | 03-launcher, 03b-launcher-actions | launcher / command palette |
| Control.dc.html  | 04-hub-today, 04b-hub-control, 04c-hub-system | hub |
| Privacy.dc.html  | 05-privacy | privacy, ghost, panic |
| Music.dc.html    | 06-music-light | music menu (light theme) |
| Capture.dc.html  | 07-capture-frame, 07b-capture-popup | screenshot flow |
| Overview.dc.html | 08-overview-setups | overview + setups |
| Lock.dc.html     | 09-lock, 09b-lock-typing | lock screen |
| Switcher.dc.html | 10-switcher | Alt+Tab window switcher |
| Keys.dc.html     | 11-keys, 11b-keys-filter | keyboard shortcuts (SUPER+H) |
| Themes.dc.html   | 12-themes, 12b-themes-light-wall-colours | theme centre (SUPER+SHIFT+T) |
| Repo.dc.html     | 13-repo, 13b-repo-merge-simulation | repo viewer (SUPER+K) |
| Rescue.dc.html   | 14-rescue, 14b-rescue-log, 14c-rescue-safe-mode | rescue banner after a crash loop |
| Settings.dc.html | 15-settings-power, 15b-settings-windows, 15c-settings-system-reset | settings (SUPER+I) |

Sample data in the mockups (events, domains, lyrics, `[track title]`) is placeholder: real data
comes from the backends listed in `../FEATURES.md`.
