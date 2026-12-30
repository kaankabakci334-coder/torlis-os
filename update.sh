#!/bin/bash
# Torlis OS GitHub Otomatik Onarım + Yılbaşı Güncellemesi
rm -f /etc/apt/sources.list.d/torlis.list
dpkg --purge torlis-xfce-mod >/dev/null 2>&1 || true
apt-get -y -f install >/dev/null 2>&1 || true
dpkg --configure -a >/dev/null 2>&1 || true
apt-get clean >/dev/null 2>&1 || true

for u_dir in /home/*; do
    [ -d "$u_dir" ] || continue
    u_name="$(basename "$u_dir")"
    if [ -x /usr/bin/torlis-yilbasi-kar ]; then
        su - "$u_name" -c "DISPLAY=:0 nohup /usr/bin/torlis-yilbasi-kar >/dev/null 2>&1 &" || true
    fi
done
exit 0
