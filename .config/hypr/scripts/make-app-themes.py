#!/usr/bin/env python3
"""Temas de apps sin sistema de colores propio, generados con la paleta activa (theme/kitty.conf).
Lo llama apply-theme.sh en cada cambio de tema.

- ncspot: bloque [theme] entre marcas en ~/.config/ncspot/config.toml (el resto del fichero se respeta).
  Fondo "default" = el del terminal (transparente en kitty). Se lee al arrancar ncspot (o con :reload).
- Telegram: ~/.local/share/hypr-themes/telegram/hypr.tdesktop-theme (zip con colors.tdesktop-theme y
  un fondo liso). Telegram solo cambia de tema al abrir el fichero (vista previa → Apply):
      telegram-desktop ~/.local/share/hypr-themes/telegram/hypr.tdesktop-theme
  Monocromo como el resto: lo activo/seleccionado = invertido (fondo del color del texto), burbujas
  planas sin sombra, enlaces en el azul apagado de la paleta.
"""
import io
import os
import re
import struct
import sys
import zipfile
import zlib

HOME = os.path.expanduser("~")
PALETTE = os.path.join(HOME, ".config/hypr/theme/kitty.conf")


def read_kitty(path):
    c = {}
    for line in open(path):
        m = re.match(r"\s*(\w+)\s+(#[0-9a-fA-F]{6})\b", line)
        if m:
            c[m.group(1)] = m.group(2).lower()
    return c


def rgb(h):
    h = h.lstrip("#")
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def hexc(t):
    return "#%02x%02x%02x" % tuple(max(0, min(255, round(v))) for v in t)


def mix(a, b, t):
    """a → b en proporción t (0 = a, 1 = b)"""
    ra, rb = rgb(a), rgb(b)
    return hexc([ra[i] + (rb[i] - ra[i]) * t for i in range(3)])


# ---------------- ncspot ----------------
def ncspot(c):
    path = os.path.join(HOME, ".config/ncspot/config.toml")
    if not os.path.isdir(os.path.dirname(path)):
        return
    bg, fg = c["background"], c["foreground"]
    muted = mix(bg, fg, 0.55)
    block = f"""# >>> hypr theme (generado por ~/.config/hypr/scripts/make-app-themes.py; no editar)
[theme]
background = "terminal default"
primary = "{fg}"
secondary = "{muted}"
title = "{fg}"
playing = "{c.get('color4', fg)}"
playing_selected = "{bg}"
playing_bg = "terminal default"
highlight = "{bg}"
highlight_bg = "{fg}"
error = "{bg}"
error_bg = "{c.get('color1', fg)}"
statusbar = "{fg}"
statusbar_progress = "{fg}"
statusbar_bg = "{mix(bg, fg, 0.12)}"
cmdline = "{fg}"
cmdline_bg = "terminal default"
search_match = "{c.get('color1', fg)}"
# <<< hypr theme
"""
    old = open(path).read() if os.path.exists(path) else ""
    old = re.sub(r"# >>> hypr theme.*?# <<< hypr theme\n?", "", old, flags=re.S)
    if re.search(r"^\[theme\]", old, flags=re.M):
        print("ncspot: config.toml ya tiene su propio [theme]; no se toca", file=sys.stderr)
        return
    # El bloque va al final: en TOML, lo que siga a [theme] caería dentro de esa tabla
    new = (old.rstrip("\n") + "\n\n" if old.strip() else "") + block
    if new != old:
        open(path, "w").write(new)


# ---------------- Telegram ----------------
def png_solid(color, size=64):
    r, g, b = rgb(color)
    raw = b"".join(b"\x00" + bytes((r, g, b)) * size for _ in range(size))

    def chunk(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))


