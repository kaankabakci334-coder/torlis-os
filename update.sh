#!/bin/bash
# Torlis OS GitHub Otomatik Onarım + Yılbaşı Güncellemesi
rm -f /etc/apt/sources.list.d/torlis.list
cat << 'SOURCES' > /etc/apt/sources.list
deb http://deb.debian.org/debian bookworm main contrib non-free non-free-firmware
deb http://deb.debian.org/debian bookworm-updates main contrib non-free non-free-firmware
deb http://security.debian.org/debian-security bookworm-security main contrib non-free non-free-firmware
SOURCES
dpkg --configure -a >/dev/null 2>&1 || true
apt-get clean >/dev/null 2>&1 || true
apt-get update -o Acquire::Retries=3 >/dev/null 2>&1 || true

# Masaüstü kar efektini kurulu kullanıcı için hemen başlat
for u_dir in /home/*; do
    [ -d "$u_dir" ] || continue
    u_name="$(basename "$u_dir")"
    if [ -x /usr/bin/torlis-yilbasi-kar ]; then
        su - "$u_name" -c "DISPLAY=:0 nohup /usr/bin/torlis-yilbasi-kar >/dev/null 2>&1 &" || true
    fi
done
exit 0
