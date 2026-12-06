#!/usr/bin/env bash
# Richtet ein frisches Debian 13 (netinst mit GNOME + SSH) auf der HP Z440 mit
# Quadro K2200 für Fernzugriff ein: NVIDIA-Treiber, GNOME Remote Login per RDP,
# kein Ruhezustand. Aufruf: sudo bash setup.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Bitte mit sudo ausführen." >&2; exit 1; }

# RDP-Login: aufrufender Benutzer mit Zufallspasswort (bleibt bei erneutem Lauf gleich)
RDP_USER=${SUDO_USER:?Bitte als normaler Benutzer mit sudo aufrufen}
PW=/root/rdp-password
[[ -s $PW ]] || (umask 077; openssl rand -base64 18 | tr -d '/+=' > "$PW")

# Ruhezustand aus (zuerst, damit die Maschine während apt wach bleibt)
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target

# contrib/non-free zu den Quellen von netinst ergänzen
sed -i -E '/^deb/ { / contrib( |$)/! s/$/ contrib/; / non-free( |$)/! s/$/ non-free/ }' /etc/apt/sources.list
apt-get update
DEBIAN_FRONTEND=noninteractive apt-get -y full-upgrade

# NVIDIA 550 (Maxwell) mit NVENC; suspend-common + Optionen braucht GDM für Wayland
DEBIAN_FRONTEND=noninteractive apt-get -y install \
  linux-headers-amd64 nvidia-driver nvidia-smi nvidia-suspend-common \
  nvidia-vulkan-icd libcuda1 libnvidia-encode1
cat > /etc/modprobe.d/z440-nvidia.conf <<'EOF'
options nvidia NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp
options nvidia-current NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp
options nvidia-drm modeset=1 fbdev=1
options nvidia-current-drm modeset=1 fbdev=1
EOF
systemctl enable nvidia-suspend nvidia-resume nvidia-hibernate
update-initramfs -u

# GDM: Wayland (Remote Login braucht Wayland)
sed -i 's/^#\?WaylandEnable=.*/WaylandEnable=true/' /etc/gdm3/daemon.conf

# gnome-remote-desktop: Remote Login per RDP auf Port 3389
D=/var/lib/gnome-remote-desktop
install -d -o gnome-remote-desktop -g gnome-remote-desktop -m 700 "$D"
if [[ ! -s $D/rdp-tls.crt ]]; then
  openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 -subj "/CN=$(hostname)" \
    -keyout "$D/rdp-tls.key" -out "$D/rdp-tls.crt"
  chown gnome-remote-desktop: "$D"/rdp-tls.*
  chmod 600 "$D/rdp-tls.key"
fi
grdctl --system rdp set-tls-key "$D/rdp-tls.key"
grdctl --system rdp set-tls-cert "$D/rdp-tls.crt"
grdctl --system rdp set-credentials "$RDP_USER" "$(cat "$PW")"
grdctl --system rdp enable
systemctl enable gnome-remote-desktop

echo
openssl x509 -in "$D/rdp-tls.crt" -noout -fingerprint -sha256
echo "RDP: $(hostname -I | awk '{print $1}'):3389  Benutzer: $RDP_USER  Passwort: $(cat "$PW")"
echo "Passwort steht auch in $PW. Fertig - jetzt: sudo reboot"
