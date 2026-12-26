#!/usr/bin/env bash
# Torlis OS GitHub Güncelleme Betiği (Sürüm 1.4)
echo "1.4" > /etc/torlis-version
if [ -x /usr/bin/torlis-notify ]; then
    /usr/bin/torlis-notify "Torlis OS 1.4 Güncellendi" "GitHub güncellemesi ve Sistem Test Merkezi başarıyla kuruldu." "emblem-default" "normal" || true
fi
