#!/usr/bin/env bash
# ==============================================================================
# TORLIS OS - GELİŞMİŞ XFCE MODİFİKASYON GÜNCELLEMESİ (GitHub Dağıtım Paketi)
# Kullanım 1 (GitHub'dan dağıtmak için .deb + version.txt + packages.txt üret):
#   bash torlis-xfce-guncelleme.sh --deb
#
# Kullanım 2 (Doğrudan mevcut Torlis OS sistemine uygula):
#   sudo bash torlis-xfce-guncelleme.sh
# ==============================================================================
set -e

MODE="${1:-install}"
if [ "$MODE" = "--deb" ]; then
    ROOT_DIR=$(mktemp -d /tmp/torlis-xfce-deb.XXXXXX)
    trap 'rm -rf "$ROOT_DIR"' EXIT
else
    if [ "${EUID:-$(id -u)}" -ne 0 ]; then
        echo "Doğrudan kurulum için root yetkisi gerekir: sudo bash $0" >&2
        exit 1
    fi
    ROOT_DIR=""
fi

mkdir -p \
    "$ROOT_DIR/usr/bin" \
    "$ROOT_DIR/etc/xdg/xfce4/xfconf/xfce-perchannel-xml" \
    "$ROOT_DIR/etc/skel/.config/xfce4/panel" \
    "$ROOT_DIR/etc/skel/.config/xfce4/terminal" \
    "$ROOT_DIR/etc/skel/.config/gtk-3.0"

XFCONF="$ROOT_DIR/etc/xdg/xfce4/xfconf/xfce-perchannel-xml"

# 1. GTK 3 KOYU TEMA VE İMLEÇ AYARLARI
cat << 'GTK3_CONF' > "$ROOT_DIR/etc/skel/.config/gtk-3.0/settings.ini"
[Settings]
gtk-theme-name=Arc-Dark
gtk-icon-theme-name=Papirus-Dark
gtk-font-name=DejaVu Sans 10
gtk-cursor-theme-name=Adwaita
gtk-cursor-theme-size=24
gtk-application-prefer-dark-theme=1
GTK3_CONF

# 2. XFCE YAZI TİPİ, HİNTİNG VE İKON AYARLARI
cat << 'XFCE_XSETTINGS' > "$XFCONF/xsettings.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xsettings" version="1.0">
  <property name="Net" type="empty">
    <property name="ThemeName" type="string" value="Arc-Dark"/>
    <property name="IconThemeName" type="string" value="Papirus-Dark"/>
    <property name="EnableEventSounds" type="bool" value="true"/>
  </property>
  <property name="Gtk" type="empty">
    <property name="FontName" type="string" value="DejaVu Sans 10"/>
    <property name="CursorThemeName" type="string" value="Adwaita"/>
    <property name="CursorThemeSize" type="int" value="24"/>
  </property>
  <property name="Xft" type="empty">
    <property name="Antialias" type="int" value="1"/>
    <property name="Hinting" type="int" value="1"/>
    <property name="HintStyle" type="string" value="hintmedium"/>
    <property name="RGBA" type="string" value="rgb"/>
  </property>
</channel>
XFCE_XSETTINGS

# 3. PENCERE YÖNETİCİSİ: AERO SNAP + GÖLGELER + AKICI COMPOSITOR
cat << 'XFCE_WM' > "$XFCONF/xfwm4.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfwm4" version="1.0">
  <property name="general" type="empty">
    <property name="theme" type="string" value="Arc-Dark"/>
    <property name="use_compositing" type="bool" value="true"/>
    <property name="button_layout" type="string" value="O|HMC"/>
    <property name="tile_on_move" type="bool" value="true"/>
    <property name="snap_to_border" type="bool" value="true"/>
    <property name="snap_to_windows" type="bool" value="true"/>
    <property name="show_frame_shadow" type="bool" value="true"/>
    <property name="show_dock_shadow" type="bool" value="true"/>
    <property name="box_move" type="bool" value="false"/>
    <property name="box_resize" type="bool" value="false"/>
    <property name="workspace_count" type="int" value="2"/>
  </property>
</channel>
XFCE_WM

# 4. KLAVYE KISAYOLLARI (Ctrl+Alt+T, Super, Print)
cat << 'XFCE_SHORTCUTS' > "$XFCONF/xfce4-keyboard-shortcuts.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-keyboard-shortcuts" version="1.0">
  <property name="commands" type="empty">
    <property name="default" type="empty">
      <property name="&lt;Primary&gt;&lt;Alt&gt;t" type="string" value="xfce4-terminal"/>
      <property name="Super_L" type="string" value="xfce4-popup-whiskermenu"/>
      <property name="Print" type="string" value="xfce4-screenshooter -f"/>
    </property>
    <property name="custom" type="empty">
      <property name="&lt;Primary&gt;&lt;Alt&gt;t" type="string" value="xfce4-terminal"/>
      <property name="Super_L" type="string" value="xfce4-popup-whiskermenu"/>
      <property name="Print" type="string" value="xfce4-screenshooter -f"/>
      <property name="override" type="bool" value="true"/>
    </property>
  </property>
