#!/usr/bin/env bash
# Nach setup.sh + Neustart: Arbeitsumgebung für den aufrufenden Benutzer.
# git (fragt nach Name/E-Mail), GitHub CLI, Google Chrome, Visual Studio Code, Docker + Compose,
# IntelliJ IDEA, Claude Code, opencode, BMAD-Method (Node.js 24, uv, bmad-init) und
# ein Dock wie bei Ubuntu (links, immer sichtbar, Favoriten + offene Programme).
# Aufruf: sudo bash apps.sh
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Bitte mit sudo ausführen." >&2; exit 1; }
U=${SUDO_USER:?Bitte als normaler Benutzer mit sudo aufrufen}
export DEBIAN_FRONTEND=noninteractive
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT

# Fragen zuerst, danach läuft alles ohne Eingriff (Enter behält den bisherigen Wert)
gitcfg() { command -v git >/dev/null && sudo -u "$U" -H git config --global "$1" || true; }
read -r -p "git user.name [$(gitcfg user.name)]: " GIT_NAME
read -r -p "git user.email [$(gitcfg user.email)]: " GIT_EMAIL
GIT_NAME=${GIT_NAME:-$(gitcfg user.name)}
GIT_EMAIL=${GIT_EMAIL:-$(gitcfg user.email)}

apt-get update
apt-get -y install curl git gnome-shell-extension-dashtodock
[[ -n $GIT_NAME ]]  && sudo -u "$U" -H git config --global user.name "$GIT_NAME"
[[ -n $GIT_EMAIL ]] && sudo -u "$U" -H git config --global user.email "$GIT_EMAIL"

# Chrome und VS Code: offizielle .deb, tragen ihre APT-Quelle für Updates selbst ein
curl -fL -o "$T/chrome.deb" https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
echo "code code/add-microsoft-repo boolean true" | debconf-set-selections
curl -fL -o "$T/code.deb" "https://update.code.visualstudio.com/latest/linux-deb-x64/stable"
apt-get -y install "$T/chrome.deb" "$T/code.deb"

# Docker Engine + Compose, GitHub CLI und Node.js 24 aus den offiziellen Repos (aktueller als Debian)
install -m 0755 -d /etc/apt/keyrings
curl -fsSL https://download.docker.com/linux/debian/gpg -o /etc/apt/keyrings/docker.asc
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian trixie stable" \
  > /etc/apt/sources.list.d/docker.list
curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg -o /etc/apt/keyrings/githubcli.gpg
chmod 644 /etc/apt/keyrings/githubcli.gpg
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/githubcli.gpg] https://cli.github.com/packages stable main" \
  > /etc/apt/sources.list.d/github-cli.list
curl -fsSL https://deb.nodesource.com/gpgkey/nodesource-repo.gpg.key -o /etc/apt/keyrings/nodesource.asc
echo "deb [arch=amd64 signed-by=/etc/apt/keyrings/nodesource.asc] https://deb.nodesource.com/node_24.x nodistro main" \
  > /etc/apt/sources.list.d/nodesource.list
apt-get update
apt-get -y install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin gh nodejs
usermod -aG docker "$U"   # docker ohne sudo (Gruppe docker = root-gleichwertig)

# IntelliJ IDEA nach /opt/idea, gehört dem Benutzer, damit die IDE sich selbst aktualisiert
if [[ ! -d /opt/idea ]]; then
  curl -fL -o "$T/idea.tar.gz" "https://data.services.jetbrains.com/products/download?code=IIU&platform=linux"
  # erst vollständig entpacken, dann umbenennen: kein halbes /opt/idea bei Abbruch
  rm -rf /opt/.idea-tmp && mkdir /opt/.idea-tmp
  tar -xzf "$T/idea.tar.gz" -C /opt/.idea-tmp --strip-components=1
  chown -R "$U": /opt/.idea-tmp
  mv /opt/.idea-tmp /opt/idea
fi
IDEA=/opt/idea/bin/idea; [[ -x $IDEA ]] || IDEA=/opt/idea/bin/idea.sh
cat > /usr/share/applications/jetbrains-idea.desktop <<EOF
[Desktop Entry]
Type=Application
Name=IntelliJ IDEA
Icon=/opt/idea/bin/idea.svg
Exec=$IDEA %u
Categories=Development;IDE;
Terminal=false
StartupWMClass=jetbrains-idea
EOF
ln -sf "$IDEA" /usr/local/bin/idea
# Vulkan-Rendering der JetBrains-Runtime stürzt auf der K2200 ab (WLVK_InitSurfaceData)
CFG=/home/$U/.config/JetBrains/$(grep -oP '"dataDirectoryName":\s*"\K[^"]+' /opt/idea/product-info.json)
sudo -u "$U" mkdir -p "$CFG"
sudo -u "$U" touch "$CFG/idea64.vmoptions"
grep -qx -- '-Dsun.java2d.vulkan=false' "$CFG/idea64.vmoptions" || echo '-Dsun.java2d.vulkan=false' >> "$CFG/idea64.vmoptions"

# Claude Code und opencode: offizielle Installer, pro Benutzer
sudo -u "$U" -H bash -c 'curl -fsSL https://claude.ai/install.sh | bash'
sudo -u "$U" -H bash -c 'curl -fsSL https://opencode.ai/install | bash'

# BMAD-Method: wird pro Projekt installiert (v7 kennt keine globale Installation).
# uv braucht BMAD für seine Hilfsskripte; bmad-init installiert ins aktuelle Projekt.
sudo -u "$U" -H env UV_NO_MODIFY_PATH=1 sh -c 'curl -LsSf https://astral.sh/uv/install.sh | sh'
cat > /usr/local/bin/bmad-init <<'EOF'
#!/bin/sh
# BMAD-Method im aktuellen Projekt für Claude Code und opencode installieren,
# danach im Agenten "bmad setup" ausführen. Weitere Optionen: bmad-init --help
exec npx -y bmad-method@latest install -t claude-code,opencode -y --no-telemetry "$@"
EOF
chmod 755 /usr/local/bin/bmad-init

# Dock wie bei Ubuntu als System-Standard (der Benutzer kann es später anpassen)
mkdir -p /etc/dconf/profile /etc/dconf/db/local.d
printf 'user-db:user\nsystem-db:local\n' > /etc/dconf/profile/user
cat > /etc/dconf/db/local.d/00-dock <<'EOF'
[org/gnome/shell]
enabled-extensions=['dash-to-dock@micxgx.gmail.com']
favorite-apps=['google-chrome.desktop', 'code.desktop', 'jetbrains-idea.desktop', 'org.gnome.Terminal.desktop', 'org.gnome.Nautilus.desktop']

[org/gnome/shell/extensions/dash-to-dock]
dock-position='LEFT'
dock-fixed=true
extend-height=true
show-running=true
EOF
dconf update

echo "Fertig. Ab- und wieder anmelden (bzw. RDP neu verbinden), dann ist das Dock aktiv."
echo "Claude: 'claude', opencode: 'opencode', Docker: 'docker compose' (nach neuer Anmeldung ohne sudo)."
echo "GitHub CLI anmelden: gh auth login"
echo "BMAD in einem Projekt: cd <projekt> && bmad-init, dann im Agenten 'bmad setup'."