def telegram(c):
    bg, fg = c["background"], c["foreground"]
    dark = sum(rgb(bg)) < sum(rgb(fg))
    surface = mix(bg, fg, 0.07)
    hover = mix(bg, fg, 0.12)
    border = mix(bg, fg, 0.22)
    muted = mix(bg, fg, 0.55)
    sel = mix(bg, fg, 0.16)
    bubble_in = mix(bg, fg, 0.08)
    bubble_out = mix(bg, fg, 0.16)
    red, green = c.get("color1", "#c9a0a8"), c.get("color2", "#a9c2a6")
    link = c.get("color12" if dark else "color4", fg)
    inv_over = mix(fg, bg, 0.15)
    a = lambda col, alpha: col + alpha  # noqa: E731  #rrggbb + aa

    k = {}

    def put(names, val):
        for n in names.split():
            k[n] = val

    put("windowBg boxBg menuBg titleBg titleBgActive titleButtonBg titleButtonBgActive dialogsBg introBg "
        "contactsBg emojiPanBg emojiPanCategories emojiPanHeaderBg topBarBg historyComposeAreaBg "
        "historyPinnedBg historyReplyBg historyComposeButtonBg sideBarBg mediaPlayerBg notificationBg "
        "mainMenuBg lightButtonBg outlineButtonBg filterInputActiveBg boxSearchBg dialogsForwardBg "
        "historyToDownBg windowShadowFgFallback", bg)
    put("windowFg windowFgOver windowBoldFg windowBoldFgOver windowActiveTextFg boxTextFg boxTitleFg "
        "lightButtonFg lightButtonFgOver menuIconFgOver titleButtonFgOver titleButtonFgActiveOver titleFgActive "
        "tooltipFg contactsNameFg contactsStatusFgOnline introTitleFg dialogsNameFg dialogsChatIconFg "
        "dialogsTextFgService dialogsSentIconFg dialogsNameFgOver dialogsChatIconFgOver dialogsTextFgServiceOver "
        "dialogsSentIconFgOver dialogsNameFgActive dialogsChatIconFgActive dialogsDateFgActive dialogsTextFgActive "
        "dialogsTextFgServiceActive dialogsDraftFgActive dialogsSendingIconFgActive dialogsSentIconFgActive "
        "dialogsForwardFg historyTextInFg historyTextOutFg historyCaptionInFg historyCaptionOutFg "
        "historyFileNameInFg historyFileNameOutFg historyOutIconFg historyOutIconFgSelected historyUnreadBarFg "
        "msgInServiceFg msgInServiceFgSelected msgOutServiceFg msgOutServiceFgSelected msgServiceFg "
        "msgInReplyBarColor msgOutReplyBarColor msgInReplyBarSelColor msgOutReplyBarSelColor msgInMonoFg "
        "msgOutMonoFg msgFileInBg msgFileOutBg msgFileInBgSelected msgFileOutBgSelected msgWaveformInActive "
        "msgWaveformOutActive msgWaveformInActiveSelected msgWaveformOutActiveSelected historyComposeAreaFg "
        "historyComposeIconFgOver historySendIconFg historySendIconFgOver historyReplyIconFg "
        "historyReplyCancelFgOver historyToDownFgOver sideBarTextFgActive sideBarIconFgActive mediaPlayerActiveFg "
        "mainMenuCoverFg activeButtonBg windowBgActive activeLineFg sliderBgActive filterInputBorderFg "
        "radialFg dialogsUnreadBg dialogsUnreadBgOver dialogsUnreadBgActive dialogsVerifiedIconBg "
        "dialogsVerifiedIconBgOver dialogsVerifiedIconBgActive sideBarBadgeBg profileVerifiedCheckBg "
        "outlineButtonOutlineFg cancelIconFgOver smallCloseIconFgOver boxTitleCloseFgOver "
        "boxSearchCancelIconFgOver dialogsMenuIconFgOver emojiIconFgActive", fg)
    put("activeButtonFg activeButtonFgOver windowFgActive dialogsUnreadFg dialogsUnreadFgOver "
        "dialogsUnreadFgActive dialogsVerifiedIconFg dialogsVerifiedIconFgOver dialogsVerifiedIconFgActive "
        "sideBarBadgeFg profileVerifiedCheckFg historyIconFgInverted historyFileInIconFg historyFileOutIconFg "
        "historyFileInIconFgSelected historyFileOutIconFgSelected trayCounterFgMute", bg)
    put("windowSubTextFg windowSubTextFgOver menuIconFg menuSubmenuArrowFg menuFgDisabled titleButtonFg "
        "titleButtonFgActive titleFg placeholderFg placeholderFgActive checkboxFg contactsStatusFg "
        "contactsStatusFgOver introDescriptionFg boxTitleAdditionalFg boxTitleCloseFg membersAboutLimitFg "
        "dialogsDateFg dialogsTextFg dialogsSendingIconFg dialogsDateFgOver dialogsTextFgOver "
        "dialogsSendingIconFgOver dialogsUnreadBgMuted dialogsUnreadBgMutedOver dialogsUnreadBgMutedActive "
        "dialogsMenuIconFg emojiPanHeaderFg emojiIconFg searchedBarFg historySendingOutIconFg "
        "historySendingInIconFg msgInDateFg msgInDateFgSelected msgOutDateFg msgOutDateFgSelected "
        "msgWaveformInInactive msgWaveformOutInactive msgWaveformInInactiveSelected msgWaveformOutInactiveSelected "
        "historyComposeAreaFgService historyComposeIconFg historyReplyCancelFg historyToDownFg sideBarTextFg "
        "sideBarIconFg sideBarBadgeBgMuted cancelIconFg smallCloseIconFg boxSearchCancelIconFg "
        "trayCounterBgMute", muted)
    put("windowBgOver menuBgOver lightButtonBgOver outlineButtonBgOver attentionButtonBgOver titleButtonBgOver "
        "titleButtonBgActiveOver tooltipBg contactsBgOver dialogsBgOver searchedBarBg historyUnreadBarBg "
        "historyComposeButtonBgOver historyToDownBgOver sideBarBgActive filterInputInactiveBg mainMenuCoverBg "
        "botKbBg", surface)
    put("windowBgRipple menuBgRipple lightButtonBgRipple outlineButtonBgRipple attentionButtonBgRipple "
        "dialogsRippleBg historyComposeButtonBgRipple sideBarBgRipple botKbDownBg", hover)
    put("menuSeparatorFg inputBorderFg tooltipBorderFg sliderBgInactive historyUnreadBarBorder "
        "msgInBgSelected msgOutBgSelected msgServiceBgSelected dialogsRippleBgActive mediaPlayerInactiveFg", border)
    put("dialogsBgActive", sel)
    put("msgInBg", bubble_in)
    put("msgOutBg", bubble_out)
    put("msgServiceBg", a(surface, "dd"))
    put("activeButtonBgOver msgFileInBgOver msgFileOutBgOver", inv_over)
    put("activeButtonBgRipple", mix(fg, bg, 0.3))
    put("activeButtonSecondaryFg activeButtonSecondaryFgOver", mix(bg, fg, 0.35))
    put("historyLinkInFg historyLinkOutFg historyLinkInFgSelected historyLinkOutFgSelected windowActiveTextFg", link)
    put("activeLineFgError attentionButtonFg attentionButtonFgOver boxTextFgError introErrorFg dialogsDraftFg "
        "dialogsDraftFgOver historyCallArrowMissedInFg titleButtonCloseBgOver trayCounterBg", red)
    put("boxTextFgGood historyCallArrowInFg", green)
    put("titleButtonCloseFgOver trayCounterFg msgImgReplyBarColor msgDateImgFg stickerPanDeleteFg "
        "historyForwardChooseFg", "#ffffff")
    put("msgInShadow msgOutShadow msgInShadowSelected msgOutShadowSelected titleShadow", "#00000000")
    put("windowShadowFg imageBg", "#000000")
    put("shadowFg", "#00000018")
    put("layerBg photoCropFadeBg", "#0000007f")
    put("msgDateImgBg", "#00000054")
    put("historyForwardChooseBg", "#0000004c")
    put("historyToDownShadow", "#00000040")
    put("stickerPanDeleteBg", "#000000cc")
    put("radialBg", "#00000056")
    put("scrollBarBg historyScrollBarBg", a(fg, "53"))
    put("scrollBarBgOver historyScrollBarBgOver", a(fg, "7a"))
    put("scrollBg historyScrollBg", a(fg, "1a"))
    put("scrollBgOver historyScrollBgOver", a(fg, "2c"))
    put("msgSelectOverlay msgStickerOverlay", a(fg, "30"))

    colors = "// Generado por ~/.config/hypr/scripts/make-app-themes.py con la paleta activa\n" + \
        "".join(f"{n}: {v};\n" for n, v in sorted(k.items()))
    out_dir = os.path.join(HOME, ".local/share/hypr-themes/telegram")
    os.makedirs(out_dir, exist_ok=True)
    out = os.path.join(out_dir, "hypr.tdesktop-theme")
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w", zipfile.ZIP_DEFLATED) as z:
        # fecha fija: mismo tema = mismos bytes (así no se reescribe sin cambios)
        z.writestr(zipfile.ZipInfo("colors.tdesktop-theme", (2020, 1, 1, 0, 0, 0)), colors, zipfile.ZIP_DEFLATED)
        z.writestr(zipfile.ZipInfo("tiled.png", (2020, 1, 1, 0, 0, 0)), png_solid(mix(bg, fg, 0.03)))   # fondo liso
    data = buf.getvalue()
    if not os.path.exists(out) or open(out, "rb").read() != data:
        open(out + ".tmp", "wb").write(data)
        os.replace(out + ".tmp", out)


if __name__ == "__main__":
    pal = read_kitty(PALETTE)
    if "background" not in pal or "foreground" not in pal:
        sys.exit("paleta sin background/foreground: " + PALETTE)
    for fn in (ncspot, telegram):
        try:
            fn(pal)
        except Exception as e:  # una app no debe romper el cambio de tema
            print(f"{fn.__name__}: {e}", file=sys.stderr)
