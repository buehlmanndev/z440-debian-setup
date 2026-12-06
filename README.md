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

Ein Monitor ist nach der Installation nicht nötig.

## 2. Setup ausführen (per SSH)

```sh
sudo apt install -y git
git clone <repo-url> z440-debian-setup
cd z440-debian-setup
sudo ./setup.sh        # fragt RDP-Benutzer und -Passwort ab
sudo reboot
sudo ./check.sh        # nach dem Neustart
```

Das Skript richtet ein:

- APT-Quellen über init7, inklusive `contrib` und `non-free`
- NVIDIA 550 mit Pinning (Maxwell-Support) und NVENC
- GDM mit Wayland
- gnome-remote-desktop im Modus Remote Login
- Ruhezustand aus

Das Log liegt unter `/var/log/z440-setup.log`.

## 3. Verbinden

Mit einem RDP-Client auf `<ip>:3389` verbinden:

- Windows: `mstsc`
- macOS: Windows App
- Linux: Remmina

Zuerst kommt die RDP-Anmeldung aus dem Setup, danach der normale GDM-Login. Beim ersten Verbinden den TLS-Fingerprint mit der Ausgabe des Setups vergleichen.

Ohne proprietären Treiber: `sudo ./setup.sh --skip-nvidia`. Dann bleibt nouveau aktiv, es gibt keine Hardware-Kodierung, und die GNOME-Sitzung kann einfrieren.
