#!/usr/bin/env bash
# z440-debian-setup: richtet eine frische Debian-13-Installation (trixie) auf der
# HP Z440 mit Quadro K2200 (GM107, Maxwell) für reinen Fernzugriff ein.
#
#   - APT-Quellen: contrib/non-free ergänzen (Spiegel vom Installer bleibt, z. B. init7)
#   - NVIDIA-Treiber aus trixie (550er-Zweig, unterstützt Maxwell); kein Pinning,
#     Debian stable wechselt nur auf Zweige, die die Hardware weiter unterstützen
#   - NVENC/CUDA-Bibliotheken für Hardware-Kodierung in gnome-remote-desktop
#   - GDM mit Wayland auf NVIDIA (Voraussetzung für Remote Login)
#   - gnome-remote-desktop im System-Modus ("Remote Login" per RDP, headless)
#   - Ruhezustand systemweit abgeschaltet (Maschine bleibt per SSH/RDP erreichbar)
#
# Idempotent: kann mehrfach laufen. Geänderte Dateien werden als *.z440.bak gesichert.
#
# Aufruf:
#   sudo ./setup.sh                 # fragt RDP-Benutzer und -Passwort ab
#   sudo ./setup.sh --skip-nvidia   # nouveau behalten, kein proprietärer Treiber
#   sudo ./setup.sh --reboot        # am Ende automatisch neu starten
#
# RDP-Zugangsdaten nicht-interaktiv:  sudo RDP_USER=... RDP_PASSWORD=... ./setup.sh
#                    oder per Datei:  sudo RDP_USER=... RDP_PASSWORD_FILE=/root/rdp-pw ./setup.sh

set -euo pipefail

MIRROR="http://mirror.init7.net"
LOG=/var/log/z440-setup.log
SKIP_NVIDIA=0
DO_REBOOT=0

for arg in "$@"; do
  case "$arg" in
    --skip-nvidia) SKIP_NVIDIA=1 ;;
    --reboot)      DO_REBOOT=1 ;;
    -h|--help)     sed -n '2,22p' "$0"; exit 0 ;;
    *) echo "Unbekannte Option: $arg" >&2; exit 2 ;;
  esac
done

[[ $EUID -eq 0 ]] || { echo "Bitte mit sudo ausführen." >&2; exit 1; }

exec > >(tee -a "$LOG") 2>&1
echo
echo "===== z440-setup $(date -Is) ====="

step() { echo; echo ">>> $*"; }
warn() { echo "WARNUNG: $*" >&2; }

backup() {  # einmalige Sicherung der Originaldatei
  local f=$1
  [[ -e $f && ! -e $f.z440.bak ]] && cp -a "$f" "$f.z440.bak"
  return 0
}

# Setzt key=value im Abschnitt [section] einer INI/Keyfile-Datei.
# Ersetzt einen vorhandenen (auch auskommentierten) Schlüssel im Abschnitt,
# legt Abschnitt bzw. Schlüssel sonst an. Keine doppelten Abschnitte.
ini_set() {
  local file=$1 section=$2 key=$3 value=$4 tmp
  backup "$file"
  touch "$file"
  tmp=$(mktemp)
  awk -v sec="[$section]" -v key="$key" -v val="$value" '
    function flush() { if (insec && !done) { print key "=" val; done=1 } }
    /^\[.*\]$/ { flush(); insec = ($0 == sec); if (insec) seen=1; print; next }
    insec && $0 ~ "^#?[[:space:]]*" key "[[:space:]]*=" { if (!done) { print key "=" val; done=1 }; next }
    { print }
    END { flush(); if (!seen) { print ""; print sec; print key "=" val } }
  ' "$file" > "$tmp"
  cat "$tmp" > "$file"
  rm -f "$tmp"
}

export DEBIAN_FRONTEND=noninteractive

# ---------------------------------------------------------------------------
step "Vorprüfungen"
. /etc/os-release
if [[ ${VERSION_CODENAME:-} != trixie ]]; then
  echo "Erwartet Debian 13 (trixie), gefunden: ${PRETTY_NAME:-?}" >&2
  exit 1
fi
if lspci -nn | grep -q '10de:13ba'; then
  echo "Quadro K2200 (10de:13ba) gefunden."
else
  warn "Keine Quadro K2200 gefunden - Skript ist für die Z440 gedacht."
fi
if command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null | grep -qi 'enabled'; then
  warn "Secure Boot ist aktiv - das DKMS-Modul von NVIDIA wird ohne MOK-Signatur nicht laden."
fi