</channel>
XFCE_SHORTCUTS

# 5. THUNAR DOSYA YÖNETİCİSİ
cat << 'XFCE_THUNAR' > "$XFCONF/thunar.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="thunar" version="1.0">
  <property name="last-view" type="string" value="ThunarIconView"/>
  <property name="last-location-bar" type="string" value="ThunarLocationButtons"/>
  <property name="misc-single-click" type="bool" value="false"/>
  <property name="misc-thumbnail-mode" type="string" value="THUNAR_THUMBNAIL_MODE_ALWAYS"/>
  <property name="misc-date-style" type="string" value="THUNAR_DATE_STYLE_SHORT"/>
</channel>
XFCE_THUNAR

# 6. MASAÜSTÜ İKON VE DUVAR KAĞIDI AYARI
cat << 'XFCE_DESKTOP' > "$XFCONF/xfce4-desktop.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-desktop" version="1.0">
  <property name="desktop-icons" type="empty">
    <property name="icon-size" type="uint" value="48"/>
    <property name="single-click" type="bool" value="false"/>
    <property name="show-tooltips" type="bool" value="true"/>
    <property name="file-icons" type="empty">
      <property name="show-home" type="bool" value="false"/>
      <property name="show-filesystem" type="bool" value="false"/>
      <property name="show-trash" type="bool" value="true"/>
      <property name="show-removable" type="bool" value="true"/>
    </property>
  </property>
</channel>
XFCE_DESKTOP

# 7. MODERN KOYU CAM ALT PANEL & WHISKER MENU
cat << 'XFCE_PANEL' > "$XFCONF/xfce4-panel.xml"
<?xml version="1.0" encoding="UTF-8"?>
<channel name="xfce4-panel" version="1.0">
  <property name="configver" type="int" value="2"/>
  <property name="panels" type="array">
    <value type="int" value="1"/>
    <property name="panel-1" type="empty">
      <property name="position" type="string" value="p=8;x=0;y=0"/>
      <property name="length" type="uint" value="100"/>
      <property name="position-locked" type="bool" value="true"/>
      <property name="size" type="uint" value="42"/>
      <property name="background-style" type="uint" value="1"/>
      <property name="background-rgba" type="array">
        <value type="double" value="0.0588"/>
        <value type="double" value="0.0901"/>
        <value type="double" value="0.1647"/>
        <value type="double" value="0.88"/>
      </property>
      <property name="plugin-ids" type="array">
        <value type="int" value="1"/>
        <value type="int" value="2"/>
        <value type="int" value="3"/>
        <value type="int" value="4"/>
        <value type="int" value="5"/>
        <value type="int" value="6"/>
        <value type="int" value="7"/>
      </property>
    </property>
  </property>
  <property name="plugins" type="empty">
    <property name="plugin-1" type="string" value="whiskermenu"/>
    <property name="plugin-2" type="string" value="tasklist">
      <property name="show-labels" type="bool" value="true"/>
      <property name="flat-buttons" type="bool" value="true"/>
      <property name="show-handle" type="bool" value="false"/>
    </property>
    <property name="plugin-3" type="string" value="separator">
      <property name="expand" type="bool" value="true"/>
      <property name="style" type="uint" value="0"/>
    </property>
    <property name="plugin-4" type="string" value="systray"/>
    <property name="plugin-5" type="string" value="pulseaudio"/>
    <property name="plugin-6" type="string" value="clock">
      <property name="digital-format" type="string" value="%H:%M  •  %d %b"/>
    </property>
    <property name="plugin-7" type="string" value="actions"/>
  </property>
</channel>
XFCE_PANEL

cat << 'WHISKER_RC' > "$ROOT_DIR/etc/skel/.config/xfce4/panel/whiskermenu-1.rc"
button-icon=/usr/share/pixmaps/torlis-logo.png
button-title= Torlis
show-button-title=true
show-button-icon=true
position-search-alternate=true
position-commands-alternate=true
hover-switch-category=true
menu-width=520
menu-height=580
WHISKER_RC

