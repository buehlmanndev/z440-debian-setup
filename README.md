# z440-debian-setup

Einrichtung von Debian 13 (trixie) auf der HP Z440 mit Quadro K2200, für reinen Fernzugriff per SSH und RDP.

## 1. Debian installieren

- Netinst-ISO von debian.org, UEFI, Secure Boot im BIOS **aus**.
- Spiegelserver: Land *Schweiz*, `mirror.init7.net`.
- Root-Passwort leer lassen, damit der erste Benutzer `sudo` bekommt.
- Softwareauswahl (tasksel):
  - [x] Debian desktop environment
  - [x] GNOME
  - [x] SSH server
  - [x] standard system utilities

## 2. Setup ausführen (per SSH)

```sh
sudo apt install -y curl
curl -fsSLO https://raw.githubusercontent.com/buehlmanndev/z440-debian-setup/main/setup.sh
sudo bash setup.sh     # zeigt am Ende RDP-Benutzer und Zufallspasswort
sudo reboot
```

Ohne `curl`, mit dem vorinstallierten `wget`:

```sh
wget https://raw.githubusercontent.com/buehlmanndev/z440-debian-setup/main/setup.sh
```

Prüfen nach dem Neustart:

```sh
curl -fsSLO https://raw.githubusercontent.com/buehlmanndev/z440-debian-setup/main/check.sh
sudo bash check.sh
```

Das Skript richtet ein:

- APT-Quellen: `contrib` und `non-free` ergänzen. Der Spiegel aus dem Installer (init7) bleibt.
- NVIDIA-Treiber aus trixie (550er-Zweig, unterstützt Maxwell) und NVENC
- GDM mit Wayland
- gnome-remote-desktop im Modus Remote Login
- Ruhezustand aus

Das Skript darf mehrfach laufen.

## 3. Verbinden

Mit einem RDP-Client auf `<ip>:3389` verbinden:

- Windows: `mstsc`
- macOS: Windows App
- Linux: Remmina

Zuerst kommt die RDP-Anmeldung (dein Benutzer, Passwort aus der Setup-Ausgabe bzw. `sudo cat /root/rdp-password`), danach der normale GDM-Login. Beim ersten Verbinden den TLS-Fingerprint mit der Ausgabe des Setups vergleichen.

RDP-Passwort ändern:

```sh
sudo grdctl --system rdp set-credentials <benutzer> <passwort>
```

## 4. Arbeitsumgebung (nach dem Neustart)

```sh
curl -fsSLO https://raw.githubusercontent.com/buehlmanndev/z440-debian-setup/main/apps.sh
sudo bash apps.sh
```

Installiert für den aufrufenden Benutzer:

- git (fragt zu Beginn nach Name und E-Mail) und GitHub CLI (`gh`, offizielles Repo)
- Google Chrome und Visual Studio Code (offizielle .deb, Updates über `apt`)
- Docker Engine und Docker Compose aus dem offiziellen Docker-Repo, Benutzer in Gruppe `docker`
- IntelliJ IDEA in `/opt/idea` (aktualisiert sich selbst)
- Claude Code (`claude`) und opencode (`opencode`)
- BMAD-Method: Node.js 24 (NodeSource) und uv. BMAD selbst gehört ins Projekt: `cd <projekt> && bmad-init`, danach im Agenten `bmad setup`
- Dock wie bei Ubuntu: links, immer sichtbar, mit festen Favoriten und allen offenen Programmen

Danach ab- und wieder anmelden bzw. RDP neu verbinden.