# ---------------------------------------------------------------------------
step "RDP-Zugangsdaten"
RDP_USER=${RDP_USER:-${SUDO_USER:-}}
if [[ -z ${RDP_PASSWORD:-} && -n ${RDP_PASSWORD_FILE:-} ]]; then
  RDP_PASSWORD=$(head -n1 "$RDP_PASSWORD_FILE")
fi
if [[ -z ${RDP_PASSWORD:-} ]]; then
  if [[ -t 0 ]]; then
    read -r -p "RDP-Benutzername [${RDP_USER}]: " in; RDP_USER=${in:-$RDP_USER}
    while :; do
      read -r -s -p "RDP-Passwort: " p1; echo
      read -r -s -p "RDP-Passwort wiederholen: " p2; echo
      [[ -n $p1 && $p1 == "$p2" ]] && break
      echo "Leer oder ungleich, nochmals."
    done
    RDP_PASSWORD=$p1
  else
    echo "Kein Terminal: RDP_USER und RDP_PASSWORD als Umgebungsvariablen setzen." >&2
    exit 1
  fi
fi
[[ -n $RDP_USER ]] || { echo "RDP_USER fehlt." >&2; exit 1; }
echo "RDP-Benutzer: $RDP_USER (Passwort ist eine eigene RDP-Anmeldung, danach folgt der normale GDM-Login)"


# ---------------------------------------------------------------------------
step "Ruhezustand abschalten (zuerst, damit die Maschine während apt wach bleibt)"
systemctl mask sleep.target suspend.target hibernate.target hybrid-sleep.target suspend-then-hibernate.target
POWER_KEYS="sleep-inactive-ac-type='nothing'
sleep-inactive-battery-type='nothing'"
# Login-Bildschirm (Debian kompiliert diese Datei beim GDM-Start)
for k in sleep-inactive-ac-type sleep-inactive-battery-type; do
  ini_set /etc/gdm3/greeter.dconf-defaults org/gnome/settings-daemon/plugins/power "$k" "'nothing'"
done
# Benutzersitzungen
mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
[[ -e /etc/dconf/profile/user ]] || printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
cat > /etc/dconf/db/local.d/00-z440-power <<EOF
# Verwaltet von z440-setup
[org/gnome/settings-daemon/plugins/power]
$POWER_KEYS
EOF
command -v dconf >/dev/null && dconf update || warn "dconf fehlt, Benutzer-Defaults werden nach Installation von dconf-cli aktiv"

# ---------------------------------------------------------------------------
step "APT-Quellen: contrib und non-free ergänzen"
# Vorhandene Einträge (vom Installer, z. B. mirror.init7.net) bleiben unverändert,
# es werden nur fehlende Komponenten an aktive Debian-Zeilen angehängt.
add_components() {
  local f=$1
  backup "$f"
  awk '
    function add(line,   c, n, i, comps) {
      n = split("main contrib non-free non-free-firmware", comps, " ")
      for (i = 1; i <= n; i++) {
        c = comps[i]
        if (line !~ ("(^|[[:space:]])" c "([[:space:]]|$)")) line = line " " c
      }
      return line
    }
    /^[[:space:]]*deb(-src)?[[:space:]]/ && / main([[:space:]]|$)/ { print add($0); next }
    /^Components:/ && / main([[:space:]]|$)/                       { print add($0); next }
    { print }
  ' "$f" > "$f.z440.tmp"
  cat "$f.z440.tmp" > "$f"
  rm -f "$f.z440.tmp"
}
shopt -s nullglob
for f in /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
  [[ -s $f ]] && add_components "$f"
done
shopt -u nullglob

# Nur falls gar keine trixie-Quelle aktiv ist (z. B. Installation ohne Netz-Spiegel):
# init7 als Standard eintragen.
if ! grep -qsE '^[[:space:]]*(deb[[:space:]].*[[:space:]]trixie([[:space:]]|$)|Suites:.*(^|[[:space:]])trixie([[:space:]]|$))' \
     /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; then
  warn "Keine trixie-Quelle gefunden, trage ${MIRROR} ein."
  cat > /etc/apt/sources.list.d/debian.sources <<EOF
# Angelegt von z440-setup
Types: deb
URIs: ${MIRROR}/debian/
Suites: trixie trixie-updates
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: http://security.debian.org/debian-security/
Suites: trixie-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF
fi
grep -hsE '^[[:space:]]*deb|^(URIs|Suites|Components):' /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources || true

# Früher gesetztes Pinning entfernen: es würde Sicherheitsupdates bei einem
# Zweigwechsel in trixie (z. B. 550 -> 580) blockieren. check.sh warnt stattdessen.
rm -f /etc/apt/preferences.d/90-nvidia-pin