# 8. ŞEFFAF KOYU TORLIS TERMINAL TEMASI
cat << 'XFCE_TERM' > "$ROOT_DIR/etc/skel/.config/xfce4/terminal/terminalrc"
[Configuration]
FontName=DejaVu Sans Mono 11
MiscAlwaysShowTabs=FALSE
MiscBell=FALSE
MiscBordersDefault=TRUE
MiscCursorBlinks=TRUE
MiscDefaultGeometry=100x28
MiscMenubarDefault=TRUE
MiscToolbarDefault=FALSE
ScrollingLines=5000
BackgroundMode=TERMINAL_BACKGROUND_TRANSPARENT
BackgroundDarkness=0.90
ColorForeground=#e2e8f0
ColorBackground=#0b1220
ColorCursor=#38bdf8
ColorPalette=#0f172a;#ef4444;#22c55e;#eab308;#3b82f6;#a855f7;#06b6d4;#cbd5e1;#475569;#f87171;#4ade80;#fde047;#60a5fa;#c084fc;#38bdf8;#f8fafc
XFCE_TERM

# 9. MEVCUT KULLANICIYA ANINDA UYGULAMA BETİĞİ
cat << 'APPLY_XFCE' > "$ROOT_DIR/usr/bin/torlis-xfce-uygula"
#!/usr/bin/env bash
for h in /home/*; do
    [ -d "$h" ] || continue
    u=$(basename "$h")
    mkdir -p "$h/.config/xfce4/panel" "$h/.config/xfce4/terminal" "$h/.config/gtk-3.0"
    cp -f /etc/skel/.config/gtk-3.0/settings.ini "$h/.config/gtk-3.0/settings.ini" 2>/dev/null || true
    cp -f /etc/skel/.config/xfce4/terminal/terminalrc "$h/.config/xfce4/terminal/terminalrc" 2>/dev/null || true
    cp -f /etc/skel/.config/xfce4/panel/whiskermenu-1.rc "$h/.config/xfce4/panel/whiskermenu-1.rc" 2>/dev/null || true
    chown -R "$u:$u" "$h/.config/xfce4" "$h/.config/gtk-3.0" 2>/dev/null || true
done
if command -v xfconf-query >/dev/null 2>&1; then
    for u_pid in $(pgrep -x xfdesktop 2>/dev/null); do
        u_name=$(ps -o user= -p "$u_pid" | tr -d ' ')
        su - "$u_name" -c "DISPLAY=:0 xfconf-query -c xfwm4 -p /general/tile_on_move -s true 2>/dev/null || true; DISPLAY=:0 xfce4-panel -r 2>/dev/null || true" >/dev/null 2>&1 || true
    done
fi
if [ -x /usr/bin/torlis-notify ]; then
    /usr/bin/torlis-notify "XFCE Güncellendi" "Yeni Torlis XFCE görünümü, Aero Snap ve şeffaf terminal uygulandı." "preferences-desktop-theme" "normal" || true
fi
APPLY_XFCE
chmod 0755 "$ROOT_DIR/usr/bin/torlis-xfce-uygula"

if [ "$MODE" = "--deb" ]; then
    mkdir -p "$ROOT_DIR/DEBIAN"
    cat << 'CTRL' > "$ROOT_DIR/DEBIAN/control"
Package: torlis-xfce-mod
Version: 1.4
Section: x11
Priority: optional
Architecture: all
Depends: xfce4, xfce4-terminal
Maintainer: Kaan Kabakci <kaankabakci334-coder@users.noreply.github.com>
Description: Torlis OS Gelismis XFCE Modifikasyon Guncellemesi (Aero Snap, Seffaf Terminal, Modern Panel)
CTRL
    cat << 'POSTINST' > "$ROOT_DIR/DEBIAN/postinst"
#!/bin/sh
set -e
/usr/bin/torlis-xfce-uygula || true
exit 0
POSTINST
    chmod 0755 "$ROOT_DIR/DEBIAN/postinst"
    OUT_DIR="$PWD/torlis-github-repo"
    mkdir -p "$OUT_DIR"
    dpkg-deb --build "$ROOT_DIR" "$OUT_DIR/torlis-xfce-mod_1.4_all.deb"
    printf '%s\n' "1.4" > "$OUT_DIR/version.txt"
    grep -qxF "torlis-xfce-mod_1.4_all.deb" "$OUT_DIR/packages.txt" 2>/dev/null || echo "torlis-xfce-mod_1.4_all.deb" >> "$OUT_DIR/packages.txt"
    echo "[OK] GitHub güncelleme paketi hazır: $OUT_DIR/torlis-xfce-mod_1.4_all.deb"
else
    /usr/bin/torlis-xfce-uygula
    echo "[OK] Gelişmiş XFCE modifikasyonu sisteme uygulandı."
fi
