#!/usr/bin/env bash
# Nur lesend, nach setup.sh und Neustart. Aufruf: sudo bash check.sh
chk() { if eval "$2" >/dev/null 2>&1; then echo "[OK]   $1"; else echo "[FEHL] $1"; fi; }

chk "Treiber nvidia aktiv"          "lspci -k -d 10de: | grep -q 'in use: nvidia'"
chk "nvidia-drm modeset=Y"          "grep -q Y /sys/module/nvidia*drm/parameters/modeset"
chk "GDM läuft mit Wayland"         "loginctl show-session \$(loginctl list-sessions --no-legend | awk '/greeter/{print \$1}') -p Type | grep -q wayland"
chk "Ruhezustand maskiert"          "[ \$(systemctl is-enabled suspend.target) = masked ]"
chk "gnome-remote-desktop läuft"    "systemctl is-active gnome-remote-desktop"
chk "RDP-Port 3389 offen"           "ss -ltn | grep -q ':3389 '"
chk "nvidia-driver < 590 (Maxwell)" "[ \$(apt-cache policy nvidia-driver | awk '/Candidate:|Installationskandidat:/{split(\$2,v,\".\"); print v[1]}') -lt 590 ]"

nvidia-smi --query-gpu=name,driver_version,temperature.gpu --format=csv,noheader 2>/dev/null
journalctl -b -q --no-pager -u gnome-remote-desktop | grep -iE 'nvenc|cuda' | tail -3
