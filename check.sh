#!/usr/bin/env bash
# Nur lesend: prüft nach setup.sh + Neustart, ob alles läuft.
# Aufruf: sudo ./check.sh

ok()   { printf '  [OK]   %s\n' "$*"; }
bad()  { printf '  [FEHL] %s\n' "$*"; }
info() { printf '  [i]    %s\n' "$*"; }

echo "== Treiber"
drv=$(lspci -nnk -d 10de:13ba | awk -F': ' '/Kernel driver in use/{print $2}')
[[ $drv == nvidia* ]] && ok "Kernel-Treiber: $drv" || bad "Kernel-Treiber: ${drv:-keiner} (erwartet nvidia)"
command -v nvidia-smi >/dev/null && nvidia-smi --query-gpu=name,driver_version,temperature.gpu --format=csv,noheader \
  | sed 's/^/  [i]    /'
for p in /sys/module/nvidia_drm/parameters/modeset /sys/module/nvidia_current_drm/parameters/modeset; do
  [[ -r $p ]] && { [[ $(cat "$p") == Y ]] && ok "nvidia-drm modeset=Y" || bad "nvidia-drm modeset=$(cat "$p")"; }
done
grep -q 'PreserveVideoMemoryAllocations: 1' /proc/driver/nvidia/params 2>/dev/null \
  && ok "PreserveVideoMemoryAllocations=1" || bad "PreserveVideoMemoryAllocations nicht 1"
lsmod | grep -q '^nouveau' && bad "nouveau ist geladen" || ok "nouveau nicht geladen"

echo "== APT"
apt-cache policy nvidia-driver | sed -n '2,3p' | sed 's/^ */  [i]    /'
cand=$(apt-cache policy nvidia-driver | awk '/Installationskandidat:|Candidate:/{print $2}')
major=${cand%%.*}
if [[ $major =~ ^[0-9]+$ && $major -ge 590 ]]; then
  bad "Angebotener nvidia-driver $cand: ab 590 keine Maxwell-Unterstützung mehr"
else
  ok "Angebotener nvidia-driver ${cand:-?} unterstützt Maxwell"
fi
if command -v nvidia-detect >/dev/null; then
  nvidia-detect 2>/dev/null | grep -Eq '^\s*nvidia-driver\s*$' \
    && ok "nvidia-detect empfiehlt nvidia-driver" \
    || bad "nvidia-detect empfiehlt ein anderes Paket: $(nvidia-detect 2>/dev/null | grep -E '^\s+nvidia' | xargs)"
fi
[[ -e /etc/apt/preferences.d/90-nvidia-pin ]] && bad "Altes NVIDIA-Pinning noch vorhanden (setup.sh erneut ausführen)"

echo "== GDM / Wayland"
systemctl is-active -q gdm && ok "gdm läuft" || bad "gdm läuft nicht"
if [[ -r /run/gdm3/custom.conf ]] && grep -q 'WaylandEnable=false' /run/gdm3/custom.conf; then
  bad "udev-Regel von GDM hat Wayland abgeschaltet (/run/gdm3/custom.conf)"
else
  ok "Wayland nicht durch GDM-Regel abgeschaltet"
fi
loginctl list-sessions --no-legend | while read -r id _ user _; do
  t=$(loginctl show-session "$id" -p Type --value); c=$(loginctl show-session "$id" -p Class --value)
  [[ $t == wayland || $t == x11 ]] && info "Session $id ($user, $c): $t"
done

echo "== Ruhezustand"
[[ $(systemctl is-enabled suspend.target 2>/dev/null) == masked ]] && ok "suspend.target maskiert" || bad "suspend.target nicht maskiert"

echo "== gnome-remote-desktop"
systemctl is-active -q gnome-remote-desktop && ok "Dienst läuft" || bad "Dienst läuft nicht"
grdctl --system status 2>/dev/null | sed 's/^/  [i]    /'
ss -ltn 2>/dev/null | grep -q ':3389 ' && ok "Port 3389 offen" || bad "Port 3389 nicht offen"
journalctl -b -q --no-pager -u gnome-remote-desktop 2>/dev/null \
  | grep -iE 'nvenc|cuda|vaapi|vulkan|hardware' | tail -5 | sed 's/^/  [i]    /'
echo "  (NVENC-Hinweise erscheinen erst nach der ersten RDP-Verbindung)"
