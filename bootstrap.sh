#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# Fedora Dev Environment Bootstrap
# Recreates a full Openbox + dev tools environment on a fresh Fedora Server
# Usage: curl -fsSL <url>/bootstrap.sh | sudo bash -s -- --user <username>
# =============================================================================

# -- Colors -------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
NC='\033[0m'

section() { echo -e "\n${CYAN}==> $1${NC}"; }
ok()      { echo -e "  ${GREEN}[OK]${NC} $1"; }
warn()    { echo -e "  ${YELLOW}[WARN]${NC} $1"; }
fail()    { echo -e "  ${RED}[FAIL]${NC} $1"; exit 1; }

# -- Pre-flight ---------------------------------------------------------------
section "Pre-flight checks"

if [[ $EUID -ne 0 ]]; then
    fail "This script must be run as root (use sudo)"
fi

if [[ ! -f /etc/fedora-release ]]; then
    fail "This script is designed for Fedora. Detected: $(cat /etc/os-release 2>/dev/null | head -1)"
fi

FEDORA_VERSION=$(rpm -E %fedora)
ok "Fedora ${FEDORA_VERSION} detected"

# Parse arguments
TARGET_USER="${SUDO_USER:-}"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --user) TARGET_USER="$2"; shift 2 ;;
        *)      warn "Unknown argument: $1"; shift ;;
    esac
done

if [[ -z "$TARGET_USER" ]]; then
    fail "No target user specified. Use --user <username> or run with sudo"
fi

TARGET_HOME=$(eval echo "~${TARGET_USER}")
if [[ ! -d "$TARGET_HOME" ]]; then
    fail "Home directory ${TARGET_HOME} does not exist for user ${TARGET_USER}"
fi

ok "Target user: ${TARGET_USER} (${TARGET_HOME})"

# -- System update ------------------------------------------------------------
section "System update"
dnf update -y
ok "System updated"

# -- Third-party repos --------------------------------------------------------
section "Adding third-party repositories"

dnf copr enable -y scottames/ghostty
ok "Ghostty COPR enabled"

dnf config-manager addrepo --from-repofile=https://download.docker.com/linux/fedora/docker-ce.repo
ok "Docker CE repo added"

# -- DNF packages -------------------------------------------------------------
section "Installing packages"

dnf install -y \
    xorg-x11-server-Xorg xorg-x11-xinit \
    openbox openbox-theme-mistral-thin \
    lightdm lightdm-gtk \
    ghostty chromium \
    virt-viewer spice-vdagent \
    git gh nano btop \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin \
    flatpak

ok "All packages installed"

# -- Enable services ----------------------------------------------------------
section "Enabling services"

systemctl set-default graphical.target
ok "Default target set to graphical"

systemctl enable lightdm
ok "LightDM enabled"

systemctl enable --now spice-vdagentd
ok "spice-vdagentd enabled"

systemctl enable --now docker
ok "Docker enabled"

# -- Flatpak setup ------------------------------------------------------------
section "Setting up Flatpak"

flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
ok "Flathub remote added"

flatpak install -y flathub md.obsidian.Obsidian
ok "Obsidian installed"

# -- Flatpak auto-update systemd units ---------------------------------------
section "Installing Flatpak auto-update timer"

cat > /etc/systemd/system/flatpak-update.service <<'EOF'
[Unit]
Description=Update Flatpak apps

[Service]
Type=oneshot
ExecStart=/usr/bin/flatpak update -y
EOF

cat > /etc/systemd/system/flatpak-update.timer <<'EOF'
[Unit]
Description=Daily Flatpak update

[Timer]
OnCalendar=daily
Persistent=true

[Install]
WantedBy=timers.target
EOF

systemctl daemon-reload
systemctl enable --now flatpak-update.timer
ok "Flatpak daily auto-update enabled"

# -- User setup ---------------------------------------------------------------
section "Configuring user environment for ${TARGET_USER}"

# Docker group
usermod -aG docker "${TARGET_USER}"
ok "Added ${TARGET_USER} to docker group"

# Openbox autostart
sudo -u "${TARGET_USER}" mkdir -p "${TARGET_HOME}/.config/openbox"
cat > "${TARGET_HOME}/.config/openbox/autostart" <<'EOF'
spice-vdagent &
sleep 1 && xrandr --auto &
EOF
chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.config/openbox/autostart"
ok "Openbox autostart configured (spice-vdagent + xrandr)"

# SSH directory
sudo -u "${TARGET_USER}" mkdir -p "${TARGET_HOME}/.ssh"
chmod 700 "${TARGET_HOME}/.ssh"
if [[ ! -f "${TARGET_HOME}/.ssh/authorized_keys" ]]; then
    touch "${TARGET_HOME}/.ssh/authorized_keys"
    chown "${TARGET_USER}:${TARGET_USER}" "${TARGET_HOME}/.ssh/authorized_keys"
    chmod 600 "${TARGET_HOME}/.ssh/authorized_keys"
    ok "SSH directory created"
else
    ok "SSH directory already exists"
fi

# Claude Code
section "Installing Claude Code"
sudo -u "${TARGET_USER}" bash -c 'curl -fsSL https://claude.ai/install.sh | bash'
ok "Claude Code installed"

# -- Summary ------------------------------------------------------------------
echo ""
echo -e "${GREEN}=============================================${NC}"
echo -e "${GREEN}  Bootstrap complete!${NC}"
echo -e "${GREEN}=============================================${NC}"
echo ""
echo -e "  Installed:"
echo -e "    - Openbox + LightDM (graphical desktop)"
echo -e "    - Ghostty terminal"
echo -e "    - Chromium browser"
echo -e "    - Docker (with compose + buildx)"
echo -e "    - Git + GitHub CLI"
echo -e "    - Obsidian (Flatpak)"
echo -e "    - Claude Code"
echo -e "    - spice-vdagent (VM display resize)"
echo -e "    - btop, nano"
echo ""
echo -e "  ${YELLOW}Manual steps remaining:${NC}"
echo -e "    1. Add your SSH public keys to ${TARGET_HOME}/.ssh/authorized_keys"
echo -e "    2. Run ${CYAN}gh auth login${NC} to authenticate GitHub CLI"
echo -e "    3. Run ${CYAN}claude${NC} to authenticate Claude Code"
echo -e "    4. ${CYAN}sudo reboot${NC} to start the graphical desktop"
echo ""