apt-get update
apt-get -y full-upgrade

# ---------------------------------------------------------------------------
step "Basispakete"
apt-get -y install --no-install-recommends \
  git curl openssl smartmontools pciutils dconf-cli
apt-get -y install gnome-remote-desktop

# ---------------------------------------------------------------------------
if [[ $SKIP_NVIDIA -eq 0 ]]; then
  step "NVIDIA-Treiber"
  apt-get -y install nvidia-detect
  if ! nvidia-detect 2>/dev/null | grep -Eq '^\s*nvidia-driver\s*$'; then
    nvidia-detect || true
    echo "nvidia-detect empfiehlt nicht 'nvidia-driver' - Abbruch vor der Treiberinstallation." >&2
    exit 1
  fi
  apt-get -y install \
    linux-headers-amd64 nvidia-driver nvidia-kernel-dkms nvidia-smi \
    nvidia-suspend-common nvidia-vulkan-icd libcuda1 libnvidia-encode1

  # Debian nennt die Module je nach Variante nvidia bzw. nvidia-current;
  # Optionen für nicht vorhandene Module ignoriert modprobe.
  cat > /etc/modprobe.d/z440-nvidia.conf <<'EOF'
# Verwaltet von z440-setup
blacklist nouveau
options nouveau modeset=0
# KMS für Wayland/GDM
options nvidia-drm modeset=1 fbdev=1
options nvidia-current-drm modeset=1 fbdev=1
# Von GDM (61-gdm.rules) verlangt, sonst wird Wayland auf NVIDIA abgeschaltet
options nvidia NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp
options nvidia-current NVreg_PreserveVideoMemoryAllocations=1 NVreg_TemporaryFilePath=/var/tmp
EOF
  # Ebenfalls von 61-gdm.rules geprüft
  for s in nvidia-suspend nvidia-resume nvidia-hibernate; do
    systemctl enable "$s.service" 2>/dev/null || warn "$s.service nicht vorhanden"
  done
  update-initramfs -u
else
  step "NVIDIA übersprungen (--skip-nvidia), nouveau bleibt aktiv"
fi

# ---------------------------------------------------------------------------
step "GDM: Wayland erzwingen (Remote Login braucht Wayland)"
ini_set /etc/gdm3/daemon.conf daemon WaylandEnable true
# ---------------------------------------------------------------------------
step "gnome-remote-desktop: Remote Login (RDP, Port 3389)"
GRD_HOME=$(getent passwd gnome-remote-desktop | cut -d: -f6)
GRD_HOME=${GRD_HOME:-/var/lib/gnome-remote-desktop}
install -d -o gnome-remote-desktop -g gnome-remote-desktop -m 0700 "$GRD_HOME"
if [[ ! -s $GRD_HOME/rdp-tls.crt ]]; then
  openssl req -new -newkey rsa:4096 -days 3650 -nodes -x509 \
    -subj "/CN=$(hostname -f 2>/dev/null || hostname)" \
    -keyout "$GRD_HOME/rdp-tls.key" -out "$GRD_HOME/rdp-tls.crt"
  chown gnome-remote-desktop:gnome-remote-desktop "$GRD_HOME"/rdp-tls.*
  chmod 0600 "$GRD_HOME/rdp-tls.key"
fi
grdctl --system rdp set-tls-key  "$GRD_HOME/rdp-tls.key"
grdctl --system rdp set-tls-cert "$GRD_HOME/rdp-tls.crt"
grdctl --system rdp set-credentials "$RDP_USER" "$RDP_PASSWORD"
grdctl --system rdp enable
systemctl enable gnome-remote-desktop.service
systemctl restart gnome-remote-desktop.service || warn "Start erst nach dem Neustart möglich"
unset RDP_PASSWORD

echo "TLS-Fingerprint (beim ersten Verbinden vergleichen):"
openssl x509 -in "$GRD_HOME/rdp-tls.crt" -noout -fingerprint -sha256

# ---------------------------------------------------------------------------
step "Fertig"
cat <<EOF
Log: $LOG
Nach dem Neustart prüfen:  sudo ./check.sh
RDP-Client auf $(hostname -I | awk '{print $1}'):3389 richten
(Windows: mstsc, macOS: Windows App, Linux: Remmina).
EOF

if [[ $DO_REBOOT -eq 1 ]]; then
  echo "Neustart in 5 s ..."; sleep 5; systemctl reboot
else
  echo "Neustart nötig:  sudo reboot"
fi
