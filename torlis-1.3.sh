#!/usr/bin/env bash
# =============================================================================
#  TORLIS OS 1.3 KDE PLASMA
#  Debian 12 "bookworm" tabanlı Live + Kurulum ISO üretici
#
#  Kullanım:   bash build-torlis.sh
#  Gereken:    Debian/Ubuntu tabanlı bir ana sistem, internet,
#              en az ~30 GB boş disk alanı, sudo yetkisi
#
#  Seçenek:    KERNEL_BACKPORTS=1 bash build-torlis.sh
#              -> Debian backports'tan yeni çekirdek + güncel sürücüler kurar.
#                 Yeni nesil ekran kartlarında (RTX 40/50, RDNA3/4) daha yüksek FPS verir.
#                 Varsayılan (0): kararlı Debian çekirdeği 6.1.
# =============================================================================
set -eEo pipefail

# Tüm çıktı build-torlis.log dosyasına da yazılır; hata olursa bu dosyayı gönderin
: > "$PWD/build-torlis.log"
exec > >(tee -a "$PWD/build-torlis.log") 2>&1
trap 'echo "[HATA] build-torlis.sh satır $LINENO: $BASH_COMMAND" >&2' ERR

export DEBIAN_FRONTEND=noninteractive
export LANG=C.UTF-8
export LC_ALL=C.UTF-8

DESKTOP="kde"
EDITION_TITLE="TORLIS OS 1.3 KDE PLASMA"
ISO_NAME="torlis-os 1.3-kde-plasma.iso"

echo "================================="
echo " $EDITION_TITLE"
echo " Çıktı ISO: $ISO_NAME"
echo "================================="

WORK="$PWD/build_workspace_$DESKTOP"
CHROOT="$WORK/chroot"
ISO_DIR="$WORK/iso"

if [ "$(id -u)" -eq 0 ]; then
    SUDO=""
else
    if ! command -v sudo >/dev/null 2>&1; then
        echo "[HATA] sudo bulunamadı. Scripti root olarak çalıştırın."
        exit 1
    fi
    SUDO="sudo"
fi

# OTOMATİK TEMİZLİK FONKSİYONU (Hata anında chroot kilitlenmesini önler)
cleanup() {
    for m in dev/pts dev proc sys; do
        $SUDO umount -f -l "$CHROOT/$m" 2>/dev/null || true
    done
}
trap cleanup EXIT INT TERM

# 1. TEMİZLİK VE HEDEF DİZİN
$SUDO mount -o remount,rw / 2>/dev/null || true
cleanup
$SUDO umount -f -l "$CHROOT" 2>/dev/null || true

# Güvenlik: bağlı (mount) bir dizin kaldıysa rm -rf ASLA çalıştırılmaz
if grep -qs " $WORK" /proc/mounts; then
    echo "[HATA] $WORK altında hala bağlı dizinler var. Bilgisayarı yeniden başlatıp tekrar deneyin."
    exit 1
fi
$SUDO rm -rf "$WORK" "$PWD/$ISO_NAME"

# 2. EV SAHİBİ SİSTEM PAKETLERİ
$SUDO apt-get update -y
$SUDO apt-get install -y debootstrap debian-archive-keyring ca-certificates \
    squashfs-tools xorriso grub-pc-bin grub-common \
    grub-efi-amd64-bin grub-efi-amd64-signed shim-signed efibootmgr \
    mtools dosfstools syslinux-utils isolinux syslinux-common \
    python3 python3-pil fonts-dejavu-core curl wget qemu-system-x86 zstd

# 3. DEBIAN BOOKWORM CHROOT OLUŞTURMA
$SUDO mkdir -p "$CHROOT"
$SUDO debootstrap --variant=minbase --arch=amd64 \
    --include=ca-certificates,gnupg,apt-utils,locales \
    bookworm "$CHROOT" http://deb.debian.org/debian/

# CHROOT MOUNT
$SUDO mount --bind /dev "$CHROOT/dev"
$SUDO mount --bind /dev/pts "$CHROOT/dev/pts"
$SUDO mount -t proc proc "$CHROOT/proc"
$SUDO mount -t sysfs sysfs "$CHROOT/sys"

# DNS (chroot içinde internet için)
{
    grep -E '^nameserver' /etc/resolv.conf | grep -vE '127\.|::1' || true
    echo "nameserver 1.1.1.1"
    echo "nameserver 8.8.8.8"
} | $SUDO tee "$CHROOT/etc/resolv.conf" >/dev/null

# CHROOT İÇİ İŞLEMLER
# NOT: Script, stdin'den (pipe ile) DEĞİL dosyadan çalıştırılır. Aksi halde
# apt/dpkg soru sorduğunda script satırlarını yutup yarım kalıyordu.
cat << 'CHROOT_SCRIPT' | $SUDO tee "$CHROOT/root/torlis-chroot.sh" >/dev/null
#!/bin/bash
set -eE
trap 'echo "[HATA] chroot betiği satır $LINENO: $BASH_COMMAND" >&2' ERR
export DEBIAN_FRONTEND=noninteractive
export LANG=C.UTF-8
export LC_ALL=C.UTF-8
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

DESKTOP="kde"
OS_PRETTY="Torlis OS 1.3 KDE Plasma"
OS_VER="1.3 KDE Plasma"
OS_BANNER="TORLIS OS 1.3 KDE PLASMA"
echo "[*] Masaüstü sürümü: KDE Plasma ($OS_PRETTY)"

SKIPPED=()

# Opsiyonel paketler: biri bulunamazsa tüm kurulum çökmesin diye tek tek kurulur
apt_optional() {
    local p
    for p in "$@"; do
        if ! apt-get install -y "$p"; then
            echo "[UYARI] Paket kurulamadı, atlanıyor: $p"
            SKIPPED+=("$p")
            dpkg --configure -a || true
            # Yarım kalan paket sonraki kurulumları engellemesin diye kaldırılır
            apt-get purge -y "$p" >/dev/null 2>&1 || dpkg --purge --force-all "$p" >/dev/null 2>&1 || true
            apt-get -f install -y >/dev/null 2>&1 || true
        fi
    done
}

# Backports'tan tek komutla (atomik) kurulum: mesa amd64 + i386 sürümleri eşleşmelidir
apt_backports() {
    if ! apt-get install -y -t bookworm-backports "$@"; then
        echo "[UYARI] Backports kurulumu başarısız, atlanıyor: $*"
        SKIPPED+=("backports: $*")
        dpkg --configure -a || true
        for q in "$@"; do
            apt-get purge -y "$q" >/dev/null 2>&1 || true
        done
        apt-get -f install -y >/dev/null 2>&1 || true
        return 1
    fi
    return 0
}

# Servislerin chroot içinde başlamasını engelle
cat << 'POLICY' > /usr/sbin/policy-rc.d
#!/bin/sh
exit 101
POLICY
chmod +x /usr/sbin/policy-rc.d

# Chroot içinde update-grub/grub-mkconfig çalışamaz (gerçek disk yok); bazı paketlerin
# kurulum betikleri bunu çağırıp yarıda kalıyordu. Geçici olarak etkisiz hale getirilir.
for g in update-grub grub-mkconfig; do
    printf '#!/bin/sh\nexit 0\n' > "/usr/local/sbin/$g"
    chmod +x "/usr/local/sbin/$g"
done

# dpkg conffile sorularına otomatik cevap
mkdir -p /etc/apt/apt.conf.d
cat << 'APTCONF' > /etc/apt/apt.conf.d/99torlis
Dpkg::Options { "--force-confdef"; "--force-confold"; };
Acquire::Retries "3";
APTCONF

# 32-BIT MIMARI EKLEME
dpkg --add-architecture i386

# DEPO AYARLARI
cat << 'REPOS' > /etc/apt/sources.list
deb http://deb.debian.org/debian bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-backports main contrib non-free non-free-firmware
REPOS

# HOSTS VE HOSTNAME AYARI
echo "torlis-os" > /etc/hostname
cat << 'HOSTS' > /etc/hosts
127.0.0.1 localhost
127.0.1.1 torlis-os
::1 localhost ip6-localhost ip6-loopback
HOSTS

apt-get update -y

# DEBCONF ÖN CEVAPLARI (kurulum sırasında soru sorulmaması için)
cat << 'DEBCONF' | debconf-set-selections
steam steam/question select I AGREE
steam steam/license note
wireshark-common wireshark-common/install-setuid boolean false
macchanger macchanger/automatically_run boolean false
keyboard-configuration keyboard-configuration/layoutcode string tr
keyboard-configuration keyboard-configuration/xkb-keymap select tr
grub-efi-amd64 grub2/update_nvram boolean false
DEBCONF

# 4. SİSTEM PAKETLERİ
apt-get install -y \
    locales console-setup keyboard-configuration fonts-dejavu-core \
    linux-image-amd64 initramfs-tools live-boot systemd-sysv zstd \
    mtools dosfstools e2fsprogs parted ntfs-3g \
    sudo git vim curl wget build-essential dkms python3 python3-pil python3-tk yad \
    libnotify-bin vorbis-tools cpufrequtils conky-all \
    gparted baobab bleachbit \
    plymouth plymouth-themes x11-xserver-utils pkexec xdotool zram-tools \
    dconf-cli xdg-user-dirs rsync squashfs-tools gdisk flatpak \
    openbox feh dbus-x11

# GRUB (chroot içinde grub-install uyarı verebilir, bu normaldir)
apt-get install -y grub-efi-amd64 grub-efi-amd64-signed shim-signed grub-pc-bin efibootmgr os-prober \
    || { echo "[UYARI] GRUB paketleri uyarı verdi, yapılandırma düzeltiliyor..."; dpkg --configure -a || true; }

apt_optional policykit-1 gdebi neofetch hardinfo timeshift live-build debootstrap
# Calamares'in disk bölümleme / dosya sistemi seçenekleri için gerekli araçlar
apt_optional btrfs-progs xfsprogs f2fs-tools cryptsetup lvm2 exfatprogs plymouth-label

# KULLANICI VE GRUP OLUŞTURMA
# DÜZELTME: Debian paketleri (network-manager vb.) bu grupları SİSTEM grubu olarak
# bekler. Normal grup olarak oluşturulunca "addgroup: The group `netdev' already
# exists and is not a system group" hatası alınıyordu.
groupadd -f live
for g in sudo input video audio render netdev plugdev cdrom; do
    groupadd -r -f "$g"
done
id live >/dev/null 2>&1 || useradd -m -s /bin/bash -g live -G sudo,input,video,audio,render,netdev,plugdev,cdrom live
passwd -d live || true
passwd -l root || true

mkdir -p /etc/sudoers.d
cat << 'SUDOERS' > /etc/sudoers.d/torlis-live
live ALL=(ALL) NOPASSWD: ALL
Defaults:live env_keep += "DISPLAY XAUTHORITY DBUS_SESSION_BUS_ADDRESS XDG_RUNTIME_DIR QT_QPA_PLATFORM"
SUDOERS
chmod 440 /etc/sudoers.d/torlis-live
visudo -cf /etc/sudoers.d/torlis-live


# 5. CACHYOS TARZI İŞLEMCİ VE PERFORMANS AYARLARI
mkdir -p /etc/sysctl.d /etc/modules-load.d /etc/udev/rules.d /etc/security/limits.d \
         /etc/systemd/system.conf.d /etc/systemd/user.conf.d /etc/environment.d \
         /etc/X11/xorg.conf.d /etc/modprobe.d /etc/meles-browser /etc/initramfs-tools/conf.d
echo "tcp_bbr" > /etc/modules-load.d/torlis-bbr.conf

# Initramfs'i zstd ile sıkıştır (açılışta çok daha hızlı çözülür)
echo "COMPRESS=zstd" > /etc/initramfs-tools/conf.d/torlis-compress.conf

# --- Çekirdek / bellek / ağ ayarları (zram ile uyumlu, CachyOS tarzı) ---
cat << 'PERF_CONF' > /etc/sysctl.d/99-cachyos-torlis-performance.conf
# Bellek
vm.max_map_count=2147483642
vm.swappiness=100
vm.page-cluster=0
vm.vfs_cache_pressure=50
vm.dirty_bytes=268435456
vm.dirty_background_bytes=67108864
vm.dirty_writeback_centisecs=1500
-vm.compaction_proactiveness=0
-vm.watermark_boost_factor=0
-vm.watermark_scale_factor=125
# İşlemci zamanlayıcı (kernel 6.1 CFS)
-kernel.sched_autogroup_enabled=1
-kernel.sched_cfs_bandwidth_slice_us=3000
-kernel.sched_migration_cost_ns=500000
-kernel.sched_nr_migrate=32
-kernel.nmi_watchdog=0
kernel.pid_max=4194304
# Dosya sistemi
fs.file-max=2097152
fs.inotify.max_user_watches=524288
# Ağ (BBR + yüksek tampon bellek)
-net.core.default_qdisc=fq
-kernel.panic=30
-net.ipv4.tcp_congestion_control=bbr
-net.ipv4.tcp_fastopen=3
-net.ipv4.tcp_mtu_probing=1
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.core.netdev_max_backlog=16384
net.core.somaxconn=8192
-dev.i915.perf_stream_paranoid=0
PERF_CONF

# DÜZELTME: After=multi-user.target + WantedBy=multi-user.target "ordering cycle"
# hatasına yol açıyordu. Ayrıca systemd'de $ işareti $$ ile yazılmalıdır.
cat << 'CPU_SERVICE' > /etc/systemd/system/cachyos-cpu-governor.service
[Unit]
Description=Torlis Performance CPU Governor
After=sysinit.target power-profiles-daemon.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=-/usr/bin/powerprofilesctl set performance
ExecStart=/bin/bash -c 'for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo performance > "$$g" 2>/dev/null || true; done'

[Install]
WantedBy=multi-user.target
CPU_SERVICE

systemctl enable cachyos-cpu-governor.service || true

# GRUB DEFAULT PARAMETRELERİ (kurulu sistem için)
# transparent_hugepage=madvise: "always" oyunlarda mikro takılmaya yol açabilir
mkdir -p /etc/default
cat << 'GRUB_DEF' > /etc/default/grub
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="Torlis OS"
GRUB_CMDLINE_LINUX_DEFAULT="panic=30 quiet splash loglevel=3 vt.global_cursor_default=0 vt.default_red=11,239,52,251,59,167,56,203,71,248,110,253,96,196,125,241 vt.default_grn=18,68,211,191,130,139,189,213,85,113,231,224,165,181,211,245 vt.default_blu=32,68,153,36,246,250,248,225,105,113,183,71,250,253,252,249 mitigations=off nowatchdog nmi_watchdog=0 zswap.enabled=0 transparent_hugepage=madvise split_lock_detect=off preempt=full"
GRUB_CMDLINE_LINUX=""
GRUB_DISABLE_OS_PROBER=false
GRUB_GFXMODE=1280x720,1024x768,800x600,auto
GRUB_GFXPAYLOAD_LINUX=keep
GRUB_THEME="/boot/grub/themes/torlis/theme.txt"
GRUB_TERMINAL_OUTPUT="gfxterm"
GRUB_DEF

# Menü satırlarında "GNU/Linux" eki görünmesin, sadece "Torlis OS" yazsın
sed -i 's#${GRUB_DISTRIBUTOR} GNU/Linux#${GRUB_DISTRIBUTOR}#' /etc/grub.d/10_linux || true

# Calamares veya apt grub güncellemeleri sonrasında da Torlis Boot Menu temasını ve ayarlarını koru
mkdir -p /etc/default/grub.d
cat << 'GRUB_D_TORLIS' > /etc/default/grub.d/99-torlis.cfg
GRUB_DEFAULT=0
GRUB_TIMEOUT=5
GRUB_DISTRIBUTOR="Torlis OS"
GRUB_DISABLE_OS_PROBER=false
GRUB_GFXMODE=1280x720,1024x768,800x600,auto
GRUB_GFXPAYLOAD_LINUX=keep
GRUB_THEME="/boot/grub/themes/torlis/theme.txt"
GRUB_TERMINAL_OUTPUT="gfxterm"
GRUB_D_TORLIS

# Kurulu sistemdeki GRUB ekranında da Boot Menu alt seçenekleri (UEFI Ayarları, Yeniden Başlat, Kapat) yer alsın
mkdir -p /etc/grub.d
cat << 'GRUB_45_MENU' > /etc/grub.d/45_torlis_bootmenu
#!/bin/sh
cat << 'EOF'
if [ "$grub_platform" = "efi" ]; then
    menuentry "UEFI Firmware Ayarları (BIOS Kurulumu)" --class efi {
        fwsetup
    }
fi
menuentry "Sistemi Yeniden Başlat" --class restart {
    reboot
}
menuentry "Bilgisayarı Kapat" --class shutdown {
    halt
}
EOF
GRUB_45_MENU
chmod +x /etc/grub.d/45_torlis_bootmenu

# Disk I/O zamanlayıcı ve okuma önbelleği: NVMe=none, SSD=mq-deadline, HDD=bfq
cat << 'IOSCHED' > /etc/udev/rules.d/60-torlis-ioschedulers.rules
ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", ATTR{queue/scheduler}="none", ATTR{bdi/read_ahead_kb}="256"
ACTION=="add|change", KERNEL=="sd[a-z]|mmcblk[0-9]*", ATTR{queue/rotational}=="0", ATTR{queue/scheduler}="mq-deadline", ATTR{bdi/read_ahead_kb}="256"
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"
IOSCHED

# Açık dosya sınırı (Wine esync / Steam) + gerçek zamanlı ses / bellek kilidi limitleri
cat << 'LIMITS_CONF' > /etc/security/limits.d/99-torlis.conf
*       soft    nofile      1048576
*       hard    nofile      1048576
*       soft    memlock     2097152
*       hard    memlock     2097152
@audio  -       rtprio      95
@audio  -       memlock     unlimited
LIMITS_CONF

cat << 'SYSTEMD_CONF' > /etc/systemd/system.conf.d/torlis.conf
[Manager]
DefaultLimitNOFILE=1048576
DefaultTimeoutStopSec=5s
SYSTEMD_CONF

cat << 'USERCONF' > /etc/systemd/user.conf.d/torlis.conf
[Manager]
DefaultLimitNOFILE=1048576
DefaultTimeoutStopSec=5s
USERCONF

# zram (sıkıştırılmış RAM takası): RAM'in yarısı, zstd
cat << 'ZRAM_CONF' > /etc/default/zramswap
ALGO=zstd
PERCENT=50
PRIORITY=100
ZRAM_CONF

# earlyoom: RAM biterse sistemin donması yerine en ağır uygulamayı kapatır
cat << 'EARLYOOM_CONF' > /etc/default/earlyoom
EARLYOOM_ARGS="-r 3600 -m 4 -s 4 --avoid (^|/)(gnome-shell|plasmashell|kwin_x11|Xorg|gdm3|sddm|systemd|Xwayland|calamares)$"
EARLYOOM_CONF

# Oyun ortam değişkenleri
cat << 'GAME_ENV' > /etc/environment.d/90-torlis-gaming.conf
__GL_THREADED_OPTIMIZATIONS=1
__GL_SHADER_DISK_CACHE=1
__GL_SHADER_DISK_CACHE_SKIP_CLEANUP=1
WINEESYNC=1
WINEFSYNC=1
STAGING_SHARED_MEMORY=1
GAME_ENV

# Bellek tasarrufu: çok iş parçacıklı uygulamalarda bellek parçalanmasını azaltır
echo "MALLOC_ARENA_MAX=2" > /etc/environment.d/80-torlis-memory.conf

# journal günlükleri RAM/disk şişirmesin
mkdir -p /etc/systemd/journald.conf.d
cat << 'JOURNALD_CONF' > /etc/systemd/journald.conf.d/torlis.conf
[Journal]
RuntimeMaxUse=48M
SystemMaxUse=200M
JOURNALD_CONF

# GameMode: oyun açılınca otomatik performans modu
cat << 'GAMEMODE_INI' > /etc/gamemode.ini
[general]
renice=10
ioprio=0
desiredgov=performance
softrealtime=auto
inhibit_screensaver=1

[custom]
start=/usr/bin/torlis-notify "GameMode Aktif" "Oyun için performans modu devrede" "applications-games" low
end=/usr/bin/torlis-notify "GameMode Kapandı" "Normal çalışma moduna dönüldü" "applications-games" low
GAMEMODE_INI

# Intel ekran kartlarında eski "intel" DDX yerine modesetting (daha hızlı, daha kararlı)
cat << 'XORG_MODESET' > /etc/X11/xorg.conf.d/20-torlis-modesetting.conf
Section "OutputClass"
    Identifier "Intel modesetting"
    MatchDriver "i915"
    Driver "modesetting"
EndSection
XORG_MODESET

# Ses kartı güç tasarrufunu kapat (çıtırtı/gecikme önler)
echo "options snd_hda_intel power_save=0 power_save_controller=N" > /etc/modprobe.d/torlis-audio.conf

# Nvidia: KMS açık (X11/GBM uyumluluğu ve takılmasız ekran)
echo "options nvidia-drm modeset=1" > /etc/modprobe.d/torlis-nvidia.conf

# Meles Browser için sistem geneli özel engel listesi (kullanıcı da kendi listesini ekleyebilir)
cat << 'MELES_BLOCKLIST' > /etc/meles-browser/blocklist.txt
# Her satıra bir alan adı yazın. Değişiklikler tarayıcı yeniden başlatılınca geçerli olur.
MELES_BLOCKLIST

plymouth-set-default-theme spinner || true

cat << 'KEYBOARD' > /etc/default/keyboard
XKBMODEL="pc105"
XKBLAYOUT="tr"
XKBVARIANT=""
XKBOPTIONS=""
BACKSPACE="guess"
KEYBOARD

# 6. SÜRÜCÜLER, SES VE AĞ
apt-get install -y \
    intel-microcode amd64-microcode \
    pipewire wireplumber pipewire-pulse pipewire-alsa alsa-utils pavucontrol \
    network-manager wireless-tools wpasupplicant bluetooth bluez \
    mesa-utils mesa-va-drivers pciutils usbutils lshw \
    xorg xserver-xorg-input-libinput xserver-xorg-video-all xserver-xorg-video-qxl

apt_optional firmware-linux firmware-linux-nonfree firmware-realtek firmware-iwlwifi \
    firmware-atheros firmware-brcm80211 firmware-misc-nonfree \
    firmware-amd-graphics firmware-intel-sound firmware-sof-signed bluez-firmware \
    pipewire-audio

# Gerçek bilgisayar (dizüstü/masaüstü) donanım desteği
apt_optional firmware-bnx2 firmware-bnx2x firmware-ath9k-htc firmware-libertas firmware-ti-connectivity
apt_optional systemd-timesyncd wireless-regdb iw rfkill libspa-0.2-bluetooth \
    fwupd thermald iio-sensor-proxy switcheroo-control acpid acpi \
    smartmontools hdparm nvme-cli inxi dmidecode mokutil bolt \
    xserver-xorg-input-wacom fprintd libpam-fprintd \
    cups cups-filters system-config-printer printer-driver-gutenprint sane-utils simple-scan \
    memtest86+

# PipeWire kullanıcı servislerini etkinleştir
systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service 2>/dev/null || true

mkdir -p /etc/NetworkManager
cat << 'NM_CONF' > /etc/NetworkManager/NetworkManager.conf
[main]
plugins=ifupdown,keyfile

[ifupdown]
managed=true

[device]
wifi.scan-rand-mac-address=no
NM_CONF

systemctl enable NetworkManager || true
systemctl enable bluetooth || true

# 7. MASAÜSTÜ (KDE Plasma)
# Debian'ın markalı SDDM teması yerine sade Breeze teması önce kurulur
apt-get install -y sddm sddm-theme-breeze
apt-get install -y kde-plasma-desktop
apt_optional plasma-nm plasma-pa kscreen bluedevil powerdevil kde-config-sddm \
    dolphin konsole kate ark gwenview okular spectacle kcalc kinfocenter \
    plasma-systemmonitor partitionmanager ffmpegthumbs kdegraphics-thumbnailers \
    plasma-discover plasma-discover-backend-flatpak breeze-gtk-theme kde-config-gtk-style \
    xdg-desktop-portal-kde libreoffice-plasma libreoffice-qt5 \
    network-manager-openvpn network-manager-vpnc \
    kdeconnect sshfs kio-extras yakuake qrencode adb python3-pil.imagetk
[ -x /usr/bin/konsole ] && update-alternatives --set x-terminal-emulator /usr/bin/konsole || true

# İki sürümde de ortak uygulamalar
apt_optional vlc mpv gimp firefox-esr firefox-esr-l10n-tr \
    libreoffice libreoffice-l10n-tr power-profiles-daemon \
    python3-pyqt5 python3-pyqt5.qtwebengine task-turkish

# Güvenlik / ağ araçları (tek tek, biri eksikse diğerleri etkilenmez)
apt_optional nmap wireshark tcpdump hydra aircrack-ng john sqlmap nikto gobuster \
    netcat-openbsd macchanger whois dnsutils

# Kurulum sihirbazı (Calamares)
apt_optional calamares kpmcore

# Sistem izleme, geliştirici araçları, iletişim, medya, gizlilik
apt_optional htop btop nvtop iotop lm-sensors bat ripgrep fd-find fzf tmux vim openssh-client
apt_optional telegram-desktop qbittorrent keepassxc micro
apt_optional tor proxychains4 torbrowser-launcher ufw gufw hashcat binwalk radare2
apt_optional fonts-noto fonts-noto-color-emoji fonts-firacode
# Ağ, uzak bağlantı ve VPN araçları
apt_optional remmina filezilla transmission-gtk wireguard-tools openvpn \
    net-tools traceroute mtr-tiny iperf3
# Medya, arşiv ve komut satırı yardımcıları
apt_optional ffmpeg yt-dlp p7zip-full unrar ncdu jq cmatrix preload
# Güvenlik / sızma testi ek araçları
apt_optional hping3 masscan sslscan dirb reaver ettercap-graphical

# Sanal makine konuk araçları (VirtualBox / VMware / QEMU-KVM): ekran hızlandırma ve çözünürlük
for p in spice-vdagent qemu-guest-agent open-vm-tools open-vm-tools-desktop \
         virtualbox-guest-utils virtualbox-guest-x11; do
    apt-get install -y --no-install-recommends "$p" || SKIPPED+=("$p")
done

# Flathub (Heroic, Bottles, Discord, Spotify vb. uygulamalar için)
flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo || true
mkdir -p /etc/flatpak/remotes.d

# Tor servisi otomatik başlamasın (Meles Browser gerektiğinde başlatır)
systemctl disable tor tor@default 2>/dev/null || true

# Preload yalnızca kurulu sistemde çalışsın (Live oturumda RAM harcamasın)
if [ -f /lib/systemd/system/preload.service ] || [ -f /etc/systemd/system/preload.service ]; then
    mkdir -p /etc/systemd/system/preload.service.d
    cat << 'PRELOAD_DROP' > /etc/systemd/system/preload.service.d/torlis-nolive.conf
[Unit]
ConditionPathExists=!/run/live
PRELOAD_DROP
fi

# UFW için KDE Connect profili (güvenlik duvarı açılsa bile telefon bağlantısı kopmasın)
mkdir -p /etc/ufw/applications.d
cat << 'UFW_KDECONNECT' > /etc/ufw/applications.d/kdeconnect
[KDEConnect]
title=KDE Connect
description=Telefon ve bilgisayar arası bildirim, arama, SMS ve dosya paylaşımı
ports=1714:1764/tcp|1714:1764/udp
UFW_KDECONNECT

# Varsayılan oturum yöneticisi (SDDM / KDE Plasma)
echo "/usr/sbin/sddm" > /etc/X11/default-display-manager
systemctl enable sddm || true
ln -sf /lib/systemd/system/sddm.service /etc/systemd/system/display-manager.service
systemctl set-default graphical.target || true
systemctl enable power-profiles-daemon || true

# 7b. PERFORMANS SERVİSLERİ VE GEREKSİZ ARKA PLAN İŞLERİNİN KAPATILMASI
apt_optional irqbalance earlyoom
for s in irqbalance earlyoom zramswap fstrim.timer; do
    systemctl enable "$s" || true
done
for s in apt-daily.timer apt-daily-upgrade.timer man-db.timer e2scrub_all.timer \
         ModemManager.service NetworkManager-wait-online.service; do
    systemctl mask "$s" || true
done

# Live oturumda otomatik giriş: SDDM, X11 oturumu (torlis-boot-mode ile kuruluma veya masaüstüne geçer)
mkdir -p /etc/sddm.conf.d
cat << 'SDDM_CONF' > /etc/sddm.conf.d/torlis-live.conf
[Autologin]
User=live
Session=plasma.desktop
Relogin=false

[Theme]
Current=breeze
SDDM_CONF
mkdir -p /usr/share/sddm/themes/breeze
cat << 'SDDM_THEME' > /usr/share/sddm/themes/breeze/theme.conf.user
[General]
type=image
background=/usr/share/backgrounds/torlis/torlis-mavi.jpg
SDDM_THEME

# Masaüstü klasörü Türkçe locale'de "Masaüstü" olmasın, "Desktop" kalsın
mkdir -p /etc/skel/.config /home/live/.config
cat << 'XDGCONF' > /etc/xdg/user-dirs.conf
enabled=False
XDGCONF
cat << 'USERDIRS' > /etc/skel/.config/user-dirs.dirs
XDG_DESKTOP_DIR="$HOME/Desktop"
XDG_DOWNLOAD_DIR="$HOME/Downloads"
XDG_DOCUMENTS_DIR="$HOME/Documents"
XDG_MUSIC_DIR="$HOME/Music"
XDG_PICTURES_DIR="$HOME/Pictures"
XDG_VIDEOS_DIR="$HOME/Videos"
USERDIRS
cp /etc/skel/.config/user-dirs.dirs /home/live/.config/user-dirs.dirs
mkdir -p /home/live/Downloads /home/live/Documents /home/live/Music /home/live/Pictures /home/live/Videos

# KDE Plasma varsayılan ayarları (/etc/xdg): koyu tema, düşük gecikmeli KWin, hızlı açılış
mkdir -p /etc/xdg
cat << 'KDE_GLOBALS' > /etc/xdg/kdeglobals
[General]
ColorScheme=BreezeDark

[Icons]
Theme=breeze-dark

[KDE]
LookAndFeelPackage=org.kde.breezedark.desktop
AnimationDurationFactor=0
widgetStyle=Breeze

[PreviewSettings]
MaximumSize=5242880
KDE_GLOBALS

cat << 'KDE_KXKB' > /etc/xdg/kxkbrc
[Layout]
LayoutList=tr
Use=true
ResetOldOptions=true
KDE_KXKB

cat << 'KDE_LOCK' > /etc/xdg/kscreenlockerrc
[Daemon]
Autolock=false
LockOnResume=false
KDE_LOCK

cat << 'KDE_BALOO' > /etc/xdg/baloofilerc
[Basic Settings]
Indexing-Enabled=false
KDE_BALOO

cat << 'KDE_SPLASH' > /etc/xdg/ksplashrc
[KSplash]
Engine=none
Theme=None
KDE_SPLASH

cat << 'KDE_KWIN' > /etc/xdg/kwinrc
[Compositing]
LatencyPolicy=Low
WindowsBlockCompositing=true
GLPreferBufferSwap=a
AnimationSpeed=0

[Plugins]
blurEnabled=false
contrastEnabled=false
KDE_KWIN

cat << OS_REL > /etc/os-release
PRETTY_NAME="$OS_PRETTY"
NAME="Torlis OS"
VERSION_ID="1.3"
VERSION="$OS_VER"
ID=torlis
ID_LIKE=debian
LOGO=torlis-logo
HOME_URL="https://discord.gg/E7Sa4aeZ4"
VARIANT="KDE Plasma"
VARIANT_ID=kde
OS_REL

echo "$OS_PRETTY \n \l" > /etc/issue
echo "torlis-os" > /etc/hostname
echo "1.3" > /etc/torlis-version
echo "$OS_PRETTY" > /etc/issue.net
cat << MOTD > /etc/motd

  $OS_PRETTY - hoş geldiniz!

MOTD

# 8. BİLDİRİM SİSTEMİ
mkdir -p /usr/share/sounds/torlis

cat << 'TORLIS_NOTIFY' > /usr/bin/torlis-notify
#!/usr/bin/env bash
BASLIK="${1:-Torlis OS Bildirim}"
MESAJ="${2:-Sistem bildirimi.}"
IKON="${3:-dialog-information}"
ACILIYET="${4:-normal}"

notify-send -u "$ACILIYET" -i "$IKON" "$BASLIK" "$MESAJ"
TORLIS_NOTIFY
chmod +x /usr/bin/torlis-notify

python3 - << 'PY_BEEP' || true
import wave, struct, math

def generate_beep(filename, freq, duration=0.07):
    sample_rate = 44100
    n_samples = int(sample_rate * duration)
    with wave.open(filename, 'w') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sample_rate)
        for i in range(n_samples):
            t = float(i) / sample_rate
            val = int(32767.0 * math.sin(2.0 * math.pi * freq * t) * (1.0 - t / duration))
            w.writeframes(struct.pack('<h', val))

generate_beep('/usr/share/sounds/torlis/usb-plug.wav', 1400, 0.08)
generate_beep('/usr/share/sounds/torlis/usb-unplug.wav', 700, 0.08)
PY_BEEP

cat << 'USB_MONITOR' > /usr/bin/torlis-usb-listener
#!/usr/bin/env bash
udevadm monitor --udev --subsystem-match=usb/usb_device | while read -r line; do
    case "$line" in
        *" add "*)
            aplay /usr/share/sounds/torlis/usb-plug.wav >/dev/null 2>&1 &
            /usr/bin/torlis-notify "Donanım Bağlandı" "Yeni bir USB cihazı sisteme eklendi." "drive-removable-media" "low"
            ;;
        *" remove "*)
            aplay /usr/share/sounds/torlis/usb-unplug.wav >/dev/null 2>&1 &
            /usr/bin/torlis-notify "Donanım Çıkarıldı" "USB cihazı sistemden güvenle ayrıldı." "drive-removable-media" "low"
            ;;
    esac
done
USB_MONITOR
chmod +x /usr/bin/torlis-usb-listener

# 9. CONKY MASAÜSTÜ SİSTEM MONİTÖRÜ
mkdir -p /etc/conky
cat << CONKY_CONF > /etc/conky/torlis-conky.conf
conky.config = {
    alignment = 'top_right',
    background = true,
    border_width = 1,
    cpu_avg_samples = 2,
    default_color = 'white',
    default_outline_color = 'white',
    default_shade_color = 'white',
    double_buffer = true,
    draw_borders = false,
    draw_graph_borders = true,
    draw_outline = false,
    draw_shades = false,
    extra_newline = false,
    font = 'DejaVu Sans:size=9:bold',
    gap_x = 25,
    gap_y = 45,
    minimum_height = 250,
    minimum_width = 280,
    maximum_width = 280,
    net_avg_samples = 2,
    no_buffers = true,
    out_to_console = false,
    out_to_ncurses = false,
    out_to_stderr = false,
    out_to_x = true,
    own_window = true,
    own_window_class = 'Conky',
    own_window_type = 'desktop',
    own_window_transparent = true,
    own_window_argb_visual = true,
    own_window_argb_value = 0,
    own_window_hints = 'undecorated,below,sticky,skip_taskbar,skip_pager',
    show_graph_range = false,
    show_graph_scale = false,
    stippled_borders = 0,
    update_interval = 3,
    uppercase = false,
    override_utf8_locale = true,
};

conky.text = [[
\${color #38bdf8}\${font DejaVu Sans:size=12:bold}$OS_BANNER\${font}\${color}
\${color #64748b}-----------------------------------\${color}
\${color #e2e8f0}Çekirdek:\${color} \${alignr}\$kernel
\${color #e2e8f0}Çalışma Süresi:\${color} \${alignr}\$uptime

\${color #38bdf8}\${font DejaVu Sans:size=10:bold}İşlemci Kullanımı\${font}\${color}
\${color #e2e8f0}CPU Yükü:\${color} \$cpu% \${cpubar 6,150}
\${color #e2e8f0}İşlemci Frekansı:\${color} \${alignr}\$freq_g GHz

\${color #38bdf8}\${font DejaVu Sans:size=10:bold}Bellek & Depolama\${font}\${color}
\${color #e2e8f0}RAM:\${color} \$mem / \$memmax \${alignr}\$memperc%
\${membar 6}
\${color #e2e8f0}Disk (/):\${color} \${fs_used /} / \${fs_size /} \${alignr}\${fs_used_perc /}%
\${fs_bar 6 /}

\${color #38bdf8}\${font DejaVu Sans:size=10:bold}Ağ Trafiği\${font}\${color}
\${color #e2e8f0}İndirme:\${color} \${downspeed \${gw_iface}} \${alignr}\${color #e2e8f0}Yükleme:\${color} \${upspeed \${gw_iface}}
]];
CONKY_CONF

# 10. TORLIS CLEANER ARACI
cat << 'TORLIS_CLEANER' > /usr/bin/torlis-cleaner
#!/usr/bin/env python3
import os
import shutil
import subprocess
import tkinter as tk
from tkinter import messagebox


class TorlisCleaner(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Sistem Temizleyici (1.3)")
        self.geometry("500x380")
        self.configure(bg="#0f172a")
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            pass

        lbl_title = tk.Label(self, text="Torlis OS Sistem Temizleyici", font=("Arial", 14, "bold"), fg="#38bdf8", bg="#0f172a")
        lbl_title.pack(pady=15)

        self.chk_apt = tk.BooleanVar(value=True)
        self.chk_logs = tk.BooleanVar(value=True)
        self.chk_tmp = tk.BooleanVar(value=True)
        self.chk_thumb = tk.BooleanVar(value=False)

        secenekler = [
            ("APT Paket Önbelleğini Temizle", self.chk_apt),
            ("Sistem Log Önbelleğini Sıfırla (journalctl)", self.chk_logs),
            ("Eski Geçici Dosyaları Temizle (/tmp)", self.chk_tmp),
            ("Kullanıcı Resim Önbelleğini Sil (~/.cache/thumbnails)", self.chk_thumb),
        ]
        for metin, degisken in secenekler:
            cb = tk.Checkbutton(self, text=metin, variable=degisken, bg="#0f172a", fg="#ffffff",
                                selectcolor="#1e293b", activebackground="#0f172a",
                                activeforeground="#ffffff", font=("Arial", 10))
            cb.pack(anchor="w", padx=40, pady=5)

        btn_run = tk.Button(self, text="Seçili Alanları Temizle", command=self.clean_now, bg="#2563eb", fg="#ffffff",
                            font=("Arial", 10, "bold"), relief="flat", padx=15, pady=8)
        btn_run.pack(pady=25)

    def clean_now(self):
        root_cmds = []
        if self.chk_apt.get():
            root_cmds.append("apt-get clean && apt-get autoremove -y")
        if self.chk_logs.get():
            root_cmds.append("journalctl --vacuum-time=3d")
        if self.chk_tmp.get():
            root_cmds.append("find /tmp -mindepth 1 -maxdepth 1 ! -name '.*' -mtime +0 -exec rm -rf {} +")

        if not root_cmds and not self.chk_thumb.get():
            messagebox.showwarning("Torlis Cleaner", "Lütfen en az bir seçenek işaretleyin.")
            return

        if root_cmds:
            sonuc = subprocess.run(["pkexec", "bash", "-c", " && ".join(root_cmds)])
            if sonuc.returncode != 0:
                messagebox.showerror("Torlis Cleaner", "Temizlik iptal edildi veya bir hata oluştu.")
                return

        if self.chk_thumb.get():
            shutil.rmtree(os.path.expanduser("~/.cache/thumbnails"), ignore_errors=True)

        subprocess.run(["/usr/bin/torlis-notify", "Temizlik Tamamlandı",
                        "Sistem önbelleği ve gereksiz dosyalar temizlendi.", "emblem-default", "normal"])
        messagebox.showinfo("Torlis Cleaner", "Seçilen alanlar başarıyla temizlendi!")


if __name__ == "__main__":
    app = TorlisCleaner()
    app.mainloop()
TORLIS_CLEANER
chmod +x /usr/bin/torlis-cleaner
# 11. TORLIS ARAÇ KUTUSU
cat << 'TORLIS_TOOLS' > /usr/bin/torlis-tools
#!/usr/bin/env python3
import tkinter as tk
import subprocess


class TorlisTools(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Araç Kutusu (1.3)")
        self.geometry("980x690")
        self.configure(bg="#0f172a")
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            pass

        lbl_title = tk.Label(self, text="Torlis OS Sistem ve Yönetim Araçları", font=("Arial", 14, "bold"), fg="#38bdf8", bg="#0f172a")
        lbl_title.pack(pady=15)

        frame = tk.Frame(self, bg="#0f172a")
        frame.pack(fill="both", expand=True, padx=20, pady=10)

        tools = [
            ("Telefon Bağlantısı (Torlis)", "/usr/bin/torlis-phone-connect", "#0284c7"),
            ("Telefon SMS Mesajları", "kdeconnect-sms", "#0369a1"),
            ("Sürücü Yöneticisi (NVIDIA)", "/usr/bin/torlis-driver-manager", "#16a34a"),
            ("Sistem Temizleyici", "/usr/bin/torlis-cleaner", "#2563eb"),
            ("Güncelleme Merkezi", "/usr/bin/torlis-updater", "#0284c7"),
            ("Donanım Bilgisi (HardInfo)", "hardinfo", "#1d4ed8"),
            ("Disk Yönetimi (GParted)", "pkexec gparted", "#0369a1"),
            ("Disk Kullanım Analizi", "baobab", "#1e40af"),
            ("Paket Kurucu (.deb)", "gdebi-gtk", "#0d9488"),
            ("Yedekleme (Timeshift)", "pkexec timeshift-gtk", "#b91c1c"),
            ("Gelişmiş Temizlik (BleachBit)", "bleachbit", "#c2410c"),
            ("Oyun Modunu AÇ (FPS Boost)", "/usr/bin/torlis-game-boost on", "#7c3aed"),
            ("Oyun Modunu KAPAT", "/usr/bin/torlis-game-boost off", "#6d28d9"),
            ("Sistem İzleyici (btop)", "x-terminal-emulator -e btop", "#047857"),
            ("GPU İzleyici (nvtop)", "x-terminal-emulator -e nvtop", "#0f766e"),
            ("MELES Browser (Tor Modu)", "/usr/bin/meles-browser --tor", "#9333ea"),
            ("Uygulama Mağazası", "/usr/bin/torlis-store", "#be185d"),
            ("Flatpak Önerilen Uygulamalar", "/usr/bin/torlis-flatpak-setup", "#a21caf"),
            ("Gelişmiş Ayarlar & DNS", "/usr/bin/torlis-advanced-settings", "#1d4ed8"),
            ("Önyükleme Yöneticisi (UEFI)", "/usr/bin/torlis-boot-manager", "#7c3aed"),
            ("Onarım ve Kurtarma Merkezi", "/usr/bin/torlis-repair", "#b45309"),
            ("Donanım Raporu Oluştur", "/usr/bin/torlis-hw-report", "#0369a1"),
            ("Duvar Kağıdını Değiştir", "/usr/bin/torlis-wallpaper", "#0e7490"),
            ("Sistem Göstergesi (Conky) Aç/Kapat", "pgrep -x conky >/dev/null && pkill -x conky || conky -d -c /etc/conky/torlis-conky.conf", "#4338ca"),
        ]

        row, col = 0, 0
        for name, cmd, color in tools:
            btn = tk.Button(frame, text=name, command=lambda c=cmd: subprocess.Popen(c, shell=True),
                            bg=color, fg="#ffffff", font=("Arial", 10, "bold"), relief="flat", width=24, height=2)
            btn.grid(row=row, column=col, padx=10, pady=8)
            col += 1
            if col > 2:
                col = 0
                row += 1


if __name__ == "__main__":
    app = TorlisTools()
    app.mainloop()
TORLIS_TOOLS
chmod +x /usr/bin/torlis-tools

# 11b. SÜRÜCÜ YÖNETİCİSİ (NVIDIA / AMD / Intel): Debian 12 için düzeltilmiş DKMS + headers + i386 desteği
cat << 'DRIVER_MANAGER' > /usr/bin/torlis-driver-manager
#!/usr/bin/env python3
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox, scrolledtext

BG, PANEL, FG, ACCENT = "#0f172a", "#1e293b", "#e2e8f0", "#38bdf8"


def run(cmd):
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=25).stdout.strip()
    except Exception:
        return ""


NVIDIA_INSTALL = r'''
export DEBIAN_FRONTEND=noninteractive
KVER=$(uname -r)
if grep -qs 'bookworm' /etc/apt/sources.list && ! grep -qs 'non-free-firmware' /etc/apt/sources.list; then
    sed -i -E 's/(bookworm[^ ]* main)(.*)/\1 contrib non-free non-free-firmware/' /etc/apt/sources.list
fi
dpkg --add-architecture i386
apt-get update
apt-get install -y dkms build-essential firmware-misc-nonfree
apt-get install -y "linux-headers-$KVER" || apt-get install -y linux-headers-amd64
if echo "$KVER" | grep -q bpo && apt-cache policy nvidia-driver | grep -q bookworm-backports; then
    apt-get install -y -t bookworm-backports nvidia-driver nvidia-settings nvidia-vulkan-icd || \
        apt-get install -y nvidia-driver nvidia-settings nvidia-vulkan-icd
else
    apt-get install -y nvidia-driver nvidia-settings nvidia-vulkan-icd
fi
apt-get install -y firmware-nvidia-gsp nvidia-vulkan-common || true
apt-get install -y nvidia-driver-libs:i386 || true
echo "options nvidia-drm modeset=1" > /etc/modprobe.d/torlis-nvidia.conf
dkms autoinstall -k "$KVER" || true
depmod -a "$KVER" || true
update-initramfs -u -k all
'''

NVIDIA_REMOVE = (
    "export DEBIAN_FRONTEND=noninteractive; "
    "P=$(dpkg -l | awk '/^ii +(nvidia-|libnvidia-|xserver-xorg-video-nvidia)/{print $2}'); "
    "if [ -n \"$P\" ]; then apt-get purge -y $P; fi; "
    "rm -f /etc/modprobe.d/torlis-nvidia.conf; "
    "apt-get autoremove -y; update-initramfs -u -k all"
)

MESA_UPDATE = (
    "export DEBIAN_FRONTEND=noninteractive; "
    "apt-get update && "
    "apt-get install -y mesa-vulkan-drivers libgl1-mesa-dri mesa-va-drivers vulkan-tools; "
    "apt-get install -y firmware-amd-graphics firmware-misc-nonfree xserver-xorg-video-amdgpu || true; "
    "apt-get install -y intel-media-va-driver-non-free || apt-get install -y intel-media-va-driver || true; "
    "update-initramfs -u -k all"
)


class DriverManager(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Sürücü Yöneticisi")
        self.geometry("780x640")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        tk.Label(self, text="Ekran Kartı Sürücüleri", font=("Arial", 16, "bold"), fg=ACCENT, bg=BG).pack(pady=(14, 4))
        self.durum = tk.Label(self, text="", font=("DejaVu Sans Mono", 10), fg=FG, bg=PANEL,
                              justify="left", anchor="w", padx=12, pady=10)
        self.durum.pack(fill="x", padx=16, pady=6)

        satir = tk.Frame(self, bg=BG)
        satir.pack(fill="x", padx=16, pady=4)
        butonlar = [
            ("NVIDIA Sürücüsünü Kur / Onar", "#16a34a", lambda: self.root_calistir(NVIDIA_INSTALL, "NVIDIA sürücüsü kuruluyor")),
            ("NVIDIA Sürücüsünü Kaldır (nouveau'ya dön)", "#b91c1c", lambda: self.root_calistir(NVIDIA_REMOVE, "NVIDIA sürücüsü kaldırılıyor")),
            ("AMD / Intel Sürücülerini Güncelle", "#0284c7", lambda: self.root_calistir(MESA_UPDATE, "AMD/Intel sürücüleri güncelleniyor")),
            ("Durumu Yenile", "#475569", self.yenile),
        ]
        self.butonlar = []
        for i, (metin, renk, komut) in enumerate(butonlar):
            b = tk.Button(satir, text=metin, command=komut, bg=renk, fg="#ffffff", relief="flat",
                          font=("Arial", 10, "bold"), padx=10, pady=8, wraplength=320)
            b.grid(row=i // 2, column=i % 2, padx=6, pady=6, sticky="ew")
            self.butonlar.append(b)
        satir.columnconfigure(0, weight=1)
        satir.columnconfigure(1, weight=1)

        self.log = scrolledtext.ScrolledText(self, height=16, bg="#020617", fg="#a7f3d0",
                                             font=("DejaVu Sans Mono", 9), state="disabled")
        self.log.pack(fill="both", expand=True, padx=16, pady=(6, 14))
        self.yenile()

    def yaz(self, metin):
        self.log.configure(state="normal")
        self.log.insert("end", metin)
        self.log.see("end")
        self.log.configure(state="disabled")

    def yenile(self):
        gpu = run("lspci -nn | grep -Ei 'vga|3d controller|display controller'") or "Ekran kartı algılanamadı."
        kullanilan = run("lspci -k | grep -EA3 'VGA|3D controller' | grep 'Kernel driver in use'") or "Kernel driver in use: (bilinmiyor)"
        smi = run("nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null")
        mod = run("modinfo -F version nvidia 2>/dev/null")
        oneri = run("nvidia-detect 2>/dev/null | tail -n 2")
        metin = "Algılanan ekran kartları:\n" + gpu + "\n\n" + kullanilan
        metin += "\nNVIDIA sürücüsü: " + (smi if smi else ("modül hazır (" + mod + "), yeniden başlatma gerekebilir" if mod else "yüklü değil / çalışmıyor"))
        if oneri:
            metin += "\nÖnerilen: " + oneri.replace("\n", " ")
        self.durum.configure(text=metin)

    def root_calistir(self, komut, baslik):
        if not messagebox.askyesno("Onay", baslik + ".\nİnternet bağlantısı gerekir. Devam edilsin mi?"):
            return
        for b in self.butonlar:
            b.configure(state="disabled")
        self.yaz("\n=== " + baslik + " ===\n")
        threading.Thread(target=self._calistir, args=(komut,), daemon=True).start()

    def _calistir(self, komut):
        try:
            proc = subprocess.Popen(["pkexec", "bash", "-c", komut], stdout=subprocess.PIPE,
                                    stderr=subprocess.STDOUT, text=True)
            for satir in proc.stdout:
                self.after(0, self.yaz, satir)
            kod = proc.wait()
        except Exception as hata:
            kod = -1
            self.after(0, self.yaz, "Hata: %s\n" % hata)
        self.after(0, self.bitti, kod)

    def bitti(self, kod):
        for b in self.butonlar:
            b.configure(state="normal")
        self.yenile()
        if kod == 0:
            self.yaz("\n=== Tamamlandı. Değişikliklerin geçerli olması için yeniden başlatın. ===\n")
            messagebox.showinfo("Tamamlandı", "İşlem tamamlandı. Yeniden başlatmanız önerilir.")
        else:
            self.yaz("\n=== İşlem başarısız veya iptal edildi (kod %s). ===\n" % kod)
            messagebox.showwarning("Uyarı", "İşlem tamamlanamadı. Ayrıntılar günlükte.")


if __name__ == "__main__":
    DriverManager().mainloop()
DRIVER_MANAGER
chmod +x /usr/bin/torlis-driver-manager

# Açılışta NVIDIA kartı var ama sürücü çalışmıyorsa nazik bir bildirim göster
cat << 'DRIVER_CHECK' > /usr/bin/torlis-driver-check
#!/usr/bin/env bash
sleep 25
lspci 2>/dev/null | grep -qi nvidia || exit 0
if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi >/dev/null 2>&1; then
    exit 0
fi
/usr/bin/torlis-notify "NVIDIA ekran kartı algılandı" "Özel sürücü etkin değil. Araç Kutusu > Sürücü Yöneticisi ile kurup onarabilirsiniz." "video-display" "normal"
DRIVER_CHECK
chmod +x /usr/bin/torlis-driver-check

# Canlı oturumda Karşılama ekranı kendiliğinden açılır (kurulum oturumunda ve kurulu sistemde açılmaz)
cat << 'WELCOME_AUTO' > /usr/bin/torlis-welcome-autostart
#!/usr/bin/env bash
[ -d /run/live ] || exit 0
if grep -qw torlis-install /proc/cmdline && [ ! -f /run/torlis-force-live ]; then
    exit 0
fi
sleep 10
exec /usr/bin/torlis-hosgeldin
WELCOME_AUTO
chmod +x /usr/bin/torlis-welcome-autostart

mkdir -p /etc/xdg/autostart
cat << 'AUTOSTART_DRV' > /etc/xdg/autostart/torlis-driver-check.desktop
[Desktop Entry]
Type=Application
Name=Torlis Sürücü Denetimi
Exec=/usr/bin/torlis-driver-check
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
AUTOSTART_DRV

cat << 'AUTOSTART_WELCOME' > /etc/xdg/autostart/torlis-welcome-autostart.desktop
[Desktop Entry]
Type=Application
Name=Torlis Karşılama
Exec=/usr/bin/torlis-welcome-autostart
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
AUTOSTART_WELCOME

# 11c. SİSTEM YÖNETİMİ: GRUB düzenleyici, Hızlı DNS, Gelişmiş Ayarlar, Önyükleme Yöneticisi, Onarım Merkezi
mkdir -p /usr/lib/torlis
cat << 'GRUB_EDIT_PY' > /usr/lib/torlis/torlis-grub-edit
#!/usr/bin/env python3
"""Torlis GRUB düzenleyici (kök yetkisiyle çalışır).
Kullanım: torlis-grub-edit timeout <sn> | default <sıra|saved> | mitigations on|off | theme on|off
"""
import os
import re
import shutil
import subprocess
import sys

GRUB_FILE = os.environ.get("TORLIS_GRUB_FILE", "/etc/default/grub")
NO_UPDATE = os.environ.get("TORLIS_NO_UPDATE") == "1"
THEME_PATH = "/boot/grub/themes/torlis/theme.txt"


def set_var(text, key, value):
    line = "%s=%s" % (key, value)
    if re.search(r"^%s=" % re.escape(key), text, re.M):
        return re.sub(r"^%s=.*$" % re.escape(key), lambda m: line, text, count=1, flags=re.M)
    return text.rstrip("\n") + "\n" + line + "\n"


def edit_cmdline(text, fn):
    m = re.search(r'^GRUB_CMDLINE_LINUX_DEFAULT="([^"]*)"', text, re.M)
    tokens = m.group(1).split() if m else []
    tokens = fn(tokens)
    new = 'GRUB_CMDLINE_LINUX_DEFAULT="%s"' % " ".join(tokens)
    if m:
        return text[:m.start()] + new + text[m.end():]
    return text.rstrip("\n") + "\n" + new + "\n"


def main(argv):
    if len(argv) < 3:
        print(__doc__)
        return 2
    op, val = argv[1], argv[2]
    with open(GRUB_FILE, "r", encoding="utf-8") as f:
        text = f.read()
    if op == "timeout":
        if not val.isdigit() or int(val) > 120:
            print("Geçersiz süre (0-120)")
            return 2
        text = set_var(text, "GRUB_TIMEOUT", val)
    elif op == "default":
        if not (val.isdigit() or val == "saved"):
            print("Geçersiz değer")
            return 2
        text = set_var(text, "GRUB_DEFAULT", val)
    elif op == "mitigations":
        if val not in ("on", "off"):
            print("on veya off olmalı")
            return 2
        def fn(tokens):
            tokens = [t for t in tokens if not t.startswith("mitigations=")]
            if val == "off":
                tokens.append("mitigations=off")
            return tokens
        text = edit_cmdline(text, fn)
    elif op == "theme":
        if val == "off":
            text = re.sub(r"^(GRUB_THEME=.*)$", r"#\1", text, flags=re.M)
        elif val == "on":
            if re.search(r"^#\s*GRUB_THEME=", text, re.M):
                text = re.sub(r"^#\s*(GRUB_THEME=.*)$", r"\1", text, count=1, flags=re.M)
            elif not re.search(r"^GRUB_THEME=", text, re.M):
                text = set_var(text, "GRUB_THEME", '"%s"' % THEME_PATH)
        else:
            print("on veya off olmalı")
            return 2
    else:
        print(__doc__)
        return 2
    if os.path.exists(GRUB_FILE):
        shutil.copy2(GRUB_FILE, GRUB_FILE + ".torlis-yedek")
    with open(GRUB_FILE, "w", encoding="utf-8") as f:
        f.write(text)
    print("GRUB ayarı güncellendi: %s %s" % (op, val))
    if not NO_UPDATE:
        return subprocess.call(["update-grub"])
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
GRUB_EDIT_PY
chmod +x /usr/lib/torlis/torlis-grub-edit

# Tek tıkla DNS değiştirici (Cloudflare / AdGuard / Quad9 / Otomatik)
cat << 'TORLIS_DNS' > /usr/bin/torlis-dns
#!/usr/bin/env bash
# Kullanım: torlis-dns cloudflare|adguard|quad9|auto
MODE="${1:-}"
CONNS=$(nmcli -t -f NAME,TYPE connection show --active 2>/dev/null | grep -E ':(802-3-ethernet|802-11-wireless)$' | cut -d: -f1)
if [ -z "$CONNS" ]; then
    echo "Etkin kablolu veya Wi-Fi bağlantısı bulunamadı."
    exit 1
fi
while IFS= read -r c; do
    [ -n "$c" ] || continue
    case "$MODE" in
        cloudflare)
            nmcli connection modify "$c" ipv4.dns "1.1.1.1 1.0.0.1" ipv4.ignore-auto-dns yes
            ;;
        adguard)
            nmcli connection modify "$c" ipv4.dns "94.140.14.14 94.140.15.15" ipv4.ignore-auto-dns yes
            ;;
        quad9)
            nmcli connection modify "$c" ipv4.dns "9.9.9.9 149.112.112.112" ipv4.ignore-auto-dns yes
            ;;
        auto)
            nmcli connection modify "$c" ipv4.dns "" ipv4.ignore-auto-dns no
            ;;
        *)
            echo "Kullanım: torlis-dns cloudflare|adguard|quad9|auto"
            exit 2
            ;;
    esac
    nmcli connection up "$c" >/dev/null 2>&1 || true
    echo "DNS güncellendi ($MODE): $c"
done <<< "$CONNS"
TORLIS_DNS
chmod +x /usr/bin/torlis-dns

cat << 'ADVANCED_SETTINGS' > /usr/bin/torlis-advanced-settings
#!/usr/bin/env python3
import re
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox, ttk

BG, PANEL, FG, ACCENT = "#0f172a", "#1e293b", "#e2e8f0", "#38bdf8"
GRUB_EDIT = "/usr/lib/torlis/torlis-grub-edit"

ANIM_AC = 'kwriteconfig5 --file kdeglobals --group KDE --key AnimationDurationFactor 1; kwriteconfig5 --file kwinrc --group Compositing --key AnimationSpeed 3; echo "Animasyonlar acildi."'
ANIM_KAPAT = 'kwriteconfig5 --file kdeglobals --group KDE --key AnimationDurationFactor 0; kwriteconfig5 --file kwinrc --group Compositing --key AnimationSpeed 0; echo "Animasyonlar kapatildi."'
TEMA_KOYU = 'plasma-apply-colorscheme BreezeDark; echo "Koyu tema secildi."'
TEMA_ACIK = 'plasma-apply-colorscheme BreezeLight; echo "Acik tema secildi."'
CONKY_TOGGLE = "pgrep -x conky >/dev/null && pkill -x conky || conky -d -c /etc/conky/torlis-conky.conf"
SISTEM_BILGI = ("head -n 6 /etc/os-release; echo; uname -srm; echo; uptime -p; echo; free -h; echo; df -h /; echo; "
                "[ -d /sys/firmware/efi ] && echo 'Onyukleme: UEFI' || echo 'Onyukleme: BIOS (Legacy)'; "
                "echo; lscpu | grep -E 'Model name|CPU\\(s\\)'")


def sudo_var():
    try:
        return subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=5).returncode == 0
    except Exception:
        return False


class AdvancedSettings(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis Gelişmiş Ayarlar")
        self.geometry("840x720")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        tk.Label(self, text="Gelişmiş Ayarlar", font=("Arial", 16, "bold"), fg=ACCENT, bg=BG).pack(pady=(12, 2))
        tk.Label(self, text="Performans, ağ/DNS, güvenlik, görünüm ve sistem ayarları tek yerde.", fg="#94a3b8", bg=BG).pack()

        defter = ttk.Notebook(self)
        defter.pack(fill="both", expand=True, padx=14, pady=8)
        self.performans = self.sekme(defter, "Performans")
        self.ag = self.sekme(defter, "Ağ & DNS")
        self.guvenlik = self.sekme(defter, "Güvenlik")
        self.gorunum = self.sekme(defter, "Görünüm")
        self.sistem = self.sekme(defter, "Sistem")

        self.log = tk.Text(self, height=9, bg="#020617", fg="#a7f3d0", font=("DejaVu Sans Mono", 9))
        self.log.pack(fill="x", padx=14, pady=(0, 12))

        self.performans_kur()
        self.ag_kur()
        self.guvenlik_kur()
        self.gorunum_kur()
        self.sistem_kur()

    def sekme(self, defter, ad):
        f = tk.Frame(defter, bg=BG)
        defter.add(f, text=ad)
        return f

    def baslik(self, f, metin):
        tk.Label(f, text=metin, font=("Arial", 11, "bold"), fg=FG, bg=BG).pack(anchor="w", padx=12, pady=(12, 4))

    def satir(self, f):
        s = tk.Frame(f, bg=BG)
        s.pack(fill="x", padx=12, pady=3)
        return s

    def dugme(self, ust, metin, komut, renk="#2563eb"):
        b = tk.Button(ust, text=metin, command=komut, bg=renk, fg="#ffffff", relief="flat",
                      font=("Arial", 9, "bold"), padx=10, pady=6)
        b.pack(side="left", padx=4)
        return b

    def yaz(self, metin):
        self.log.insert("end", metin)
        self.log.see("end")

    def calistir(self, cmd, kok=False, onay=None):
        if onay and not messagebox.askyesno("Onay", onay):
            return
        if kok:
            argv = ["sudo", "-n", "bash", "-c", cmd] if sudo_var() else ["pkexec", "bash", "-c", cmd]
        else:
            argv = ["bash", "-c", cmd]
        self.yaz("\n$ %s\n" % cmd)
        threading.Thread(target=self._calistir, args=(argv,), daemon=True).start()

    def _calistir(self, argv):
        try:
            p = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            for satir in p.stdout:
                self.after(0, self.yaz, satir)
            kod = p.wait()
        except Exception as hata:
            kod = -1
            self.after(0, self.yaz, "Hata: %s\n" % hata)
        self.after(0, self.yaz, "--- bitti (kod %s) ---\n" % kod)

    def performans_kur(self):
        f = self.performans
        self.baslik(f, "Güç profili")
        s = self.satir(f)
        self.dugme(s, "Performans", lambda: self.calistir("powerprofilesctl set performance && echo 'Performans profili secildi.'"), "#16a34a")
        self.dugme(s, "Dengeli", lambda: self.calistir("powerprofilesctl set balanced && echo 'Dengeli profil secildi.'"))
        self.dugme(s, "Güç Tasarrufu", lambda: self.calistir("powerprofilesctl set power-saver && echo 'Guc tasarrufu secildi.'"), "#b45309")

        self.baslik(f, "Oyun modu")
        s = self.satir(f)
        self.dugme(s, "Oyun Modunu Aç", lambda: self.calistir("/usr/bin/torlis-game-boost on"), "#7c3aed")
        self.dugme(s, "Oyun Modunu Kapat", lambda: self.calistir("/usr/bin/torlis-game-boost off"), "#475569")

        self.baslik(f, "Bellek (swappiness)")
        s = self.satir(f)
        tk.Label(s, text="Değer (0-200):", fg=FG, bg=BG).pack(side="left")
        self.swap = tk.Spinbox(s, from_=0, to=200, width=6)
        self.swap.delete(0, "end")
        self.swap.insert(0, "100")
        self.swap.pack(side="left", padx=8)
        self.dugme(s, "Uygula", self.swap_uygula)

        self.baslik(f, "Disk ve bellek optimizasyonu")
        s = self.satir(f)
        self.dugme(s, "RAM Önbelleğini Rahatlat", lambda: self.calistir("sync && echo 3 > /proc/sys/vm/drop_caches && free -h", kok=True), "#0284c7")
        self.dugme(s, "SSD TRIM çalıştır", lambda: self.calistir("fstrim -av", kok=True), "#0369a1")
        self.dugme(s, "zram durumu", lambda: self.calistir("zramctl; echo; swapon --show"), "#475569")

    def ag_kur(self):
        f = self.ag
        self.baslik(f, "Hızlı DNS ve Gizlilik Değiştirici")
        tk.Label(f, text="Aktif Wi-Fi / Ethernet bağlantıları için tek tıkla DNS sunucusunu değiştirir.",
                 fg="#94a3b8", bg=BG, wraplength=740, justify="left").pack(anchor="w", padx=12)
        s = self.satir(f)
        self.dugme(s, "Cloudflare (1.1.1.1 - Hızlı)", lambda: self.calistir("/usr/bin/torlis-dns cloudflare", kok=True), "#2563eb")
        self.dugme(s, "AdGuard (Reklam Engelleyici)", lambda: self.calistir("/usr/bin/torlis-dns adguard", kok=True), "#16a34a")
        self.dugme(s, "Quad9 (9.9.9.9 - Güvenlik)", lambda: self.calistir("/usr/bin/torlis-dns quad9", kok=True), "#7c3aed")
        self.dugme(s, "Otomatik (ISP)", lambda: self.calistir("/usr/bin/torlis-dns auto", kok=True), "#475569")

        self.baslik(f, "Telefon Bağlantısı (Torlis / KDE Connect)")
        s = self.satir(f)
        self.dugme(s, "Torlis Telefon Bağlantısını Aç", lambda: subprocess.Popen(["/usr/bin/torlis-phone-connect"]), "#0284c7")
        self.dugme(s, "Güvenlik Duvarı Portlarını Aç", lambda: self.calistir("ufw allow 1714:1764/tcp && ufw allow 1714:1764/udp", kok=True), "#475569")

    def swap_uygula(self):
        v = self.swap.get().strip()
        if v.isdigit() and 0 <= int(v) <= 200:
            self.calistir("sysctl -w vm.swappiness=%s && echo 'vm.swappiness=%s' > /etc/sysctl.d/98-torlis-kullanici.conf" % (v, v), kok=True)
        else:
            messagebox.showwarning("Geçersiz", "0 ile 200 arasında bir sayı girin.")

    def guvenlik_kur(self):
        f = self.guvenlik
        self.baslik(f, "CPU güvenlik korumaları (mitigations)")
        tk.Label(f, text="Kapalıyken performans artar, ancak işlemci açıklarına karşı koruma azalır. Yeniden başlatma gerekir.",
                 fg="#94a3b8", bg=BG, wraplength=740, justify="left").pack(anchor="w", padx=12)
        s = self.satir(f)
        self.dugme(s, "Korumaları Aç (güvenli)", lambda: self.calistir("%s mitigations on" % GRUB_EDIT, kok=True), "#16a34a")
        self.dugme(s, "Korumaları Kapat (hızlı)", lambda: self.calistir("%s mitigations off" % GRUB_EDIT, kok=True,
                                                                          onay="CPU güvenlik korumaları kapatılacak. Devam edilsin mi?"), "#b91c1c")
        self.dugme(s, "Şu anki durum", lambda: self.calistir("grep -o 'mitigations=[a-z,]*' /proc/cmdline || echo 'mitigations: varsayilan (acik)'"), "#475569")

        self.baslik(f, "Güvenlik duvarı (ufw)")
        s = self.satir(f)
        self.dugme(s, "Etkinleştir (KDE Connect dahil)", lambda: self.calistir("ufw allow 1714:1764/tcp && ufw allow 1714:1764/udp && ufw --force enable", kok=True), "#16a34a")
        self.dugme(s, "Kapat", lambda: self.calistir("ufw disable", kok=True), "#b91c1c")
        self.dugme(s, "Durum", lambda: self.calistir("ufw status verbose", kok=True), "#475569")

        self.baslik(f, "Hesaplar")
        s = self.satir(f)
        self.dugme(s, "Root hesabı durumu", lambda: self.calistir("passwd -S root", kok=True), "#475569")

    def gorunum_kur(self):
        f = self.gorunum
        self.baslik(f, "Animasyonlar")
        s = self.satir(f)
        self.dugme(s, "Aç", lambda: self.calistir(ANIM_AC), "#16a34a")
        self.dugme(s, "Kapat (daha hızlı)", lambda: self.calistir(ANIM_KAPAT), "#475569")
        self.baslik(f, "Tema")
        s = self.satir(f)
        self.dugme(s, "Koyu tema", lambda: self.calistir(TEMA_KOYU), "#1e40af")
        self.dugme(s, "Açık tema", lambda: self.calistir(TEMA_ACIK), "#475569")
        self.baslik(f, "Masaüstü")
        s = self.satir(f)
        self.dugme(s, "Duvar kağıdını değiştir", lambda: self.calistir("/usr/bin/torlis-wallpaper"), "#0e7490")
        self.dugme(s, "Sistem göstergesi (Conky) aç/kapat", lambda: self.calistir(CONKY_TOGGLE), "#4338ca")

    def sistem_kur(self):
        f = self.sistem
        self.baslik(f, "Bilgisayar adı")
        s = self.satir(f)
        self.ad = tk.Entry(s, width=28)
        self.ad.pack(side="left", padx=4)
        self.dugme(s, "Uygula", self.ad_uygula)

        self.baslik(f, "Saat")
        s = self.satir(f)
        self.dugme(s, "Otomatik saat eşitleme: Aç", lambda: self.calistir("timedatectl set-ntp true && echo 'Saat esitleme acik.'", kok=True), "#16a34a")
        self.dugme(s, "Kapat", lambda: self.calistir("timedatectl set-ntp false && echo 'Saat esitleme kapali.'", kok=True), "#475569")

        self.baslik(f, "Bilgi")
        s = self.satir(f)
        self.dugme(s, "Sistem bilgisi", lambda: self.calistir(SISTEM_BILGI), "#0284c7")

        self.baslik(f, "Diğer Torlis araçları")
        s = self.satir(f)
        self.dugme(s, "Önyükleme Yöneticisi", lambda: subprocess.Popen(["/usr/bin/torlis-boot-manager"]), "#7c3aed")
        self.dugme(s, "Onarım Merkezi", lambda: subprocess.Popen(["/usr/bin/torlis-repair"]), "#b45309")
        self.dugme(s, "Sürücü Yöneticisi", lambda: subprocess.Popen(["/usr/bin/torlis-driver-manager"]), "#16a34a")

    def ad_uygula(self):
        v = self.ad.get().strip().lower()
        if re.fullmatch(r"[a-z0-9]([a-z0-9-]{0,30}[a-z0-9])?", v):
            self.calistir("hostnamectl set-hostname %s && echo 'Bilgisayar adi: %s'" % (v, v), kok=True,
                          onay="Bilgisayar adı '%s' olarak değiştirilecek. Devam edilsin mi?" % v)
        else:
            messagebox.showwarning("Geçersiz ad", "Yalnızca küçük harf, rakam ve tire kullanın (örnek: torlis-pc).")


if __name__ == "__main__":
    AdvancedSettings().mainloop()
ADVANCED_SETTINGS
chmod +x /usr/bin/torlis-advanced-settings

cat << 'BOOT_MANAGER' > /usr/bin/torlis-boot-manager
#!/usr/bin/env python3
import os
import re
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox, ttk

BG, PANEL, FG, ACCENT = "#0f172a", "#1e293b", "#e2e8f0", "#38bdf8"
GRUB_EDIT = "/usr/lib/torlis/torlis-grub-edit"


def calistir_cikti(cmd):
    try:
        return subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=25).stdout
    except Exception:
        return ""


def sudo_var():
    try:
        return subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=5).returncode == 0
    except Exception:
        return False


def parse_efibootmgr(text):
    """efibootmgr çıktısını (girişler, sıra, şu anki) olarak ayrıştırır."""
    entries, order, current = [], [], ""
    for line in text.splitlines():
        m = re.match(r"^Boot([0-9A-Fa-f]{4})(\*?)\s+(.*?)(?:\t.*)?$", line)
        if m:
            entries.append((m.group(1).upper(), m.group(3).strip(), bool(m.group(2))))
        elif line.startswith("BootOrder:"):
            order = [x.strip().upper() for x in line.split(":", 1)[1].split(",") if x.strip()]
        elif line.startswith("BootCurrent:"):
            current = line.split(":", 1)[1].strip().upper()
    return entries, order, current


def parse_grub_menu(text):
    """grub.cfg içindeki üst düzey menü başlıklarını sırasıyla döndürür."""
    return re.findall(r"^menuentry\s+'([^']*)'", text, re.M)


class BootManager(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis Önyükleme Yöneticisi (UEFI / GRUB)")
        self.geometry("820x680")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None
        self.uefi = os.path.isdir("/sys/firmware/efi")
        self.entries, self.order, self.current = [], [], ""

        tk.Label(self, text="Önyükleme Yöneticisi", font=("Arial", 16, "bold"), fg=ACCENT, bg=BG).pack(pady=(12, 2))
        self.bilgi = tk.Label(self, text="", font=("DejaVu Sans Mono", 10), fg=FG, bg=PANEL,
                              justify="left", anchor="w", padx=12, pady=8)
        self.bilgi.pack(fill="x", padx=14, pady=6)

        self.defter = ttk.Notebook(self)
        self.defter.pack(fill="both", expand=True, padx=14, pady=4)
        self.sekme_uefi = tk.Frame(self.defter, bg=BG)
        self.sekme_grub = tk.Frame(self.defter, bg=BG)
        self.defter.add(self.sekme_uefi, text="UEFI Girişleri")
        self.defter.add(self.sekme_grub, text="GRUB Ayarları")
        self.uefi_sekmesi_kur()
        self.grub_sekmesi_kur()

        self.log = tk.Text(self, height=7, bg="#020617", fg="#a7f3d0", font=("DejaVu Sans Mono", 9))
        self.log.pack(fill="x", padx=14, pady=(4, 12))
        self.yenile()

    def yaz(self, metin):
        self.log.insert("end", metin)
        self.log.see("end")

    def root_calistir(self, cmd, sonra=None):
        argv = (["sudo", "-n", "bash", "-c", cmd] if sudo_var() else ["pkexec", "bash", "-c", cmd])
        self.yaz("\n$ %s\n" % cmd)
        threading.Thread(target=self._calistir, args=(argv, sonra), daemon=True).start()

    def _calistir(self, argv, sonra):
        try:
            p = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            for satir in p.stdout:
                self.after(0, self.yaz, satir)
            kod = p.wait()
        except Exception as hata:
            kod = -1
            self.after(0, self.yaz, "Hata: %s\n" % hata)
        self.after(0, self.yaz, "--- bitti (kod %s) ---\n" % kod)
        if sonra:
            self.after(0, sonra)

    def uefi_sekmesi_kur(self):
        f = self.sekme_uefi
        self.liste = tk.Listbox(f, height=8, bg=PANEL, fg=FG, selectbackground="#2563eb",
                                font=("DejaVu Sans Mono", 10), activestyle="none")
        self.liste.pack(fill="both", expand=True, padx=8, pady=8)
        sira = tk.Frame(f, bg=BG)
        sira.pack(fill="x", padx=8, pady=(0, 8))
        dugmeler = [
            ("İlk sıraya al", "#2563eb", self.ilk_sira),
            ("Sonraki açılışta kullan", "#0284c7", self.sonraki_acilis),
            ("Seçili girişi sil", "#b91c1c", self.giris_sil),
            ("Firmware (UEFI) ayarlarına yeniden başlat", "#7c3aed", self.firmware_ayar),
            ("Listeyi yenile", "#475569", self.yenile),
        ]
        for i, (metin, renk, komut) in enumerate(dugmeler):
            tk.Button(sira, text=metin, command=komut, bg=renk, fg="#ffffff", relief="flat",
                      font=("Arial", 9, "bold"), padx=8, pady=6).grid(row=i // 3, column=i % 3, padx=4, pady=4, sticky="ew")

    def secili_giris(self):
        sec = self.liste.curselection()
        if not sec or sec[0] >= len(self.entries):
            messagebox.showinfo("Seçim yok", "Önce listeden bir giriş seçin.")
            return None
        return self.entries[sec[0]][0]

    def ilk_sira(self):
        if not self.uefi:
            return
        n = self.secili_giris()
        if n is None:
            return
        yeni = [n] + [x for x in self.order if x != n]
        self.root_calistir("efibootmgr -o %s" % ",".join(yeni), self.yenile)

    def sonraki_acilis(self):
        n = self.secili_giris()
        if n is not None and self.uefi:
            self.root_calistir("efibootmgr -n %s" % n, self.yenile)

    def giris_sil(self):
        n = self.secili_giris()
        if n is None or not self.uefi:
            return
        if messagebox.askyesno("Onay", "Boot%s girişi silinsin mi?\nBu işlem geri alınamaz." % n):
            self.root_calistir("efibootmgr -b %s -B" % n, self.yenile)

    def firmware_ayar(self):
        if not self.uefi:
            messagebox.showinfo("Bilgi", "Bu bilgisayar BIOS (Legacy) modunda açılmış.")
            return
        if messagebox.askyesno("Onay", "Bilgisayar yeniden başlatılıp UEFI ayar ekranı açılacak. Devam edilsin mi?"):
            self.root_calistir("systemctl reboot --firmware-setup")

    def grub_sekmesi_kur(self):
        f = self.sekme_grub
        satir1 = tk.Frame(f, bg=BG)
        satir1.pack(fill="x", padx=10, pady=10)
        tk.Label(satir1, text="Menü bekleme süresi (sn):", fg=FG, bg=BG).pack(side="left")
        self.sure = tk.Spinbox(satir1, from_=0, to=60, width=5)
        self.sure.pack(side="left", padx=8)
        tk.Button(satir1, text="Uygula", bg="#2563eb", fg="#ffffff", relief="flat",
                  command=self.sure_uygula).pack(side="left")

        satir2 = tk.Frame(f, bg=BG)
        satir2.pack(fill="x", padx=10, pady=6)
        tk.Label(satir2, text="Varsayılan menü girişi:", fg=FG, bg=BG).pack(side="left")
        self.varsayilan = ttk.Combobox(satir2, width=48, state="readonly")
        self.varsayilan.pack(side="left", padx=8)
        tk.Button(satir2, text="Uygula", bg="#2563eb", fg="#ffffff", relief="flat",
                  command=self.varsayilan_uygula).pack(side="left")

        satir3 = tk.Frame(f, bg=BG)
        satir3.pack(fill="x", padx=10, pady=6)
        for metin, renk, komut in (
            ("Torlis temasını aç", "#0284c7", lambda: self.grub_islem("theme on")),
            ("Torlis temasını kapat", "#475569", lambda: self.grub_islem("theme off")),
            ("GRUB menüsünü yenile (update-grub)", "#16a34a", lambda: self.root_calistir("update-grub", self.yenile)),
        ):
            tk.Button(satir3, text=metin, command=komut, bg=renk, fg="#ffffff", relief="flat",
                      padx=8, pady=6).pack(side="left", padx=4)

        satir4 = tk.Frame(f, bg=BG)
        satir4.pack(fill="x", padx=10, pady=6)
        tk.Button(satir4, text="GRUB'ı UEFI için yeniden kur (onarım)", bg="#b45309", fg="#ffffff", relief="flat",
                  padx=8, pady=6, command=self.grub_yeniden_kur).pack(side="left", padx=4)
        tk.Label(f, text="Not: Ayar değişiklikleri bir sonraki açılışta geçerli olur. Önceki dosya /etc/default/grub.torlis-yedek olarak saklanır.",
                 fg="#94a3b8", bg=BG, wraplength=740, justify="left").pack(anchor="w", padx=12, pady=10)

    def grub_islem(self, argumanlar):
        self.root_calistir("%s %s" % (GRUB_EDIT, argumanlar), self.yenile)

    def sure_uygula(self):
        v = self.sure.get().strip()
        if v.isdigit() and 0 <= int(v) <= 60:
            self.grub_islem("timeout %s" % v)
        else:
            messagebox.showwarning("Geçersiz", "0 ile 60 arasında bir sayı girin.")

    def varsayilan_uygula(self):
        i = self.varsayilan.current()
        if i >= 0:
            self.grub_islem("default %d" % i)

    def grub_yeniden_kur(self):
        if not self.uefi:
            messagebox.showinfo("Bilgi", "Bu işlev yalnızca UEFI modunda kullanılabilir.")
            return
        if messagebox.askyesno("Onay", "GRUB, UEFI sistem bölümüne yeniden kurulacak. Devam edilsin mi?"):
            self.root_calistir("grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=debian && update-grub")

    def yenile(self):
        sb = calistir_cikti("mokutil --sb-state 2>&1").strip().splitlines()
        sb = sb[0] if sb else "bilinmiyor"
        mod = "UEFI" if self.uefi else "BIOS (Legacy)"
        self.bilgi.configure(text="Önyükleme modu : %s\nSecure Boot    : %s" % (mod, sb))

        self.liste.delete(0, "end")
        if self.uefi:
            self.entries, self.order, self.current = parse_efibootmgr(calistir_cikti("efibootmgr 2>&1"))
            for kimlik, ad, aktif in self.entries:
                isaret = ""
                if kimlik == self.current:
                    isaret += "  [şu an açılan]"
                if self.order and kimlik == self.order[0]:
                    isaret += "  [ilk sıra]"
                self.liste.insert("end", "Boot%s  %s%s" % (kimlik, ad, isaret))
            if not self.entries:
                self.liste.insert("end", "UEFI girişi okunamadı (efibootmgr yüklü mü?)")
        else:
            self.entries, self.order, self.current = [], [], ""
            self.liste.insert("end", "Bu bilgisayar BIOS (Legacy) modunda; UEFI girişi yok.")

        zaman = re.search(r"^GRUB_TIMEOUT=(\d+)", calistir_cikti("cat /etc/default/grub 2>/dev/null"), re.M)
        self.sure.delete(0, "end")
        self.sure.insert(0, zaman.group(1) if zaman else "5")
        basliklar = parse_grub_menu(calistir_cikti("cat /boot/grub/grub.cfg 2>/dev/null"))
        self.varsayilan["values"] = ["%d: %s" % (i, b) for i, b in enumerate(basliklar)]
        if basliklar and self.varsayilan.current() < 0:
            self.varsayilan.current(0)


if __name__ == "__main__":
    BootManager().mainloop()
BOOT_MANAGER
chmod +x /usr/bin/torlis-boot-manager

cat << 'REPAIR_CENTER' > /usr/bin/torlis-repair
#!/usr/bin/env python3
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox

BG, PANEL, FG, ACCENT = "#0f172a", "#1e293b", "#e2e8f0", "#38bdf8"


def sudo_var():
    try:
        return subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=5).returncode == 0
    except Exception:
        return False


ISLEMLER = [
    ("Bozuk paketleri onar",
     "Yarım kalmış paket kurulumlarını tamamlar ve eksik bağımlılıkları giderir.",
     "export DEBIAN_FRONTEND=noninteractive; dpkg --configure -a; apt-get -f install -y", True, None),
    ("NVIDIA DKMS modülünü yeniden derle",
     "Çekirdek güncellemesi sonrası NVIDIA sürücü modülünü mevcut çekirdek için yeniden kurar.",
     "dkms autoinstall -k \"$(uname -r)\" && depmod -a && update-initramfs -u", True, None),
    ("Önyükleme görüntüsünü yeniden oluştur",
     "initramfs dosyalarını yeniden üretir (açılış sorunlarında işe yarar).",
     "update-initramfs -u -k all", True, None),
    ("GRUB menüsünü yenile",
     "Önyükleme menüsünü (update-grub) yeniden oluşturur.",
     "update-grub", True, None),
    ("UEFI GRUB'ı yeniden kur",
     "Sistem açılmıyorsa UEFI önyükleyiciyi yeniden yazar.",
     "if [ -d /sys/firmware/efi ]; then grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=debian && update-grub; else echo 'Bu bilgisayar UEFI modunda degil.'; fi",
     True, "UEFI önyükleyici yeniden kurulacak. Devam edilsin mi?"),
    ("Disk sağlık kontrolü (SMART)",
     "Tüm disklerin SMART sağlık durumunu gösterir.",
     "for d in /dev/sd? /dev/nvme?n?; do [ -e \"$d\" ] && { echo \"== $d\"; smartctl -H \"$d\"; }; done", True, None),
    ("Disk kontrolünü bir sonraki açılışa planla",
     "Sonraki açılışta dosya sistemi taranır (fsck).",
     "touch /forcefsck && echo 'Bir sonraki acilista disk kontrol edilecek.'", True, None),
    ("Başarısız servisleri göster ve sıfırla",
     "Hata veren sistem servislerini listeler ve durumlarını temizler.",
     "systemctl --failed --no-pager; systemctl reset-failed; echo 'Sifirlandi.'", True, None),
    ("Ağ servisini yeniden başlat",
     "NetworkManager'ı yeniden başlatır (internet bağlantısı sorunlarında).",
     "systemctl restart NetworkManager && echo 'Ag servisi yeniden baslatildi.'", True, None),
    ("Ses servisini yeniden başlat",
     "PipeWire ses servislerini yeniden başlatır (ses gelmiyorsa).",
     "systemctl --user restart wireplumber pipewire pipewire-pulse && echo 'Ses servisleri yeniden baslatildi.'", False, None),
    ("Geçici dosyaları ve günlükleri temizle",
     "Paket önbelleğini ve eski sistem günlüklerini temizler.",
     "apt-get clean; journalctl --vacuum-time=3d", True, None),
    ("Masaüstü ayarlarını sıfırla",
     "Torlis ilk ayarlarını ve KDE Plasma masaüstü düzenini varsayılana döndürür (oturum yeniden açılmalı).",
     "rm -f \"$HOME/.config/torlis-ilk-ayar-yapildi\" \"$HOME/.config/plasma-org.kde.plasma.desktop-appletsrc\"; echo 'Sifirlandi. Oturumu kapatip tekrar acin.'",
     False, "Masaüstü düzeni varsayılana dönecek. Devam edilsin mi?"),
]


class RepairCenter(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis Onarım ve Kurtarma Merkezi")
        self.geometry("820x640")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        tk.Label(self, text="Onarım ve Kurtarma Merkezi", font=("Arial", 16, "bold"), fg=ACCENT, bg=BG).pack(pady=(12, 2))
        tk.Label(self, text="Bir işlem seçin, açıklamasını okuyun ve Çalıştır'a basın.", fg="#94a3b8", bg=BG).pack()

        orta = tk.Frame(self, bg=BG)
        orta.pack(fill="both", expand=True, padx=14, pady=8)
        self.liste = tk.Listbox(orta, width=38, bg=PANEL, fg=FG, selectbackground="#2563eb",
                                font=("Arial", 10), activestyle="none")
        self.liste.pack(side="left", fill="y")
        for baslik, _a, _c, _r, _o in ISLEMLER:
            self.liste.insert("end", baslik)
        self.liste.bind("<<ListboxSelect>>", self.secim_degisti)

        sag = tk.Frame(orta, bg=BG)
        sag.pack(side="left", fill="both", expand=True, padx=12)
        self.aciklama = tk.Label(sag, text="", fg=FG, bg=PANEL, wraplength=380, justify="left",
                                 anchor="nw", padx=12, pady=12, height=7)
        self.aciklama.pack(fill="x")
        self.dugme = tk.Button(sag, text="Çalıştır", bg="#16a34a", fg="#ffffff", relief="flat",
                               font=("Arial", 11, "bold"), padx=16, pady=8, command=self.calistir)
        self.dugme.pack(pady=12)

        self.log = tk.Text(self, height=12, bg="#020617", fg="#a7f3d0", font=("DejaVu Sans Mono", 9))
        self.log.pack(fill="both", expand=True, padx=14, pady=(0, 12))
        self.liste.selection_set(0)
        self.secim_degisti()

    def secili(self):
        sec = self.liste.curselection()
        return ISLEMLER[sec[0]] if sec else None

    def secim_degisti(self, _olay=None):
        i = self.secili()
        if i:
            self.aciklama.configure(text=i[0] + "\n\n" + i[1] + ("\n\n(Yönetici yetkisi gerekir)" if i[3] else ""))

    def yaz(self, metin):
        self.log.insert("end", metin)
        self.log.see("end")

    def calistir(self):
        i = self.secili()
        if not i:
            return
        baslik, _aciklama, komut, kok, onay = i
        if onay and not messagebox.askyesno("Onay", onay):
            return
        if kok:
            argv = ["sudo", "-n", "bash", "-c", komut] if sudo_var() else ["pkexec", "bash", "-c", komut]
        else:
            argv = ["bash", "-c", komut]
        self.dugme.configure(state="disabled")
        self.yaz("\n=== %s ===\n" % baslik)
        threading.Thread(target=self._calistir, args=(argv,), daemon=True).start()

    def _calistir(self, argv):
        try:
            p = subprocess.Popen(argv, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            for satir in p.stdout:
                self.after(0, self.yaz, satir)
            kod = p.wait()
        except Exception as hata:
            kod = -1
            self.after(0, self.yaz, "Hata: %s\n" % hata)
        self.after(0, self.bitti, kod)

    def bitti(self, kod):
        self.yaz("--- bitti (kod %s) ---\n" % kod)
        self.dugme.configure(state="normal")


if __name__ == "__main__":
    RepairCenter().mainloop()
REPAIR_CENTER
chmod +x /usr/bin/torlis-repair

# 11d. TORLIS TELEFON BAĞLANTISI (Özel Uygulama: Wi-Fi KDE Connect + USB ADB + QR Eşleştirme)
cat << 'PHONE_CONNECT' > /usr/bin/torlis-phone-connect
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Torlis Telefon Bağlantısı: Wi-Fi (KDE Connect) + USB (ADB) + QR Eşleştirme."""
import os
import re
import shutil
import socket
import subprocess
import threading
import tkinter as tk
from tkinter import filedialog, messagebox, scrolledtext, ttk

BG, PANEL, CARD, FG, ACCENT = "#0f172a", "#1e293b", "#162235", "#e2e8f0", "#38bdf8"
QR_PATH = "/tmp/torlis-phone-qr.png"


def run_cmd(cmd, timeout=12):
    try:
        r = subprocess.run(cmd, shell=True, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout or "").strip(), (r.stderr or "").strip()
    except Exception as exc:
        return 1, "", str(exc)


def get_local_ip():
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(1.0)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        _rc, out, _err = run_cmd("hostname -I | awk '{print $1}'")
        return out or "127.0.0.1"


def ensure_services():
    """UFW portlarını ve kdeconnectd arka plan servisini hazırlar."""
    run_cmd("if command -v ufw >/dev/null 2>&1 && sudo -n ufw status 2>/dev/null | grep -qi 'Status: active'; then "
            "sudo -n ufw allow 1714:1764/tcp >/dev/null 2>&1; sudo -n ufw allow 1714:1764/udp >/dev/null 2>&1; fi",
            timeout=6)
    rc, _, _ = run_cmd("pgrep -x kdeconnectd", timeout=4)
    if rc != 0:
        for d in ("/usr/lib/x86_64-linux-gnu/libexec/kdeconnectd", "/usr/lib/libexec/kdeconnectd", "/usr/bin/kdeconnectd"):
            if os.path.exists(d) and os.access(d, os.X_OK):
                subprocess.Popen([d], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                break


class TorlisPhoneConnect(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis Telefon Bağlantısı (Wi-Fi & USB)")
        self.geometry("940x680")
        self.minsize(820, 580)
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None
        self.qr_img = None
        self.devices = []  # list of dicts: {kind, id, name, status, battery}

        style = ttk.Style()
        style.theme_use("default")
        style.configure("TNotebook", background=BG, borderwidth=0)
        style.configure("TNotebook.Tab", background=PANEL, foreground="#94a3b8", padding=[14, 7], font=("Arial", 10, "bold"))
        style.map("TNotebook.Tab", background=[("selected", "#2563eb")], foreground=[("selected", "#ffffff")])
        style.configure("Treeview", background=PANEL, foreground=FG, fieldbackground=PANEL, rowheight=28, font=("Arial", 10))
        style.configure("Treeview.Heading", background="#0b1220", foreground=ACCENT, font=("Arial", 10, "bold"))
        style.map("Treeview", background=[("selected", "#2563eb")], foreground=[("selected", "#ffffff")])

        self._build_header()
        self.nb = ttk.Notebook(self)
        self.nb.pack(fill="both", expand=True, padx=14, pady=8)

        self.tab_devices = tk.Frame(self.nb, bg=BG)
        self.tab_sms = tk.Frame(self.nb, bg=BG)
        self.tab_notif = tk.Frame(self.nb, bg=BG)
        self.tab_files = tk.Frame(self.nb, bg=BG)
        self.nb.add(self.tab_devices, text="Cihazlar & QR Eşleştirme")
        self.nb.add(self.tab_sms, text="SMS Mesajları")
        self.nb.add(self.tab_notif, text="Bildirimler & Aramalar")
        self.nb.add(self.tab_files, text="Dosya & USB ADB")

        self._build_devices_tab()
        self._build_sms_tab()
        self._build_notif_tab()
        self._build_files_tab()

        self.status_bar = tk.Label(self, text="Servisler başlatılıyor...", bg="#0b1220", fg="#94a3b8",
                                   anchor="w", padx=14, pady=6, font=("Arial", 9))
        self.status_bar.pack(fill="x", side="bottom")

        threading.Thread(target=self._startup, daemon=True).start()

    def _build_header(self):
        hdr = tk.Frame(self, bg=PANEL, padx=14, pady=10)
        hdr.pack(fill="x", padx=14, pady=(12, 4))
        tk.Label(hdr, text="Torlis Telefon Bağlantısı", font=("Arial", 16, "bold"), fg=ACCENT, bg=PANEL).pack(side="left")
        self.net_lbl = tk.Label(hdr, text="Yerel IP: ...", font=("DejaVu Sans Mono", 10), fg=FG, bg=PANEL)
        self.net_lbl.pack(side="right")

    def _build_devices_tab(self):
        f = self.tab_devices
        top = tk.Frame(f, bg=BG)
        top.pack(fill="both", expand=True, padx=10, pady=10)

        left = tk.Frame(top, bg=BG)
        left.pack(side="left", fill="both", expand=True, padx=(0, 10))
        tk.Label(left, text="Algılanan Telefonlar (Wi-Fi / USB ADB)", font=("Arial", 11, "bold"), fg=FG, bg=BG).pack(anchor="w", pady=(0, 6))

        cols = ("tur", "ad", "kimlik", "durum", "pil")
        self.tree = ttk.Treeview(left, columns=cols, show="headings", height=11)
        for c, h, w in (("tur", "Bağlantı", 85), ("ad", "Cihaz Adı", 170), ("kimlik", "Cihaz Kimliği", 150),
                        ("durum", "Durum", 130), ("pil", "Pil", 65)):
            self.tree.heading(c, text=h)
            self.tree.column(c, width=w, anchor="w")
        self.tree.pack(fill="both", expand=True)
        self.tree.bind("<<TreeviewSelect>>", lambda _e: self._on_select_device())

        btns = tk.Frame(left, bg=BG)
        btns.pack(fill="x", pady=(10, 0))
        for txt, color, cmd in (
            ("Cihazları Tara", "#2563eb", self.refresh_devices),
            ("Eşleştir", "#16a34a", self.pair_selected),
            ("Eşleşmeyi Kaldır", "#b91c1c", self.unpair_selected),
            ("Telefonu Çaldır (Bul)", "#7c3aed", self.ring_selected),
            ("Klasöre Gözat", "#0284c7", self.browse_selected),
        ):
            tk.Button(btns, text=txt, command=cmd, bg=color, fg="#ffffff", relief="flat",
                      font=("Arial", 9, "bold"), padx=10, pady=6).pack(side="left", padx=3)

        right = tk.Frame(top, bg=CARD, padx=12, pady=12, width=270)
        right.pack(side="right", fill="y")
        right.pack_propagate(False)
        tk.Label(right, text="Hızlı Bağlantı & QR Kod", font=("Arial", 11, "bold"), fg=ACCENT, bg=CARD).pack(pady=(0, 6))
        self.qr_label = tk.Label(right, bg="#ffffff", text="QR Hazırlanıyor...", width=190, height=190)
        self.qr_label.pack(pady=6)
        self.qr_info = tk.Label(right, text=(
            "1. Telefonunuza KDE Connect uygulamasını kurun.\n"
            "2. Bilgisayarla aynı Wi-Fi ağına bağlanın.\n"
            "3. Alternatif olarak USB kablo ile Android Hata Ayıklama (ADB) açın.\n"
            "4. Gelen aramalar, SMS ve bildirimler otomatik olarak Plasma'ya gelir."
        ), fg="#cbd5e1", bg=CARD, wraplength=240, justify="left", font=("Arial", 9))
        self.qr_info.pack(pady=8, fill="x")
        tk.Button(right, text="KDE Connect Ayarlarını Aç", command=self.open_kcm, bg="#334155", fg="#ffffff",
                  relief="flat", font=("Arial", 9, "bold"), padx=8, pady=5).pack(fill="x", pady=(4, 0))

    def _build_sms_tab(self):
        f = self.tab_sms
        box = tk.Frame(f, bg=CARD, padx=16, pady=16)
        box.pack(fill="x", padx=12, pady=12)
        tk.Label(box, text="Seçili Telefondan SMS Gönder", font=("Arial", 12, "bold"), fg=ACCENT, bg=CARD).pack(anchor="w", pady=(0, 8))

        r1 = tk.Frame(box, bg=CARD)
        r1.pack(fill="x", pady=4)
        tk.Label(r1, text="Telefon Numarası:", fg=FG, bg=CARD, width=18, anchor="w").pack(side="left")
        self.sms_num = tk.Entry(r1, bg=PANEL, fg=FG, insertbackground=FG, font=("Arial", 11), relief="flat")
        self.sms_num.pack(side="left", fill="x", expand=True, ipady=4)

        tk.Label(box, text="Mesaj Metni:", fg=FG, bg=CARD, anchor="w").pack(anchor="w", pady=(8, 4))
        self.sms_body = tk.Text(box, height=5, bg=PANEL, fg=FG, insertbackground=FG, font=("Arial", 10), relief="flat")
        self.sms_body.pack(fill="x")

        r2 = tk.Frame(box, bg=CARD)
        r2.pack(fill="x", pady=(10, 0))
        tk.Button(r2, text="SMS Gönder", command=self.send_sms, bg="#16a34a", fg="#ffffff",
                  relief="flat", font=("Arial", 10, "bold"), padx=14, pady=6).pack(side="left", padx=(0, 8))
        tk.Button(r2, text="Tam SMS Geçmişini Aç (kdeconnect-sms)", command=lambda: subprocess.Popen(["kdeconnect-sms"]),
                  bg="#0284c7", fg="#ffffff", relief="flat", font=("Arial", 10, "bold"), padx=14, pady=6).pack(side="left")

        box2 = tk.Frame(f, bg=CARD, padx=16, pady=16)
        box2.pack(fill="x", padx=12, pady=(0, 12))
        tk.Label(box2, text="Hızlı Pano / Metin Gönderimi", font=("Arial", 11, "bold"), fg=ACCENT, bg=CARD).pack(anchor="w", pady=(0, 6))
        tk.Button(box2, text="Bilgisayar Panosunu Telefona Gönder", command=self.share_clipboard,
                  bg="#2563eb", fg="#ffffff", relief="flat", font=("Arial", 9, "bold"), padx=12, pady=6).pack(anchor="w")

    def _build_notif_tab(self):
        f = self.tab_notif
        top = tk.Frame(f, bg=BG)
        top.pack(fill="x", padx=12, pady=(12, 6))
        tk.Label(top, text="Telefondan Gelen Aktif Bildirimler ve Aramalar", font=("Arial", 11, "bold"), fg=FG, bg=BG).pack(side="left")
        tk.Button(top, text="Bildirimleri Yenile", command=self.refresh_notifications, bg="#2563eb", fg="#ffffff",
                  relief="flat", font=("Arial", 9, "bold"), padx=10, pady=5).pack(side="right", padx=4)
        tk.Button(top, text="Masaüstü Bildirim Testi", command=self.test_notify, bg="#0284c7", fg="#ffffff",
                  relief="flat", font=("Arial", 9, "bold"), padx=10, pady=5).pack(side="right", padx=4)

        self.notif_txt = scrolledtext.ScrolledText(f, bg="#020617", fg="#e2e8f0", font=("DejaVu Sans Mono", 10), state="disabled")
        self.notif_txt.pack(fill="both", expand=True, padx=12, pady=(0, 12))

    def _build_files_tab(self):
        f = self.tab_files
        c1 = tk.Frame(f, bg=CARD, padx=16, pady=16)
        c1.pack(fill="x", padx=12, pady=12)
        tk.Label(c1, text="Kablosuz / USB Dosya Aktarımı", font=("Arial", 12, "bold"), fg=ACCENT, bg=CARD).pack(anchor="w", pady=(0, 8))
        r = tk.Frame(c1, bg=CARD)
        r.pack(fill="x")
        tk.Button(r, text="Telefona Dosya Gönder...", command=self.send_file, bg="#16a34a", fg="#ffffff",
                  relief="flat", font=("Arial", 10, "bold"), padx=14, pady=7).pack(side="left", padx=(0, 8))
        tk.Button(r, text="Gelen Dosyalar (İndirilenler)", command=lambda: subprocess.Popen(["xdg-open", os.path.expanduser("~/Downloads")]),
                  bg="#0284c7", fg="#ffffff", relief="flat", font=("Arial", 10, "bold"), padx=14, pady=7).pack(side="left")

        c2 = tk.Frame(f, bg=CARD, padx=16, pady=16)
        c2.pack(fill="both", expand=True, padx=12, pady=(0, 12))
        tk.Label(c2, text="Android USB (ADB) Araçları", font=("Arial", 12, "bold"), fg=ACCENT, bg=CARD).pack(anchor="w", pady=(0, 8))
        r2 = tk.Frame(c2, bg=CARD)
        r2.pack(fill="x", pady=(0, 8))
        tk.Button(r2, text="Telefon Bilgisi (ADB)", command=self.adb_info, bg="#2563eb", fg="#ffffff",
                  relief="flat", font=("Arial", 9, "bold"), padx=12, pady=6).pack(side="left", padx=(0, 6))
        tk.Button(r2, text="Ekran Görüntüsü Al (Masaüstü)", command=self.adb_screenshot, bg="#7c3aed", fg="#ffffff",
                  relief="flat", font=("Arial", 9, "bold"), padx=12, pady=6).pack(side="left", padx=(0, 6))
        tk.Button(r2, text="Kablosuz ADB Aç (5555)", command=self.adb_tcpip, bg="#0d9488", fg="#ffffff",
                  relief="flat", font=("Arial", 9, "bold"), padx=12, pady=6).pack(side="left")

        self.adb_log = scrolledtext.ScrolledText(c2, height=10, bg="#020617", fg="#a7f3d0", font=("DejaVu Sans Mono", 9), state="disabled")
        self.adb_log.pack(fill="both", expand=True)

    def _set_status(self, msg):
        self.after(0, lambda: self.status_bar.configure(text=msg))

    def _append_adb(self, msg):
        def _w():
            self.adb_log.configure(state="normal")
            self.adb_log.insert("end", msg + "\n")
            self.adb_log.see("end")
            self.adb_log.configure(state="disabled")
        self.after(0, _w)

    def _startup(self):
        ensure_services()
        ip = get_local_ip()
        host = socket.gethostname()
        self.after(0, lambda: self.net_lbl.configure(text=f"Bilgisayar: {host}  |  Yerel IP: {ip}"))
        if shutil.which("qrencode"):
            payload = f"torlis://pair?host={host}&ip={ip}&port=1716"
            rc, _, _ = run_cmd(f"qrencode -s 5 -m 2 -o '{QR_PATH}' '{payload}'")
            if rc == 0 and os.path.exists(QR_PATH):
                def _show_qr():
                    try:
                        self.qr_img = tk.PhotoImage(file=QR_PATH)
                        self.qr_label.configure(image=self.qr_img, text="", width=self.qr_img.width(), height=self.qr_img.height())
                    except Exception:
                        pass
                self.after(0, _show_qr)
        self.refresh_devices()

    def selected_device(self):
        sel = self.tree.selection()
        if not sel:
            if len(self.devices) == 1:
                return self.devices[0]
            return None
        idx = self.tree.index(sel[0])
        return self.devices[idx] if 0 <= idx < len(self.devices) else None

    def _on_select_device(self):
        d = self.selected_device()
        if d:
            self._set_status(f"Seçili cihaz: {d['name']} ({d['kind']} - {d['id']})")

    def refresh_devices(self):
        self._set_status("Wi-Fi ve USB cihazları taranıyor...")
        threading.Thread(target=self._scan_worker, daemon=True).start()

    def _scan_worker(self):
        found = []
        if shutil.which("kdeconnect-cli"):
            run_cmd("kdeconnect-cli --refresh", timeout=6)
            rc, out, _ = run_cmd("kdeconnect-cli -l", timeout=8)
            if rc == 0 and out:
                for line in out.splitlines():
                    m = re.match(r"^-\s+(.+?):\s+([A-Za-z0-9_-]+)\s+\((.+)\)\s*$", line.strip())
                    if m:
                        name, dev_id, st = m.group(1), m.group(2), m.group(3)
                        bat = "-"
                        if "paired" in st.lower() and shutil.which("qdbus"):
                            b_rc, b_out, _ = run_cmd(
                                f"qdbus org.kde.kdeconnect /modules/kdeconnect/devices/{dev_id}/battery org.kde.kdeconnect.device.battery.charge",
                                timeout=4,
                            )
                            if b_rc == 0 and b_out.isdigit():
                                bat = f"%{b_out}"
                        durum = "Eşleşmiş & Bağlı" if ("paired and reachable" in st.lower()) else (
                            "Eşleşmiş (Çevrimdışı)" if "paired" in st.lower() else "Eşleşmeye Hazır"
                        )
                        found.append({"kind": "Wi-Fi", "id": dev_id, "name": name, "status": durum, "battery": bat})

        if shutil.which("adb"):
            rc, out, _ = run_cmd("adb devices -l", timeout=6)
            if rc == 0 and out:
                for line in out.splitlines()[1:]:
                    parts = line.split()
                    if len(parts) >= 2 and parts[1] == "device":
                        ser = parts[0]
                        model_m = re.search(r"model:(\S+)", line)
                        model = model_m.group(1).replace("_", " ") if model_m else "Android Cihaz"
                        b_rc, b_out, _ = run_cmd(f"adb -s {ser} shell dumpsys battery | awk '/level:/{{print $2; exit}}'", timeout=4)
                        bat = f"%{b_out}" if (b_rc == 0 and b_out.isdigit()) else "-"
                        found.append({"kind": "USB ADB", "id": ser, "name": model, "status": "USB Bağlı", "battery": bat})

        def _update_tree():
            self.devices = found
            for item in self.tree.get_children():
                self.tree.delete(item)
            for d in found:
                self.tree.insert("", "end", values=(d["kind"], d["name"], d["id"], d["status"], d["battery"]))
            if not found:
                self._set_status("Cihaz bulunamadı. Telefonunuzla aynı Wi-Fi ağına bağlanın veya USB kablo takın.")
            else:
                self._set_status(f"{len(found)} cihaz algılandı.")
        self.after(0, _update_tree)

    def pair_selected(self):
        d = self.selected_device()
        if not d:
            messagebox.showinfo("Torlis Telefon", "Lütfen listeden bir cihaz seçin.")
            return
        if d["kind"] != "Wi-Fi":
            messagebox.showinfo("Torlis Telefon", "USB ADB cihazı zaten doğrudan bağlıdır.")
            return
        run_cmd(f"kdeconnect-cli -d '{d['id']}' --pair", timeout=8)
        messagebox.showinfo("Eşleştirme İsteği", f"{d['name']} cihazına eşleştirme isteği gönderildi. Telefonunuzdan onaylayın.")
        self.after(2000, self.refresh_devices)

    def unpair_selected(self):
        d = self.selected_device()
        if not d or d["kind"] != "Wi-Fi":
            return
        run_cmd(f"kdeconnect-cli -d '{d['id']}' --unpair", timeout=8)
        self.refresh_devices()

    def ring_selected(self):
        d = self.selected_device()
        if not d or d["kind"] != "Wi-Fi":
            messagebox.showinfo("Bilgi", "Telefon çaldırma için eşleşmiş bir Wi-Fi cihazı seçin.")
            return
        run_cmd(f"kdeconnect-cli -d '{d['id']}' --ring", timeout=6)
        self._set_status(f"{d['name']} çaldırılıyor...")

    def browse_selected(self):
        d = self.selected_device()
        if not d:
            return
        if d["kind"] == "Wi-Fi" and shutil.which("dolphin"):
            subprocess.Popen(["dolphin", f"kdeconnect://{d['id']}/"])
        elif d["kind"] == "USB ADB" and shutil.which("dolphin"):
            subprocess.Popen(["dolphin", "mtp:/"])

    def open_kcm(self):
        for cmd in (["kdeconnect-app"], ["kdeconnect-settings"], ["kcmshell5", "kcm_kdeconnect"]):
            if shutil.which(cmd[0]):
                subprocess.Popen(cmd)
                return
        messagebox.showwarning("Bilgi", "KDE Connect arayüzü bulunamadı.")

    def send_sms(self):
        d = self.selected_device()
        if not d or d["kind"] != "Wi-Fi":
            messagebox.showwarning("Torlis SMS", "SMS göndermek için Wi-Fi üzerinden eşleşmiş bir cihaz seçin.")
            return
        num = self.sms_num.get().strip()
        msg = self.sms_body.get("1.0", "end").strip()
        if not num or not msg:
            messagebox.showwarning("Torlis SMS", "Telefon numarası ve mesaj metni girin.")
            return
        proc = subprocess.run(
            ["kdeconnect-cli", "-d", d["id"], "--send-sms", msg, "--destination", num],
            capture_output=True, text=True
        )
        rc = proc.returncode
        err = (proc.stderr or proc.stdout or "").strip()
        if rc == 0:
            self.sms_body.delete("1.0", "end")
            self._set_status(f"SMS gönderildi -> {num}")
            messagebox.showinfo("Torlis SMS", "Mesaj telefonunuza iletildi.")
        else:
            messagebox.showerror("Hata", f"SMS gönderilemedi: {err}")

    def share_clipboard(self):
        d = self.selected_device()
        if not d or d["kind"] != "Wi-Fi":
            messagebox.showwarning("Bilgi", "Wi-Fi üzerinden eşleşmiş cihaz seçin.")
            return
        try:
            txt = self.clipboard_get()
        except Exception:
            messagebox.showinfo("Pano Boş", "Bilgisayar panosunda metin bulunamadı.")
            return
        subprocess.run(["kdeconnect-cli", "-d", d["id"], "--share-text", txt])
        self._set_status("Pano metni telefona gönderildi.")

    def refresh_notifications(self):
        d = self.selected_device()
        lines = []
        if d and d["kind"] == "Wi-Fi" and shutil.which("kdeconnect-cli"):
            rc, out, err = run_cmd(f"kdeconnect-cli -d '{d['id']}' --list-notifications", timeout=6)
            lines.append(f"=== {d['name']} (Wi-Fi Bildirimleri) ===")
            lines.append(out if (rc == 0 and out) else (err or "Aktif bildirim yok."))
        elif d and d["kind"] == "USB ADB" and shutil.which("adb"):
            rc, out, _ = run_cmd(f"adb -s {d['id']} shell dumpsys notification --noredact | grep -E 'android.title=|android.text=' | head -n 40", timeout=8)
            lines.append(f"=== {d['name']} (USB ADB Bildirim Özeti) ===")
            lines.append(out if (rc == 0 and out) else "Bildirim okunamadı veya aktif bildirim yok.")
        else:
            lines.append("Önce 'Cihazlar' sekmesinden bağlı bir telefon seçin.\n\nNot: Gelen aramalar ve yeni bildirimler telefon eşleştiğinde otomatik olarak KDE Plasma bildirim alanına düşer.")

        self.notif_txt.configure(state="normal")
        self.notif_txt.delete("1.0", "end")
        self.notif_txt.insert("1.0", "\n".join(lines))
        self.notif_txt.configure(state="disabled")

    def test_notify(self):
        subprocess.Popen(["/usr/bin/torlis-notify", "Torlis Telefon Bağlantısı",
                          "Gelen aramalar ve telefon bildirimleri bu şekilde masaüstünüzde görünecek.", "smartphone", "normal"])

    def send_file(self):
        d = self.selected_device()
        if not d:
            messagebox.showinfo("Dosya Aktarımı", "Lütfen 'Cihazlar' sekmesinden hedef telefonu seçin.")
            return
        path = filedialog.askopenfilename(title="Telefona Gönderilecek Dosyayı Seçin")
        if not path:
            return
        if d["kind"] == "Wi-Fi":
            subprocess.Popen(["kdeconnect-cli", "-d", d["id"], "--share", path])
            self._set_status(f"Dosya gönderiliyor: {os.path.basename(path)}")
        else:
            self._append_adb(f"USB ADB ile gönderiliyor: {path} -> /sdcard/Download/")
            threading.Thread(target=lambda: self._run_adb_bg(["adb", "-s", d["id"], "push", path, "/sdcard/Download/"])).start()

    def _run_adb_bg(self, argv):
        try:
            p = subprocess.run(argv, capture_output=True, text=True, timeout=60)
            self._append_adb((p.stdout or "") + (p.stderr or ""))
        except Exception as exc:
            self._append_adb(f"Hata: {exc}")

    def adb_info(self):
        d = self.selected_device()
        if not d or d["kind"] != "USB ADB":
            messagebox.showinfo("USB ADB", "Lütfen 'Cihazlar' sekmesinden USB ADB bağlı bir cihaz seçin.")
            return
        cmd = (f"echo 'Model:' $(adb -s {d['id']} shell getprop ro.product.model); "
               f"echo 'Android:' $(adb -s {d['id']} shell getprop ro.build.version.release); "
               f"echo 'IP:' $(adb -s {d['id']} shell ip route | awk '/src/{{print $NF; exit}}')")
        _rc, out, err = run_cmd(cmd, timeout=8)
        self._append_adb(out or err)

    def adb_screenshot(self):
        d = self.selected_device()
        if not d or d["kind"] != "USB ADB":
            messagebox.showinfo("USB ADB", "Lütfen USB ADB bağlı bir cihaz seçin.")
            return
        out_png = os.path.expanduser("~/Desktop/telefon-ekran.png")
        rc, _, err = run_cmd(f"adb -s {d['id']} exec-out screencap -p > '{out_png}'", timeout=10)
        if rc == 0:
            self._append_adb(f"Ekran görüntüsü kaydedildi: {out_png}")
        else:
            self._append_adb(f"Hata: {err}")

    def adb_tcpip(self):
        d = self.selected_device()
        if not d or d["kind"] != "USB ADB":
            messagebox.showinfo("USB ADB", "Önce telefonu USB ile bağlayın.")
            return
        _rc, out, err = run_cmd(f"adb -s {d['id']} tcpip 5555", timeout=8)
        self._append_adb(out or err or "Kablosuz ADB portu (5555) açıldı.")


if __name__ == "__main__":
    TorlisPhoneConnect().mainloop()
PHONE_CONNECT
chmod +x /usr/bin/torlis-phone-connect

# 11e. MAVİ KURULUM OTURUMU (Masaüstünü açmadan doğrudan mavi tema + kurulum sihirbazı)
mkdir -p /etc/xdg/openbox /usr/share/xsessions

cat << 'OB_RC' > /etc/xdg/openbox/torlis-installer-rc.xml
<?xml version="1.0" encoding="UTF-8"?>
<openbox_config xmlns="http://openbox.org/3.4/rc">
  <resistance><strength>10</strength><screen_edge_strength>20</screen_edge_strength></resistance>
  <focus><focusNew>yes</focusNew><followMouse>no</followMouse></focus>
  <placement><policy>Smart</policy><center>yes</center></placement>
  <theme>
    <name>Clearlooks</name>
    <titleLayout>NLIMC</titleLayout>
    <keepBorder>yes</keepBorder>
    <animateIconify>no</animateIconify>
  </theme>
  <desktops><number>1</number></desktops>
  <applications>
    <application class="calamares">
      <decor>yes</decor>
      <position force="yes"><x>center</x><y>center</y></position>
    </application>
    <application class="TorlisBar">
      <decor>no</decor>
      <skip_pager>yes</skip_pager>
      <skip_taskbar>yes</skip_taskbar>
      <layer>above</layer>
    </application>
  </applications>
</openbox_config>
OB_RC

cat << 'INSTALLER_BAR' > /usr/lib/torlis/torlis-installer-bar
#!/usr/bin/env python3
import subprocess
import tkinter as tk
from tkinter import messagebox


class InstallerBar(tk.Tk):
    def __init__(self):
        super().__init__(className="TorlisBar")
        self.overrideredirect(True)
        self.attributes("-topmost", True)
        self.configure(bg="#0f172a")

        sw = self.winfo_screenwidth()
        w, h = 420, 42
        self.geometry(f"{w}x{h}+{sw - w - 18}+14")

        frame = tk.Frame(self, bg="#0f172a", highlightbackground="#2563eb", highlightthickness=1)
        frame.pack(fill="both", expand=True)

        tk.Button(
            frame, text="Canlı Masaüstüne Geç", command=self.go_live,
            bg="#1d4ed8", fg="#ffffff", activebackground="#2563eb", activeforeground="#ffffff",
            font=("Arial", 9, "bold"), relief="flat", padx=10, pady=4
        ).pack(side="left", padx=(6, 4), pady=4)

        tk.Button(
            frame, text="Yeniden Başlat", command=self.do_reboot,
            bg="#1e293b", fg="#e2e8f0", activebackground="#334155", activeforeground="#ffffff",
            font=("Arial", 9, "bold"), relief="flat", padx=8, pady=4
        ).pack(side="left", padx=4, pady=4)

        tk.Button(
            frame, text="Kapat", command=self.do_poweroff,
            bg="#7f1d1d", fg="#ffffff", activebackground="#991b1b", activeforeground="#ffffff",
            font=("Arial", 9, "bold"), relief="flat", padx=8, pady=4
        ).pack(side="left", padx=(4, 6), pady=4)

    def go_live(self):
        if messagebox.askyesno("Canlı Masaüstü", "Kurulum kapatılıp tam KDE Plasma masaüstü oturumuna geçilsin mi?"):
            subprocess.Popen(["sudo", "-n", "bash", "-c",
                              "trap '' HUP; touch /run/torlis-force-live && /usr/lib/torlis/torlis-boot-mode && pkill -9 calamares 2>/dev/null || true; sleep 0.3; nohup systemctl restart display-manager >/dev/null 2>&1 &"])

    def do_reboot(self):
        if messagebox.askyesno("Yeniden Başlat", "Bilgisayar yeniden başlatılsın mı?"):
            subprocess.Popen(["sudo", "-n", "systemctl", "reboot"])

    def do_poweroff(self):
        if messagebox.askyesno("Bilgisayarı Kapat", "Bilgisayar kapatılsın mı?"):
            subprocess.Popen(["sudo", "-n", "systemctl", "poweroff"])


if __name__ == "__main__":
    InstallerBar().mainloop()
INSTALLER_BAR
chmod +x /usr/lib/torlis/torlis-installer-bar

cat << 'INSTALLER_SESSION' > /usr/bin/torlis-installer-session
#!/usr/bin/env bash
export QT_QPA_PLATFORM=xcb
export GTK_THEME="Adwaita:dark"
export XDG_CURRENT_DESKTOP="TorlisInstaller"

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v dbus-launch >/dev/null 2>&1; then
    eval "$(dbus-launch --sh-syntax)"
fi

xsetroot -cursor_name left_ptr 2>/dev/null || true
xsetroot -solid "#0b1a36" 2>/dev/null || true

# Mavi kurulum temalı arka plan
if [ -f /usr/share/backgrounds/torlis/torlis-installer-bg.jpg ]; then
    feh --no-fehbg --bg-fill /usr/share/backgrounds/torlis/torlis-installer-bg.jpg 2>/dev/null || true
elif [ -f /usr/share/backgrounds/torlis/torlis-mavi.jpg ]; then
    feh --no-fehbg --bg-fill /usr/share/backgrounds/torlis/torlis-mavi.jpg 2>/dev/null || true
fi

openbox --config-file /etc/xdg/openbox/torlis-installer-rc.xml &
OB_PID=$!
sleep 1

/usr/lib/torlis/torlis-installer-bar &
BAR_PID=$!

cleanup_session() {
    kill "$BAR_PID" "$OB_PID" 2>/dev/null || true
}
trap cleanup_session EXIT

while true; do
    /usr/bin/torlis-installer || true
    [ -f /run/torlis-force-live ] && exit 0
    CHOICE=$(yad --center --width=460 --title="Torlis OS Kurulum" \
        --window-icon="/usr/share/pixmaps/torlis-logo.png" \
        --text="<span font='12' weight='bold' foreground='#38bdf8'>Torlis OS Kurulum Oturumu</span>\n\nKurulum tamamlandıysa yeniden başlatabilir veya canlı masaüstüne geçebilirsiniz." \
        --button="Canlı Masaüstüne Geç:2" \
        --button="Kurucuyu Tekrar Aç:0" \
        --button="Yeniden Başlat:3" \
        --button="Bilgisayarı Kapat:4")
    RC=$?
    case "$RC" in
        0) continue ;;
        2)
            sudo -n bash -c "touch /run/torlis-force-live && /usr/lib/torlis/torlis-boot-mode && systemctl restart display-manager"
            exit 0
            ;;
        3)
            sudo -n systemctl reboot
            exit 0
            ;;
        4)
            sudo -n systemctl poweroff
            exit 0
            ;;
        *)
            continue
            ;;
    esac
done
INSTALLER_SESSION
chmod +x /usr/bin/torlis-installer-session

cat << 'XSESS_INST' > /usr/share/xsessions/torlis-installer.desktop
[Desktop Entry]
Name=Torlis Kurulum (Mavi Oturum)
Comment=Torlis OS doğrudan kurulum oturumu
Exec=/usr/bin/torlis-installer-session
Type=Application
DesktopNames=TorlisInstaller
XSESS_INST

cat << 'BOOT_MODE_SH' > /usr/lib/torlis/torlis-boot-mode
#!/usr/bin/env bash
[ -d /run/live ] || exit 0

# Kurtarma modu seçildiyse, masaüstü yerine doğrudan kurtarma menüsünü aç
if grep -qw torlis-recovery /proc/cmdline; then
    mkdir -p /run
    touch /run/torlis-recovery
    exit 0
fi

if grep -qw torlis-install /proc/cmdline && [ ! -f /run/torlis-force-live ]; then
    if [ -f /etc/sddm.conf.d/torlis-live.conf ]; then
        sed -i 's/^Session=.*/Session=torlis-installer.desktop/' /etc/sddm.conf.d/torlis-live.conf
    fi
else
    if [ -f /etc/sddm.conf.d/torlis-live.conf ]; then
        sed -i 's/^Session=.*/Session=plasma.desktop/' /etc/sddm.conf.d/torlis-live.conf
    fi
fi
exit 0
BOOT_MODE_SH
chmod +x /usr/lib/torlis/torlis-boot-mode

cat << 'BOOT_MODE_SVC' > /etc/systemd/system/torlis-boot-mode.service
[Unit]
Description=Torlis Live Boot Mode Selector (Installer vs Desktop)
Before=display-manager.service sddm.service gdm3.service
ConditionPathExists=/run/live

[Service]
Type=oneshot
ExecStart=/usr/lib/torlis/torlis-boot-mode

[Install]
WantedBy=multi-user.target
BOOT_MODE_SVC

# Kurtarma modu otomatik başlatıcı: GRUB'dan "Kurtarma Modu" seçilirse masaüstü yerine direkt kurtarma ekranı açılır
cat << 'TORLIS_RECOVERY_AUTOSTART' > /usr/bin/torlis-recovery-autostart
#!/usr/bin/env bash
# Eğer GRUB'dan "Kurtarma Modu" ile açıldıysa, direkt Kurtarma Menüsü'ni aç.
sleep 5
if [ -f /run/torlis-recovery ]; then
    rm -f /run/torlis-recovery
    # X oturumu hazır olana kadar bekle
    for i in $(seq 1 30); do
        if [ -n "$DISPLAY" ] || pgrep -x sddm >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    /usr/bin/torlis-kurtarma >/dev/null 2>&1 &
fi
exit 0
TORLIS_RECOVERY_AUTOSTART
chmod +x /usr/bin/torlis-recovery-autostart

cat << 'TORLIS_RECOVERY_DESKTOP' > /etc/xdg/autostart/torlis-recovery-autostart.desktop
[Desktop Entry]
Type=Application
Name=Torlis Kurtarma Otomatik
Exec=/usr/bin/torlis-recovery-autostart
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
TORLIS_RECOVERY_DESKTOP
systemctl enable torlis-boot-mode.service || true

# 12. LOGO VE DUVAR KAĞIDI
mkdir -p /usr/share/icons/hicolor/256x256/apps /usr/share/pixmaps /usr/share/backgrounds/torlis

python3 - << 'PY_LOGO' || true
from PIL import Image, ImageDraw, ImageFont

img = Image.new('RGBA', (250, 250), (0, 0, 0, 0))
draw = ImageDraw.Draw(img)
draw.ellipse((10, 10, 240, 240), fill='#1e40af')
try:
    font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 120)
except Exception:
    font = ImageFont.load_default()
draw.text((125, 120), 'T', fill='#ffffff', anchor='mm', font=font)
img.save('/usr/share/pixmaps/torlis-logo.png')
img.resize((256, 256)).save('/usr/share/icons/hicolor/256x256/apps/torlis-logo.png')
PY_LOGO

# 8 farklı duvar kağıdı + özel mavi kurulum arka planı üretilir; hem KDE Plasma hem GNOME'a kaydedilir
python3 - << 'PY_WALLPAPERS' || true
import json, math, os, random, shutil
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.environ.get('WP_OUT', '/usr/share/backgrounds/torlis')
W, H = 1920, 1080
os.makedirs(OUT, exist_ok=True)

def vgrad(top, bottom):
    img = Image.new('RGB', (W, H))
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / (H - 1)
        d.line([(0, y), (W, y)], fill=tuple(int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)))
    return img

def glow(img, layer, radius):
    """layer: RGBA, parlayan çizim; bulanıkla ve üstüne ekle."""
    blur = layer.filter(ImageFilter.GaussianBlur(radius))
    base = img.convert('RGBA')
    base.alpha_composite(blur)
    base.alpha_composite(layer)
    return base.convert('RGB')

def save(img, name):
    img.save(os.path.join(OUT, name + '.jpg'), quality=90, optimize=True)

def font(size, bold=False, mono=False):
    names = ['/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf'] if mono else \
        ['/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf' if bold else '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf']
    for n in names:
        try:
            return ImageFont.truetype(n, size)
        except Exception:
            pass
    return ImageFont.load_default()

# 0) Mavi Kurulum Arka Planı (Calamares arkasında temiz, parlak Torlis mavi tema)
def torlis_installer_bg():
    img = vgrad((7, 17, 42), (24, 72, 165))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    for k, x in enumerate((260, 720, 1220, 1680)):
        d.polygon([(x, 0), (x + 240, 0), (x - 420, H), (x - 660, H)], fill=(56, 189, 248, 22 + 8 * (k % 2)))
    d.ellipse((W // 2 - 480, H // 2 - 360, W // 2 + 480, H // 2 + 360), fill=(37, 99, 235, 85))
    img = Image.alpha_composite(img.convert('RGBA'), l.filter(ImageFilter.GaussianBlur(65))).convert('RGB')
    tlay = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    td = ImageDraw.Draw(tlay)
    td.text((64, 42), 'TORLIS OS 1.3', fill=(226, 232, 240, 210), font=font(30, bold=True))
    td.text((64, 80), 'KDE PLASMA KURULUM OTURUMU', fill=(56, 189, 248, 200), font=font(16, bold=True))
    td.text((W // 2, H - 42), 'Torlis OS Kurulum Sihirbazı  •  Güvenli ve Hızlı Sistem Kurulumu',
            fill=(191, 219, 254, 180), anchor='mm', font=font(17))
    save(Image.alpha_composite(img.convert('RGBA'), tlay).convert('RGB'), 'torlis-installer-bg')

# 1) Torlis Mavi
def torlis_mavi():
    img = vgrad((8, 14, 30), (22, 52, 120))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    for k, x in enumerate((300, 760, 1240, 1640)):
        d.polygon([(x, 0), (x + 220, 0), (x - 380, H), (x - 600, H)], fill=(56, 189, 248, 16 + 6 * (k % 2)))
    img = Image.alpha_composite(img.convert('RGBA'), l.filter(ImageFilter.GaussianBlur(18))).convert('RGB')
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    cx, cy, r = W // 2, H // 2, 150
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=(37, 99, 235, 255), outline=(147, 197, 253, 255), width=5)
    f = font(190, bold=True)
    d.text((cx, cy), 'T', fill=(255, 255, 255, 255), anchor='mm', font=f)
    save(glow(img, l, 30), 'torlis-mavi')

# 2) Neon Izgara
def neon_izgara():
    img = vgrad((14, 6, 36), (10, 26, 70))
    hy = int(H * 0.56)
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    d.ellipse((W // 2 - 230, hy - 230, W // 2 + 230, hy + 230), fill=(255, 70, 160, 210))
    d.rectangle((0, hy, W, H), fill=(10, 6, 30, 255))
    for k in range(1, 15):
        y = hy + int((H - hy) * (k / 14) ** 2.2)
        d.line([(0, y), (W, y)], fill=(56, 189, 248, 200), width=2)
    for k in range(-16, 17):
        d.line([(W // 2 + k * 40, hy), (W // 2 + k * 260, H)], fill=(236, 72, 153, 190), width=2)
    d.line([(0, hy), (W, hy)], fill=(255, 255, 255, 230), width=3)
    save(glow(img, l, 10), 'neon-izgara')

# 3) Aurora
def aurora():
    img = vgrad((5, 9, 22), (12, 20, 44))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    random.seed(7)
    cols = [(56, 189, 248, 170), (167, 139, 250, 150), (52, 211, 153, 140), (37, 99, 235, 160)]
    for i in range(9):
        x, y = random.randint(-100, W), random.randint(80, H - 200)
        rx, ry = random.randint(260, 560), random.randint(80, 190)
        d.ellipse((x - rx, y - ry, x + rx, y + ry), fill=cols[i % 4])
    l = l.filter(ImageFilter.GaussianBlur(110))
    save(Image.alpha_composite(img.convert('RGBA'), l).convert('RGB'), 'aurora')

# 4) Devre
def devre():
    random.seed(11)
    img = vgrad((6, 12, 26), (10, 22, 48))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    for _ in range(95):
        x, y = random.randrange(0, W, 40), random.randrange(0, H, 40)
        col = random.choice([(56, 189, 248, 200), (37, 99, 235, 190), (52, 211, 153, 170)])
        pts = [(x, y)]
        for _ in range(random.randint(2, 5)):
            dx, dy = random.choice([(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, 1)])
            n = random.randint(2, 7) * 40
            x, y = x + dx * n, y + dy * n
            pts.append((x, y))
        d.line(pts, fill=col, width=3, joint='curve')
        for p in (pts[0], pts[-1]):
            d.ellipse((p[0] - 7, p[1] - 7, p[0] + 7, p[1] + 7), outline=col, width=3)
    save(glow(img, l, 6), 'devre')

# 5) Petek
def petek():
    img = vgrad((7, 13, 28), (12, 30, 66))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    R = 54
    dx, dy = R * 1.5, R * math.sqrt(3) / 2
    for i in range(-2, int(W / dx) + 3):
        for j in range(-2, int(H / (2 * dy)) + 3):
            cx = i * dx
            cy = j * 2 * dy + (dy if i % 2 else 0)
            dist = math.hypot(cx - W * 0.65, cy - H * 0.45) / 900
            a = int(max(0, 235 - 200 * dist))
            if a <= 5:
                continue
            pts = [(cx + R * math.cos(math.radians(60 * k)), cy + R * math.sin(math.radians(60 * k))) for k in range(6)]
            d.polygon(pts, outline=(56, 189, 248, a))
    save(glow(img, l, 5), 'petek')

# 6) Minimal T
def minimal_t():
    img = vgrad((10, 16, 34), (18, 40, 96))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(l)
    d.text((W * 0.74, H * 0.52), 'T', fill=(37, 99, 235, 55), anchor='mm', font=font(980, bold=True))
    d.ellipse((W * 0.74 - 430, H * 0.52 - 430, W * 0.74 + 430, H * 0.52 + 430), outline=(56, 189, 248, 70), width=6)
    d.text((140, H - 150), 'TORLIS OS', fill=(226, 232, 240, 150), font=font(54, bold=True))
    save(Image.alpha_composite(img.convert('RGBA'), l.filter(ImageFilter.GaussianBlur(1.3))).convert('RGB'), 'minimal-t')

# 7) Kod Yağmuru
def kod_yagmuru():
    random.seed(3)
    img = vgrad((3, 8, 16), (6, 16, 34))
    d = ImageDraw.Draw(img)
    f = font(22, mono=True)
    chars = '01ABCDEF<>/{}$#'
    for x in range(10, W, 30):
        y = random.randint(-600, H)
        n = random.randint(10, 34)
        for k in range(n):
            t = k / n
            col = (int(20 + 36 * t), int(70 + 119 * t), int(120 + 128 * t))
            if k == n - 1:
                col = (200, 240, 255)
            d.text((x, y + k * 26), random.choice(chars), fill=col, font=f)
    save(img.filter(ImageFilter.GaussianBlur(0.6)), 'kod-yagmuru')

# 8) Gün Batımı
def gun_batimi():
    img = vgrad((20, 10, 50), (255, 120, 80))
    d = ImageDraw.Draw(img)
    for y in range(H):
        t = y / H
        if t > 0.45:
            u = (t - 0.45) / 0.55
            d.line([(0, y), (W, y)], fill=(int(60 + 195 * u ** 1.4), int(40 + 90 * u ** 1.6), int(120 - 40 * u)))
    l = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    ld = ImageDraw.Draw(l)
    ld.ellipse((W // 2 - 190, int(H * 0.52) - 190, W // 2 + 190, int(H * 0.52) + 190), fill=(255, 210, 120, 255))
    img = glow(img, l, 40)
    d = ImageDraw.Draw(img)
    random.seed(5)
    for layer, col in enumerate(((52, 30, 90), (28, 16, 60), (12, 8, 32))):
        base = int(H * (0.66 + 0.08 * layer))
        pts = [(0, H)]
        x = 0
        while x <= W + 80:
            pts.append((x, base - random.randint(30, 150 - 25 * layer)))
            x += random.randint(60, 140)
        pts.append((W, H))
        d.polygon(pts, fill=col)
    save(img, 'gun-batimi')

for fn in (torlis_installer_bg, torlis_mavi, neon_izgara, aurora, devre, petek, minimal_t, kod_yagmuru, gun_batimi):
    fn()

names = [('torlis-mavi', 'Torlis Mavi'), ('neon-izgara', 'Neon Izgara'), ('aurora', 'Aurora'),
         ('devre', 'Devre'), ('petek', 'Petek'), ('minimal-t', 'Minimal T'),
         ('kod-yagmuru', 'Kod Yağmuru'), ('gun-batimi', 'Gün Batımı')]

# GNOME Ayarlar > Arka Plan XML
xml_dir = os.environ.get('WP_XML', '/usr/share/gnome-background-properties')
os.makedirs(xml_dir, exist_ok=True)
with open(os.path.join(xml_dir, 'torlis-wallpapers.xml'), 'w', encoding='utf-8') as f:
    f.write('<?xml version="1.0"?>\n<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">\n<wallpapers>\n')
    for fn, title in names:
        path = os.path.join('/usr/share/backgrounds/torlis', fn + '.jpg')
        f.write('  <wallpaper deleted="false">\n    <name>%s</name>\n    <filename>%s</filename>\n'
                '    <filename-dark>%s</filename-dark>\n    <options>zoom</options>\n'
                '    <shade_type>solid</shade_type>\n    <pcolor>#0f172a</pcolor>\n    <scolor>#0f172a</scolor>\n'
                '  </wallpaper>\n' % (title, path, path))
    f.write('</wallpapers>\n')

# KDE Plasma Masaüstü Duvar Kağıdı Paketleri (/usr/share/wallpapers/Torlis-*)
kde_wp_root = '/usr/share/wallpapers'
for fn, title in names:
    pkg = os.path.join(kde_wp_root, 'Torlis-' + fn)
    img_dir = os.path.join(pkg, 'contents', 'images')
    os.makedirs(img_dir, exist_ok=True)
    shutil.copy2(os.path.join(OUT, fn + '.jpg'), os.path.join(img_dir, '1920x1080.jpg'))
    meta = {
        "KPlugin": {
            "Id": "Torlis-" + fn,
            "Name": title,
            "Authors": [{"Name": "Torlis OS"}]
        }
    }
    with open(os.path.join(pkg, 'metadata.json'), 'w', encoding='utf-8') as mf:
        json.dump(meta, mf, ensure_ascii=False, indent=2)
PY_WALLPAPERS
chmod 644 /usr/share/backgrounds/torlis/*.jpg /usr/share/gnome-background-properties/torlis-wallpapers.xml || true
gtk-update-icon-cache -f /usr/share/icons/hicolor 2>/dev/null || true

# 12b. ANİMASYONLU AÇILIŞ EKRANI (Plymouth) - dönen mavi T logosu
PLY_DIR=/usr/share/plymouth/themes/torlis-boot
mkdir -p "$PLY_DIR"

python3 - << 'PY_PLYMOUTH' || true
import math, os
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.environ.get('PLY_OUT', '/usr/share/plymouth/themes/torlis-boot')
LOGO = os.environ.get('LOGO', '/usr/share/pixmaps/torlis-logo.png')
FRAMES, SIZE, SS, D = 72, 300, 3, 190

try:
    logo = Image.open(LOGO).convert('RGBA')
except Exception:
    logo = Image.new('RGBA', (250, 250), (30, 64, 175, 255))
logo = logo.resize((D * SS, D * SS), Image.LANCZOS)

base = Image.new('RGBA', (SIZE * SS, SIZE * SS), (0, 0, 0, 0))
g = Image.new('RGBA', base.size, (0, 0, 0, 0))
gd = ImageDraw.Draw(g)
c = SIZE * SS // 2
gd.ellipse((c - 130 * SS, c - 130 * SS, c + 130 * SS, c + 130 * SS), fill=(37, 99, 235, 70))
g = g.filter(ImageFilter.GaussianBlur(28 * SS))
base.alpha_composite(g)
sh = Image.new('RGBA', base.size, (0, 0, 0, 0))
ImageDraw.Draw(sh).ellipse((c - 70 * SS, c + 112 * SS, c + 70 * SS, c + 128 * SS), fill=(0, 0, 0, 110))
base.alpha_composite(sh.filter(ImageFilter.GaussianBlur(7 * SS)))

for i in range(FRAMES):
    th = 2 * math.pi * i / FRAMES
    cs, sn = abs(math.cos(th)), math.sin(th)
    fw = max(2, int(D * SS * cs))
    fr = base.copy()
    rim_w = int(14 * SS * abs(sn))
    face = logo.resize((fw, D * SS), Image.LANCZOS)
    k = 0.55 + 0.45 * cs
    r, gch, b, a = face.split()
    face = Image.merge('RGBA', (r.point(lambda v: int(v * k)), gch.point(lambda v: int(v * k)),
                               b.point(lambda v: int(v * k)), a))
    total = fw + rim_w
    x0 = c - total // 2
    y0 = c - D * SS // 2 - 10 * SS
    if rim_w > 0:
        rim = Image.new('RGBA', (total, D * SS), (0, 0, 0, 0))
        ImageDraw.Draw(rim).rounded_rectangle((0, 0, total - 1, D * SS - 1), radius=max(1, total // 2),
                                              fill=(34, 74, 190, 255))
        fr.alpha_composite(rim, (x0, y0))
    fr.alpha_composite(face, (x0 + (rim_w if sn < 0 else 0), y0))
    fr.resize((SIZE, SIZE), Image.LANCZOS).save('%s/frame-%d.png' % (OUT, i), optimize=True)

BW, BH = 420, 8
bg = Image.new('RGBA', (BW * 4, BH * 4), (0, 0, 0, 0))
ImageDraw.Draw(bg).rounded_rectangle((0, 0, BW * 4 - 1, BH * 4 - 1), radius=BH * 2, fill=(30, 41, 59, 255))
bg.resize((BW, BH), Image.LANCZOS).save(OUT + '/bar-bg.png')
fill = Image.new('RGBA', (BW, BH), (0, 0, 0, 0))
fd = ImageDraw.Draw(fill)
for x in range(BW):
    t = x / BW
    fd.line([(x, 0), (x, BH)], fill=(int(37 + 19 * t), int(99 + 90 * t), int(235 + 13 * t), 255))
fill.save(OUT + '/bar-fill.png')

try:
    tf = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 30)
except Exception:
    tf = ImageFont.load_default()
ti = Image.new('RGBA', (360, 50), (0, 0, 0, 0))
ImageDraw.Draw(ti).text((180, 25), 'TORLIS OS', fill=(226, 232, 240, 255), anchor='mm', font=tf)
ti.save(OUT + '/title.png')
PY_PLYMOUTH

cat << 'PLY_THEME' > "$PLY_DIR/torlis-boot.plymouth"
[Plymouth Theme]
Name=Torlis Boot
Description=Torlis OS animasyonlu açılış ekranı
ModuleName=script

[script]
ImageDir=/usr/share/plymouth/themes/torlis-boot
ScriptFile=/usr/share/plymouth/themes/torlis-boot/torlis-boot.script
PLY_THEME

cat << 'PLY_SCRIPT' > "$PLY_DIR/torlis-boot.script"
# Torlis OS açılış / kapanış animasyonu: dönen mavi "T" logosu
Window.SetBackgroundTopColor(0.04, 0.07, 0.13);
Window.SetBackgroundBottomColor(0.07, 0.12, 0.24);

screen.w = Window.GetWidth(0);
screen.h = Window.GetHeight(0);
cx = screen.w / 2;
cy = screen.h / 2;

FRAME_COUNT = 72;
for (i = 0; i < FRAME_COUNT; i++)
    frames[i] = Image("frame-" + i + ".png");

frame_w = frames[0].GetWidth();
frame_h = frames[0].GetHeight();

anim.sprite = Sprite();
anim.sprite.SetX(Window.GetX() + cx - frame_w / 2);
anim.sprite.SetY(Window.GetY() + cy - frame_h / 2 - 30);
anim.sprite.SetZ(10);
anim.counter = 0;

title.image = Image("title.png");
title.sprite = Sprite(title.image);
title.sprite.SetX(Window.GetX() + cx - title.image.GetWidth() / 2);
title.sprite.SetY(Window.GetY() + cy + frame_h / 2 - 10);
title.sprite.SetZ(10);

bar_bg.image = Image("bar-bg.png");
bar_fill.image = Image("bar-fill.png");
bar_w = bar_bg.image.GetWidth();
bar_h = bar_bg.image.GetHeight();
bar_x = Window.GetX() + cx - bar_w / 2;
bar_y = Window.GetY() + cy + frame_h / 2 + 50;

bar_bg.sprite = Sprite(bar_bg.image);
bar_bg.sprite.SetX(bar_x);
bar_bg.sprite.SetY(bar_y);
bar_bg.sprite.SetZ(10);

bar_fill.sprite = Sprite();
bar_fill.sprite.SetX(bar_x);
bar_fill.sprite.SetY(bar_y);
bar_fill.sprite.SetZ(11);

fun refresh_callback ()
{
    anim.counter = anim.counter + 0.8;
    idx = Math.Int(anim.counter) % FRAME_COUNT;
    anim.sprite.SetImage(frames[idx]);
}
Plymouth.SetRefreshFunction(refresh_callback);

progress = 0;
fun boot_progress_callback (duration, p)
{
    if (p > progress)
        progress = p;
    w = Math.Int(bar_w * progress);
    if (w < 1)
        w = 1;
    bar_fill.sprite.SetImage(bar_fill.image.Scale(w, bar_h));
}
Plymouth.SetBootProgressFunction(boot_progress_callback);

pw.sprite = Sprite();
pw.sprite.SetZ(20);
pw.sprite.SetOpacity(0);

fun display_password_callback (prompt, bullets)
{
    txt = prompt + ": ";
    for (j = 0; j < bullets; j++)
        txt = txt + "*";
    pw.image = Image.Text(txt, 1, 1, 1);
    pw.sprite.SetImage(pw.image);
    pw.sprite.SetX(Window.GetX() + cx - pw.image.GetWidth() / 2);
    pw.sprite.SetY(bar_y + 50);
    pw.sprite.SetOpacity(1);
}
Plymouth.SetDisplayPasswordFunction(display_password_callback);

fun display_normal_callback ()
{
    pw.sprite.SetOpacity(0);
}
Plymouth.SetDisplayNormalFunction(display_normal_callback);

fun message_callback (text)
{
}
Plymouth.SetMessageFunction(message_callback);
PLY_SCRIPT

plymouth-set-default-theme torlis-boot || true

# Açılışta ve kapanışta animasyonun erken ve takılmadan görünmesi için
echo "FRAMEBUFFER=y" > /etc/initramfs-tools/conf.d/splash

# 12c. GRUB ÖNYÜKLEYİCİ TEMASI: UEFI / BIOS Boot Menu görünümü
mkdir -p /boot/grub/themes/torlis
python3 - << 'PY_GRUBTHEME' || true
import os, subprocess
from PIL import Image, ImageDraw, ImageFilter

OUT = os.environ.get('GRUB_THEME_OUT', '/boot/grub/themes/torlis')
LOGO = os.environ.get('LOGO', '/usr/share/pixmaps/torlis-logo.png')
FONT = '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf'
FONT_B = '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf'
FONT_M = '/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf'
os.makedirs(OUT, exist_ok=True)
W, H = 1920, 1080

# Koyu UEFI Boot Menu arka planı + ince ızgara dokusu
bg = Image.new('RGB', (W, H))
d = ImageDraw.Draw(bg)
for y in range(H):
    t = y / (H - 1)
    d.line([(0, y), (W, y)], fill=(int(6 + 6 * t), int(12 + 12 * t), int(24 + 26 * t)))

grid = Image.new('RGBA', (W, H), (0, 0, 0, 0))
gd = ImageDraw.Draw(grid)
for gx in range(0, W, 64):
    gd.line([(gx, 0), (gx, H)], fill=(56, 189, 248, 12), width=1)
for gy in range(0, H, 64):
    gd.line([(0, gy), (W, gy)], fill=(56, 189, 248, 12), width=1)
# Üst ve alt ince Boot Menu şeritleri
gd.rectangle((0, 0, W, 6), fill=(37, 99, 235, 220))
gd.rectangle((0, H - 6, W, H), fill=(37, 99, 235, 220))
bg = Image.alpha_composite(bg.convert('RGBA'), grid)

try:
    logo = Image.open(LOGO).convert('RGBA')
except Exception:
    logo = Image.new('RGBA', (250, 250), (30, 64, 175, 255))
bg.convert('RGB').save(OUT + '/background.png', optimize=True)
logo.resize((72, 72), Image.LANCZOS).save(OUT + '/logo.png')

# 9-patch Boot Menu kutu çerçevesi (menu_*.png)
M = 12
mbox = Image.new('RGBA', (M * 3, M * 3), (0, 0, 0, 0))
md = ImageDraw.Draw(mbox)
md.rectangle((0, 0, M * 3 - 1, M * 3 - 1), fill=(11, 21, 40, 240), outline=(56, 189, 248, 255), width=2)
md.rectangle((3, 3, M * 3 - 4, M * 3 - 4), outline=(30, 58, 138, 200), width=1)
parts = {'nw': (0, 0), 'n': (1, 0), 'ne': (2, 0), 'w': (0, 1), 'c': (1, 1), 'e': (2, 1),
         'sw': (0, 2), 's': (1, 2), 'se': (2, 2)}
for name, (cx_, cy_) in parts.items():
    mbox.crop((cx_ * M, cy_ * M, cx_ * M + M, cy_ * M + M)).save('%s/menu_%s.png' % (OUT, name))

# 9-patch Boot Menu seçili satır vurgusu (select_*.png)
S = 8
base = Image.new('RGBA', (S * 3, S * 3), (0, 0, 0, 0))
sd = ImageDraw.Draw(base)
sd.rectangle((0, 0, S * 3 - 1, S * 3 - 1), fill=(37, 99, 235, 245), outline=(125, 211, 252, 255), width=1)
sd.rectangle((0, 0, 3, S * 3 - 1), fill=(56, 189, 248, 255))
for name, (cx_, cy_) in parts.items():
    base.crop((cx_ * S, cy_ * S, cx_ * S + S, cy_ * S + S)).save('%s/select_%s.png' % (OUT, name))

def pf2_name(path):
    data = open(path, 'rb').read()
    pos = 0
    while pos + 8 <= len(data):
        sec = data[pos:pos + 4]
        ln = int.from_bytes(data[pos + 4:pos + 8], 'big')
        if sec == b'NAME':
            return data[pos + 8:pos + 8 + ln].rstrip(b'\0').decode('utf-8', 'replace')
        if sec == b'DATA':
            break
        pos += 8 + ln
    return None

def mkfont(src, size, outname, fallback):
    out = '%s/%s.pf2' % (OUT, outname)
    try:
        subprocess.run(['grub-mkfont', '-s', str(size), '-o', out, src], check=True,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        name = pf2_name(out)
        if name:
            return name
    except Exception:
        pass
    return fallback

F_ITEM = mkfont(FONT_M if os.path.exists(FONT_M) else FONT, 18, 'item', 'Unifont Regular 16')
F_TITLE = mkfont(FONT_B, 26, 'title', 'Unifont Regular 16')
F_SMALL = mkfont(FONT, 14, 'small', 'Unifont Regular 16')

theme = '''desktop-image: "background.png"
desktop-color: "#060d18"
title-text: ""
title-font: "__TITLE__"
terminal-font: "__SMALL__"

+ image {
    left = 50%-36
    top = 5%
    width = 72
    height = 72
    file = "logo.png"
}

+ label {
    left = 0
    top = 14%
    width = 100%
    align = "center"
    text = "TORLIS OS  —  ÖNYÜKLEME MENÜSÜ (BOOT MENU)"
    font = "__TITLE__"
    color = "#38bdf8"
}

+ label {
    left = 0
    top = 19%
    width = 100%
    align = "center"
    text = "Başlatmak istediğiniz işletim sistemini veya önyükleme seçeneğini seçin"
    font = "__SMALL__"
    color = "#94a3b8"
}

+ boot_menu {
    left = 15%
    top = 25%
    width = 70%
    height = 50%
    menu_pixmap_style = "menu_*.png"
    item_font = "__ITEM__"
    item_color = "#cbd5e1"
    selected_item_font = "__ITEM__"
    selected_item_color = "#ffffff"
    icon_width = 0
    icon_height = 0
    item_icon_space = 0
    item_height = 38
    item_padding = 14
    item_spacing = 6
    selected_item_pixmap_style = "select_*.png"
    scrollbar = true
    scrollbar_width = 8
}

+ progress_bar {
    id = "__timeout__"
    left = 15%
    top = 79%
    width = 70%
    height = 10
    show_text = false
    bg_color = "#0f172a"
    fg_color = "#38bdf8"
    border_color = "#1e40af"
    text_color = "#ffffff"
}

+ label {
    id = "__timeout__"
    left = 0
    top = 82%
    width = 100%
    align = "center"
    text = "Seçili sistem %d saniye içinde otomatik başlatılacak"
    font = "__SMALL__"
    color = "#e2e8f0"
}

+ label {
    left = 0
    top = 88%
    width = 100%
    align = "center"
    text = "↑ / ↓ : Seçim Yap     |     Enter : Başlat     |     e : Parametre Düzenle     |     c : GRUB Komut Satırı"
    font = "__SMALL__"
    color = "#38bdf8"
}

+ label {
    left = 0
    top = 93%
    width = 100%
    align = "center"
    text = "Torlis OS 1.3 KDE Plasma  •  Debian 12 Tabanlı Güvenli Önyükleme"
    font = "__SMALL__"
    color = "#64748b"
}
'''
theme = theme.replace('__TITLE__', F_TITLE).replace('__ITEM__', F_ITEM).replace('__SMALL__', F_SMALL)
open(OUT + '/theme.txt', 'w', encoding='utf-8').write(theme)
print('GRUB Boot Menu teması hazır:', F_ITEM, '|', F_TITLE, '|', F_SMALL)
PY_GRUBTHEME
# 13. OTOMATİK MASAÜSTÜ İLK AYARLAYICI
cat << 'AUTO_SETUP' > /usr/bin/torlis-desktop-init
#!/usr/bin/env bash
sleep 3

# Conky varsayılan olarak KAPALI (bellek ve işlemci tasarrufu). Araç Kutusu'ndan açılabilir.
pgrep -f torlis-usb-listener >/dev/null || (/usr/bin/torlis-usb-listener >/dev/null 2>&1 &)

BAYRAK="$HOME/.config/torlis-ilk-ayar-yapildi"
if [ ! -f "$BAYRAK" ]; then
    case "$XDG_CURRENT_DESKTOP" in
        *KDE*|*)
            sleep 6
            # Sanal makinede (3D yok) bileşik görünümü kapat: masaüstü belirgin şekilde hızlanır
            if [ "$(systemd-detect-virt 2>/dev/null || echo none)" != "none" ]; then
                kwriteconfig5 --file kwinrc --group Compositing --key Enabled false 2>/dev/null
                dbus-send --session --dest=org.kde.KWin --type=method_call /KWin org.kde.KWin.reconfigure >/dev/null 2>&1
            fi
            # KDE Connect daemon'unu başlat (telefon bildirim, arama ve SMS senkronizasyonu)
            if ! pgrep -x kdeconnectd >/dev/null 2>&1; then
                for d in /usr/lib/x86_64-linux-gnu/libexec/kdeconnectd /usr/lib/libexec/kdeconnectd /usr/bin/kdeconnectd; do
                    [ -x "$d" ] && { ("$d" >/dev/null 2>&1 &); break; }
                done
            fi
            # Duvar kağıdı ve başlat menüsü simgesi (Torlis T logosu)
            JS='var ds = desktops(); for (var i = 0; i < ds.length; i++) { var d = ds[i]; d.wallpaperPlugin = "org.kde.image"; d.currentConfigGroup = ["Wallpaper", "org.kde.image", "General"]; d.writeConfig("Image", "file:///usr/share/backgrounds/torlis/torlis-mavi.jpg"); } var ps = panels(); for (var p = 0; p < ps.length; p++) { var ws = ps[p].widgets(); for (var w = 0; w < ws.length; w++) { if (ws[w].type == "org.kde.plasma.kickoff") { ws[w].currentConfigGroup = ["General"]; ws[w].writeConfig("icon", "torlis-logo"); } } }'
            dbus-send --session --dest=org.kde.plasmashell --type=method_call /PlasmaShell org.kde.PlasmaShell.evaluateScript "string:$JS" >/dev/null 2>&1 || true
            ;;
    esac
    mkdir -p "$HOME/.config"
    touch "$BAYRAK"
fi

for f in "$HOME"/Desktop/*.desktop; do
    [ -f "$f" ] || continue
    chmod +x "$f" 2>/dev/null || true
    gio set "$f" metadata::trusted true 2>/dev/null || true
done

PRETTY=$(grep -m1 '^PRETTY_NAME=' /etc/os-release 2>/dev/null | cut -d= -f2- | tr -d '"')
PRETTY=${PRETTY:-Torlis OS 1.3}
/usr/bin/torlis-notify "$PRETTY Hazır" "Performans, Telefon Bağlantısı ve Araç Kutusu aktif!" "torlis-logo" "normal"
AUTO_SETUP
chmod +x /usr/bin/torlis-desktop-init

mkdir -p /etc/xdg/autostart
cat << 'AUTOSTART' > /etc/xdg/autostart/torlis-desktop-init.desktop
[Desktop Entry]
Type=Application
Name=Torlis Desktop Init
Comment=Torlis OS masaüstü ilk ayarları
Exec=/usr/bin/torlis-desktop-init
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
AUTOSTART

# 13b. GAME BOOST, KURULUM BAŞLATICI VE MANGOHUD AYARI
cat << 'GAME_BOOST' > /usr/bin/torlis-game-boost
#!/usr/bin/env bash
# Kullanım: torlis-game-boost on|off
if sudo -n true 2>/dev/null; then
    ROOT="sudo -n"
else
    ROOT="pkexec"
fi

case "$1" in
    on)
        pkill -x conky 2>/dev/null
        powerprofilesctl set performance 2>/dev/null
        $ROOT bash -c 'for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo performance > "$g" 2>/dev/null; done; for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do echo high > "$f" 2>/dev/null; done'
        command -v nvidia-settings >/dev/null 2>&1 && nvidia-settings -a '[gpu:0]/GPUPowerMizerMode=1' >/dev/null 2>&1
        /usr/bin/torlis-notify "Oyun Modu AÇIK" "CPU/GPU maksimum performans, arka plan yükü azaltıldı." "applications-games" "normal"
        ;;
    off)
        powerprofilesctl set balanced 2>/dev/null
        $ROOT bash -c 'for f in /sys/class/drm/card*/device/power_dpm_force_performance_level; do echo auto > "$f" 2>/dev/null; done'
        command -v nvidia-settings >/dev/null 2>&1 && nvidia-settings -a '[gpu:0]/GPUPowerMizerMode=0' >/dev/null 2>&1
        /usr/bin/torlis-notify "Oyun Modu KAPALI" "Normal çalışma moduna dönüldü." "applications-games" "low"
        ;;
    *)
        echo "Kullanım: torlis-game-boost on|off"
        ;;
esac
GAME_BOOST
chmod +x /usr/bin/torlis-game-boost

# Önerilen Flatpak uygulamalarını seçip Flathub'dan kurar (yalnızca kullanıcının kendi hesabına)
cat << 'FLATPAK_SETUP' > /usr/bin/torlis-flatpak-setup
#!/usr/bin/env bash
command -v yad >/dev/null 2>&1 || exit 1
if ! command -v flatpak >/dev/null 2>&1; then
    yad --error --text="Flatpak yüklü değil." --center
    exit 1
fi
if [ -d /usr/share/themes/Yaru-dark ]; then export GTK_THEME="Yaru-dark"; else export GTK_THEME="Adwaita:dark"; fi
LOG=/tmp/torlis-flatpak.log

flatpak remote-add --user --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo >/dev/null 2>&1

SECIM=$(yad --list --checklist --center --width=700 --height=480 --title="Flatpak Uygulama Kurucu" \
    --text="Kurmak istediğiniz uygulamaları işaretleyin (internet gerekir).\nHepsi Flathub'dan kendi hesabınıza kurulur." \
    --column="Kur" --column="Uygulama" --column="Açıklama" --column="ID":HD \
    FALSE "Heroic Games Launcher" "Epic, GOG ve Amazon oyunları" com.heroicgameslauncher.hgl \
    FALSE "Bottles" "Windows uygulamaları ve oyunları için Wine yöneticisi" com.usebottles.bottles \
    FALSE "ProtonUp-Qt" "Steam/Lutris için Proton-GE sürümleri" net.davidotek.pupgui2 \
    FALSE "Discord" "Sesli ve yazılı sohbet" com.discordapp.Discord \
    FALSE "Spotify" "Müzik" com.spotify.Client \
    FALSE "OBS Studio" "Ekran kaydı ve yayın" com.obsproject.Studio \
    FALSE "Flatseal" "Flatpak uygulama izinleri" com.github.tchx84.Flatseal \
    FALSE "Visual Studio Code" "Kod editörü" com.visualstudio.code \
    --print-column=4 --separator=" " --button="Kur:0" --button="Kapat:1") || exit 0

IDS=$(echo "$SECIM" | tr '|' ' ' | tr '\n' ' ')
[ -n "$(echo "$IDS" | tr -d ' ')" ] || exit 0

: > "$LOG"
(
    for id in $IDS; do
        echo "# $id kuruluyor..."
        flatpak install --user -y --noninteractive flathub "$id" >> "$LOG" 2>&1
    done
    echo "# Tamamlandı"
) | yad --progress --pulsate --auto-close --no-buttons --center --width=440 \
    --title="Flatpak Uygulama Kurucu" --text="Uygulamalar kuruluyor, lütfen bekleyin..."

/usr/bin/torlis-notify "Flatpak Kurulumu Bitti" "Seçtiğiniz uygulamalar uygulama menüsüne eklendi." "emblem-default" "normal"
FLATPAK_SETUP
chmod +x /usr/bin/torlis-flatpak-setup

# Donanım raporu
cat << 'HW_REPORT' > /usr/bin/torlis-hw-report
#!/usr/bin/env bash
DESK="$HOME/Desktop"
mkdir -p "$DESK"
OUT="$DESK/torlis-donanim-raporu.txt"
if sudo -n true 2>/dev/null; then ROOT="sudo -n"; else ROOT=""; fi
{
    echo "=== Torlis OS Donanim Raporu - $(date) ==="
    echo; echo "--- Sistem ---"; head -n 6 /etc/os-release; uname -a
    echo; echo "--- Onyukleme modu ---"
    if [ -d /sys/firmware/efi ]; then echo "UEFI"; else echo "BIOS (Legacy)"; fi
    mokutil --sb-state 2>&1
    echo; echo "--- Bilgisayar modeli ---"
    $ROOT dmidecode -t system -t baseboard 2>/dev/null | grep -E 'Manufacturer|Product Name|Version'
    echo; echo "--- Islemci ve bellek ---"; lscpu | head -n 20; free -h
    echo; echo "--- PCI aygitlari ve suruculeri ---"; lspci -nnk
    echo; echo "--- USB aygitlari ---"; lsusb
    echo; echo "--- Diskler ---"; lsblk -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINT,MODEL
    echo; echo "--- Ag ---"; nmcli device status 2>&1; rfkill list 2>&1
    echo; echo "--- Ses ---"; aplay -l 2>&1
    echo; echo "--- Ekran karti ---"; nvidia-smi 2>&1 | head -n 12
    echo; echo "--- Cekirdek uyarilari ve hatalari ---"; $ROOT dmesg --level=err,warn 2>/dev/null | tail -n 80
} > "$OUT" 2>&1
/usr/bin/torlis-notify "Donanim Raporu Hazir" "Masaustune kaydedildi: torlis-donanim-raporu.txt" "text-x-generic" "normal"
HW_REPORT
chmod +x /usr/bin/torlis-hw-report

# Duvar kağıdı seçici (KDE Plasma)
cat << 'TORLIS_WALLPAPER' > /usr/bin/torlis-wallpaper
#!/usr/bin/env bash
DIR=/usr/share/backgrounds/torlis
FILE=$(yad --file --filename="$DIR/" --title="Duvar Kağıdı Seç" \
    --file-filter="Resimler | *.jpg *.jpeg *.png" --width=900 --height=600 --center) || exit 0
FILE=${FILE%%|*}
[ -f "$FILE" ] || exit 0
plasma-apply-wallpaperimage "$FILE"
TORLIS_WALLPAPER
chmod +x /usr/bin/torlis-wallpaper

# Uygulama mağazası (KDE Discover)
cat << 'TORLIS_STORE' > /usr/bin/torlis-store
#!/usr/bin/env bash
exec plasma-discover
TORLIS_STORE
chmod +x /usr/bin/torlis-store

# Yedek otomatik kurucu (yalnızca masaüstü oturumuna düşülürse devreye girer)
cat << 'AUTO_INSTALLER' > /usr/bin/torlis-auto-installer
#!/usr/bin/env bash
grep -qw torlis-install /proc/cmdline || exit 0
[ -f /run/torlis-force-live ] && exit 0
sleep 6
exec /usr/bin/torlis-installer
AUTO_INSTALLER
chmod +x /usr/bin/torlis-auto-installer

mkdir -p /etc/xdg/autostart
cat << 'AUTO_INSTALLER_DESKTOP' > /etc/xdg/autostart/torlis-auto-installer.desktop
[Desktop Entry]
Type=Application
Name=Torlis Otomatik Kurulum
Exec=/usr/bin/torlis-auto-installer
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
AUTO_INSTALLER_DESKTOP

# UEFI firmware önyükleme menüsünde "debian" yerine "Torlis OS" görünsün
cat << 'FIX_BOOTLABEL' > /usr/bin/torlis-fix-bootlabel
#!/usr/bin/env bash
[ -d /sys/firmware/efi ] || exit 0
command -v efibootmgr >/dev/null 2>&1 || exit 0
ESP_SRC=$(findmnt -no SOURCE /boot/efi 2>/dev/null) || exit 0
[ -n "$ESP_SRC" ] || exit 0
PART=$(cat "/sys/class/block/$(basename "$ESP_SRC")/partition" 2>/dev/null) || exit 0
PKN=$(lsblk -no PKNAME "$ESP_SRC" 2>/dev/null | head -n1)
[ -n "$PKN" ] || exit 0
DISK="/dev/$PKN"
if [ -f /boot/efi/EFI/debian/shimx64.efi ]; then
    LOADER='\EFI\debian\shimx64.efi'
else
    LOADER='\EFI\debian\grubx64.efi'
fi
OLD=$(efibootmgr | sed -n 's/^Boot\([0-9A-Fa-f]\{4\}\)\*\? debian\([[:space:]]\|$\).*/\1/p')
efibootmgr -c -d "$DISK" -p "$PART" -L "Torlis OS" -l "$LOADER" >/dev/null 2>&1 || exit 0
for b in $OLD; do
    efibootmgr -b "$b" -B >/dev/null 2>&1
done
exit 0
FIX_BOOTLABEL
chmod +x /usr/bin/torlis-fix-bootlabel

# Kurulum başlatıcı: packagechooser yoksa Oyun Entegrasyon seçicisini açar, sonra Calamares'i çalıştırır.
cat << 'TORLIS_INSTALLER' > /usr/bin/torlis-installer
#!/usr/bin/env bash
LOG=/tmp/torlis-calamares-debug.log
DESK="$HOME/Desktop"
mkdir -p "$DESK"

if [ ! -d /usr/lib/x86_64-linux-gnu/calamares/modules/packagechooser ] && \
   [ ! -d /usr/lib/calamares/modules/packagechooser ] && \
   command -v python3 >/dev/null 2>&1; then
    python3 - << 'PY_GAMING_PICKER' || true
import json
import tkinter as tk

items = [
    ("gaming_perf", "GameMode, MangoHud & Vulkan FPS Araçları", True),
    ("gaming_platforms", "Steam, Lutris & Proton-GE Entegrasyonu", True),
    ("gaming_wine", "Wine, Winetricks & DXVK (Windows Oyunları)", True),
    ("gaming_controllers", "Oyun Kolu & Kontrolcü Desteği (Xbox / DualSense / DS4)", True),
    ("gaming_online", "Heroic, Bottles, ProtonUp-Qt & Discord (Çevrimiçi)", False),
    ("gaming_boost", "Torlis Ultra Oyun Performansı Profili", True),
]

root = tk.Tk()
root.title("Torlis OS — Oyun ve Oyun Entegrasyonları")
root.geometry("620x400")
root.configure(bg="#0f172a")
tk.Label(root, text="Oyun ve Oyun Entegrasyonları", font=("Arial", 15, "bold"), fg="#38bdf8", bg="#0f172a").pack(pady=(14, 4))
tk.Label(root, text="Kurulum sonrası otomatik yapılandırılacak oyun özelliklerini seçin:", fg="#94a3b8", bg="#0f172a").pack(pady=(0, 10))

vars_map = {}
for key, label, default in items:
    v = tk.BooleanVar(value=default)
    vars_map[key] = v
    tk.Checkbutton(root, text=label, variable=v, bg="#0f172a", fg="#e2e8f0",
                   selectcolor="#1e293b", activebackground="#0f172a", activeforeground="#ffffff",
                   font=("Arial", 10)).pack(anchor="w", padx=32, pady=5)

def save_and_go():
    chosen = [k for k, v in vars_map.items() if v.get()]
    with open("/tmp/torlis-gaming-choices.json", "w", encoding="utf-8") as f:
        json.dump(chosen, f)
    root.destroy()

tk.Button(root, text="Seçimleri Kaydet ve Kuruluma Geç", command=save_and_go,
          bg="#2563eb", fg="#ffffff", relief="flat", font=("Arial", 11, "bold"), padx=18, pady=8).pack(pady=18)
root.mainloop()
PY_GAMING_PICKER
fi

export QT_QPA_PLATFORM="${QT_QPA_PLATFORM:-xcb}"
sudo -E /usr/bin/calamares -d 2>&1 | tee "$LOG"

cp "$LOG" "$DESK/torlis-kurulum-debug.log" 2>/dev/null
SESSION=$(sudo find /root /home -maxdepth 5 -name session.log -path '*alamares*' 2>/dev/null | head -n1)
if [ -n "$SESSION" ]; then
    sudo cp "$SESSION" "$DESK/torlis-kurulum-session.log"
    sudo chown "$(id -u):$(id -g)" "$DESK/torlis-kurulum-session.log"
fi
if [ "${XDG_CURRENT_DESKTOP:-}" != "TorlisInstaller" ]; then
    /usr/bin/torlis-notify "Kurulum Günlükleri" "Günlükler masaüstüne kaydedildi: torlis-kurulum-*.log" "text-x-generic" "low"
fi
TORLIS_INSTALLER
chmod +x /usr/bin/torlis-installer

# MangoHud: oyun içi FPS / frametime / CPU-GPU sıcaklık göstergesi (Shift+F12 ile aç-kapa)
mkdir -p /etc/skel/.config/MangoHud /home/live/.config/MangoHud
cat << 'MANGOHUD_CONF' > /etc/skel/.config/MangoHud/MangoHud.conf
legacy_layout=false
fps
frametime
frame_timing
cpu_stats
cpu_temp
gpu_stats
gpu_temp
ram
vram
position=top-left
toggle_hud=Shift_R+F12
text_outline
background_alpha=0.4
font_size=20
MANGOHUD_CONF
cp /etc/skel/.config/MangoHud/MangoHud.conf /home/live/.config/MangoHud/MangoHud.conf

# 14. KARŞILAMA UYGULAMASI
cat << 'WELCOME_APP' > /usr/bin/torlis-hosgeldin
#!/usr/bin/env python3
import os
import tkinter as tk
from tkinter import ttk
import subprocess


def is_kde():
    return True


class TorlisWelcome(tk.Tk):
    def __init__(self):
        super().__init__()
        edition = "Torlis OS 1.3 KDE Plasma"
        self.title(f"{edition} Karşılama Ekranı")
        self.geometry("760x700")
        self.configure(bg="#0f172a")
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            pass
        try:
            kucuk = self.ikon.subsample(4)
            self.kucuk_logo = kucuk
            baslik = tk.Frame(self, bg="#0f172a")
            baslik.pack(fill="x", pady=(10, 0))
            tk.Label(baslik, image=kucuk, bg="#0f172a").pack(side="left", padx=18)
            tk.Label(baslik, text="Torlis OS", font=("Arial", 24, "bold"), fg="#38bdf8", bg="#0f172a").pack(side="left")
            tk.Label(baslik, text="  Karşılama", font=("Arial", 16), fg="#94a3b8", bg="#0f172a").pack(side="left")
        except (tk.TclError, AttributeError):
            pass

        style = ttk.Style()
        style.theme_use('default')
        style.configure('TNotebook', background='#0f172a', borderwidth=0)
        style.configure('TNotebook.Tab', background='#1e293b', foreground='#94a3b8', padding=[12, 6], font=('Arial', 10, 'bold'))
        style.map('TNotebook.Tab', background=[('selected', '#2563eb')], foreground=[('selected', '#ffffff')])

        notebook = ttk.Notebook(self)
        notebook.pack(fill='both', expand=True, padx=12, pady=12)

        tab_purpose = tk.Frame(notebook, bg="#1e293b")
        notebook.add(tab_purpose, text="İşletim Sisteminin Amacı")

        de_desc = "modern ve hızlı bir KDE Plasma masaüstü"
        p1 = f"{edition}; kullanıcılarına yüksek performans, düşük bellek kullanımı ve {de_desc} deneyimi sunan, Linux tabanlı bir işletim sistemidir."
        p2 = "Sistem; CachyOS tarzı işlemci/bellek optimizasyonları, Telefon Bağlantısı (KDE Connect), Mavi Kurulum Oturumu, MX Linux tarzı araç kutusu, oyun modu ve gizlilik odaklı MELES Browser bileşenlerini barındırır."

        lbl_p = tk.Label(tab_purpose, text=f"{p1}\n\n{p2}", font=("Arial", 10), fg="#e2e8f0", bg="#1e293b", justify="left", wraplength=640)
        lbl_p.pack(padx=20, pady=20)

        tab_feats = tk.Frame(notebook, bg="#1e293b")
        notebook.add(tab_feats, text="Sistem Özellikleri")

        de_line = "KDE Plasma (Breeze Koyu Tema, F12 Yakuake Terminal)"
        notif_line = "Plasma Bildirimleri & USB Ses Sürücüsü"
        feats = (
            f"• Sürüm: {edition}\n"
            f"• Masaüstü: {de_line}\n"
            "• Telefon Bağlantısı: Torlis Telefon Bağlantısı (Wi-Fi KDE Connect + USB ADB, Arama, SMS, Dosya)\n"
            "• Kurulum Modu: Doğrudan Mavi Temalı Kurulum Oturumu + Tek Tıkla Canlı Masaüstü\n"
            "• Performans: Performance Governor, zram (zstd), I/O & BBR ağ, zstd initramfs, oyun optimizasyonları\n"
            "• Duvar Kağıtları: 8 özel tasarım (Masaüstü Ayarları & Duvar Kağıdı Seçici)\n"
            "• Açılış/Kapanış: Dönen mavi T animasyonu (Plymouth)\n"
            "• Oyun: GameMode, MangoHud, Vulkan, Wine/DXVK, Steam, Lutris, Oyun Modu (FPS Boost)\n"
            "• Tarayıcı: MELES Browser 4.0 (Tor, reklam engelleyici, yalnızca HTTPS)\n"
            "• Araç Kutusu: Torlis Tools, Gelişmiş Ayarlar & Hızlı DNS, Sürücü Yöneticisi\n"
            f"• Bildirimler: {notif_line}\n"
            "• Sürücüler: Dahili NVIDIA Proprietary (DKMS) & Vulkan Desteği"
        )
        lbl_f = tk.Label(tab_feats, text=feats, font=("Arial", 10), fg="#38bdf8", bg="#1e293b", justify="left", anchor="w")
        lbl_f.pack(padx=20, pady=20, fill="both")

        tab_adv = tk.Frame(notebook, bg="#1e293b")
        notebook.add(tab_adv, text="Hızlı Araçlar")

        btn_tools = tk.Button(tab_adv, text="Torlis Araç Kutusunu Aç (MX Tools)", command=lambda: subprocess.Popen(["/usr/bin/torlis-tools"]), bg="#2563eb", fg="#ffffff", font=("Arial", 10, "bold"), relief="flat", padx=12, pady=7)
        btn_tools.pack(pady=12)

        btn_phone = tk.Button(tab_adv, text="Torlis Telefon Bağlantısı (Wi-Fi & USB ADB)", command=lambda: subprocess.Popen(["/usr/bin/torlis-phone-connect"]), bg="#0d9488", fg="#ffffff", font=("Arial", 10, "bold"), relief="flat", padx=12, pady=7)
        btn_phone.pack(pady=8)

        btn_drv = tk.Button(tab_adv, text="Ekran Kartı Sürücü Yöneticisi (NVIDIA)", command=lambda: subprocess.Popen(["/usr/bin/torlis-driver-manager"]), bg="#16a34a", fg="#ffffff", font=("Arial", 10, "bold"), relief="flat", padx=12, pady=7)
        btn_drv.pack(pady=8)

        btn_inst = tk.Button(tab_adv, text="Sistemi Diske Kur (Calamares)", command=lambda: subprocess.Popen(["/usr/bin/torlis-installer"]), bg="#0284c7", fg="#ffffff", font=("Arial", 10, "bold"), relief="flat", padx=12, pady=7)
        btn_inst.pack(pady=8)


if __name__ == "__main__":
    app = TorlisWelcome()
    app.mainloop()
WELCOME_APP
chmod +x /usr/bin/torlis-hosgeldin

# 15. GÜNCELLEME VE PAKET MERKEZİ (Paket Arama + Debian Resmi Güncellemeleri)
cat << 'TORLIS_UPDATER' > /usr/bin/torlis-updater
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Torlis OS Güncelleme & Paket Merkezi: Paket arama/kurma + Debian resmi sistem güncellemeleri."""
import os
import re
import shlex
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox, scrolledtext, ttk
import urllib.request

BG, PANEL, CARD, FG, ACCENT = "#0f172a", "#1e293b", "#162235", "#e2e8f0", "#38bdf8"
GITHUB_URL = "https://raw.githubusercontent.com/ODE-CEO/Meles-Os/main/update_checker_torlis.sh"
DEBIAN_SOURCES = """deb http://deb.debian.org/debian bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-backports main contrib non-free non-free-firmware
"""


def get_root_prefix():
    try:
        if subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=4).returncode == 0:
            return ["sudo", "-n", "bash", "-c"]
    except Exception:
        pass
    return ["pkexec", "bash", "-c"]


def apt_lists_ready():
    d = "/var/lib/apt/lists"
    if not os.path.isdir(d):
        return False
    for f in os.listdir(d):
        if "Packages" in f:
            return True
    return False


def read_local_version():
    try:
        with open("/etc/torlis-version", "r", encoding="utf-8") as f:
            v = f.read().strip().strip('"')
            return v or "1.3"
    except Exception:
        return "1.3"


def check_debian_repos():
    try:
        with open("/etc/apt/sources.list", "r", encoding="utf-8") as f:
            txt = f.read()
        has_deb = "deb.debian.org/debian" in txt
        has_sec = "security.debian.org/debian-security" in txt
        return has_deb and has_sec
    except Exception:
        return False


class TorlisUpdater(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Güncelleme & Paket Merkezi (Debian 12)")
        self.geometry("1020x740")
        self.minsize(880, 620)
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        self.busy = False
        self.action_buttons = []

        style = ttk.Style()
        style.theme_use("default")
        style.configure("Treeview", background=PANEL, foreground=FG, fieldbackground=PANEL, rowheight=26, font=("Arial", 10))
        style.configure("Treeview.Heading", background="#0b1220", foreground=ACCENT, font=("Arial", 10, "bold"))
        style.map("Treeview", background=[("selected", "#2563eb")], foreground=[("selected", "#ffffff")])
        style.configure("Torlis.Horizontal.TProgressbar", background=ACCENT, troughcolor="#0b1220", borderwidth=0)

        self._build_header()
        self._build_search_section()
        self._build_log_section()
        self._build_bottom_update_bar()

        threading.Thread(target=self._initial_check, daemon=True).start()

    def _build_header(self):
        hdr = tk.Frame(self, bg=PANEL, padx=14, pady=10)
        hdr.pack(fill="x", padx=14, pady=(12, 6))

        left = tk.Frame(hdr, bg=PANEL)
        left.pack(side="left", fill="x", expand=True)
        tk.Label(left, text="Torlis OS Güncelleme & Paket Merkezi", font=("Arial", 16, "bold"), fg=ACCENT, bg=PANEL).pack(anchor="w")
        self.ver_lbl = tk.Label(
            left,
            text=f"Kurulu Sürüm: {read_local_version()}  |  Torlis Güncellemesi: Denetleniyor...  |  Kaynak: deb.debian.org",
            font=("Arial", 9), fg="#cbd5e1", bg=PANEL
        )
        self.ver_lbl.pack(anchor="w", pady=(2, 0))

        self.repo_lbl = tk.Label(
            hdr,
            text="Debian Resmi Depo: Bağlı" if check_debian_repos() else "Debian Depo: Eksik!",
            font=("Arial", 9, "bold"),
            fg="#34d399" if check_debian_repos() else "#f87171",
            bg="#0b1220", padx=10, pady=6
        )
        self.repo_lbl.pack(side="right")

    def _build_search_section(self):
        box = tk.Frame(self, bg=CARD, padx=12, pady=10)
        box.pack(fill="both", expand=True, padx=14, pady=4)

        sbar = tk.Frame(box, bg=CARD)
        sbar.pack(fill="x", pady=(0, 8))
        tk.Label(sbar, text="Paket Ara:", font=("Arial", 10, "bold"), fg=ACCENT, bg=CARD).pack(side="left", padx=(0, 8))
        self.search_var = tk.StringVar()
        self.search_entry = tk.Entry(
            sbar, textvariable=self.search_var, bg=PANEL, fg=FG, insertbackground=FG,
            font=("Arial", 11), relief="flat"
        )
        self.search_entry.pack(side="left", fill="x", expand=True, ipady=5, padx=(0, 8))
        self.search_entry.bind("<Return>", lambda _e: self.search_packages())
        self.search_entry.focus_set()

        b_search = tk.Button(sbar, text="Paket Ara", command=self.search_packages, bg="#2563eb", fg="#ffffff",
                             relief="flat", font=("Arial", 10, "bold"), padx=14, pady=5)
        b_search.pack(side="left", padx=(0, 6))
        self.action_buttons.append(b_search)

        b_list_upg = tk.Button(sbar, text="Güncellenebilir Paketler", command=self.show_upgradable, bg="#0284c7", fg="#ffffff",
                               relief="flat", font=("Arial", 9, "bold"), padx=10, pady=5)
        b_list_upg.pack(side="left")
        self.action_buttons.append(b_list_upg)

        # Sonuç tablosu
        tbl_frame = tk.Frame(box, bg=CARD)
        tbl_frame.pack(fill="both", expand=True)
        cols = ("paket", "durum", "aciklama")
        self.tree = ttk.Treeview(tbl_frame, columns=cols, show="headings", height=9)
        self.tree.heading("paket", text="Paket Adı")
        self.tree.heading("durum", text="Durum")
        self.tree.heading("aciklama", text="Açıklama")
        self.tree.column("paket", width=210, anchor="w")
        self.tree.column("durum", width=115, anchor="center")
        self.tree.column("aciklama", width=620, anchor="w")
        vsb = ttk.Scrollbar(tbl_frame, orient="vertical", command=self.tree.yview)
        self.tree.configure(yscrollcommand=vsb.set)
        self.tree.pack(side="left", fill="both", expand=True)
        vsb.pack(side="right", fill="y")

        # Paket işlem düğmeleri
        pbar = tk.Frame(box, bg=CARD)
        pbar.pack(fill="x", pady=(8, 0))
        for txt, color, cmd in (
            ("Seçili Paketi İndir ve Kur", "#16a34a", self.install_selected),
            ("Seçili Paketi Kaldır", "#b91c1c", self.remove_selected),
            ("Paket Bilgisini Göster", "#334155", self.info_selected),
            ("Doğrudan Adıyla Kur...", "#0d9488", self.install_exact_name),
        ):
            b = tk.Button(pbar, text=txt, command=cmd, bg=color, fg="#ffffff", relief="flat",
                          font=("Arial", 9, "bold"), padx=12, pady=6)
            b.pack(side="left", padx=(0, 6))
            self.action_buttons.append(b)

    def _build_log_section(self):
        lframe = tk.Frame(self, bg=BG)
        lframe.pack(fill="x", padx=14, pady=(4, 4))
        self.pbar = ttk.Progressbar(lframe, style="Torlis.Horizontal.TProgressbar", mode="indeterminate")
        self.pbar.pack(fill="x", pady=(0, 4))
        self.log = scrolledtext.ScrolledText(lframe, height=8, bg="#020617", fg="#a7f3d0",
                                             font=("DejaVu Sans Mono", 9), state="disabled")
        self.log.pack(fill="x")

    def _build_bottom_update_bar(self):
        bot = tk.Frame(self, bg=PANEL, padx=14, pady=12)
        bot.pack(fill="x", side="bottom", padx=14, pady=(4, 12))

        info_col = tk.Frame(bot, bg=PANEL)
        info_col.pack(side="left", fill="x", expand=True)
        self.upg_status = tk.Label(
            info_col,
            text="Debian resmi depolarından (deb.debian.org) sistem güncellemeleri denetleniyor...",
            font=("Arial", 10, "bold"), fg=FG, bg=PANEL, anchor="w"
        )
        self.upg_status.pack(anchor="w")
        tk.Label(
            info_col,
            text="Tüm Debian Bookworm güvenlik ve sistem yamalarını bilgisayarınıza indirip kurar.",
            font=("Arial", 9), fg="#94a3b8", bg=PANEL, anchor="w"
        ).pack(anchor="w")

        btn_row = tk.Frame(bot, bg=PANEL)
        btn_row.pack(side="right")

        b_fix = tk.Button(btn_row, text="Debian Depolarını Onar", command=self.repair_repos,
                          bg="#334155", fg="#ffffff", relief="flat", font=("Arial", 9, "bold"), padx=10, pady=8)
        b_fix.pack(side="left", padx=4)
        self.action_buttons.append(b_fix)

        b_chk = tk.Button(btn_row, text="Güncellemeleri Denetle", command=self.check_updates_now,
                          bg="#0284c7", fg="#ffffff", relief="flat", font=("Arial", 10, "bold"), padx=12, pady=8)
        b_chk.pack(side="left", padx=4)
        self.action_buttons.append(b_chk)

        b_upd = tk.Button(btn_row, text="Sistemi Güncelle (Debian Resmi)", command=self.update_system_now,
                          bg="#16a34a", fg="#ffffff", relief="flat", font=("Arial", 11, "bold"), padx=16, pady=8)
        b_upd.pack(side="left", padx=(6, 0))
        self.action_buttons.append(b_upd)

    def append_log(self, text):
        def _w():
            self.log.configure(state="normal")
            self.log.insert("end", text)
            self.log.see("end")
            self.log.configure(state="disabled")
        self.after(0, _w)

    def set_busy(self, state):
        self.busy = state
        def _apply():
            for b in self.action_buttons:
                b.configure(state="disabled" if state else "normal")
            if state:
                self.pbar.start(12)
            else:
                self.pbar.stop()
        self.after(0, _apply)

    def _installed_set(self):
        try:
            r = subprocess.run(["dpkg-query", "-W", "-f=${Package}\t${db:Status-Abbrev}\n"],
                               capture_output=True, text=True, timeout=10)
            inst = set()
            for line in r.stdout.splitlines():
                parts = line.split("\t")
                if len(parts) >= 2 and parts[1].startswith("ii"):
                    inst.add(parts[0])
            return inst
        except Exception:
            return set()

    def _initial_check(self):
        local_v = read_local_version()
        remote_v = "alınamadı"
        try:
            with urllib.request.urlopen(GITHUB_URL, timeout=5) as resp:
                txt = resp.read().decode("utf-8", "replace")
                m = re.search(r'^version="([^"]+)"', txt, re.M)
                if m:
                    remote_v = m.group(1)
        except Exception:
            pass
        self.after(0, lambda: self.ver_lbl.configure(
            text=f"Kurulu Sürüm: {local_v}  |  Son Torlis Sürümü: {remote_v}  |  Kaynak: deb.debian.org (Bookworm)"
        ))
        self._refresh_upgradable_label()

    def _refresh_upgradable_label(self):
        try:
            r = subprocess.run(["apt", "list", "--upgradable"], capture_output=True, text=True, timeout=10)
            cnt = max(0, len([l for l in r.stdout.splitlines() if "/" in l]))
            if not apt_lists_ready():
                msg = "Paket listesi henüz taze değil. Aramadan önce 'Güncellemeleri Denetle' çalışır."
            elif cnt > 0:
                msg = f"Debian depolarından {cnt} adet sistem güncellemesi kurulmaya hazır!"
            else:
                msg = "Sisteminiz Debian 12 depolarıyla güncel görünüyor (yeniden denetleyebilirsiniz)."
        except Exception:
            msg = "Debian depolarına bağlanmak için 'Güncellemeleri Denetle' veya 'Sistemi Güncelle' basın."
        self.after(0, lambda: self.upg_status.configure(text=msg))

    def _run_root_stream(self, shell_cmd, title, done_cb=None):
        if self.busy:
            return
        self.set_busy(True)
        self.append_log(f"\n=== {title} ===\n")

        def _worker():
            prefix = get_root_prefix()
            code = -1
            try:
                proc = subprocess.Popen(prefix + [shell_cmd], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                for line in proc.stdout:
                    self.append_log(line)
                code = proc.wait()
            except Exception as exc:
                self.append_log(f"Hata: {exc}\n")
            self.set_busy(False)
            self._refresh_upgradable_label()
            if done_cb:
                self.after(0, done_cb, code)
        threading.Thread(target=_worker, daemon=True).start()

    def search_packages(self):
        q = self.search_var.get().strip()
        if not q:
            messagebox.showinfo("Paket Ara", "Lütfen aramak istediğiniz paket adını veya anahtar kelimeyi yazın (ör. vlc, obs, htop).")
            return
        if self.busy:
            return
        self.set_busy(True)
        self.append_log(f"\n[*] Paket aranıyor: {q}\n")

        def _worker():
            if not apt_lists_ready():
                self.append_log("[*] Paket önbelleği boş, Debian depolarından güncelleniyor (apt-get update)...\n")
                prefix = get_root_prefix()
                p = subprocess.Popen(prefix + ["apt-get update"], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                for line in p.stdout:
                    self.append_log(line)
                p.wait()

            installed = self._installed_set()
            r = subprocess.run(["apt-cache", "search", q], capture_output=True, text=True, timeout=20)
            rows = []
            q_low = q.lower()
            for line in r.stdout.splitlines():
                if " - " in line:
                    pkg, desc = line.split(" - ", 1)
                    pkg = pkg.strip()
                    status = "Kurulu" if pkg in installed else "Kurulu Değil"
                    score = 0 if pkg == q_low else (1 if pkg.startswith(q_low) else (2 if q_low in pkg else 3))
                    rows.append((score, pkg, status, desc.strip()))
            rows.sort(key=lambda x: (x[0], x[1]))
            rows = rows[:180]

            def _fill():
                for item in self.tree.get_children():
                    self.tree.delete(item)
                for _sc, pkg, st, desc in rows:
                    self.tree.insert("", "end", values=(pkg, st, desc))
                self.append_log(f"[*] '{q}' için {len(rows)} paket listelendi.\n")
            self.after(0, _fill)
            self.set_busy(False)

        threading.Thread(target=_worker, daemon=True).start()

    def show_upgradable(self):
        if self.busy:
            return
        self.set_busy(True)

        def _worker():
            if not apt_lists_ready():
                prefix = get_root_prefix()
                subprocess.run(prefix + ["apt-get update"], capture_output=True)
            r = subprocess.run(["apt", "list", "--upgradable"], capture_output=True, text=True, timeout=15)
            rows = []
            for line in r.stdout.splitlines():
                if "/" in line:
                    pkg = line.split("/", 1)[0].strip()
                    rows.append((pkg, "Güncellenebilir", line.strip()))

            def _fill():
                for item in self.tree.get_children():
                    self.tree.delete(item)
                for pkg, st, desc in rows:
                    self.tree.insert("", "end", values=(pkg, st, desc))
                self.append_log(f"[*] {len(rows)} güncellenebilir paket listelendi.\n")
            self.after(0, _fill)
            self.set_busy(False)

        threading.Thread(target=_worker, daemon=True).start()

    def _selected_pkg(self):
        sel = self.tree.selection()
        if not sel:
            return None
        vals = self.tree.item(sel[0], "values")
        return vals[0] if vals else None

    def install_selected(self):
        pkg = self._selected_pkg()
        if not pkg:
            messagebox.showinfo("Paket Kur", "Lütfen listeden kurmak istediğiniz bir paket seçin.")
            return
        if not messagebox.askyesno("Paket Kurulumu", f"'{pkg}' paketi Debian depolarından indirip kurulsun mu?"):
            return
        qpkg = shlex.quote(pkg)
        cmd = f"export DEBIAN_FRONTEND=noninteractive; apt-get update && apt-get install -y {qpkg}"
        self._run_root_stream(cmd, f"Paket Kuruluyor: {pkg}", lambda c: self._pkg_done(pkg, "kuruldu", c))

    def install_exact_name(self):
        pkg = self.search_var.get().strip()
        if not pkg or not re.fullmatch(r"[A-Za-z0-9.+:-]+", pkg):
            messagebox.showinfo("Doğrudan Kurulum", "Arama kutusuna geçerli bir paket adı yazın (ör. neofetch).")
            return
        if not messagebox.askyesno("Paket Kurulumu", f"'{pkg}' paketi doğrudan kurulsun mu?"):
            return
        qpkg = shlex.quote(pkg)
        cmd = f"export DEBIAN_FRONTEND=noninteractive; apt-get update && apt-get install -y {qpkg}"
        self._run_root_stream(cmd, f"Paket Kuruluyor: {pkg}", lambda c: self._pkg_done(pkg, "kuruldu", c))

    def remove_selected(self):
        pkg = self._selected_pkg()
        if not pkg:
            messagebox.showinfo("Paket Kaldır", "Lütfen listeden kaldırılacak paketi seçin.")
            return
        if not messagebox.askyesno("Paket Kaldırma", f"'{pkg}' paketi sistemden kaldırılsın mı?"):
            return
        qpkg = shlex.quote(pkg)
        cmd = f"export DEBIAN_FRONTEND=noninteractive; apt-get remove -y {qpkg} && apt-get autoremove -y"
        self._run_root_stream(cmd, f"Paket Kaldırılıyor: {pkg}", lambda c: self._pkg_done(pkg, "kaldırıldı", c))

    def info_selected(self):
        pkg = self._selected_pkg()
        if not pkg:
            messagebox.showinfo("Paket Bilgisi", "Lütfen listeden bir paket seçin.")
            return
        r = subprocess.run(["apt-cache", "show", pkg], capture_output=True, text=True, timeout=10)
        self.append_log(f"\n=== Paket Bilgisi: {pkg} ===\n" + (r.stdout[:2500] or r.stderr))

    def _pkg_done(self, pkg, action, code):
        if code == 0:
            subprocess.Popen(["/usr/bin/torlis-notify", "Paket İşlemi Tamamlandı", f"{pkg} başarıyla {action}.", "emblem-default", "normal"])
            messagebox.showinfo("Tamamlandı", f"'{pkg}' başarıyla {action}.")
            if self.search_var.get().strip():
                self.search_packages()
        else:
            messagebox.showerror("Hata", f"'{pkg}' işlemi başarısız oldu (kod {code}). Günlüğü kontrol edin.")

    def repair_repos(self):
        if not messagebox.askyesno("Debian Depolarını Onar",
                                   "/etc/apt/sources.list dosyası resmi Debian 12 (deb.debian.org + security.debian.org) depolarına ayarlanacak. Devam edilsin mi?"):
            return
        cmd = (
            "cat << 'EOF' > /etc/apt/sources.list\n"
            + DEBIAN_SOURCES
            + "EOF\napt-get update"
        )
        def _done(code):
            ok = check_debian_repos()
            self.repo_lbl.configure(
                text="Debian Resmi Depo: Bağlı" if ok else "Debian Depo: Eksik!",
                fg="#34d399" if ok else "#f87171"
            )
            if code == 0:
                messagebox.showinfo("Tamamlandı", "Resmi Debian 12 (debian.org) depoları başarıyla doğrulandı ve yenilendi.")
        self._run_root_stream(cmd, "Debian Resmi Depoları Onarılıyor", _done)

    def check_updates_now(self):
        self._run_root_stream("apt-get update && apt list --upgradable", "Debian Güncellemeleri Denetleniyor",
                              lambda _c: self._initial_check())

    def update_system_now(self):
        if not messagebox.askyesno(
            "Sistemi Güncelle (Debian Resmi)",
            "Debian resmi depolarından (deb.debian.org / security.debian.org) tüm sistem ve güvenlik güncellemeleri indirip kurulacak.\n\nDevam edilsin mi?"
        ):
            return
        cmd = (
            "export DEBIAN_FRONTEND=noninteractive; "
            "if ! grep -qs 'deb.debian.org/debian' /etc/apt/sources.list; then "
            "cat << 'EOF' > /etc/apt/sources.list\n" + DEBIAN_SOURCES + "EOF\n"
            "fi; "
            "dpkg --configure -a || true; "
            "apt-get update && "
            "apt-get -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold dist-upgrade && "
            "apt-get -y autoremove"
        )
        self._run_root_stream(cmd, "Debian Sistem Güncellemesi Çalışıyor", self._system_update_done)

    def _system_update_done(self, code):
        if code == 0:
            subprocess.Popen(["/usr/bin/torlis-notify", "Sistem Güncellendi",
                              "Debian resmi güncellemeleri başarıyla kuruldu.", "emblem-default", "normal"])
            if messagebox.askyesno("Güncelleme Tamamlandı",
                                   "Sistem Debian resmi depolarıyla başarıyla güncellendi!\n\nDeğişikliklerin tam geçerli olması için bilgisayar yeniden başlatılsın mı?"):
                subprocess.Popen(["systemctl", "reboot"])
        else:
            subprocess.Popen(["/usr/bin/torlis-notify", "Güncelleme Hatası",
                              "Sistem güncellemesi tamamlanamadı.", "dialog-error", "critical"])
            messagebox.showerror("Güncelleme Başarısız", f"Güncelleme hata kodu ile durdu ({code}). Ayrıntılar günlük ekranında.")


if __name__ == "__main__":
    TorlisUpdater().mainloop()
TORLIS_UPDATER
chmod +x /usr/bin/torlis-updater

# 16. MELES BROWSER 4.0 (sekmeli, reklam engelleyici, Tor modu, gizli pencere)
cat << 'MELES_BROWSER' > /usr/bin/meles-browser
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
MELES Browser 4.0 - Torlis OS gizlilik odaklı tarayıcısı
"""
import json
import os
import socket
import subprocess
import sys
import time
from html import escape
from urllib.parse import quote_plus

APP_NAME = "MELES Browser"
APP_VERSION = "4.0"

CONFIG_DIR = os.path.expanduser("~/.config/meles-browser")
DATA_DIR = os.path.expanduser("~/.local/share/meles-browser")
BOOKMARKS_FILE = os.path.join(CONFIG_DIR, "bookmarks.json")
SETTINGS_FILE = os.path.join(CONFIG_DIR, "settings.json")
USER_BLOCKLIST = os.path.join(CONFIG_DIR, "blocklist.txt")
SYSTEM_BLOCKLIST = "/etc/meles-browser/blocklist.txt"
TOR_HOST, TOR_PORT = "127.0.0.1", 9050

CHROME_UA = ("Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
             "(KHTML, like Gecko) Chrome/87.0.4280.144 Safari/537.36")

SEARCH_ENGINES = {
    "DuckDuckGo": ("https://duckduckgo.com/", "q"),
    "Startpage": ("https://www.startpage.com/do/search", "query"),
    "Brave Search": ("https://search.brave.com/search", "q"),
    "Google": ("https://www.google.com/search", "q"),
    "Yandex": ("https://yandex.com.tr/search/", "text"),
}

DEFAULT_SETTINGS = {
    "engine": "DuckDuckGo",
    "block_trackers": True,
    "https_only": True,
    "dnt": True,
    "persistent_cookies": False,
}

BUILTIN_BLOCKLIST = """
doubleclick.net googlesyndication.com googleadservices.com google-analytics.com
googletagmanager.com googletagservices.com adservice.google.com pagead2.googlesyndication.com
facebook.net connect.facebook.net pixel.facebook.com scorecardresearch.com
taboola.com outbrain.com criteo.com criteo.net hotjar.com static.hotjar.com
ads-twitter.com analytics.twitter.com amazon-adsystem.com adnxs.com rubiconproject.com
pubmatic.com openx.net quantserve.com mathtag.com bluekai.com demdex.net
krxd.net casalemedia.com adsrvr.org moatads.com advertising.com 2mdn.net
mc.yandex.ru an.yandex.ru analytics.yahoo.com ads.yahoo.com bat.bing.com
clarity.ms mixpanel.com segment.io segment.com fullstory.com mouseflow.com
luckyorange.com crazyegg.com chartbeat.com chartbeat.net newrelic.com nr-data.net
branch.io app-measurement.com adjust.com appsflyer.com onesignal.com
tiktok.com.analytics ads.tiktok.com analytics.tiktok.com snap.licdn.com
px.ads.linkedin.com ads.linkedin.com smartadserver.com adform.net
""".split()


def ensure_dirs():
    for d in (CONFIG_DIR, DATA_DIR, os.path.join(DATA_DIR, "storage"), os.path.join(DATA_DIR, "cache")):
        os.makedirs(d, exist_ok=True)


def load_json(path, default):
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default


def save_json(path, data):
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(data, f, ensure_ascii=False, indent=2)
    except Exception as exc:
        print("Kaydedilemedi:", path, exc, file=sys.stderr)


def load_blocklist():
    domains = set(BUILTIN_BLOCKLIST)
    for path in (SYSTEM_BLOCKLIST, USER_BLOCKLIST):
        try:
            with open(path, "r", encoding="utf-8") as f:
                for line in f:
                    line = line.split("#", 1)[0].strip()
                    if not line:
                        continue
                    parts = line.split()
                    domains.add(parts[-1].lower())
        except OSError:
            pass
    return domains


def tor_running():
    try:
        with socket.create_connection((TOR_HOST, TOR_PORT), timeout=1):
            return True
    except OSError:
        return False


def is_local_host(host):
    if not host or "." not in host:
        return True
    if host in ("localhost",) or host.endswith((".local", ".lan", ".home", ".internal", ".localhost")):
        return True
    if host.startswith(("127.", "10.", "192.168.", "169.254.")):
        return True
    if host.startswith("172."):
        try:
            return 16 <= int(host.split(".")[1]) <= 31
        except (ValueError, IndexError):
            return False
    return False


def build_chromium_flags(tor, safe, is_root):
    flags = []
    if safe:
        flags.append("--disable-gpu")
    else:
        flags += ["--enable-gpu-rasterization", "--ignore-gpu-blocklist", "--enable-zero-copy"]
    if tor:
        flags += [
            "--proxy-server=socks5://%s:%d" % (TOR_HOST, TOR_PORT),
            "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1",
            "--force-webrtc-ip-handling-policy=disable_non_proxied_udp",
        ]
    if is_root:
        flags.append("--no-sandbox")
    return flags


_args = sys.argv[1:]
TOR_MODE = "--tor" in _args
PRIVATE_START = "--private" in _args
SAFE_GRAPHICS = "--safe-graphics" in _args
START_URLS = [a for a in _args if not a.startswith("--")]

_existing_flags = os.environ.get("QTWEBENGINE_CHROMIUM_FLAGS", "")
os.environ["QTWEBENGINE_CHROMIUM_FLAGS"] = (
    _existing_flags + " " + " ".join(build_chromium_flags(TOR_MODE, SAFE_GRAPHICS, os.geteuid() == 0))
).strip()

from PyQt5.QtCore import Qt, QUrl, QTimer, QCoreApplication, QStandardPaths
from PyQt5.QtGui import QColor, QDesktopServices, QIcon, QKeySequence, QPalette
from PyQt5.QtWebEngineCore import QWebEngineUrlRequestInterceptor
from PyQt5.QtWebEngineWidgets import (QWebEnginePage, QWebEngineProfile, QWebEngineSettings,
                                      QWebEngineView)
from PyQt5.QtWidgets import (QAction, QActionGroup, QApplication, QFileDialog, QHBoxLayout,
                             QInputDialog, QLabel, QLineEdit, QMainWindow, QMenu, QMessageBox,
                             QProgressBar, QPushButton, QStyleFactory, QTabWidget, QToolButton,
                             QVBoxLayout, QWidget)


class MelesInterceptor(QWebEngineUrlRequestInterceptor):
    """Reklam/izleyici engelleme, HTTPS yükseltme ve gizlilik başlıkları."""

    def __init__(self, settings, blocklist, parent=None):
        super().__init__(parent)
        self.settings = settings
        self.blocklist = blocklist
        self.blocked = 0

    def is_blocked(self, host):
        parts = host.split(".")
        for i in range(len(parts) - 1):
            if ".".join(parts[i:]) in self.blocklist:
                return True
        return False

    def interceptRequest(self, info):
        try:
            url = info.requestUrl()
            host = url.host().lower()
            if self.settings.get("block_trackers", True) and self.is_blocked(host):
                info.block(True)
                self.blocked += 1
                return
            if self.settings.get("dnt", True):
                info.setHttpHeader(b"DNT", b"1")
                info.setHttpHeader(b"Sec-GPC", b"1")
            if (self.settings.get("https_only", True) and url.scheme() == "http"
                    and not is_local_host(host)):
                secure = QUrl(url)
                secure.setScheme("https")
                info.redirect(secure)
        except Exception:
            pass


class MelesPage(QWebEnginePage):
    def __init__(self, profile, window):
        super().__init__(profile, window)
        self.window_ref = window
        self.featurePermissionRequested.connect(self.on_permission)
        self.fullScreenRequested.connect(self.on_fullscreen)

    def javaScriptConsoleMessage(self, level, message, line, source):
        pass

    def on_permission(self, origin, feature):
        media = (QWebEnginePage.MediaAudioCapture, QWebEnginePage.MediaVideoCapture,
                 QWebEnginePage.MediaAudioVideoCapture)
        if feature in media:
            cevap = QMessageBox.question(
                self.window_ref, "İzin İsteği",
                "%s kamera/mikrofon erişimi istiyor.\nİzin verilsin mi?" % origin.host())
            policy = (QWebEnginePage.PermissionGrantedByUser if cevap == QMessageBox.Yes
                      else QWebEnginePage.PermissionDeniedByUser)
        else:
            policy = QWebEnginePage.PermissionDeniedByUser
        self.setFeaturePermission(origin, feature, policy)

    def on_fullscreen(self, request):
        request.accept()
        if request.toggleOn():
            self.window_ref.showFullScreen()
        else:
            self.window_ref.showNormal()


class MelesView(QWebEngineView):
    def __init__(self, window, profile):
        super().__init__()
        self.main = window
        self.setPage(MelesPage(profile, window))

    def createWindow(self, wtype):
        if wtype in (QWebEnginePage.WebBrowserTab, QWebEnginePage.WebBrowserBackgroundTab,
                     QWebEnginePage.WebDialog, QWebEnginePage.WebBrowserWindow):
            return self.main.add_tab(None, background=(wtype == QWebEnginePage.WebBrowserBackgroundTab))
        return super().createWindow(wtype)


def start_page_html(engine, tor, private, tracker_on):
    base, param = SEARCH_ENGINES.get(engine, SEARCH_ENGINES["DuckDuckGo"])
    durum = []
    if tor:
        durum.append("🧅 Tor modu aktif")
    if private:
        durum.append("🕶️ Gizli pencere")
    durum.append("🛡️ İzleyici engelleme: " + ("açık" if tracker_on else "kapalı"))
    html = """<!DOCTYPE html><html><head><meta charset="utf-8"><title>MELES Başlangıç</title>
<style>
body{margin:0;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;
background:linear-gradient(160deg,#0b1220,#16233f);font-family:'DejaVu Sans',Arial,sans-serif;color:#e2e8f0}
h1{font-size:44px;margin:0 0 6px;color:#38bdf8;letter-spacing:6px}
p.alt{margin:0 0 28px;color:#94a3b8}
form{width:min(640px,88vw)}
input{width:100%;box-sizing:border-box;padding:15px 20px;font-size:17px;border-radius:30px;
border:2px solid #1e40af;background:#0f172a;color:#fff;outline:none}
input:focus{border-color:#38bdf8}
.durum{margin-top:18px;color:#64748b;font-size:13px}
.linkler{margin-top:30px;display:flex;gap:14px;flex-wrap:wrap;justify-content:center}
.linkler a{padding:10px 18px;border-radius:12px;background:#1e293b;color:#e2e8f0;text-decoration:none;font-size:14px}
.linkler a:hover{background:#2563eb}
</style></head><body>
<h1>MELES</h1><p class="alt">Torlis OS gizlilik tarayıcısı &middot; @@APP@@ &middot; @@VER@@</p>
<form action="@@BASE@@" method="get"><input name="@@PARAM@@" placeholder="Ara veya adres yaz..." autofocus autocomplete="off"></form>
<div class="durum">@@DURUM@@</div>
<div class="linkler">
<a href="https://discord.gg/E7Sa4aeZ4">Torlis Discord</a>
<a href="https://github.com/ODE-CEO/Meles-Os">GitHub</a>
<a href="https://duckduckgo.com">DuckDuckGo</a>
<a href="https://check.torproject.org">Tor Kontrolü</a>
</div></body></html>"""
    return (html.replace("@@APP@@", escape(APP_NAME)).replace("@@VER@@", escape(APP_VERSION))
            .replace("@@BASE@@", escape(base)).replace("@@PARAM@@", escape(param))
            .replace("@@DURUM@@", escape("  ·  ".join(durum))))


class BrowserApp:
    def __init__(self, app):
        ensure_dirs()
        self.app = app
        self.settings = dict(DEFAULT_SETTINGS)
        self.settings.update(load_json(SETTINGS_FILE, {}))
        self.bookmarks = load_json(BOOKMARKS_FILE, [])
        self.blocklist = load_blocklist()
        self.history = []
        self.downloads = []
        self.windows = []
        self.interceptor = MelesInterceptor(self.settings, self.blocklist)
        self.profile = self.make_profile(private=False)
        self.private_profile = None
        self.private_interceptor = None

    def make_profile(self, private):
        if private:
            profile = QWebEngineProfile(self.app)
            interceptor = MelesInterceptor(self.settings, self.blocklist)
            self.private_interceptor = interceptor
        else:
            profile = QWebEngineProfile("meles", self.app)
            profile.setPersistentStoragePath(os.path.join(DATA_DIR, "storage"))
            profile.setCachePath(os.path.join(DATA_DIR, "cache"))
            profile.setPersistentCookiesPolicy(
                QWebEngineProfile.AllowPersistentCookies if self.settings.get("persistent_cookies")
                else QWebEngineProfile.NoPersistentCookies)
            interceptor = self.interceptor
        profile.setHttpUserAgent(CHROME_UA)
        profile.setUrlRequestInterceptor(interceptor)
        profile.downloadRequested.connect(self.on_download)
        s = profile.settings()
        s.setAttribute(QWebEngineSettings.PluginsEnabled, False)
        s.setAttribute(QWebEngineSettings.FullScreenSupportEnabled, True)
        s.setAttribute(QWebEngineSettings.WebRTCPublicInterfacesOnly, True)
        s.setAttribute(QWebEngineSettings.JavascriptCanOpenWindows, True)
        s.setAttribute(QWebEngineSettings.LocalStorageEnabled, True)
        s.setAttribute(QWebEngineSettings.AutoLoadIconsForPage, True)
        s.setAttribute(QWebEngineSettings.ErrorPageEnabled, True)
        s.setAttribute(QWebEngineSettings.PdfViewerEnabled, True)
        return profile

    def get_private_profile(self):
        if self.private_profile is None:
            self.private_profile = self.make_profile(private=True)
        return self.private_profile

    def save_settings(self):
        save_json(SETTINGS_FILE, {k: self.settings[k] for k in DEFAULT_SETTINGS})

    def save_bookmarks(self):
        save_json(BOOKMARKS_FILE, self.bookmarks)

    def active_window(self):
        w = QApplication.activeWindow()
        return w if w in self.windows else (self.windows[-1] if self.windows else None)

    def blocked_total(self):
        total = self.interceptor.blocked
        if self.private_interceptor is not None:
            total += self.private_interceptor.blocked
        return total

    def new_window(self, private=False, url=None):
        win = MainWindow(self, private=private)
        self.windows.append(win)
        win.show()
        win.add_tab(url, start=url is None)
        return win

    def on_download(self, item):
        win = self.active_window()
        name = item.downloadFileName() or "indirilen-dosya"
        hedef_dizin = QStandardPaths.writableLocation(QStandardPaths.DownloadLocation) or os.path.expanduser("~")
        os.makedirs(hedef_dizin, exist_ok=True)
        path, _ = QFileDialog.getSaveFileName(win, "İndirmeyi Kaydet", os.path.join(hedef_dizin, name))
        if not path:
            item.cancel()
            return
        item.setDownloadDirectory(os.path.dirname(path))
        item.setDownloadFileName(os.path.basename(path))
        item.accept()
        self.downloads.append(item)

        def progress(received, total, n=os.path.basename(path)):
            w = self.active_window()
            if w is not None and total > 0:
                w.statusBar().showMessage("İndiriliyor: %s  %%%d" % (n, int(received * 100 / total)), 2000)

        def finished(i=item, n=os.path.basename(path)):
            w = self.active_window()
            if w is not None:
                w.statusBar().showMessage("İndirme tamamlandı: " + n, 8000)
            try:
                subprocess.Popen(["notify-send", "-i", "emblem-downloads", "MELES İndirme", n + " indirildi"])
            except OSError:
                pass

        item.downloadProgress.connect(progress)
        item.finished.connect(finished)

    def restart(self, extra_args):
        os.execv(sys.executable, [sys.executable, os.path.abspath(sys.argv[0])] + extra_args)


class MainWindow(QMainWindow):
    def __init__(self, browser, private=False):
        super().__init__()
        self.browser = browser
        self.private = private
        self.profile = browser.get_private_profile() if private else browser.profile
        self._devtools = []
        self.setWindowTitle(APP_NAME + (" - Gizli" if private else ""))
        self.resize(1280, 820)
        icon_path = "/usr/share/pixmaps/torlis-logo.png"
        if os.path.exists(icon_path):
            self.setWindowIcon(QIcon(icon_path))

        self.tabs = QTabWidget()
        self.tabs.setDocumentMode(True)
        self.tabs.setTabsClosable(True)
        self.tabs.setMovable(True)
        self.tabs.tabCloseRequested.connect(self.close_tab)
        self.tabs.currentChanged.connect(self.on_tab_changed)

        yeni_sekme = QToolButton()
        yeni_sekme.setText("＋")
        yeni_sekme.setToolTip("Yeni sekme (Ctrl+T)")
        yeni_sekme.clicked.connect(lambda: self.add_tab(None, start=True))
        self.tabs.setCornerWidget(yeni_sekme, Qt.TopRightCorner)

        self.progress = QProgressBar()
        self.progress.setMaximumHeight(3)
        self.progress.setTextVisible(False)
        self.progress.setRange(0, 100)
        self.progress.hide()

        self.find_bar = self.build_find_bar()
        self.find_bar.hide()

        central = QWidget()
        layout = QVBoxLayout(central)
        layout.setContentsMargins(0, 0, 0, 0)
        layout.setSpacing(0)
        layout.addWidget(self.build_toolbar_widget())
        layout.addWidget(self.progress)
        layout.addWidget(self.tabs, 1)
        layout.addWidget(self.find_bar)
        self.setCentralWidget(central)

        self.build_menus()

        self.mode_label = QLabel()
        self.block_label = QLabel()
        self.statusBar().addPermanentWidget(self.mode_label)
        self.statusBar().addPermanentWidget(self.block_label)
        self.update_mode_label()
        timer = QTimer(self)
        timer.timeout.connect(self.update_block_label)
        timer.start(1500)

    def build_toolbar_widget(self):
        w = QWidget()
        h = QHBoxLayout(w)
        h.setContentsMargins(6, 4, 6, 4)
        h.setSpacing(4)

        def btn(text, tip, slot):
            b = QToolButton()
            b.setText(text)
            b.setToolTip(tip)
            b.clicked.connect(slot)
            return b

        h.addWidget(btn("◄", "Geri (Alt+←)", lambda: self.current_view() and self.current_view().back()))
        h.addWidget(btn("►", "İleri (Alt+→)", lambda: self.current_view() and self.current_view().forward()))
        h.addWidget(btn("↻", "Yenile (F5)", lambda: self.current_view() and self.current_view().reload()))
        h.addWidget(btn("⌂", "Başlangıç sayfası", lambda: self.navigate("meles://start")))

        self.lock_label = QLabel("🔒")
        self.lock_label.setToolTip("Bağlantı güvenliği")
        h.addWidget(self.lock_label)

        self.url_bar = QLineEdit()
        self.url_bar.setPlaceholderText("Ara veya adres yaz...")
        self.url_bar.setClearButtonEnabled(True)
        self.url_bar.returnPressed.connect(lambda: self.navigate(self.url_bar.text()))
        h.addWidget(self.url_bar, 1)

        self.star_btn = btn("☆", "Yer imi ekle/kaldır (Ctrl+D)", self.toggle_bookmark)
        h.addWidget(self.star_btn)
        return w

    def build_find_bar(self):
        w = QWidget()
        h = QHBoxLayout(w)
        h.setContentsMargins(6, 3, 6, 3)
        h.addWidget(QLabel("Sayfada ara:"))
        self.find_edit = QLineEdit()
        self.find_edit.textChanged.connect(lambda t: self.find_text(t))
        self.find_edit.returnPressed.connect(lambda: self.find_text(self.find_edit.text()))
        h.addWidget(self.find_edit, 1)
        onceki = QPushButton("▲")
        onceki.clicked.connect(lambda: self.find_text(self.find_edit.text(), backward=True))
        sonraki = QPushButton("▼")
        sonraki.clicked.connect(lambda: self.find_text(self.find_edit.text()))
        kapat = QPushButton("✕")
        kapat.clicked.connect(self.close_find)
        for b in (onceki, sonraki, kapat):
            b.setMaximumWidth(36)
            h.addWidget(b)
        return w

    def act(self, menu, text, slot, shortcut=None, checkable=False, checked=False):
        a = QAction(text, self)
        if shortcut:
            a.setShortcut(QKeySequence(shortcut))
        if checkable:
            a.setCheckable(True)
            a.setChecked(checked)
            a.toggled.connect(slot)
        else:
            a.triggered.connect(lambda _=False: slot())
        menu.addAction(a)
        return a

    def build_menus(self):
        bar = self.menuBar()
        b = self.browser

        m_file = bar.addMenu("&Dosya")
        self.act(m_file, "Yeni sekme", lambda: self.add_tab(None, start=True), "Ctrl+T")
        self.act(m_file, "Yeni pencere", lambda: b.new_window(), "Ctrl+N")
        self.act(m_file, "Yeni gizli pencere", lambda: b.new_window(private=True), "Ctrl+Shift+N")
        m_file.addSeparator()
        self.act(m_file, "Sayfayı PDF olarak kaydet", self.save_pdf, "Ctrl+P")
        self.act(m_file, "İndirilenler klasörünü aç", self.open_downloads)
        m_file.addSeparator()
        self.act(m_file, "Sekmeyi kapat", lambda: self.close_tab(self.tabs.currentIndex()), "Ctrl+W")
        self.act(m_file, "Çıkış", QApplication.quit, "Ctrl+Q")

        m_edit = bar.addMenu("D&üzen")
        self.act(m_edit, "Adres çubuğuna odaklan", self.focus_url, "Ctrl+L")
        self.act(m_edit, "Sayfada ara", self.show_find, "Ctrl+F")

        m_view = bar.addMenu("&Görünüm")
        self.act(m_view, "Yakınlaştır", lambda: self.zoom(0.1), "Ctrl++")
        self.act(m_view, "Uzaklaştır", lambda: self.zoom(-0.1), "Ctrl+-")
        self.act(m_view, "Yakınlaştırmayı sıfırla", lambda: self.zoom(0), "Ctrl+0")
        m_view.addSeparator()
        self.act(m_view, "Tam ekran", self.toggle_fullscreen, "F11")
        self.act(m_view, "Sayfa kaynağı", self.view_source, "Ctrl+U")
        self.act(m_view, "Geliştirici araçları", self.open_devtools, "F12")
        self.act(m_view, "Sonraki sekme", lambda: self.cycle_tab(1), "Ctrl+Tab")
        self.act(m_view, "Önceki sekme", lambda: self.cycle_tab(-1), "Ctrl+Shift+Tab")
        self.act(m_view, "Yenile", lambda: self.current_view() and self.current_view().reload(), "F5")

        self.m_bookmarks = bar.addMenu("&Yer İmleri")
        self.m_bookmarks.aboutToShow.connect(self.rebuild_bookmarks_menu)

        self.m_history = bar.addMenu("Ge&çmiş")
        self.m_history.aboutToShow.connect(self.rebuild_history_menu)

        m_tools = bar.addMenu("&Gizlilik && Araçlar")
        s = b.settings
        self.act(m_tools, "Reklam / izleyici engelleyici", lambda v: self.set_setting("block_trackers", v),
                 checkable=True, checked=s["block_trackers"])
        self.act(m_tools, "Yalnızca HTTPS (http'yi otomatik yükselt)", lambda v: self.set_setting("https_only", v),
                 checkable=True, checked=s["https_only"])
        self.act(m_tools, "İzleme yapma isteği gönder (DNT / GPC)", lambda v: self.set_setting("dnt", v),
                 checkable=True, checked=s["dnt"])
        self.act(m_tools, "Çerezleri kalıcı tut (yeniden başlatınca geçerli)",
                 lambda v: self.set_setting("persistent_cookies", v),
                 checkable=True, checked=s["persistent_cookies"])
        m_tools.addSeparator()
        m_engine = m_tools.addMenu("Arama motoru")
        group = QActionGroup(self)
        for name in SEARCH_ENGINES:
            a = QAction(name, self, checkable=True)
            a.setChecked(name == s["engine"])
            a.triggered.connect(lambda _=False, n=name: self.set_setting("engine", n))
            group.addAction(a)
            m_engine.addAction(a)
        m_tools.addSeparator()
        tor_text = "Tor modundan çık (yeniden başlatır)" if TOR_MODE else "Tor ile yeniden başlat"
        self.act(m_tools, tor_text, self.toggle_tor)
        self.act(m_tools, "Gezinme verilerini temizle", self.clear_data, "Ctrl+Shift+Del")
        self.act(m_tools, "Özel engel listesini düzenle (blocklist.txt)", self.open_blocklist)

        m_help = bar.addMenu("&Yardım")
        self.act(m_help, "MELES Browser hakkında", self.about)

    def current_view(self):
        return self.tabs.currentWidget()

    def add_tab(self, url, background=False, start=False):
        view = MelesView(self, self.profile)
        index = self.tabs.addTab(view, "Yeni sekme")
        view.titleChanged.connect(lambda t, v=view: self.on_title(v, t))
        view.urlChanged.connect(lambda u, v=view: self.on_url(v, u))
        view.iconChanged.connect(lambda ic, v=view: self.on_icon(v, ic))
        view.loadProgress.connect(lambda p, v=view: self.on_progress(v, p))
        view.loadFinished.connect(lambda ok, v=view: self.on_loaded(v, ok))
        if not background:
            self.tabs.setCurrentIndex(index)
        if start:
            self.load_start(view)
            if not background:
                self.url_bar.setFocus()
        elif url:
            view.setUrl(self.to_url(url) if isinstance(url, str) else url)
        return view

    def close_tab(self, index):
        if index < 0:
            return
        widget = self.tabs.widget(index)
        if self.tabs.count() <= 1:
            self.close()
            return
        self.tabs.removeTab(index)
        if widget is not None:
            page = widget.page()
            widget.deleteLater()
            page.deleteLater()

    def cycle_tab(self, step):
        if self.tabs.count():
            self.tabs.setCurrentIndex((self.tabs.currentIndex() + step) % self.tabs.count())

    def load_start(self, view):
        s = self.browser.settings
        view.setHtml(start_page_html(s["engine"], TOR_MODE, self.private, s["block_trackers"]),
                     QUrl("meles://start"))

    def on_tab_changed(self, _):
        view = self.current_view()
        if view is None:
            return
        self.update_url_bar(view.url())
        self.setWindowTitle((view.title() or APP_NAME) + " - " + APP_NAME)

    def on_title(self, view, title):
        i = self.tabs.indexOf(view)
        if i >= 0:
            self.tabs.setTabText(i, (title[:24] + "…") if len(title) > 25 else (title or "Yeni sekme"))
            self.tabs.setTabToolTip(i, title)
        if view is self.current_view():
            self.setWindowTitle((title or APP_NAME) + " - " + APP_NAME)

    def on_url(self, view, url):
        if view is self.current_view():
            self.update_url_bar(url)

    def on_icon(self, view, icon):
        i = self.tabs.indexOf(view)
        if i >= 0:
            self.tabs.setTabIcon(i, icon)

    def on_progress(self, view, p):
        if view is self.current_view():
            return
        if p >= 100:
            self.progress.hide()
        else:
            self.progress.setValue(p)
            self.progress.show()

    def on_loaded(self, view, ok):
        url = view.url().toString()
        if view is self.current_view():
            self.progress.hide()
        if ok and not self.private and url and not url.startswith(("meles://", "about:", "data:")):
            hist = self.browser.history
            if not hist or hist[-1][1] != url:
                hist.append((view.title() or url, url, time.time()))
                del hist[:-500]

    def update_url_bar(self, url):
        text = url.toString()
        if text.startswith(("meles://", "about:blank")):
            text = ""
        self.url_bar.setText(text)
        self.url_bar.setCursorPosition(0)
        scheme = url.scheme()
        if scheme == "https":
            self.lock_label.setText("🔒")
            self.lock_label.setToolTip("Şifreli bağlantı (HTTPS)")
        elif scheme in ("http",):
            self.lock_label.setText("⚠️")
            self.lock_label.setToolTip("Şifrelenmemiş bağlantı (HTTP)")
        else:
            self.lock_label.setText("🛡️")
            self.lock_label.setToolTip("Yerel / dahili sayfa")
        self.star_btn.setText("★" if self.find_bookmark(url.toString()) is not None else "☆")

    def to_url(self, text):
        text = text.strip()
        if not text:
            return QUrl("meles://start")
        lower = text.lower()
        if lower.startswith(("http://", "https://", "file://", "view-source:", "about:", "meles://", "data:")):
            return QUrl(text)
        if " " not in text and ("." in text or lower.startswith("localhost")) and not text.endswith("."):
            return QUrl.fromUserInput(text)
        base, param = SEARCH_ENGINES.get(self.browser.settings["engine"], SEARCH_ENGINES["DuckDuckGo"])
        return QUrl("%s?%s=%s" % (base, param, quote_plus(text)))

    def navigate(self, text):
        view = self.current_view()
        if view is None:
            view = self.add_tab(None)
        url = self.to_url(text)
        if url.scheme() == "meles":
            self.load_start(view)
        else:
            view.setUrl(url)
        view.setFocus()

    def focus_url(self):
        self.url_bar.setFocus()
        self.url_bar.selectAll()

    def show_find(self):
        self.find_bar.show()
        self.find_edit.setFocus()
        self.find_edit.selectAll()

    def close_find(self):
        self.find_bar.hide()
        view = self.current_view()
        if view is not None:
            view.findText("")

    def find_text(self, text, backward=False):
        view = self.current_view()
        if view is None:
            return
        flags = QWebEnginePage.FindFlags()
        if backward:
            flags |= QWebEnginePage.FindBackward
        view.findText(text, flags)

    def keyPressEvent(self, event):
        if event.key() == Qt.Key_Escape and self.find_bar.isVisible():
            self.close_find()
            return
        super().keyPressEvent(event)

    def zoom(self, delta):
        view = self.current_view()
        if view is None:
            return
        if delta == 0:
            view.setZoomFactor(1.0)
        else:
            view.setZoomFactor(max(0.25, min(5.0, view.zoomFactor() + delta)))
        self.statusBar().showMessage("Yakınlaştırma: %%%d" % int(view.zoomFactor() * 100), 2000)

    def toggle_fullscreen(self):
        if self.isFullScreen():
            self.showNormal()
        else:
            self.showFullScreen()

    def view_source(self):
        view = self.current_view()
        if view is not None and view.url().scheme() in ("http", "https"):
            self.add_tab("view-source:" + view.url().toString())

    def open_devtools(self):
        view = self.current_view()
        if view is None:
            return
        dev = QWebEngineView()
        dev.setWindowTitle("MELES Geliştirici Araçları")
        dev.resize(1000, 620)
        view.page().setDevToolsPage(dev.page())
        dev.show()
        self._devtools.append(dev)

    def save_pdf(self):
        view = self.current_view()
        if view is None:
            return
        varsayilan = os.path.join(os.path.expanduser("~"), (view.title() or "sayfa")[:40].replace("/", "-") + ".pdf")
        path, _ = QFileDialog.getSaveFileName(self, "PDF olarak kaydet", varsayilan, "PDF (*.pdf)")
        if path:
            view.page().printToPdf(path)
            self.statusBar().showMessage("PDF kaydediliyor: " + path, 5000)

    def open_downloads(self):
        d = QStandardPaths.writableLocation(QStandardPaths.DownloadLocation) or os.path.expanduser("~")
        QDesktopServices.openUrl(QUrl.fromLocalFile(d))

    def open_blocklist(self):
        os.makedirs(CONFIG_DIR, exist_ok=True)
        if not os.path.exists(USER_BLOCKLIST):
            with open(USER_BLOCKLIST, "w", encoding="utf-8") as f:
                f.write("# Her satıra bir alan adı yazın (ör. reklam-sitesi.com)\n"
                        "# Değişiklikler tarayıcı yeniden başlatılınca geçerli olur.\n")
        QDesktopServices.openUrl(QUrl.fromLocalFile(USER_BLOCKLIST))

    def about(self):
        QMessageBox.information(
            self, "MELES Browser hakkında",
            "%s %s\n\nTorlis OS için gizlilik odaklı tarayıcı.\n"
            "Engellenen izleyici isteği: %d\nMod: %s" % (
                APP_NAME, APP_VERSION, self.browser.blocked_total(),
                "Tor" if TOR_MODE else ("Gizli" if self.private else "Normal")))

    def set_setting(self, key, value):
        self.browser.settings[key] = value
        self.browser.save_settings()
        if key == "persistent_cookies":
            QMessageBox.information(self, "MELES", "Bu ayar tarayıcı yeniden başlatılınca geçerli olur.")
        elif key == "engine":
            self.statusBar().showMessage("Arama motoru: " + str(value), 3000)

    def update_mode_label(self):
        parts = []
        if TOR_MODE:
            parts.append("🧅 TOR")
        if self.private:
            parts.append("🕶️ GİZLİ")
        self.mode_label.setText("  ".join(parts))

    def update_block_label(self):
        self.block_label.setText("🛡️ %d engellendi" % self.browser.blocked_total())

    def toggle_tor(self):
        if TOR_MODE:
            self.browser.restart([])
            return
        if not tor_running():
            cevap = QMessageBox.question(
                self, "Tor servisi kapalı",
                "Tor servisi çalışmıyor. Başlatılsın mı? (yönetici parolası istenebilir)")
            if cevap != QMessageBox.Yes:
                return
            try:
                subprocess.run(["pkexec", "systemctl", "start", "tor@default"], timeout=60)
            except (OSError, subprocess.SubprocessError):
                pass
            for _ in range(20):
                if tor_running():
                    break
                time.sleep(1)
            if not tor_running():
                QMessageBox.warning(self, "Tor", "Tor başlatılamadı. Terminalde şunu deneyin:\n"
                                    "sudo systemctl start tor@default")
                return
        self.browser.restart(["--tor"])

    def clear_data(self):
        cevap = QMessageBox.question(
            self, "Verileri temizle",
            "Önbellek, çerezler ve geçmiş silinsin mi?")
        if cevap != QMessageBox.Yes:
            return
        profiles = [self.browser.profile]
        if self.browser.private_profile is not None:
            profiles.append(self.browser.private_profile)
        for p in profiles:
            p.clearHttpCache()
            p.cookieStore().deleteAllCookies()
            p.clearAllVisitedLinks()
        self.browser.history.clear()
        self.statusBar().showMessage("Gezinme verileri temizlendi.", 5000)

    def find_bookmark(self, url):
        for i, bm in enumerate(self.browser.bookmarks):
            if bm.get("url") == url:
                return i
        return None

    def toggle_bookmark(self):
        view = self.current_view()
        if view is None:
            return
        url = view.url().toString()
        if not url or url.startswith(("meles://", "about:")):
            return
        idx = self.find_bookmark(url)
        if idx is not None:
            del self.browser.bookmarks[idx]
            self.statusBar().showMessage("Yer imi kaldırıldı.", 3000)
        else:
            title, ok = QInputDialog.getText(self, "Yer imi ekle", "Başlık:", text=view.title() or url)
            if not ok:
                return
            self.browser.bookmarks.append({"title": title or url, "url": url})
            self.statusBar().showMessage("Yer imi eklendi.", 3000)
        self.browser.save_bookmarks()
        self.update_url_bar(view.url())

    def rebuild_bookmarks_menu(self):
        m = self.m_bookmarks
        m.clear()
        self.act(m, "Bu sayfayı yer imlerine ekle / kaldır", self.toggle_bookmark, "Ctrl+D")
        m.addSeparator()
        if not self.browser.bookmarks:
            m.addAction("(Yer imi yok)").setEnabled(False)
        for bm in self.browser.bookmarks:
            a = QAction((bm.get("title") or bm.get("url"))[:60], self)
            a.triggered.connect(lambda _=False, u=bm.get("url"): self.add_tab(u))
            m.addAction(a)

    def rebuild_history_menu(self):
        m = self.m_history
        m.clear()
        if self.private:
            m.addAction("(Gizli pencerede geçmiş tutulmaz)").setEnabled(False)
            return
        hist = self.browser.history
        if not hist:
            m.addAction("(Geçmiş boş)").setEnabled(False)
        for title, url, _ts in reversed(hist[-25:]):
            a = QAction(title[:60], self)
            a.triggered.connect(lambda _=False, u=url: self.add_tab(u))
            m.addAction(a)

    def closeEvent(self, event):
        for dev in self._devtools:
            dev.close()
        if self in self.browser.windows:
            self.browser.windows.remove(self)
        super().closeEvent(event)


def apply_dark_theme(app):
    app.setStyle(QStyleFactory.create("Fusion"))
    p = QPalette()
    p.setColor(QPalette.Window, QColor("#0f172a"))
    p.setColor(QPalette.WindowText, QColor("#e2e8f0"))
    p.setColor(QPalette.Base, QColor("#1e293b"))
    p.setColor(QPalette.AlternateBase, QColor("#0f172a"))
    p.setColor(QPalette.ToolTipBase, QColor("#1e293b"))
    p.setColor(QPalette.ToolTipText, QColor("#e2e8f0"))
    p.setColor(QPalette.Text, QColor("#e2e8f0"))
    p.setColor(QPalette.Button, QColor("#1e293b"))
    p.setColor(QPalette.ButtonText, QColor("#e2e8f0"))
    p.setColor(QPalette.BrightText, QColor("#ffffff"))
    p.setColor(QPalette.Highlight, QColor("#2563eb"))
    p.setColor(QPalette.HighlightedText, QColor("#ffffff"))
    p.setColor(QPalette.Link, QColor("#38bdf8"))
    app.setPalette(p)
    app.setStyleSheet(
        "QProgressBar{border:0;background:#0f172a;}"
        "QProgressBar::chunk{background:#38bdf8;}"
        "QToolButton{padding:4px 8px;border-radius:6px;}"
        "QToolButton:hover{background:#2563eb;}"
        "QLineEdit{padding:6px 10px;border-radius:14px;border:1px solid #334155;}"
        "QLineEdit:focus{border:1px solid #38bdf8;}"
        "QTabBar::tab{padding:7px 14px;max-width:220px;}"
        "QTabBar::tab:selected{background:#1e40af;}"
    )


def main():
    QCoreApplication.setAttribute(Qt.AA_ShareOpenGLContexts)
    app = QApplication([sys.argv[0]])
    app.setApplicationName("meles-browser")
    app.setApplicationDisplayName(APP_NAME)
    apply_dark_theme(app)

    if TOR_MODE and not tor_running():
        QMessageBox.warning(None, "Tor", "Tor modu istendi ancak 127.0.0.1:9050 üzerinde Tor çalışmıyor.\n"
                            "Önce: sudo systemctl start tor@default")

    browser = BrowserApp(app)
    if START_URLS:
        for i, u in enumerate(START_URLS):
            if i == 0:
                browser.new_window(private=PRIVATE_START, url=u)
            else:
                browser.windows[-1].add_tab(u)
    else:
        browser.new_window(private=PRIVATE_START)
    sys.exit(app.exec_())


if __name__ == "__main__":
    main()
MELES_BROWSER
chmod +x /usr/bin/meles-browser
# 17. MASAÜSTÜ KISAYOLLARINI (.DESKTOP) OLUŞTURMA
mkdir -p /home/live/Desktop /etc/skel/Desktop

cat << 'DESK_HOSGELDIN' > /home/live/Desktop/torlis-hosgeldin.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Torlis OS Karşılama
Comment=Torlis OS Karşılama Ekranı
Exec=/usr/bin/torlis-hosgeldin
Icon=torlis-logo
Terminal=false
Categories=System;Utility;
DESK_HOSGELDIN

cat << 'DESK_TOOLS' > /home/live/Desktop/torlis-tools.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Torlis Araç Kutusu (MX Tools)
Comment=Sistem Yönetim Araçları Paneli
Exec=/usr/bin/torlis-tools
Icon=preferences-system
Terminal=false
Categories=System;
DESK_TOOLS

cat << 'DESK_PHONE' > /home/live/Desktop/torlis-phone-connect.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Torlis Telefon Bağlantısı
Comment=Wi-Fi ve USB üzerinden telefon aramaları, SMS, bildirim ve dosya aktarımı
Exec=/usr/bin/torlis-phone-connect
Icon=smartphone
Terminal=false
Categories=Network;Utility;
Actions=SMS;

[Desktop Action SMS]
Name=SMS Mesajlarını Aç
Exec=kdeconnect-sms
DESK_PHONE

cat << 'DESK_UPDATER' > /home/live/Desktop/torlis-updater.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Torlis OS Güncelleme Merkezi
Comment=Torlis OS Sürüm Güncelleyici
Exec=/usr/bin/torlis-updater
Icon=system-software-update
Terminal=false
Categories=System;Utility;
DESK_UPDATER

cat << 'DESK_BROWSER' > /home/live/Desktop/meles-browser.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=MELES Browser 4.0
Comment=Gizlilik odaklı web tarayıcısı (Tor, reklam engelleyici)
Exec=/usr/bin/meles-browser %U
Icon=web-browser
Terminal=false
Categories=Network;WebBrowser;
Actions=Private;Tor;

[Desktop Action Private]
Name=Gizli Pencere
Exec=/usr/bin/meles-browser --private

[Desktop Action Tor]
Name=Tor Modu
Exec=/usr/bin/meles-browser --tor
DESK_BROWSER

cat << 'DESK_BOOST' > /home/live/Desktop/torlis-game-boost.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Oyun Modu (FPS Boost)
Comment=CPU/GPU maksimum performans, arka plan yükünü azalt
Exec=/usr/bin/torlis-game-boost on
Icon=applications-games
Terminal=false
Categories=Game;System;
Actions=Off;

[Desktop Action Off]
Name=Oyun Modunu Kapat
Exec=/usr/bin/torlis-game-boost off
DESK_BOOST

cat << 'DESK_CALAMARES' > /home/live/Desktop/calamares.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Torlis OS Diske Kur
Comment=Torlis OS Kurulum Sihirbazı
Exec=/usr/bin/torlis-installer
Icon=torlis-logo
Terminal=false
Categories=System;
DESK_CALAMARES

cat << 'DESK_ADVANCED' > /home/live/Desktop/torlis-advanced-settings.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Gelişmiş Ayarlar
Comment=Performans, DNS, güvenlik, görünüm ve sistem ayarları
Exec=/usr/bin/torlis-advanced-settings
Icon=preferences-system
Terminal=false
Categories=System;Settings;
DESK_ADVANCED

cat << 'DESK_BOOTMGR' > /home/live/Desktop/torlis-boot-manager.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Önyükleme Yöneticisi (UEFI)
Comment=UEFI girişleri ve GRUB ayarları
Exec=/usr/bin/torlis-boot-manager
Icon=drive-harddisk
Terminal=false
Categories=System;Settings;
DESK_BOOTMGR

cat << 'DESK_REPAIR' > /home/live/Desktop/torlis-repair.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Onarım Merkezi
Comment=Sistem onarım ve kurtarma işlemleri
Exec=/usr/bin/torlis-repair
Icon=applications-utilities
Terminal=false
Categories=System;
DESK_REPAIR

cat << 'DESK_DRIVER' > /home/live/Desktop/torlis-driver-manager.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Sürücü Yöneticisi (NVIDIA)
Comment=NVIDIA, AMD ve Intel ekran kartı sürücülerini kur veya güncelle
Exec=/usr/bin/torlis-driver-manager
Icon=video-display
Terminal=false
Categories=System;Settings;
DESK_DRIVER

cp /home/live/Desktop/*.desktop /etc/skel/Desktop/
chmod +x /home/live/Desktop/*.desktop /etc/skel/Desktop/*.desktop
cp /home/live/Desktop/*.desktop /usr/share/applications/

# 18. CALAMARES YAPILANDIRMASI
BRANDING_DIR="/etc/calamares/branding/torlisos"
mkdir -p "$BRANDING_DIR" /etc/calamares/modules

cat << CAL_BRANDING > "$BRANDING_DIR/branding.desc"
---
componentName:  torlisos

welcomeStyleCalamares:   true
welcomeExpandingLogo:    true
windowExpanding:         normal
windowSize:              840px,560px
windowPlacement:         center
sidebar:                 widget
navigation:              widget

strings:
    productName:         Torlis OS
    shortProductName:    Torlis
    version:             "1.3"
    shortVersion:        "1.3"
    versionedName:       $OS_PRETTY
    shortVersionedName:  Torlis OS 1.3
    bootloaderEntryName: Torlis OS
    productUrl:          https://discord.gg/E7Sa4aeZ4
    supportUrl:          https://discord.gg/E7Sa4aeZ4
    knownIssuesUrl:      https://discord.gg/E7Sa4aeZ4
    releaseNotesUrl:     https://discord.gg/E7Sa4aeZ4

images:
    productLogo:         "logo.png"
    productIcon:         "logo.png"
    productWelcome:      "welcome.png"

slideshow:               "show.qml"
slideshowAPI:            2

style:
    sidebarBackground:    "#0f172a"
    sidebarText:          "#e2e8f0"
    sidebarTextSelect:    "#38bdf8"
    sidebarTextHighlight: "#1e40af"
CAL_BRANDING

cat << 'CAL_QSS' > "$BRANDING_DIR/stylesheet.qss"
QWidget {
    background-color: #0b1220;
    color: #e2e8f0;
    font-size: 11pt;
}
QLabel { background: transparent; color: #e2e8f0; }
QPushButton {
    background-color: #2563eb;
    color: #ffffff;
    border: 0px;
    border-radius: 8px;
    padding: 8px 20px;
}
QPushButton:hover { background-color: #3b82f6; }
QPushButton:pressed { background-color: #1d4ed8; }
QPushButton:disabled { background-color: #1e293b; color: #64748b; }
QLineEdit, QTextEdit, QPlainTextEdit, QSpinBox, QComboBox {
    background-color: #111c33;
    color: #e2e8f0;
    border: 1px solid #1e40af;
    border-radius: 6px;
    padding: 5px 8px;
    selection-background-color: #2563eb;
    selection-color: #ffffff;
}
QLineEdit:focus, QComboBox:focus { border: 1px solid #38bdf8; }
QComboBox QAbstractItemView, QAbstractItemView, QListView, QTreeView, QTableView {
    background-color: #111c33;
    color: #e2e8f0;
    border: 1px solid #1e40af;
    selection-background-color: #2563eb;
    selection-color: #ffffff;
    alternate-background-color: #0f1a30;
}
QHeaderView::section {
    background-color: #1e293b;
    color: #e2e8f0;
    border: 0px;
    padding: 5px;
}
QCheckBox, QRadioButton { background: transparent; color: #e2e8f0; spacing: 8px; }
QGroupBox { border: 1px solid #1e40af; border-radius: 8px; margin-top: 10px; padding-top: 8px; }
QProgressBar {
    background-color: #1e293b;
    border: 0px;
    border-radius: 6px;
    text-align: center;
    color: #ffffff;
}
QProgressBar::chunk { background-color: #38bdf8; border-radius: 6px; }
QScrollBar:vertical { background: #0b1220; width: 12px; }
QScrollBar::handle:vertical { background: #1e40af; border-radius: 6px; min-height: 24px; }
QScrollBar:horizontal { background: #0b1220; height: 12px; }
QScrollBar::handle:horizontal { background: #1e40af; border-radius: 6px; min-width: 24px; }
QScrollBar::add-line, QScrollBar::sub-line { width: 0px; height: 0px; }
QToolTip { background-color: #1e293b; color: #e2e8f0; border: 1px solid #38bdf8; }
CAL_QSS

CAL_DE_TEXT="KDE Plasma masaüstü\\nGüçlü, hızlı, özelleştirilebilir Breeze koyu tema"

cat << CAL_SHOW > "$BRANDING_DIR/show.qml"
import QtQuick 2.0
import calamares.slideshow 1.0

Presentation {
    id: presentation

    function nextSlide() {
        presentation.goToNextSlide()
    }

    Timer {
        id: advanceTimer
        interval: 7000
        running: presentation.activatedInCalamares
        repeat: true
        onTriggered: nextSlide()
    }

    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#0f172a"
        }
        Text {
            anchors.centerIn: parent
            text: "$OS_PRETTY\\nHoş geldiniz! Sistem kuruluyor..."
            horizontalAlignment: Text.AlignHCenter
            color: "#38bdf8"
            font.pixelSize: 26
        }
    }

    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#1e293b"
        }
        Text {
            anchors.centerIn: parent
            text: "$CAL_DE_TEXT"
            horizontalAlignment: Text.AlignHCenter
            color: "#e2e8f0"
            font.pixelSize: 26
        }
    }

    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#0f172a"
        }
        Text {
            anchors.centerIn: parent
            text: "Torlis Telefon Bağlantısı\\nWi-Fi (KDE Connect) & USB ADB ile aramalar, SMS ve dosya aktarımı"
            horizontalAlignment: Text.AlignHCenter
            color: "#38bdf8"
            font.pixelSize: 24
        }
    }

    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#1e293b"
        }
        Text {
            anchors.centerIn: parent
            text: "Oyun ve Oyun Entegrasyonları\\nGameMode, MangoHud, Steam, Lutris, Wine/DXVK, Xbox/DualSense kol desteği"
            horizontalAlignment: Text.AlignHCenter
            color: "#a78bfa"
            font.pixelSize: 24
        }
    }

    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#0f172a"
        }
        Text {
            anchors.centerIn: parent
            text: "MELES Browser 4.0 & Güvenlik Araçları\\nReklam engelleyici, Tor modu, nmap, Wireshark, aircrack-ng"
            horizontalAlignment: Text.AlignHCenter
            color: "#34d399"
            font.pixelSize: 24
        }
    }

    Slide {
        Rectangle {
            anchors.fill: parent
            color: "#1e293b"
        }
        Text {
            anchors.centerIn: parent
            text: "Kurulum sürüyor\\nBu işlem birkaç dakika sürebilir, lütfen bekleyin..."
            horizontalAlignment: Text.AlignHCenter
            color: "#38bdf8"
            font.pixelSize: 26
        }
    }

    function onActivate() { }
    function onLeave() { }
}
CAL_SHOW

python3 - << 'PY_CAL' || true
from PIL import Image, ImageDraw, ImageFont

logo = Image.open('/usr/share/pixmaps/torlis-logo.png')
logo.save('/etc/calamares/branding/torlisos/logo.png')
wall = Image.open('/usr/share/backgrounds/torlis/torlis-mavi.jpg')
wall.resize((800, 450)).save('/etc/calamares/branding/torlisos/welcome.png')

try:
    fnt = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', 28)
except Exception:
    fnt = ImageFont.load_default()

badges = [
    ('gaming-perf.png', '#2563eb', 'FPS'),
    ('gaming-platforms.png', '#7c3aed', 'OYUN'),
    ('gaming-wine.png', '#0284c7', 'WINE'),
    ('gaming-ctrl.png', '#0d9488', 'PAD'),
    ('gaming-online.png', '#db2777', 'WEB'),
    ('gaming-boost.png', '#16a34a', 'MAX'),
]
for fname, color, label in badges:
    im = Image.new('RGBA', (96, 96), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr.rounded_rectangle((4, 4, 92, 92), radius=20, fill=color, outline='#38bdf8', width=3)
    dr.text((48, 48), label, fill='#ffffff', anchor='mm', font=fnt)
    im.save('/etc/calamares/branding/torlisos/' + fname)
PY_CAL

# Calamares: Oyun ve Oyun Entegrasyonları Bölümü
cat << 'CAL_GAMING_PKG' > /etc/calamares/modules/packagechooser_gaming.conf
---
mode: optionalmultiple
method: legacy
labels:
    step: "Oyun & Entegrasyon"
items:
    - id: gaming_perf
      packages: []
      name: "GameMode, MangoHud & Vulkan FPS Araçları"
      description: "Oyunlarda otomatik CPU/GPU önceliği (GameMode), Shift+F12 FPS/sıcaklık göstergesi (MangoHud) ve Vulkan ayarlarını kurulu sistemde etkinleştirir."
      screenshot: "/etc/calamares/branding/torlisos/gaming-perf.png"
    - id: gaming_platforms
      packages: []
      name: "Steam, Lutris & Proton-GE Entegrasyonu"
      description: "Steam ve Lutris oyun kütüphaneleri için ortam yapılandırmasını ve masaüstü/menü oyun entegrasyonlarını hazırlar."
      screenshot: "/etc/calamares/branding/torlisos/gaming-platforms.png"
    - id: gaming_wine
      packages: []
      name: "Wine, Winetricks & DXVK (Windows Oyunları)"
      description: "Windows oyunları ve .exe yazılımları için ESYNC/FSYNC, DXVK ve VKD3D bellek/performans ayarlarını etkinleştirir."
      screenshot: "/etc/calamares/branding/torlisos/gaming-wine.png"
    - id: gaming_controllers
      packages: []
      name: "Oyun Kolu & Kontrolcü Desteği (Xbox / DualSense / DS4)"
      description: "Xbox, PlayStation DualSense/DS4, Nintendo Switch Pro ve 8BitDo kontrolcüler için udev erişim kurallarını ve Input Remapper desteğini etkinleştirir."
      screenshot: "/etc/calamares/branding/torlisos/gaming-ctrl.png"
    - id: gaming_online
      packages: []
      name: "Heroic, Bottles, ProtonUp-Qt & Discord (Çevrimiçi)"
      description: "İlk masaüstü açılışında Epic/GOG/Bottles/Discord için tek tıkla Flatpak oyun kurulum yardımcısını hazırlar (internet gerektirir)."
      screenshot: "/etc/calamares/branding/torlisos/gaming-online.png"
    - id: gaming_boost
      packages: []
      name: "Torlis Ultra Oyun Performansı Profili"
      description: "Performance CPU Governor ve düşük gecikmeli oyun çekirdek/bellek ayarlarını kurulu sistemde varsayılan yapar."
      screenshot: "/etc/calamares/branding/torlisos/gaming-boost.png"
CAL_GAMING_PKG

CAL_MOD_DIR=$(find /usr/lib -maxdepth 4 -type d -path '*/calamares/modules' 2>/dev/null | head -n1 || true)
[ -n "$CAL_MOD_DIR" ] || CAL_MOD_DIR="/usr/lib/x86_64-linux-gnu/calamares/modules"
mkdir -p "$CAL_MOD_DIR/torlisgaming"

cat << 'TORLISGAMING_DESC' > "$CAL_MOD_DIR/torlisgaming/module.desc"
---
type:       "job"
name:       "torlisgaming"
interface:  "python"
script:     "main.py"
TORLISGAMING_DESC

cat << 'TORLISGAMING_PY' > "$CAL_MOD_DIR/torlisgaming/main.py"
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Calamares Torlis OS Oyun & Oyun Entegrasyonları Kurulum Modülü."""
import json
import os
import shutil
import subprocess
import libcalamares


def pretty_name():
    return "Torlis Oyun ve Oyun Entegrasyonları yapılandırılıyor..."


def _read_choices():
    for key in ("packagechooser_gaming", "packagechooser_packagechooser"):
        val = libcalamares.globalstorage.value(key)
        if isinstance(val, list) and val:
            return [str(x) for x in val]
    tmp_file = "/tmp/torlis-gaming-choices.json"
    if os.path.exists(tmp_file):
        try:
            with open(tmp_file, "r", encoding="utf-8") as f:
                data = json.load(f)
            if isinstance(data, list) and data:
                return [str(x) for x in data]
        except Exception:
            pass
    return ["gaming_perf", "gaming_controllers", "gaming_boost"]


def run():
    root = libcalamares.globalstorage.value("rootMountPoint") or "/tmp"
    username = libcalamares.globalstorage.value("username") or ""
    choices = _read_choices()
    cset = set(choices)

    try:
        with open(os.path.join(root, "etc", "torlis-gaming-profile.json"), "w", encoding="utf-8") as f:
            json.dump({"selected": choices}, f, ensure_ascii=False, indent=2)
    except Exception:
        pass

    if "gaming_controllers" in cset:
        udev_dir = os.path.join(root, "etc", "udev", "rules.d")
        os.makedirs(udev_dir, exist_ok=True)
        rules = (
            '# Torlis OS Xbox / DualSense / DualShock / Switch Pro kontrolcu udev kurallari\n'
            'KERNEL=="hidraw*", ATTRS{idVendor}=="054c", MODE="0666", TAG+="uaccess"\n'
            'KERNEL=="hidraw*", ATTRS{idVendor}=="045e", MODE="0666", TAG+="uaccess"\n'
            'KERNEL=="hidraw*", ATTRS{idVendor}=="057e", MODE="0666", TAG+="uaccess"\n'
            'KERNEL=="hidraw*", ATTRS{idVendor}=="2dc8", MODE="0666", TAG+="uaccess"\n'
            'KERNEL=="hidraw*", ATTRS{idVendor}=="28de", MODE="0666", TAG+="uaccess"\n'
        )
        with open(os.path.join(udev_dir, "60-torlis-controllers.rules"), "w", encoding="utf-8") as f:
            f.write(rules)
        try:
            libcalamares.utils.target_env_call(["systemctl", "enable", "input-remapper"])
        except Exception:
            pass

    if "gaming_wine" in cset:
        env_dir = os.path.join(root, "etc", "environment.d")
        os.makedirs(env_dir, exist_ok=True)
        with open(os.path.join(env_dir, "91-torlis-wine-dxvk.conf"), "w", encoding="utf-8") as f:
            f.write("WINEESYNC=1\nWINEFSYNC=1\nWINE_LARGE_ADDRESS_AWARE=1\nPROTON_ENABLE_NVAPI=1\nVKD3D_CONFIG=dxr11\n")

    if "gaming_perf" in cset:
        if username:
            try:
                libcalamares.utils.target_env_call(["usermod", "-aG", "gamemode", username])
            except Exception:
                pass
            mh_src = os.path.join(root, "etc", "skel", ".config", "MangoHud", "MangoHud.conf")
            mh_dst = os.path.join(root, "home", username, ".config", "MangoHud")
            if os.path.exists(mh_src):
                os.makedirs(mh_dst, exist_ok=True)
                shutil.copy2(mh_src, os.path.join(mh_dst, "MangoHud.conf"))

    if "gaming_platforms" in cset and username:
        user_desk = os.path.join(root, "home", username, "Desktop")
        os.makedirs(user_desk, exist_ok=True)
        for app_name in ("steam.desktop", "net.lutris.Lutris.desktop"):
            src = os.path.join(root, "usr", "share", "applications", app_name)
            if os.path.exists(src):
                dst = os.path.join(user_desk, app_name)
                shutil.copy2(src, dst)
                os.chmod(dst, 0o755)

    if "gaming_online" in cset:
        bin_dir = os.path.join(root, "usr", "bin")
        auto_dir = os.path.join(root, "etc", "xdg", "autostart")
        os.makedirs(bin_dir, exist_ok=True)
        os.makedirs(auto_dir, exist_ok=True)
        once_sh = os.path.join(bin_dir, "torlis-gaming-online-once")
        with open(once_sh, "w", encoding="utf-8") as f:
            f.write(
                "#!/usr/bin/env bash\n"
                "FLAG=\"$HOME/.config/torlis-gaming-online-done\"\n"
                "[ -f \"$FLAG\" ] && exit 0\n"
                "mkdir -p \"$HOME/.config\" && touch \"$FLAG\"\n"
                "sleep 14\n"
                "exec /usr/bin/torlis-flatpak-setup\n"
            )
        os.chmod(once_sh, 0o755)
        with open(os.path.join(auto_dir, "torlis-gaming-online-once.desktop"), "w", encoding="utf-8") as f:
            f.write(
                "[Desktop Entry]\nType=Application\nName=Torlis Çevrimiçi Oyun Kurucu\n"
                "Exec=/usr/bin/torlis-gaming-online-once\nTerminal=false\nNoDisplay=true\n"
            )

    if "gaming_boost" in cset:
        try:
            libcalamares.utils.target_env_call(["systemctl", "enable", "cachyos-cpu-governor.service"])
        except Exception:
            pass

    return None
TORLISGAMING_PY

if [ -d "$CAL_MOD_DIR/packagechooser" ]; then
    echo "[*] Calamares packagechooser modülü bulundu: Oyun & Entegrasyon sekmesi etkinleştiriliyor."
    GAMING_SHOW_STEP="    - packagechooser@gaming"
    GAMING_INSTANCE="- id:       gaming
  module:   packagechooser
  config:   packagechooser_gaming.conf"
else
    echo "[BİLGİ] packagechooser bulunamadı; kurulum öncesi Torlis Oyun Entegrasyon seçici kullanılacak."
    GAMING_SHOW_STEP=""
    GAMING_INSTANCE=""
fi

cat << CAL_SETTINGS > /etc/calamares/settings.conf
---
modules-search: [ local ]

instances:
$GAMING_INSTANCE
- id:       cleanup
  module:   shellprocess
  config:   shellprocess_cleanup.conf
- id:       bootlabel
  module:   shellprocess
  config:   shellprocess_bootlabel.conf

sequence:
  - show:
    - welcome
    - locale
    - keyboard
    - partition
    - users
$GAMING_SHOW_STEP
    - summary
  - exec:
    - partition
    - mount
    - unpackfs
    - machineid
    - fstab
    - locale
    - keyboard
    - localecfg
    - users
    - networkcfg
    - torlisgaming
    - shellprocess@cleanup
    - initramfs
    - grubcfg
    - bootloader
    - shellprocess@bootlabel
    - umount
  - show:
    - finished

branding: torlisos
prompt-install: true
dont-chroot: false
oem-setup: false
disable-cancel: false
disable-cancel-during-exec: true
CAL_SETTINGS

cat << 'CAL_BOOTLABEL' > /etc/calamares/modules/shellprocess_bootlabel.conf
---
dontChroot: false
timeout: 60
script:
    - "/usr/bin/torlis-fix-bootlabel || true"
CAL_BOOTLABEL

cat << 'CAL_CLEANUP' > /etc/calamares/modules/shellprocess_cleanup.conf
---
dontChroot: false
timeout: 60
script:
    - "userdel -r live || true"
    - "rm -f /etc/sudoers.d/torlis-live"
    - "rm -f /var/lib/AccountsService/users/live /etc/sddm.conf.d/torlis-live.conf"
    - "rm -rf /home/live || true"
    - "passwd -l root || true"
    - "rm -f /etc/systemd/system/torlis-boot-mode.service /etc/systemd/system/multi-user.target.wants/torlis-boot-mode.service /usr/lib/torlis/torlis-boot-mode || true"
    - "rm -f /usr/share/xsessions/torlis-installer.desktop /usr/bin/torlis-installer-session /usr/lib/torlis/torlis-installer-bar /etc/xdg/openbox/torlis-installer-rc.xml || true"
    - "rm -f /etc/xdg/autostart/torlis-auto-installer.desktop /usr/bin/torlis-auto-installer /usr/bin/torlis-installer || true"
    - "rm -f /usr/share/applications/calamares.desktop /usr/share/applications/torlis-installer.desktop /etc/skel/Desktop/calamares.desktop /home/*/Desktop/calamares.desktop /home/*/Desktop/torlis-installer.desktop || true"
    - "rm -rf /usr/lib/*/calamares/modules/torlisgaming || true"
    - "DEBIAN_FRONTEND=noninteractive apt-get purge -y calamares kpmcore live-boot live-boot-initramfs-tools || true"
CAL_CLEANUP

cat << 'CAL_LOCALE' > /etc/calamares/modules/locale.conf
---
localeGenPath: /etc/locale.gen
region: "Europe"
zone: "Istanbul"
geoip:
    style: "json"
    url: "https://geoip.kde.org/v1/calamares"
    selector: ""
CAL_LOCALE

cat << 'CAL_KEYBOARD' > /etc/calamares/modules/keyboard.conf
---
xOrgConfFileName: "/etc/X11/xorg.conf.d/00-keyboard.conf"
convertedKeymapPath: "/lib/kbd/keymaps/xkb"
writeEtcDefaultKeyboard: true
CAL_KEYBOARD

cat << 'CAL_BOOTLOADER' > /etc/calamares/modules/bootloader.conf
---
efiBootLoader: "grub"
efiBootloaderId: "debian"
kernel: "/vmlinuz-linux"
img: "/initramfs-linux.img"
fallback: "/initramfs-linux-fallback.img"
timeout: "10"
grubInstall: "grub-install"
grubMkconfig: "grub-mkconfig"
grubCfg: "/boot/grub/grub.cfg"
grubProbe: "grub-probe"
efiBootMgr: "efibootmgr"
installEFIFallback: true
CAL_BOOTLOADER

cat << 'CAL_GRUBCFG' > /etc/calamares/modules/grubcfg.conf
---
overwrite: false
keep_distributor: true
prefer_grub_d: false
kernel_params: [ "quiet", "splash", "loglevel=3", "vt.global_cursor_default=0", "vt.default_red=11,239,52,251,59,167,56,203,71,248,110,253,96,196,125,241", "vt.default_grn=18,68,211,191,130,139,189,213,85,113,231,224,165,181,211,245", "vt.default_blu=32,68,153,36,246,250,248,225,105,113,183,71,250,253,252,249", "panic=30", "mitigations=off", "nowatchdog", "nmi_watchdog=0", "zswap.enabled=0", "transparent_hugepage=madvise", "split_lock_detect=off", "preempt=full" ]
CAL_GRUBCFG

cat << 'UNPACKFS_CONF' > /etc/calamares/modules/unpackfs.conf
---
unpack:
    - source: "/run/live/medium/live/filesystem.squashfs"
      sourcefs: "squashfs"
      destination: ""
UNPACKFS_CONF

cat << 'FSTAB_CONF' > /etc/calamares/modules/fstab.conf
---
mountOptions:
    default: defaults,noatime
    btrfs: defaults,noatime,autodefrag,compress=zstd
    btrfs_swap: defaults,noatime
    ext4: defaults,noatime
    xfs: defaults,noatime
    f2fs: defaults,noatime
    ntfs: defaults,umask=0077
ssdExtraMountOptions:
    ext4: discard
    xfs: discard
    btrfs: discard=async,ssd
crypttabOptions: luks
efiMountOptions: umask=0077
tmpOptions:
    default:
        tmpfs: false
        options: ""
    ssd:
        tmpfs: true
        options: "defaults,noatime,mode=1777"
FSTAB_CONF

cat << 'MOUNT_CONF' > /etc/calamares/modules/mount.conf
---
extraMounts:
    - device: proc
      fs: proc
      mountPoint: /proc
    - device: sys
      fs: sysfs
      mountPoint: /sys
    - device: /dev
      mountPoint: /dev
      options: bind
    - device: tmpfs
      fs: tmpfs
      mountPoint: /run
    - device: /run/udev
      mountPoint: /run/udev
      options: bind

extraMountsEfi:
    - device: efivarfs
      fs: efivarfs
      mountPoint: /sys/firmware/efi/efivars
MOUNT_CONF

cat << 'PARTITION_CONF' > /etc/calamares/modules/partition.conf
---
efiSystemPartition: "/boot/efi"
efiSystemPartitionSize: 300M
userSwapChoices:
    - none
    - small
    - suspend
    - file
initialPartitioningChoice: erase
initialSwapChoice: small
drawNestedPartitions: false
alwaysShowPartitionLabels: true
defaultFileSystemType: "ext4"
availableFileSystemTypes: [ "ext4", "btrfs", "xfs" ]
PARTITION_CONF

cat << 'USERS_CONF' > /etc/calamares/modules/users.conf
---
defaultGroups:
    - users
    - sudo
    - audio
    - video
    - input
    - render
    - netdev
    - plugdev
    - cdrom
autologinGroup: autologin
doAutologin: false
sudoersGroup: sudo
setRootPassword: false
userShell: /bin/bash
allowWeakPasswords: true
allowWeakPasswordsDefault: true
USERS_CONF

cat << 'FINISHED_CONF' > /etc/calamares/modules/finished.conf
---
restartNowEnabled: true
restartNowChecked: true
restartNowCommand: "systemctl -i reboot"
notifyOnFinished: true
FINISHED_CONF

cat << 'CONFEOF' > /etc/calamares/modules/welcome.conf
---
showSupportUrl:         true
showKnownIssuesUrl:     true
showReleaseNotesUrl:    true
requirements:
    requiredStorage:    14.0
    requiredRam:        1.0
    internetCheckUrl:   http://network-test.debian.org/nm
    check:
        - storage
        - ram
        - power
        - internet
        - root
    required:
        - storage
        - ram
        - root
geoip:
    style:    "json"
    url:      "https://geoip.kde.org/v1/ubiquity"
    selector: "country"
CONFEOF

chown -R live:live /home/live

# 19. OYUN / GRAFİK PAKETLERİ (NVIDIA DKMS DÜZELTMESİ DAHİL)
if [ "${KERNEL_BACKPORTS:-0}" = "1" ]; then
    echo "[*] Backports çekirdeği ve sürücüler kuruluyor (KERNEL_BACKPORTS=1)..."
    apt_backports linux-image-amd64 linux-headers-amd64 || apt_optional linux-headers-amd64
    if dpkg-query -W 'linux-image-*bpo*' >/dev/null 2>&1; then
        for k in $(dpkg-query -W -f='${Package}\n' 'linux-image-6.1.*' 2>/dev/null); do
            apt-get purge -y "$k" || true
        done
    fi
    # Backports'ta nvidia-driver yoksa veya bağımlılık tutmazsa standart Bookworm'a düş
    if ! apt_backports nvidia-driver nvidia-vulkan-icd nvidia-settings; then
        echo "[BİLGİ] Backports NVIDIA yerine kararlı Debian NVIDIA paketi deneniyor..."
        apt_optional nvidia-driver nvidia-vulkan-icd nvidia-settings
    fi
    apt_optional firmware-nvidia-gsp nvidia-vulkan-common nvidia-detect
    apt_backports nvidia-driver-libs:i386 || apt_optional nvidia-driver-libs:i386
else
    apt_optional linux-headers-amd64
    # Çekirdek başlıkları + DKMS hazırlandıktan sonra NVIDIA ana paketleri birlikte kurulur
    if ! apt-get install -y nvidia-driver nvidia-vulkan-icd nvidia-settings; then
        echo "[UYARI] NVIDIA toplu kurulumu başarısız; tekil kurulum deneniyor..."
        dpkg --configure -a || true
        apt-get -f install -y || true
        apt_optional nvidia-driver nvidia-vulkan-icd nvidia-settings
    fi
    apt_optional firmware-nvidia-gsp nvidia-vulkan-common nvidia-detect nvidia-driver-libs:i386
fi

# CHROOT İÇİNDE DKMS MODÜLLERİNİ HEDEF ÇEKİRDEK İÇİN DERLE (Ev sahibi çekirdeği yerine)
for kdir in /lib/modules/*; do
    [ -d "$kdir/build" ] || continue
    kver="$(basename "$kdir")"
    echo "[*] DKMS modülleri derleniyor ($kver)..."
    dkms autoinstall -k "$kver" || true
    depmod -a "$kver" || true
done
if find /lib/modules -name 'nvidia*.ko*' 2>/dev/null | grep -q .; then
    echo "[OK] NVIDIA çekirdek modülü başarıyla derlendi:"
    find /lib/modules -name 'nvidia*.ko*' 2>/dev/null
else
    echo "[UYARI] NVIDIA çekirdek modülü chroot içinde bulunamadı; açılışta torlis-nvidia-dkms servisi tekrar deneyecek."
fi

# Sistem açılışında çekirdek güncellenmişse veya DKMS eksikse otomatik tamamla
cat << 'NVIDIA_DKMS_SVC' > /etc/systemd/system/torlis-nvidia-dkms.service
[Unit]
Description=Torlis NVIDIA DKMS Module Safety Check
After=local-fs.target
Before=display-manager.service sddm.service gdm3.service

[Service]
Type=oneshot
ExecStart=/bin/bash -c 'dpkg -s nvidia-kernel-dkms >/dev/null 2>&1 || exit 0; modinfo -k "$(uname -r)" nvidia >/dev/null 2>&1 && exit 0; [ -d "/lib/modules/$(uname -r)/build" ] && dkms autoinstall -k "$(uname -r)" && depmod -a "$(uname -r)" || true'

[Install]
WantedBy=multi-user.target
NVIDIA_DKMS_SVC
systemctl enable torlis-nvidia-dkms.service || true

# Güncel Mesa (AMD/Intel için en büyük FPS kazancı): backports'tan, amd64 + i386 birlikte
apt_backports mesa-vulkan-drivers mesa-vulkan-drivers:i386 libgl1-mesa-dri libgl1-mesa-dri:i386 \
    libglx-mesa0 libglx-mesa0:i386 mesa-va-drivers mesa-vdpau-drivers || true

apt_optional wine wine32 wine64 libwine libwine:i386 fonts-wine winetricks
apt_optional dxvk dxvk-wine32 dxvk-wine64 vkd3d-compiler
apt_optional gamemode libgamemode0:i386 libgamemodeauto0:i386
apt_optional mangohud mangohud:i386 goverlay lutris steam-installer steam-devices protontricks corectrl
apt_optional vulkan-tools libvulkan1:i386 libasound2-plugins:i386
apt_optional joystick evtest input-remapper

dpkg --configure -a || true

# 19b. PERFORMANS TEMİZLİĞİ: gereksiz masaüstü arka plan işleri
systemctl --global mask tracker-miner-fs-3.service tracker-extract-3.service \
    tracker-miner-fs-control-3.service 2>/dev/null || true
systemctl --global mask gnome-remote-desktop.service tracker-xdg-portal-3.service 2>/dev/null || true
rm -f /etc/xdg/autostart/tracker-*.desktop \
      /etc/xdg/autostart/gnome-software-service.desktop \
      /etc/xdg/autostart/org.gnome.Software.desktop \
      /etc/xdg/autostart/orca-autostart.desktop \
      /etc/xdg/autostart/evolution-alarm-notify.desktop \
      /etc/xdg/autostart/geoclue-demo-agent.desktop \
      /etc/xdg/autostart/gnome-remote-desktop-handover.desktop \
      /etc/xdg/autostart/org.kde.discover.notifier.desktop \
      /etc/xdg/autostart/org.kde.plasma-welcome.desktop \
      /etc/xdg/autostart/baloo_file.desktop 2>/dev/null || true
for s in avahi-daemon.service avahi-daemon.socket cups-browsed.service; do
    systemctl disable "$s" 2>/dev/null || true
done

# Debian marka/tema paketleri kaldırılır: hiçbir yerde Debian logosu veya yazısı kalmasın
apt-get purge -y desktop-base debian-faq doc-debian sddm-theme-debian-breeze 2>/dev/null || true
rm -rf /usr/share/desktop-base 2>/dev/null || true
plymouth-set-default-theme torlis-boot || true
dconf update || true

# 20. LOCALE (Türkçe)
sed -i -e 's/^# *\(tr_TR.UTF-8 UTF-8\)/\1/' -e 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' /etc/locale.gen
locale-gen
echo "LANG=tr_TR.UTF-8" > /etc/default/locale

# 20b. TORLIS KERNEL PANIC / ÖNYÜKLEME HATASI EKRANI
mkdir -p /etc/initramfs-tools/scripts/panic
cat << 'TORLIS_PANIC' > /etc/initramfs-tools/scripts/panic/torlis-panic
#!/bin/sh
PREREQ=""
prereqs() { echo "$PREREQ"; }
case "$1" in
    prereqs) prereqs; exit 0 ;;
esac

MSG="$*"
CY='\033[1;36m'
RD='\033[1;31m'
DM='\033[0;37m'
RS='\033[0m'

printf '\033[2J\033[H\n\n'
printf "  ${CY}TORLIS OS${RS}  -  ${RD}KERNEL PANIC${RS}\n\n"
printf "  Sistem baslatilamadi.\n"
printf "  Bilgisayari yeniden baslatin; sorun surerse GRUB menusunden eski cekirdegi secin.\n\n"
if [ -n "$MSG" ]; then
    printf "  ${DM}Hata: %s${RS}\n\n" "$MSG"
fi
exit 0
TORLIS_PANIC
chmod +x /etc/initramfs-tools/scripts/panic/torlis-panic

cat << 'PANIC_PREVIEW' > /usr/bin/torlis-panic-preview
#!/usr/bin/env bash
sh /etc/initramfs-tools/scripts/panic/torlis-panic "Onizleme: ornek hata mesaji (gercek bir panic degil)"
read -r -p "Cikmak icin Enter'a basin..." _
clear
PANIC_PREVIEW
chmod +x /usr/bin/torlis-panic-preview

for u in emergency rescue; do
    mkdir -p "/etc/systemd/system/$u.service.d"
    cat << EMERGENCY_DROPIN > "/etc/systemd/system/$u.service.d/torlis.conf"
[Service]
ExecStartPre=-/bin/sh /etc/initramfs-tools/scripts/panic/torlis-panic "Sistem normal acilamadi: $u modu"
EMERGENCY_DROPIN
done

# 21. INITRAMFS
update-initramfs -u -k all

# CHROOT TEMİZLİĞİ
apt-get clean
rm -rf /tmp/* /var/lib/apt/lists/*
rm -f /usr/sbin/policy-rc.d /etc/apt/apt.conf.d/99torlis /usr/local/sbin/update-grub /usr/local/sbin/grub-mkconfig
rm -f /etc/resolv.conf
touch /etc/resolv.conf
: > /etc/machine-id
ln -sf /etc/machine-id /var/lib/dbus/machine-id
rm -f /root/.bash_history

if [ "${#SKIPPED[@]}" -gt 0 ]; then
    echo "-----------------------------------------------------------"
    echo "[BİLGİ] Kurulamayıp atlanan opsiyonel paketler:"
    printf '   - %s\n' "${SKIPPED[@]}"
    echo "-----------------------------------------------------------"
fi

# =============================================================================
# YENI BÖLÜM: TORLIS KERNEL PANİK / ÖNYÜKLEME HATASI EKRANI (RAM/initramfs üzerinde çalışır)
# =============================================================================
mkdir -p /etc/initramfs-tools/scripts/panic
cat << 'TORLIS_PANIC' > /etc/initramfs-tools/scripts/panic/torlis-panic
#!/bin/sh
# Torlis OS Kernel Panic / Önyükleme Hata Ekranı.
# initramfs içinde (RAM'dan) çalışır; busybox sh uyumlu, minimum komut gerektirir.
PREREQ=""
prereqs() { echo "$PREREQ"; }
case "$1" in
    prereqs) prereqs; exit 0 ;;
esac

MSG="$*"
CY='\033[1;36m'
RD='\033[1;31m'
YL='\033[1;33m'
DM='\033[0;37m'
RS='\033[0m'
BOLD='\033[1m'

clear
printf '\033[2J\033[H\n'
printf "  ${RD}╔═════════════════════════════════════════════════╗${RS}\n"
printf "  ${RD}║${RS}          ${CY}TORLIS OS  -  KERNEL PANIC${RS}             ${RD}║${RS}\n"
printf "  ${RD}║${RS}      ${YL}Sistem Başlatılamadı / Çekirdek Hatası${RS}     ${RD}║${RS}\n"
printf "  ${RD}╚═════════════════════════════════════════════════╝${RS}\n\n"
if [ -n "$MSG" ]; then
    printf "  ${DM}Hata:${RS} %s\n\n" "$MSG"
fi
printf "  ${BOLD}Yapabilecekleriniz:${RS}\n"
printf "  1) Bilgisayarı Yeniden Başlat (öncelikle deneyin)\n"
printf "  2) Kurtarma Kabuğuna Geç (fsck, GRUB, veri kurtarma için)\n"
printf "  3) GRUB Menüsünden Eski Çekirdeği Seçin\n\n"
printf "  ${YL}Not:${RS} Bu ekran RAM (initramfs) üzerinde çalışır. Diskteki dosyalarınız zarar görmemiş olabilir.\n\n"
printf "  Seçiminiz [1-3]: "
read -r SECIM 2>/dev/null || true
case "$SECIM" in
    2)
        exec /bin/sh
        ;;
    *)
        echo "Yeniden baslatiliyor..."
        sleep 2
        reboot -f 2>/dev/null || true
        ;;
esac
exit 0
TORLIS_PANIC
chmod +x /etc/initramfs-tools/scripts/panic/torlis-panic

# Panik ekranı önizleme (kurulu sistemde güvenli test)
cat << 'PANIC_PREVIEW' > /usr/bin/torlis-panic-preview
#!/usr/bin/env bash
clear
echo "=============================================="
echo "  TORLIS OS  -  KERNEL PANIC (ONIZLEME)"
echo "=============================================="
echo ""
echo "Bu, sistem dosyası bozulduğu veya çekirdek"
echo "hatası nedeniyle başlatılamadığı zaman"
echo "RAM (initramfs) üzerinde gösterilen ekrandır."
echo ""
if [ -n "$1" ]; then
    echo "Örnek hata: $1"
else
    echo "Örnek hata: VFS: Unable to mount root fs on unknown-block(0,0)"
fi
echo ""
echo "Yapabilecekleriniz:"
echo "  1) Bilgisayarı Yeniden Başlat"
echo "  2) Kurtarma Kabuğuna Geç (fsck / GRUB / veri kurtarma)"
echo "  3) GRUB Menüsünden Eski Çekirdeği Seçin"
echo ""
read -r -p "Cikmak icin Enter'a basin..." _
clear
PANIC_PREVIEW
chmod +x /usr/bin/torlis-panic-preview

# Güvenli panik testi aracı: gerçek kernel paniğine YOK, sadece ekranı gösterir
cat << 'PANIC_TEST' > /usr/bin/torlis-panic-test
#!/usr/bin/env bash
clear
echo "=============================================="
echo "  TORLIS OS  -  KERNEL PANIC EKRANI TESTI"
echo "=============================================="
echo ""
echo "Bu bir TEST oturumudur. Gerçek bir kernel paniği"
echo "olmadığından sisteminiz kararlıdır ve çalışmaya devam eder."
echo ""
echo "Aşağıda, sistem dosyası bozulduğunda görünecek"
echo "gerçek panik ekranının nasıl görüneceği gösterilmektedir:"
echo ""
echo "----------------------------------------------"
sh /etc/initramfs-tools/scripts/panic/torlis-panic "TEST: simüle edilmiş panik (güvenli, sistem çökmez)"
echo "----------------------------------------------"
echo ""
echo "Test tamamlandı. Gerçek bir panik durumunda bu ekran"
echo "RAM (initramfs) üzerinden otomatik olarak çıkar."
echo ""
read -r -p "Kapatmak için Enter'a basin..." _
clear
PANIC_TEST
chmod +x /usr/bin/torlis-panic-test

for u in emergency rescue; do
    mkdir -p "/etc/initramfs-tools/scripts/panic/torlis-panic" 2>/dev/null || true
    mkdir -p "/etc/systemd/system/$u.service.d"
    cat << EMERGENCY_DROPIN > "/etc/systemd/system/$u.service.d/torlis.conf"
[Service]
ExecStartPre=-/bin/sh /etc/initramfs-tools/scripts/panic/torlis-panic "Sistem normal acilamadi: $u modu"
EMERGENCY_DROPIN
done

# =============================================================================
# YENI BÖLÜM: KURTARMA MENÜSÜ (sistem dosyası bozulduğunda: fsck, paket, GRUB, initramfs, veri kurtarma)
# =============================================================================
cat << 'TORLIS_KURTARMA' > /usr/bin/torlis-kurtarma
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Torlis OS Kurtarma Menüsü: Sistem dosyası bozukluğu, paket/GRUB/initramfs onarımı ve veri kurtarma."""
import os
import shutil
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox, scrolledtext, filedialog, ttk

BG, PANEL, CARD, FG, ACCENT = "#0f172a", "#1e293b", "#162235", "#e2e8f0", "#38bdf8"


def sudo_var():
    try:
        return subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=5).returncode == 0
    except Exception:
        return False


def root_prefix():
    return ["sudo", "-n", "bash", "-c"] if sudo_var() else ["pkexec", "bash", "-c"]


def run_root(cmd, log, timeout=None):
    prefix = root_prefix()
    p = subprocess.Popen(prefix + [cmd], stdout=subprocess.PIPE,
                         stderr=subprocess.STDOUT, text=True)
    for line in p.stdout:
        log(line)
    p.wait(timeout=timeout)
    return p.returncode


class KurtarmaMerkezi(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Kurtarma Menüsü")
        self.geometry("860x700")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        tk.Label(self, text="Kurtarma Menüsü", font=("Arial", 16, "bold"),
                 fg=ACCENT, bg=BG).pack(pady=(12, 2))
        tk.Label(self, text="Sistem dosyası bozulduğunda: fsck, paket, GRUB, initramfs onarımı ve veri kurtarma.",
                 fg="#94a3b8", bg=BG).pack()

        orta = tk.Frame(self, bg=BG)
        orta.pack(fill="both", expand=True, padx=14, pady=8)
        self.liste = tk.Listbox(orta, width=40, bg=PANEL, fg=FG, selectbackground="#2563eb",
                                font=("Arial", 10), activestyle="none")
        self.liste.pack(side="left", fill="y")

        self.ISLEMLER = [
            ("Dosya Sistemi Denetimi (fsck)", "Açılmayan diskin dosya sistemini tarar/onarır (bölümü seçin).", False, None),
            ("Bozuk Paketleri Onar", "Yarım paketleri tamamlar ve eksik bağımlılıkları giderir.", True, None),
            ("GRUB Onar (BIOS / UEFI)", "Önyükleyiciyi diske yeniden kurar ve menüyü oluşturur.", True, "GRUB diske yeniden yazılacak. Devam edilsin mi?"),
            ("Initramfs Yeniden Oluştur", "Açılış görüntüsünü tüm çekirdekler için yeniden derler.", True, None),
            ("Kullanıcı Verilerini Yedekle / Kurtar", "Klasör seçip veriyi başka bir diske/USB'e kopyalar.", False, None),
            ("Kullanıcı Şifresini Sıfırla", "Geçerli kullanıcının şifresini sıfırlar (live/kurulu sistem).", False, None),
            ("Başarısız Servisleri Temizle", "systemctl --failed listesini sıfırlar.", True, None),
            ("Ağ Servisini Yeniden Başlat", "NetworkManager'ı yeniden başlatır.", True, None),
            ("Root Komut İstemi", "Gelişmiş işlemler için root terminal açar.", False, None),
            ("Bilgisayarı Yeniden Başlat", "İşlemden sonra sistemi yeniden başlatır.", True, None),
            ("Bilgisayarı Kapat", "Sistemi düzgün kapatır.", True, None),
        ]

        for baslik, _a, _k, _o in self.ISLEMLER:
            self.liste.insert("end", baslik)
        self.liste.bind("<<ListboxSelect>>", self.secim_degisti)

        sag = tk.Frame(orta, bg=BG)
        sag.pack(side="left", fill="both", expand=True, padx=12)
        self.aciklama = tk.Label(sag, text="", fg=FG, bg=PANEL, wraplength=380,
                                 justify="left", anchor="nw", padx=12, pady=12, height=7)
        self.aciklama.pack(fill="x")

        self.param_frame = tk.Frame(sag, bg=BG)
        self.param_frame.pack(fill="x", pady=(6, 0))
        self.param_lbl = tk.Label(self.param_frame, text="", fg="#94a3b8", bg=BG,
                                  wraplength=380, justify="left", anchor="w")
        self.param_lbl.pack(anchor="w")
        self.param_entry = tk.Entry(self.param_frame, bg=PANEL, fg=FG, insertbackground=FG,
                                    font=("Arial", 10), width=40)
        self.param_entry.pack(anchor="w", pady=(2, 4))
        self.param_btn = tk.Button(self.param_frame, text="Gözat...", bg="#1e293b", fg="#ffffff",
                                   relief="flat", font=("Arial", 9, "bold"), command=self.param_gözat)
        self.param_btn.pack(anchor="w")
        self.param_frame.pack_forget()

        self.dugme = tk.Button(sag, text="Çalıştır", bg="#16a34a", fg="#ffffff", relief="flat",
                               font=("Arial", 11, "bold"), padx=16, pady=8, command=self.calistir)
        self.dugme.pack(pady=12)

        self.log = tk.Text(self, height=12, bg="#020617", fg="#a7f3d0",
                           font=("DejaVu Sans Mono", 9))
        self.log.pack(fill="both", expand=True, padx=14, pady=(0, 12))
        self.liste.selection_set(0)
        self.secim_degisti()

    def secim_degisti(self, _olay=None):
        sec = self.liste.curselection()
        i = self.ISLEMLER[sec[0]] if sec else None
        if i:
            baslik, aciklama, kok, onay = i
            self.aciklama.configure(text=baslik + "\n\n" + aciklama +
                                    ("\n\n(Yönetici yetkisi gerekir)" if kok else ""))
            self.param_frame.pack_forget()
            self.param = ""
            if baslik.startswith("Kullanıcı Verileri"):
                self.param_lbl.configure(text="Yedeklenecek klasör (kaynak):")
                self.param_frame.pack(fill="x", pady=(6, 0))
            elif baslik.startswith("Dosya Sistemi"):
                self.param_lbl.configure(text="Bölüm aygıtı (ör. /dev/sda2):")
                self.param_frame.pack(fill="x", pady=(6, 0))
            elif baslik.startswith("GRUB"):
                self.param_lbl.configure(text="Hedef disk (ör. /dev/sda, boş bırak = otomatik):")
                self.param_frame.pack(fill="x", pady=(6, 0))
            else:
                self.param = ""

    def param_gözat(self):
        sec = self.liste.curselection()
        i = self.ISLEMLER[sec[0]] if sec else None
        baslik = i[0] if i else ""
        if baslik.startswith("Kullanıcı Verileri"):
            path = filedialog.askdirectory(title="Yedeklenecek klasörü seçin (kaynak)")
            if path:
                self.param_entry.delete(0, "end")
                self.param_entry.insert(0, path)
        else:
            messagebox.showinfo("Bilgi", "Aygıtı elle yazın (ör. /dev/sda2).")

    def yaz(self, metin):
        self.log.insert("end", metin)
        self.log.see("end")

    def calistir(self):
        sec = self.liste.curselection()
        if not sec:
            return
        baslik, aciklama, kok, onay = self.ISLEMLER[sec[0]]
        if onay and not messagebox.askyesno("Onay", onay):
            return
        param = self.param_entry.get().strip()
        self.dugme.configure(state="disabled")
        self.yaz("\n=== %s ===\n" % baslik)
        threading.Thread(target=self._calistir, args=(baslik, kok, param), daemon=True).start()

    def _calistir(self, baslik, kok, param):
        kod = -1
        try:
            if baslik.startswith("Dosya Sistemi"):
                if not param:
                    self.after(0, self.yaz, "Hata: bölüm aygıtı girin (ör. /dev/sda2).\n")
                    kod = 1
                else:
                    self.after(0, self.yaz, "Bölüm bağlantısı koparılıyor...\n")
                    subprocess.run(["umount", param], capture_output=True)
                    cmd = "fsck -y %s" % param
                    kod = run_root(cmd, lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Bozuk Paketleri"):
                cmd = "dpkg --configure -a; apt-get -f install -y; echo 'Paket onarımı tamamlandı.'"
                kod = run_root(cmd, lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("GRUB"):
                if param:
                    cmd = "if [ -d /sys/firmware/efi ]; then grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=debian; else grub-install --target=i386-pc %s; fi; update-grub" % param
                else:
                    cmd = "if [ -d /sys/firmware/efi ]; then grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=debian; else grub-install --target=i386-pc /dev/sda; fi; update-grub"
                kod = run_root(cmd, lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Initramfs"):
                kod = run_root("update-initramfs -u -k all; echo 'Initramfs yeniden oluşturuldu.'",
                               lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Kullanıcı Verileri"):
                if not param:
                    self.after(0, self.yaz, "Hata: kaynak klasör seçin.\n")
                    kod = 1
                else:
                    dest = filedialog.askdirectory(title="Hedef klasörü seçin (USB/disk)")
                    if not dest:
                        self.after(0, self.yaz, "İptal edildi.\n")
                        kod = 1
                    else:
                        self.after(0, self.yaz, "Veri kopyalanıyor: %s -> %s\n" % (param, dest))
                        p = subprocess.Popen(["rsync", "-av", "--progress", param + "/", dest],
                                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                        for line in p.stdout:
                            self.after(0, self.yaz, line)
                        kod = p.wait()
                        self.after(0, self.yaz, "Veri kopyalama tamamlandı (kod %s).\n" % kod)
            elif baslik.startswith("Kullanıcı Şifre"):
                user = os.environ.get("SUDO_USER") or os.environ.get("USER") or "live"
                cmd = "passwd %s" % user
                self.after(0, self.yaz, "Yeni şifre giriniz (ekranda görünmez):\n")
                kod = run_root(cmd, lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Başarısız Servisler"):
                kod = run_root("systemctl reset-failed; echo 'Servis durumu temizlendi.'",
                               lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Ağ Servisi"):
                kod = run_root("systemctl restart NetworkManager; echo 'Ağ servisi yeniden başlatıldı.'",
                               lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Root Komut"):
                subprocess.Popen(["x-terminal-emulator", "-e", "sudo -i" if sudo_var() else "pkexec bash"],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                self.after(0, self.yaz, "Root komut istemi açıldı.\n")
                kod = 0
            elif baslik.startswith("Yeniden Başlat"):
                kod = run_root("systemctl reboot", lambda m: self.after(0, self.yaz, m))
            elif baslik.startswith("Kapat"):
                kod = run_root("systemctl poweroff", lambda m: self.after(0, self.yaz, m))
        except Exception as hata:
            self.after(0, self.yaz, "Hata: %s\n" % hata)
            kod = -1
        self.after(0, self.bitti, kod)

    def bitti(self, kod):
        self.yaz("--- bitti (kod %s) ---\n" % kod)
        self.dugme.configure(state="normal")


if __name__ == "__main__":
    KurtarmaMerkezi().mainloop()
TORLIS_KURTARMA
chmod +x /usr/bin/torlis-kurtarma

# =============================================================================
# YENI BÖLÜM: CACHYOS TARZI HIZLI GÖRSEL AÇILIŞ ANİMASYONU (Plymouth)
# =============================================================================
cat << 'TORLIS_PLYMOUTH_CACHYOS' > /usr/share/plymouth/themes/torlis-boot/torlis-boot.script
# Torlis OS CachyOS tarzı hızlı ve görsel açılış animasyonu
Window.SetBackgroundTopColor(0.04, 0.07, 0.13);
Window.SetBackgroundBottomColor(0.07, 0.12, 0.24);

screen.w = Window.GetWidth(0);
screen.h = Window.GetHeight(0);
cx = screen.w / 2;
cy = screen.h / 2;

# Logo çerçeveleri
FRAME_COUNT = 72;
for (i = 0; i < FRAME_COUNT; i++)
    frames[i] = Image("frame-" + i + ".png");

frame_w = frames[0].GetWidth();
frame_h = frames[0].GetHeight();

# Logo sprite'ı
anim.sprite = Sprite();
anim.sprite.SetX(Window.GetX() + cx - frame_w / 2);
anim.sprite.SetY(Window.GetY() + cy - frame_h / 2 - 30);
anim.sprite.SetZ(10);
anim.counter = 0;

# Başlık metni
title.image = Image("title.png");
title.sprite = Sprite(title.image);
title.sprite.SetX(Window.GetX() + cx - title.image.GetWidth() / 2);
title.sprite.SetY(Window.GetY() + cy + frame_h / 2 - 10);
title.sprite.SetZ(10);

# İlerleme çubuğu arka planı
bar_bg.image = Image("bar-bg.png");
bar_fill.image = Image("bar-fill.png");
bar_w = bar_bg.image.GetWidth();
bar_h = bar_bg.image.GetHeight();
bar_x = Window.GetX() + cx - bar_w / 2;
bar_y = Window.GetY() + cy + frame_h / 2 + 50;

bar_bg.sprite = Sprite(bar_bg.image);
bar_bg.sprite.SetX(bar_x);
bar_bg.sprite.SetY(bar_y);
bar_bg.sprite.SetZ(10);

bar_fill.sprite = Sprite();
bar_fill.sprite.SetX(bar_x);
bar_fill.sprite.SetY(bar_y);
bar_fill.sprite.SetZ(11);

# Hızlı animasyon döngüsü (CachyOS tarzı - hızlı geçiş)
fun refresh_callback ()
{
    anim.counter = anim.counter + 1.5;
    idx = Math.Int(anim.counter) % FRAME_COUNT;
    anim.sprite.SetImage(frames[idx]);
}
Plymouth.SetRefreshFunction(refresh_callback);

progress = 0;
fun boot_progress_callback (duration, p)
{
    if (p > progress)
        progress = p;
    w = Math.Int(bar_w * progress);
    if (w < 1)
        w = 1;
    bar_fill.sprite.SetImage(bar_fill.image.Scale(w, bar_h));
}
Plymouth.SetBootProgressFunction(boot_progress_callback);

# Şifre istemi
pw.sprite = Sprite();
pw.sprite.SetZ(20);
pw.sprite.SetOpacity(0);

fun display_password_callback (prompt, bullets)
{
    txt = prompt + ": ";
    for (j = 0; j < bullets; j++)
        txt = txt + "*";
    pw.image = Image.Text(txt, 1, 1, 1);
    pw.sprite.SetImage(pw.image);
    pw.sprite.SetX(Window.GetX() + cx - pw.image.GetWidth() / 2);
    pw.sprite.SetY(bar_y + 50);
    pw.sprite.SetOpacity(1);
}
Plymouth.SetDisplayPasswordFunction(display_password_callback);

fun display_normal_callback ()
{
    pw.sprite.SetOpacity(0);
}
Plymouth.SetDisplayNormalFunction(display_normal_callback);

fun message_callback (text)
{
}
Plymouth.SetMessageFunction(message_callback);
TORLIS_PLYMOUTH_CACHYOS

# Plymouth yapılandırması - hızlı geçiş, beklemesin
cat << 'TORLIS_PLYMOUTH_CONF' > /etc/plymouth/plymouthd.conf
[Daemon]
Theme=torlis-boot
ShowDelay=0
ShowDuringBoot=true
ShowShutdown=false
TORLIS_PLYMOUTH_CONF

# Initramfs'te splash etkin
echo "FRAMEBUFFER=y" > /etc/initramfs-tools/conf.d/splash

# =============================================================================
# YENI BÖLÜM: YAZILIM SEÇİMİ (Kurulum sırasında yazılım seçimi)
# =============================================================================

cat << 'TORLIS_SOFTWARE_PICKER' > /usr/bin/torlis-software-picker
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Torlis OS Yazılım Seçimi - Kurulum sırasında yazılım yükleme."""
import os
import json
import subprocess
import threading
import tkinter as tk
from tkinter import messagebox, scrolledtext

BG, PANEL, CARD, FG, ACCENT = "#0f172a", "#1e293b", "#162235", "#e2e8f0", "#38bdf8"

SOFTWARE_GROUPS = {
    "Ofis Uygulamaları": [
        ("libreoffice", "LibreOffice ofis paketi", True),
        ("libreoffice-l10n-tr", "LibreOffice Türkçe dil paketi", True),
        ("onlyoffice-desktopeditors", "OnlyOffice Masaüstü Editörleri", False),
        ("abiword", "AbiWord hafif kelime işlemci", False),
    ],
    "İnternet & Tarayıcılar": [
        ("firefox-esr", "Firefox web tarayıcı", True),
        ("firefox-esr-l10n-tr", "Firefox Türkçe dil paketi", True),
        ("chromium", "Chromium web tarayıcı", False),
        ("telegram-desktop", "Telegram masaüstü", False),
        ("thunderbird", "Thunderbird e-posta istemcisi", False),
    ],
    "Çoklu Ortim & Medya": [
        ("vlc", "VLC medya oynatıcı", True),
        ("obs-studio", "OBS Studio ekran kaydı", False),
        ("gimp", "GIMP görüntü düzenleyici", False),
        ("ffmpeg", "FFmpeg medya araçları", False),
    ],
    "Oyun & Oyun Entegrasyonu": [
        ("steam-installer", "Steam oyun platformu", False),
        ("lutris", "Lutris oyun yöneticisi", False),
        ("gamemode", "Feral GameMode performans", False),
        ("mangohud", "MangoHud FPS/sıcaklık göstergesi", False),
    ],
    "Geliştirici Araçları": [
        ("code", "Visual Studio Code", False),
        ("git", "Git sürüm kontrolü", False),
        ("build-essential", "Derleme araçları (gcc, make)", False),
        ("python3-pip", "Python paket yükleyicisi", False),
    ],
    "Sistem & Araçlar": [
        ("timeshift", "Sistem yedekleme/geri yükleme", False),
        ("gparted", "GParted bölüm editörü", False),
        ("bleachbit", "Sistem temizleyici", False),
        ("htop", "İşlemci/bellek izleyici", False),
    ],
    "Güvenlik": [
        ("nmap", "Ağ keşif ve güvenlik tarama", False),
        ("wireshark", "Ağ protokol analizörü", False),
    ],
}

def sudo_var():
    try:
        return subprocess.run(["sudo", "-n", "true"], capture_output=True, timeout=5).returncode == 0
    except Exception:
        return False

def root_prefix():
    return ["sudo", "-n", "bash", "-c"] if sudo_var() else ["pkexec", "bash", "-c"]

class SoftwarePicker(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Yazılım Seçimi")
        self.geometry("800x700")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        tk.Label(self, text="Yazılım Seçimi", font=("Arial", 16, "bold"),
                 fg=ACCENT, bg=BG).pack(pady=(12, 2))
        tk.Label(self, text="Kurulum sırasında yüklemek istediğiniz yazılım gruplarını seçin:",
                 fg="#94a3b8", bg=BG).pack()

        canvas = tk.Canvas(self, bg=BG, highlightthickness=0)
        scroll = tk.Scrollbar(self, orient="vertical", command=canvas.yview)
        self.scroll_frame = tk.Frame(canvas, bg=BG)
        self.scroll_frame.bind("<Configure>", lambda e: canvas.configure(scrollregion=canvas.bbox("all")))
        canvas.create_window((0, 0), window=self.scroll_frame, anchor="nw")
        canvas.configure(yscrollcommand=scroll.set)
        canvas.pack(side="left", fill="both", expand=True, padx=(14, 0), pady=(8, 0))
        scroll.pack(side="right", fill="y", pady=(8, 0))

        self.vars = {}
        for kat, elemanlar in SOFTWARE_GROUPS.items():
            kf = tk.LabelFrame(self.scroll_frame, text=kat, fg=ACCENT, bg=PANEL,
                               font=("Arial", 11, "bold"), padx=10, pady=8)
            kf.pack(fill="x", padx=14, pady=6)
            hepsi_var = tk.BooleanVar(value=False)
            self.vars[kat + "__hepsi"] = hepsi_var

            def toggle_kat(k=kat, hv=hepsi_var, es=elemanlar):
                val = hv.get()
                for ad, _d, _ in es:
                    self.vars[k + ":" + ad].set(val)

            tk.Checkbutton(kf, text="Tümünü işaretle / kaldır", variable=hepsi_var,
                           command=toggle_kat, bg=PANEL, fg=FG, selectcolor="#1e293b",
                           activebackground=PANEL, activeforeground=FG,
                           font=("Arial", 9, "bold")).pack(anchor="w")
            for ad, aciklama, default in elemanlar:
                v = tk.BooleanVar(value=default)
                self.vars[kat + ":" + ad] = v
                cb = tk.Checkbutton(kf, text=ad, variable=v, bg=PANEL, fg=FG,
                                    selectcolor="#1e293b", activebackground=PANEL,
                                    activeforeground=FG, font=("Arial", 10))
                cb.pack(anchor="w", padx=24)
                tk.Label(kf, text="  " + aciklama, fg="#94a3b8", bg=PANEL,
                         font=("Arial", 9)).pack(anchor="w", padx=24)

        btn_frame = tk.Frame(self, bg=BG)
        btn_frame.pack(fill="x", padx=14, pady=12)
        tk.Button(btn_frame, text="Tümünü Seç", bg="#2563eb", fg="#ffffff", relief="flat",
                  font=("Arial", 9, "bold"), padx=12, pady=6,
                  command=self.tumunu_sec).pack(side="left", padx=4)
        tk.Button(btn_frame, text="Temizle", bg="#475569", fg="#ffffff", relief="flat",
                  font=("Arial", 9, "bold"), padx=12, pady=6,
                  command=self.temizle).pack(side="left", padx=4)
        tk.Button(btn_frame, text="Seçilenleri Kur", bg="#16a34a", fg="#ffffff", relief="flat",
                  font=("Arial", 11, "bold"), padx=16, pady=8,
                  command=self.kur).pack(side="right", padx=4)

        self.log = scrolledtext.ScrolledText(self, height=10, bg="#020617", fg="#a7f3d0",
                                             font=("DejaVu Sans Mono", 9), state="disabled")
        self.log.pack(fill="both", expand=True, padx=14, pady=(0, 12))

    def tumunu_sec(self):
        for v in self.vars.values():
            v.set(True)

    def temizle(self):
        for v in self.vars.values():
            v.set(False)

    def yaz(self, metin):
        def _w():
            self.log.configure(state="normal")
            self.log.insert("end", metin)
            self.log.see("end")
            self.log.configure(state="disabled")
        self.after(0, _w)

    def secilen_paketler(self):
        pkgs = []
        for kat, elemanlar in SOFTWARE_GROUPS.items():
            for ad, _a, _d in elemanlar:
                if self.vars[kat + ":" + ad].get():
                    pkgs.append(ad)
        return pkgs

    def kur(self):
        pkgs = self.secilen_paketler()
        if not pkgs:
            messagebox.showinfo("Yazılım Seçimi", "Lütfen en az bir uygulama seçin.")
            return
        listed = ", ".join(pkgs)
        if not messagebox.askyesno("Yazılım Kurulumu",
                                   "Aşağıdaki paketler kurulacak:\n%s\n\nDevam edilsin mi?" % listed):
            return
        self.log.configure(state="normal")
        self.log.delete("1.0", "end")
        self.log.configure(state="disabled")
        cmd = ("export DEBIAN_FRONTEND=noninteractive; "
               "apt-get update && apt-get install -y %s" % " ".join(pkgs))
        self.yaz("\n=== Yazılımlar kuruluyor: %s ===\n" % listed)
        threading.Thread(target=self._calistir, args=(cmd,), daemon=True).start()

    def _calistir(self, cmd):
        prefix = root_prefix()
        try:
            p = subprocess.Popen(prefix + [cmd], stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True)
            for line in p.stdout:
                self.yaz(line)
            kod = p.wait()
        except Exception as hata:
            self.yaz("Hata: %s\n" % hata)
            kod = -1
        self.yaz("--- işlem bitti (kod %s) ---\n" % kod)
        if kod == 0:
            self.after(0, lambda: messagebox.showinfo("Tamamlandı",
                        "Seçilen yazılımlar başarıyla kuruldu."))
        else:
            self.after(0, lambda: messagebox.showwarning("Uyarı",
                        "Kurulum tamamlanamadı veya kısmen başarısız oldu (kod %s)." % kod))


if __name__ == "__main__":
    SoftwarePicker().mainloop()
TORLIS_SOFTWARE_PICKER
chmod +x /usr/bin/torlis-software-picker

# Yazılım Seçimi masaüstü kısayolu
cat << 'DESK_SOFTWARE_PICKER' > /home/live/Desktop/torlis-software-picker.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Yazılım Seçici
Comment=Kurulacak yazılımları seçin ve yükleyin
Exec=/usr/bin/torlis-software-picker
Icon=package-utils
Terminal=false
Categories=System;Settings;
DESK_SOFTWARE_PICKER
chmod +x /home/live/Desktop/torlis-software-picker.desktop
cp /home/live/Desktop/torlis-software-picker.desktop /etc/skel/Desktop/
cp /home/live/Desktop/torlis-software-picker.desktop /usr/share/applications/

# =============================================================================
# YENI BÖLÜM: OYUN KARŞILAMA EKRANI (Görsel oyun giriş ekranı)
# =============================================================================

cat << 'TORLIS_GAMES_WELCOME' > /usr/bin/torlis-games-welcome
#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Torlis OS Oyun Karşılama Ekranı - Görsel oyun giriş ekranı."""
import os
import tkinter as tk
from tkinter import ttk
import subprocess

BG, PANEL, CARD, FG, ACCENT = "#0f172a", "#1e293b", "#162235", "#e2e8f0", "#38bdf8"

GAMES = [
    ("Steam", "steam", "#1b2838", "Oyun kütüphanesi ve mağaza"),
    ("Lutris", "lutris", "#4a90e2", "Tüm platformlardaki oyunları yönetin"),
    ("Heroic Games Launcher", "com.heroicgameslauncher.hgl", "#f46d43", "Epic, GOG ve Amazon oyunları"),
    ("MangoHud", "mangohud", "#ff9900", "FPS ve sıcaklık monitörü"),
    ("GameMode", "gamemode", "#00ff00", "Oyun performans optimizasyonu"),
    ("ProtonUp-Qt", "net.davidotek.pupgui2", "#8e44ad", "Proton-GE sürüm yöneticisi"),
    ("Wine", "wine", "#8a2be2", "Windows uygulamaları için uyumlu katman"),
    ("DXVK", "dxvk", "#00ffff", "DirectX 9/10/11'den Vulkan'a dönüştürücü"),
]

class GamesWelcome(tk.Tk):
    def __init__(self):
        super().__init__()
        self.title("Torlis OS Oyun Karşılama")
        self.geometry("800x600")
        self.configure(bg=BG)
        try:
            self.ikon = tk.PhotoImage(file="/usr/share/pixmaps/torlis-logo.png")
            self.iconphoto(True, self.ikon)
        except tk.TclError:
            self.ikon = None

        tk.Label(self, text="🎮 Oyun Karşılama", font=("Arial", 20, "bold"),
                 fg=ACCENT, bg=BG).pack(pady=(20, 10))
        tk.Label(self, text="Torlis OS oyun ortamınıza hoş geldiniz!",
                 fg="#94a3b8", bg=BG).pack(pady=(0, 20))

        canvas = tk.Canvas(self, bg=BG, highlightthickness=0)
        scroll = tk.Scrollbar(self, orient="vertical", command=canvas.yview)
        self.scroll_frame = tk.Frame(canvas, bg=BG)
        self.scroll_frame.bind("<Configure>", lambda e: canvas.configure(scrollregion=canvas.bbox("all")))
        canvas.create_window((0, 0), window=self.scroll_frame, anchor="nw")
        canvas.configure(yscrollcommand=scroll.set)
        canvas.pack(side="left", fill="both", expand=True, padx=(14, 0), pady=(0, 20))
        scroll.pack(side="right", fill="y", pady=(0, 20))

        for name, cmd, color, desc in GAMES:
            card = tk.Frame(self.scroll_frame, bg=CARD, padx=15, pady=12)
            card.pack(fill="x", padx=14, pady=6)

            tk.Label(card, text=name, font=("Arial", 12, "bold"),
                     fg=FG, bg=CARD).pack(side="left")
            tk.Label(card, text=desc, fg="#94a3b8", bg=CARD,
                     font=("Arial", 9)).pack(side="left", padx=(20, 0))

            tk.Button(card, text="Yükle", bg=color, fg="#ffffff", relief="flat",
                      font=("Arial", 9, "bold"), padx=15, pady=5,
                      command=lambda c=cmd: self.install_game(c)).pack(side="right")

    def install_game(self, pkg):
        subprocess.Popen(["/usr/bin/torlis-notify", "Oyun Yükleniyor",
                          "%s yükleniyor..." % pkg, "applications-games", "normal"])
        cmd = "export DEBIAN_FRONTEND=noninteractive; apt-get update && apt-get install -y %s" % pkg
        subprocess.Popen(["pkexec", "bash", "-c", cmd],
                         stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


if __name__ == "__main__":
    GamesWelcome().mainloop()
TORLIS_GAMES_WELCOME
chmod +x /usr/bin/torlis-games-welcome

# Oyun Karşılama masaüstü kısayolu
cat << 'DESK_GAMES_WELCOME' > /home/live/Desktop/torlis-games-welcome.desktop
[Desktop Entry]
Version=1.0
Type=Application
Name=Oyun Karşılama
Comment=Torlis OS oyun ortamı giriş ekranı
Exec=/usr/bin/torlis-games-welcome
Icon=applications-games
Terminal=false
Categories=Game;
DESK_GAMES_WELCOME
chmod +x /home/live/Desktop/torlis-games-welcome.desktop
cp /home/live/Desktop/torlis-games-welcome.desktop /etc/skel/Desktop/
cp /home/live/Desktop/torlis-games-welcome.desktop /usr/share/applications/

# =============================================================================
# YENI BÖLÜM: PERFORMANS OPTİMİZASYONU (Hızlı açılış ve sistem iyileştirme)
# =============================================================================

# earlyoom yapılandırması - RAM biterse ağır uygulamayı kapat (donmayı önler)
cat << 'TORLIS_EARLYOOM' > /etc/default/earlyoom
EARLYOOM_ARGS="-r 3600 -m 8 -s 8 --avoid '(^|/)(gnome-shell|plasmashell|kwin_x11|Xorg|gdm3|sddm|systemd|Xwayland|calamares|torlis-kurtarma|torlis-panic)$'"
TORLIS_EARLYOOM

# zram optimizasyonu - daha yüksek sıkıştırma oranı
cat << 'TORLIS_ZRAM' > /etc/default/zramswap
ALGO=zstd
PERCENT=75
PRIORITY=100
TORLIS_ZRAM

# Disk I/O zamanlayıcı optimizasyonu (NVMe/SSD için)
cat << 'TORLIS_IOSCHED' > /etc/udev/rules.d/60-torlis-ioschedulers.rules
ACTION=="add|change", KERNEL=="nvme[0-9]*n[0-9]*", ATTR{queue/scheduler}="none", ATTR{bdi/read_ahead_kb}="512"
ACTION=="add|change", KERNEL=="sd[a-z]|mmcblk[0-9]*", ATTR{queue/rotational}=="0", ATTR{queue/scheduler}="mq-deadline", ATTR{bdi/read_ahead_kb}="512"
ACTION=="add|change", KERNEL=="sd[a-z]", ATTR{queue/rotational}=="1", ATTR{queue/scheduler}="bfq"
TORLIS_IOSCHED

# CPU governor - performans modu (her açılışta)
cat << 'TORLIS_CPU_PERF' > /etc/systemd/system/cpu-performance.service
[Unit]
Description=Torlis CPU Performance Optimization
After=sysinit.target power-profiles-daemon.service

[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=-/usr/bin/powerprofilesctl set performance
ExecStart=/bin/bash -c 'for g in /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor; do echo performance > "$$g" 2>/dev/null || true; done'

[Install]
WantedBy=multi-user.target
TORLIS_CPU_PERF
systemctl enable cpu-performance.service || true

# Bellek optimizasyonu
cat << 'TORLIS_MEM_OPT' > /etc/sysctl.d/99-torlis-memory-opt.conf
vm.swappiness=10
vm.vfs_cache_pressure=50
vm.dirty_bytes=268435456
vm.dirty_background_bytes=67108864
vm.dirty_writeback_centisecs=1500
vm.max_map_count=2147483642
vm.page-cluster=0
TORLIS_MEM_OPT

# Ağ optimizasyonu (BBR)
cat << 'TORLIS_NET_OPT' > /etc/sysctl.d/99-torlis-network-opt.conf
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.ipv4.tcp_fastopen=3
net.ipv4.tcp_mtu_probing=1
net.core.rmem_max=16777216
net.core.wmem_max=16777216
net.core.netdev_max_backlog=16384
net.core.somaxconn=8192
TORLIS_NET_OPT

# SDDM otomatik giriş ve hızlı yükleme
cat << 'TORLIS_SDDM' > /etc/sddm.conf.d/torlis-performance.conf
[Autologin]
User=live
Session=plasma.desktop
Relogin=false

[Theme]
Current=breeze

[General]
Numlock=on
TORLIS_SDDM

# Masaüstü efektlerini varsayılan olarak devre dışı bırak (sanal makine ve eski bilgisayarlar için)
cat << 'TORLIS_KWIN' > /etc/xdg/kwinrc
[Compositing]
LatencyPolicy=Low
WindowsBlockCompositing=true
GLPreferBufferSwap=a
AnimationSpeed=0
Enabled=false

[Plugins]
blurEnabled=false
contrastEnabled=false
TORLIS_KWIN

# =============================================================================

exit 0
CHROOT_SCRIPT

$SUDO chroot "$CHROOT" /usr/bin/env KERNEL_BACKPORTS="${KERNEL_BACKPORTS:-0}" DESKTOP="$DESKTOP" \
    /bin/bash /root/torlis-chroot.sh < /dev/null
$SUDO rm -f "$CHROOT/root/torlis-chroot.sh"

# 19. CHROOT MOUNT SÖKME
cleanup

# 20. LIVE ISO DİZİN YAPISI VE SQUASHFS
echo "[*] Live ISO hazırlanıyor..."
$SUDO mkdir -p "$ISO_DIR/live" "$ISO_DIR/boot/grub/i386-pc" "$ISO_DIR/boot/grub/x86_64-efi" \
    "$ISO_DIR/boot/grub/fonts" "$ISO_DIR/EFI/BOOT" "$ISO_DIR/EFI/debian" "$ISO_DIR/.disk"

printf '%s\n' "$EDITION_TITLE - amd64" | $SUDO tee "$ISO_DIR/.disk/info" >/dev/null
: | $SUDO tee "$ISO_DIR/.disk/torlis-1.3-live" >/dev/null
: | $SUDO tee "$ISO_DIR/.disk/base_installable" >/dev/null

KERNEL_FILE=$($SUDO ls -1 "$CHROOT"/boot/vmlinuz-* | sort -V | tail -n1)
INITRD_FILE=$($SUDO ls -1 "$CHROOT"/boot/initrd.img-* | sort -V | tail -n1)
echo "[*] Çekirdek: $(basename "$KERNEL_FILE")  /  Initrd: $(basename "$INITRD_FILE")"
$SUDO cp "$KERNEL_FILE" "$ISO_DIR/live/vmlinuz"
$SUDO cp "$INITRD_FILE" "$ISO_DIR/live/initrd.img"

printf '%s\n' 'proc/*' 'sys/*' 'dev/*' 'run/*' 'tmp/*' | $SUDO tee "$WORK/squashfs-exclude.txt" >/dev/null
COMP_OPTS=(-comp xz -b 1M -Xbcj x86)
if mksquashfs -help 2>&1 | grep -qw zstd; then
    COMP_OPTS=(-comp zstd -Xcompression-level 15 -b 256K)
fi
echo "[*] Sıkıştırma: ${COMP_OPTS[*]}"
$SUDO mksquashfs "$CHROOT" "$ISO_DIR/live/filesystem.squashfs" \
    -noappend "${COMP_OPTS[@]}" -wildcards -ef "$WORK/squashfs-exclude.txt"

# 21. GRUB ISO CONFIG (Varsayılan 0: Doğrudan Mavi Kurulum Ekranı)
GRUB_OS_LABEL="Torlis OS 1.3 KDE Plasma"

cat << GRUB_ISO | $SUDO tee "$ISO_DIR/boot/grub/grub.cfg" >/dev/null
set default=0
set timeout=6

insmod all_video
search --no-floppy --file --set=root /.disk/torlis-1.3-live

insmod gfxterm
insmod gfxmenu
insmod png
insmod jpeg
set gfxmode=1280x720,1024x768,800x600,auto
set gfxpayload=keep
loadfont unicode
loadfont /boot/grub/fonts/unicode.pf2
loadfont /boot/grub/themes/torlis/item.pf2
loadfont /boot/grub/themes/torlis/title.pf2
loadfont /boot/grub/themes/torlis/small.pf2
terminal_output gfxterm
set theme=/boot/grub/themes/torlis/theme.txt
export theme

menuentry "$GRUB_OS_LABEL - Kurulum (Mavi Kurulum Ekranı)" {
    linux /live/vmlinuz boot=live torlis-install quiet splash loglevel=3 vt.global_cursor_default=0 vt.default_red=11,239,52,251,59,167,56,203,71,248,110,253,96,196,125,241 vt.default_grn=18,68,211,191,130,139,189,213,85,113,231,224,165,181,211,245 vt.default_blu=32,68,153,36,246,250,248,225,105,113,183,71,250,253,252,249 mitigations=off nowatchdog nmi_watchdog=0 zswap.enabled=0 transparent_hugepage=madvise split_lock_detect=off preempt=full ---
    initrd /live/initrd.img
}

menuentry "$GRUB_OS_LABEL - Canlı Oturum (Masaüstü)" {
    linux /live/vmlinuz boot=live quiet splash loglevel=3 vt.global_cursor_default=0 vt.default_red=11,239,52,251,59,167,56,203,71,248,110,253,96,196,125,241 vt.default_grn=18,68,211,191,130,139,189,213,85,113,231,224,165,181,211,245 vt.default_blu=32,68,153,36,246,250,248,225,105,113,183,71,250,253,252,249 mitigations=off nowatchdog nmi_watchdog=0 zswap.enabled=0 transparent_hugepage=madvise split_lock_detect=off preempt=full ---
    initrd /live/initrd.img
}

menuentry "$GRUB_OS_LABEL - Kurulum (Güvenli Grafik Modu)" {
    linux /live/vmlinuz boot=live nomodeset torlis-install ---
    initrd /live/initrd.img
}

menuentry "$GRUB_OS_LABEL - Canlı Oturum (Nvidia Sürücü Modu)" {
    linux /live/vmlinuz boot=live quiet splash loglevel=3 vt.default_red=11,239,52,251,59,167,56,203,71,248,110,253,96,196,125,241 vt.default_grn=18,68,211,191,130,139,189,213,85,113,231,224,165,181,211,245 vt.default_blu=32,68,153,36,246,250,248,225,105,113,183,71,250,253,252,249 nvidia-drm.modeset=1 nouveau.modeset=0 mitigations=off nowatchdog zswap.enabled=0 transparent_hugepage=madvise ---
    initrd /live/initrd.img
}

menuentry "$GRUB_OS_LABEL - Canlı Oturum (Güvenli Grafik Modu - nomodeset)" {
    linux /live/vmlinuz boot=live nomodeset ---
    initrd /live/initrd.img
}

menuentry "$GRUB_OS_LABEL - Kurtarma Modu (Sistem & Veri Onarımı)" {
    linux /live/vmlinuz boot=live torlis-recovery quiet splash loglevel=3 vt.global_cursor_default=0 vt.default_red=11,239,52,251,59,167,56,203,71,248,110,253,96,196,125,241 vt.default_grn=18,68,211,191,130,139,189,213,85,113,231,224,165,181,211,245 vt.default_blu=32,68,153,36,246,250,248,225,105,113,183,71,250,253,252,249 mitigations=off nowatchdog nmi_watchdog=0 zswap.enabled=0 transparent_hugepage=madvise split_lock_detect=off preempt=full ---
    initrd /live/initrd.img
}

if [ "\$grub_platform" = "efi" ]; then
    menuentry "UEFI Firmware Ayarları (BIOS Setup)" {
        fwsetup
    }
fi

menuentry "Yeniden Başlat" {
    reboot
}

menuentry "Bilgisayarı Kapat" {
    halt
}
GRUB_ISO

# Bellek testi
if [ -f "$CHROOT/boot/memtest86+x64.bin" ] && [ -f "$CHROOT/boot/memtest86+x64.efi" ]; then
    $SUDO mkdir -p "$ISO_DIR/boot/memtest"
    $SUDO cp "$CHROOT/boot/memtest86+x64.bin" "$CHROOT/boot/memtest86+x64.efi" "$ISO_DIR/boot/memtest/"
    cat << 'MEMTEST_ENTRY' | $SUDO tee -a "$ISO_DIR/boot/grub/grub.cfg" >/dev/null

if [ "$grub_platform" = "efi" ]; then
    menuentry "Bellek Testi (Memtest86+, Secure Boot kapalıyken)" {
        chainloader /boot/memtest/memtest86+x64.efi
    }
else
    menuentry "Bellek Testi (Memtest86+)" {
        linux /boot/memtest/memtest86+x64.bin
    }
fi
MEMTEST_ENTRY
fi

# 22. BOOTLOADER VE XORRISO İLE ISO ÜRETİMİ (BIOS + UEFI Çift Önyükleme)
cat << 'GRUB_EMBED' | $SUDO tee "$WORK/grub-embed.cfg" >/dev/null
insmod part_gpt
insmod part_msdos
insmod iso9660
insmod search_fs_file
search --no-floppy --file --set=root /.disk/torlis-1.3-live
set prefix=($root)/boot/grub
configfile ($root)/boot/grub/grub.cfg
GRUB_EMBED

GRUB_PC_DIR="$CHROOT/usr/lib/grub/i386-pc"
[ -d "$GRUB_PC_DIR" ] && [ -f "$GRUB_PC_DIR/boot_hybrid.img" ] || GRUB_PC_DIR="/usr/lib/grub/i386-pc"
GRUB_EFI_DIR="$CHROOT/usr/lib/grub/x86_64-efi"
[ -d "$GRUB_EFI_DIR" ] || GRUB_EFI_DIR="/usr/lib/grub/x86_64-efi"

EFI_IMG="$ISO_DIR/boot/grub/efi.img"
SB_SHIM="$CHROOT/usr/lib/shim/shimx64.efi.signed"
SB_GRUB="$CHROOT/usr/lib/grub/x86_64-efi-signed/grubx64.efi.signed"
SB_MM="$CHROOT/usr/lib/shim/mmx64.efi.signed"

# UEFI spesifikasyonuna tam uyumlu 32 MiB FAT16 EFI imajı
$SUDO dd if=/dev/zero of="$EFI_IMG" bs=1M count=32 status=none
$SUDO mkfs.vfat -F 16 -n "TORLIS_EFI" "$EFI_IMG" >/dev/null

if [ "${SECURE_BOOT:-1}" = "1" ] && [ -f "$SB_SHIM" ] && [ -f "$SB_GRUB" ]; then
    echo "[*] UEFI: Secure Boot uyumlu önyükleyici kullanılıyor (imzalı shim + GRUB)"
    $SUDO mmd -i "$EFI_IMG" ::EFI ::EFI/BOOT ::EFI/debian ::boot ::boot/grub
    $SUDO mcopy -i "$EFI_IMG" "$SB_SHIM" ::EFI/BOOT/BOOTX64.EFI
    $SUDO mcopy -i "$EFI_IMG" "$SB_GRUB" ::EFI/BOOT/grubx64.efi
    $SUDO mcopy -i "$EFI_IMG" "$SB_GRUB" ::EFI/debian/grubx64.efi
    [ -f "$SB_MM" ] && $SUDO mcopy -i "$EFI_IMG" "$SB_MM" ::EFI/BOOT/mmx64.efi
    $SUDO mcopy -i "$EFI_IMG" "$WORK/grub-embed.cfg" ::EFI/debian/grub.cfg
    $SUDO mcopy -i "$EFI_IMG" "$WORK/grub-embed.cfg" ::EFI/BOOT/grub.cfg
    $SUDO mcopy -i "$EFI_IMG" "$WORK/grub-embed.cfg" ::boot/grub/grub.cfg

    # ISO9660 kökündeki /EFI dizinine de kopyala (UEFI shell / Ventoy / Rufus uyumu)
    $SUDO cp "$SB_SHIM" "$ISO_DIR/EFI/BOOT/BOOTX64.EFI"
    $SUDO cp "$SB_GRUB" "$ISO_DIR/EFI/BOOT/grubx64.efi"
    $SUDO cp "$SB_GRUB" "$ISO_DIR/EFI/debian/grubx64.efi"
    [ -f "$SB_MM" ] && $SUDO cp "$SB_MM" "$ISO_DIR/EFI/BOOT/mmx64.efi"
    $SUDO cp "$WORK/grub-embed.cfg" "$ISO_DIR/EFI/debian/grub.cfg"
    $SUDO cp "$WORK/grub-embed.cfg" "$ISO_DIR/EFI/BOOT/grub.cfg"
else
    echo "[*] UEFI: Bağımsız GRUB EFI önyükleyicisi kullanılıyor (grub-mkstandalone)..."
    $SUDO grub-mkstandalone \
        --format=x86_64-efi \
        --directory="$GRUB_EFI_DIR" \
        --output="$ISO_DIR/EFI/BOOT/BOOTX64.EFI" \
        --locales="" \
        --fonts="" \
        "boot/grub/grub.cfg=$WORK/grub-embed.cfg"
    $SUDO cp "$WORK/grub-embed.cfg" "$ISO_DIR/EFI/BOOT/grub.cfg"
    $SUDO mmd -i "$EFI_IMG" ::EFI ::EFI/BOOT
    $SUDO mcopy -i "$EFI_IMG" "$ISO_DIR/EFI/BOOT/BOOTX64.EFI" ::EFI/BOOT/BOOTX64.EFI
    $SUDO mcopy -i "$EFI_IMG" "$WORK/grub-embed.cfg" ::EFI/BOOT/grub.cfg
fi

$SUDO grub-mkimage \
    -O i386-pc \
    -d "$GRUB_PC_DIR" \
    -o "$WORK/core.img" \
    -p /boot/grub \
    biosdisk iso9660 fat ext2 part_msdos part_gpt normal test boot linux configfile \
    search search_fs_file search_label echo ls cat
$SUDO bash -c "cat '$GRUB_PC_DIR/cdboot.img' '$WORK/core.img' > '$ISO_DIR/boot/grub/i386-pc/eltorito.img'"
$SUDO cp "$GRUB_PC_DIR"/*.mod "$GRUB_PC_DIR"/*.lst "$ISO_DIR/boot/grub/i386-pc/"
$SUDO cp "$GRUB_EFI_DIR"/*.mod "$GRUB_EFI_DIR"/*.lst "$ISO_DIR/boot/grub/x86_64-efi/"

if [ -d "$CHROOT/boot/grub/themes/torlis" ]; then
    $SUDO mkdir -p "$ISO_DIR/boot/grub/themes"
    $SUDO cp -r "$CHROOT/boot/grub/themes/torlis" "$ISO_DIR/boot/grub/themes/"
fi

for uf in "$CHROOT/usr/share/grub/unicode.pf2" "$CHROOT/boot/grub/fonts/unicode.pf2" "/usr/share/grub/unicode.pf2"; do
    if [ -f "$uf" ]; then
        $SUDO cp "$uf" "$ISO_DIR/boot/grub/unicode.pf2"
        $SUDO cp "$uf" "$ISO_DIR/boot/grub/fonts/unicode.pf2"
        break
    fi
done

$SUDO xorriso -as mkisofs \
    -iso-level 3 \
    -full-iso9660-filenames \
    -r -J -joliet-long \
    -volid "TORLIS_OS_1_1" \
    --grub2-mbr "$GRUB_PC_DIR/boot_hybrid.img" \
    -b boot/grub/i386-pc/eltorito.img \
    -no-emul-boot -boot-load-size 4 -boot-info-table --grub2-boot-info \
    -c boot/boot.catalog \
    -eltorito-alt-boot \
    -e boot/grub/efi.img \
    -no-emul-boot \
    -isohybrid-gpt-basdat \
    -o "$PWD/$ISO_NAME" \
    "$ISO_DIR"

$SUDO chown "$(id -u):$(id -g)" "$PWD/$ISO_NAME"

echo "[*] ISO önyükleme kayıtları doğrulanıyor..."
xorriso -indev "$PWD/$ISO_NAME" -report_el_torito plain -report_system_area plain 2>&1 || true

echo "================================="
echo " $EDITION_TITLE ISO BAŞARIYLA ÜRETİLDİ!"
echo " Günlük dosyası: build-torlis.log"
echo " Çıktı: $ISO_NAME  ($(du -h "$PWD/$ISO_NAME" | cut -f1))"
echo " Test:  qemu-system-x86_64 -m 4096 -enable-kvm -cdrom \"$ISO_NAME\""
echo "================================="
