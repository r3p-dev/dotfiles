#!/usr/bin/env bash
set -euo pipefail

# ==========================================
# Dotfiles installer -- Arch Linux / EndeavourOS
#
# Targets a clean Arch Linux or EndeavourOS installation. Installs the
# base system from packages/arch-base.txt, desktop and CLI packages
# from packages/arch.txt, and AUR packages from packages/aur.txt.
#
# Uses Umbriel (window manager), Noctalia (shell), Noctalia Greeter
# (login screen), and Luciole (file manager & file picker portal).
# ==========================================

REPO="https://github.com/r3p-dev/dotfiles/archive/refs/heads/main.tar.gz"
TEMP_DIR="$(mktemp -d)"

cleanup() {
    rm -rf "$TEMP_DIR"
}

trap cleanup EXIT

MISSING_PACKAGES=()

echo "==> Dotfiles installer (Arch Linux)"
echo

# ------------------------------------------
# Make sure this is Arch Linux
# ------------------------------------------

if [[ ! -f /etc/os-release ]]; then
    echo "ERROR: /etc/os-release not found."
    exit 1
fi

# shellcheck disable=SC1091
. /etc/os-release

if [[ "$ID" != "arch" && "${ID_LIKE:-}" != *"arch"* ]]; then
    echo "ERROR: This script targets Arch Linux / EndeavourOS. Detected: $ID"
    exit 1
fi

echo "==> $PRETTY_NAME"

if ! command -v sudo &>/dev/null; then
    echo "ERROR: sudo is not installed."
    exit 1
fi

# ------------------------------------------
# Sudo
# ------------------------------------------
#
# Ask for the password now, while someone is still at the screen. If
# the prompt shows up in the middle of package installation, it is easy
# to miss and sudo times out.

echo "==> Requesting sudo access..."

if ! sudo -v; then
    echo "ERROR: sudo authentication failed."
    exit 1
fi

while true; do
    sudo -n true
    sleep 50
    kill -0 "$$" 2>/dev/null || exit
done &>/dev/null &

SUDO_KEEPALIVE_PID=$!

cleanup_sudo() {
    kill "$SUDO_KEEPALIVE_PID" 2>/dev/null || true
}

trap 'cleanup; cleanup_sudo' EXIT

# ------------------------------------------
# Bootstrap tools
# ------------------------------------------

BOOTSTRAP_TOOLS=()

for tool in curl tar git lspci; do
    command -v "$tool" &>/dev/null || BOOTSTRAP_TOOLS+=("$tool")
done

if ((${#BOOTSTRAP_TOOLS[@]} > 0)); then
    echo "==> Installing bootstrap tools: ${BOOTSTRAP_TOOLS[*]}"
    sudo pacman -S --needed --noconfirm "${BOOTSTRAP_TOOLS[@]/lspci/pciutils}"
fi

# ------------------------------------------
# Hardware detection
# ------------------------------------------

HAS_NVIDIA=0

if lspci | grep -qi 'vga\|3d controller' && lspci | grep -qi nvidia; then
    HAS_NVIDIA=1
    echo "==> NVIDIA GPU detected"
else
    echo "==> No NVIDIA GPU; skipping proprietary driver"
fi

# ------------------------------------------
# Download dotfiles
# ------------------------------------------

echo "==> Downloading dotfiles..."

curl -fsSL "$REPO" | tar -xz -C "$TEMP_DIR"

SCRIPT_DIR="$TEMP_DIR/dotfiles-main"

ARCH_BASE_PACKAGES="$SCRIPT_DIR/packages/arch-base.txt"
ARCH_PACKAGES="$SCRIPT_DIR/packages/arch.txt"
AUR_PACKAGES="$SCRIPT_DIR/packages/aur.txt"
CONFIGS_DIR="$SCRIPT_DIR/configs"

read_package_list() {
    local file="$1"

    [[ -f "$file" ]] || return 1

    grep -vE '^[[:space:]]*(#|$)' "$file" | sed 's/[[:space:]]*#.*$//' | sed 's/[[:space:]]*$//'
}

pacman_install() {
    if sudo pacman -S --needed --noconfirm "$@"; then
        return 0
    fi

    echo "==> Falling back to per-package installation..."

    local pkg

    for pkg in "$@"; do
        if ! sudo pacman -S --needed --noconfirm "$pkg"; then
            MISSING_PACKAGES+=("$pkg")
        fi
    done
}

aur_install() {
    local helper="$1"
    shift

    if "$helper" -S --needed --noconfirm "$@"; then
        return 0
    fi

    echo "==> Falling back to per-package AUR installation..."

    local pkg

    for pkg in "$@"; do
        if ! "$helper" -S --needed --noconfirm "$pkg"; then
            MISSING_PACKAGES+=("aur:$pkg")
        fi
    done
}

# ------------------------------------------
# System update
# ------------------------------------------

echo "==> Updating system..."
sudo pacman -Syu --noconfirm

# ------------------------------------------
# Official repository packages
# ------------------------------------------

if [[ -f "$ARCH_BASE_PACKAGES" ]]; then
    echo "==> Installing base system packages..."

    mapfile -t ARCH_BASE < <(read_package_list "$ARCH_BASE_PACKAGES")

    if ((${#ARCH_BASE[@]} > 0)); then
        pacman_install "${ARCH_BASE[@]}"
    fi
fi

if [[ -f "$ARCH_PACKAGES" ]]; then
    echo "==> Installing packages..."

    mapfile -t ARCH_PKGS < <(read_package_list "$ARCH_PACKAGES")

    if ((${#ARCH_PKGS[@]} > 0)); then
        pacman_install "${ARCH_PKGS[@]}"
    fi
else
    echo "WARNING: $ARCH_PACKAGES not found."
fi

# ------------------------------------------
# NVIDIA driver
# ------------------------------------------

if ((HAS_NVIDIA)); then
    echo "==> Installing NVIDIA driver..."

    # nvidia-open targets Turing and newer GPUs on the stock Arch kernel.
    if pacman -Qq linux &>/dev/null; then
        pacman_install \
            nvidia-open \
            nvidia-utils \
            libva-nvidia-driver \
            libva-utils \
            vdpauinfo
    else
        pacman_install \
            nvidia-open-dkms \
            nvidia-utils \
            libva-nvidia-driver \
            libva-utils \
            vdpauinfo
    fi
fi

# ------------------------------------------
# AUR helper & packages
# ------------------------------------------

AUR_HELPER=""

if command -v paru &>/dev/null; then
    AUR_HELPER="paru"
elif command -v yay &>/dev/null; then
    AUR_HELPER="yay"
else
    echo "==> Installing paru-bin from AUR..."
    PARU_DIR="$TEMP_DIR/paru-bin"
    if git clone --depth 1 https://aur.archlinux.org/paru-bin.git "$PARU_DIR" &&
        (cd "$PARU_DIR" && makepkg -si --noconfirm); then
        AUR_HELPER="paru"
    else
        echo "WARNING: Failed to install paru-bin; AUR packages will be skipped."
    fi
fi

if [[ -n "$AUR_HELPER" && -f "$AUR_PACKAGES" ]]; then
    echo "==> Installing AUR packages with $AUR_HELPER..."

    mapfile -t AUR_PKGS < <(read_package_list "$AUR_PACKAGES")

    if ((${#AUR_PKGS[@]} > 0)); then
        aur_install "$AUR_HELPER" "${AUR_PKGS[@]}"
    fi
elif [[ -f "$AUR_PACKAGES" ]]; then
    mapfile -t AUR_PKGS < <(read_package_list "$AUR_PACKAGES")
    for pkg in "${AUR_PKGS[@]}"; do
        MISSING_PACKAGES+=("aur:$pkg")
    done
fi

# ------------------------------------------
# Per-user toolchains
# ------------------------------------------
#
# Node (via fnm), Bun and Rust are installed with their official
# installers into the home directory so their versions can be changed
# without sudo.

if [[ ! -x "$HOME/.local/share/fnm/fnm" ]]; then
    echo "==> Installing fnm..."
    curl -fsSL https://fnm.vercel.app/install | bash -s -- --skip-shell ||
        MISSING_PACKAGES+=("fnm")
fi

FNM_BIN="$HOME/.local/share/fnm/fnm"

if [[ -x "$FNM_BIN" ]] && ! "$FNM_BIN" current &>/dev/null; then
    echo "==> Installing Node.js (LTS) via fnm..."
    "$FNM_BIN" install --lts || true
    "$FNM_BIN" default lts-latest || true
fi

if [[ ! -x "$HOME/.bun/bin/bun" ]]; then
    echo "==> Installing Bun..."
    curl -fsSL https://bun.sh/install | bash ||
        MISSING_PACKAGES+=("bun")
fi

if [[ ! -x "$HOME/.cargo/bin/rustup" ]]; then
    echo "==> Installing Rust (rustup)..."
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y ||
        MISSING_PACKAGES+=("rustup")
fi

# ------------------------------------------
# Secure Boot (sbctl)
# ------------------------------------------
#
# On Arch Linux / EndeavourOS, sbctl manages custom Secure Boot keys
# and includes a pacman hook to re-sign kernels automatically.
# Keys can only be enrolled while UEFI is in Setup Mode.

if [[ -d /sys/firmware/efi ]]; then
    echo "==> Checking Secure Boot setup (sbctl)..."
    pacman_install sbctl

    if command -v sbctl &>/dev/null; then
        SB_STATUS="$(sbctl status 2>/dev/null || true)"
        echo "$SB_STATUS"

        if echo "$SB_STATUS" | grep -qi 'Setup Mode:.*Enabled'; then
            echo "==> UEFI is in Setup Mode."
            read -rp "Create & enroll Secure Boot keys with Microsoft CA now? [y/N]: " ENROLL_SB

            if [[ "${ENROLL_SB,,}" == "y" || "${ENROLL_SB,,}" == "yes" ]]; then
                if [[ ! -f /usr/share/secureboot/keys/db/db.key ]]; then
                    sudo sbctl create-keys
                fi

                sudo sbctl enroll-keys --microsoft
                sudo sbctl sign-all || echo "WARNING: sbctl sign-all reported errors; check with: sudo sbctl verify"
                echo "==> Secure Boot keys enrolled and EFI binaries signed."
                echo "==> You can now enable Secure Boot in your UEFI firmware settings."
            else
                echo "==> Skipping Secure Boot key enrollment."
            fi
        elif echo "$SB_STATUS" | grep -qi 'Installed:.*✓'; then
            echo "==> sbctl keys already installed; ensuring EFI binaries are signed..."
            sudo sbctl sign-all || echo "WARNING: sbctl sign-all reported errors; check with: sudo sbctl verify"
        else
            echo "==> Secure Boot keys are not enrolled and UEFI is NOT in Setup Mode."
            echo "    To enable Secure Boot later:"
            echo "    1. Reboot into UEFI/BIOS and clear Secure Boot keys (enable Setup Mode)"
            echo "    2. Run: sudo sbctl create-keys && sudo sbctl enroll-keys --microsoft && sudo sbctl sign-all"
            echo "    3. Re-enable Secure Boot in UEFI/BIOS"
        fi
    fi
else
    echo "==> Legacy BIOS boot detected; skipping Secure Boot setup."
fi

# ------------------------------------------
# Greeter
# ------------------------------------------

GREETER_SESSION="$(command -v noctalia-greeter-session || true)"
REBOOT_REQUIRED=0

if [[ -n "$GREETER_SESSION" ]]; then
    echo "==> Configuring Noctalia greeter..."

    sudo install -d /etc/greetd

    # Arch's greetd package creates the "greeter" system user.
    if getent passwd greeter &>/dev/null; then
        GREETER_USER="greeter"
    elif getent passwd greetd &>/dev/null; then
        GREETER_USER="greetd"
    else
        echo "ERROR: Neither 'greeter' nor 'greetd' user account was found."
        echo "ERROR: Is the greetd package installed?"
        exit 1
    fi

    echo "    -> Greeter account: $GREETER_USER"
    echo "    -> Writing /etc/greetd/config.toml"

    sudo tee /etc/greetd/config.toml >/dev/null <<EOF
[terminal]
vt = 1

[default_session]
command = "$GREETER_SESSION -- --session umbriel"
user = "$GREETER_USER"
EOF

    if [[ -d /var/lib/noctalia-greeter ]]; then
        echo "    -> Fixing ownership of /var/lib/noctalia-greeter"
        sudo chown -R "$GREETER_USER": /var/lib/noctalia-greeter
    fi

    if command -v noctalia-greeter-apply-appearance &>/dev/null; then
        echo "    -> Setting up Noctalia greeter appearance sync"
        sudo noctalia-greeter-apply-appearance --setup-system || true
    fi

    DM_LINK="/etc/systemd/system/display-manager.service"

    if [[ -L "$DM_LINK" ]]; then
        CURRENT_DM="$(basename "$(readlink -f "$DM_LINK")")"

        if [[ "$CURRENT_DM" != "greetd.service" ]]; then
            echo "    -> Disabling $CURRENT_DM"
            sudo systemctl disable "$CURRENT_DM"
        fi
    fi

    echo "    -> Enabling greetd"
    sudo systemctl reset-failed greetd 2>/dev/null || true
    sudo systemctl enable greetd

    if [[ "$(systemctl get-default)" != "graphical.target" ]]; then
        echo "    -> Setting default target to graphical"
        sudo systemctl set-default graphical.target
    fi

    echo "==> Enabling base system services..."
    sudo systemctl enable NetworkManager 2>/dev/null || true
    sudo systemctl enable bluetooth 2>/dev/null || true
    sudo systemctl enable firewalld 2>/dev/null || true

    REBOOT_REQUIRED=1
else
    echo "WARNING: noctalia-greeter-session was not found."
    echo "WARNING: Skipping greetd configuration."
fi

# ------------------------------------------
# Fish as the default shell
# ------------------------------------------

FISH_PATH="$(command -v fish || true)"

if [[ -n "$FISH_PATH" ]]; then
    CURRENT_SHELL="$(getent passwd "$USER" | cut -d: -f7)"

    if [[ "$CURRENT_SHELL" != "$FISH_PATH" ]]; then
        echo "==> Setting Fish as default shell..."

        if ! grep -qxF "$FISH_PATH" /etc/shells; then
            echo "    -> Adding $FISH_PATH to /etc/shells"
            echo "$FISH_PATH" | sudo tee -a /etc/shells >/dev/null
        fi

        sudo chsh -s "$FISH_PATH" "$USER"
        echo "    -> Fish is now the default shell."
    else
        echo "==> Fish is already the default shell."
    fi
else
    echo "WARNING: fish was not found; cannot set default shell."
fi

# ------------------------------------------
# User directories
# ------------------------------------------

if command -v xdg-user-dirs-update &>/dev/null; then
    echo "==> Initializing user directories..."
    xdg-user-dirs-update
fi

# ------------------------------------------
# Wallpaper
# ------------------------------------------

WALLPAPERS_DIR="$SCRIPT_DIR/wallpapers"
WALLPAPERS_TARGET="$HOME/Pictures/Wallpapers"

if [[ -d "$WALLPAPERS_DIR" ]]; then
    echo "==> Installing wallpapers..."
    mkdir -p "$WALLPAPERS_TARGET"
    cp -a "$WALLPAPERS_DIR"/. "$WALLPAPERS_TARGET"/
fi

# ------------------------------------------
# Config
# ------------------------------------------

echo "==> Installing config files..."

mkdir -p "$HOME/.config"

if [[ -d "$CONFIGS_DIR" ]]; then
    for config in "$CONFIGS_DIR"/*; do
        [[ -e "$config" ]] || continue

        name="$(basename "$config")"

        echo "    -> $name"

        cp -a "$config" "$HOME/.config/"
    done
else
    echo "WARNING: $CONFIGS_DIR not found."
fi

# ------------------------------------------
# ~/.local (desktop entries, etc.)
# ------------------------------------------

LOCAL_DIR="$SCRIPT_DIR/locals"

if [[ -d "$LOCAL_DIR" ]]; then
    echo "==> Installing ~/.local files..."
    mkdir -p "$HOME/.local"
    cp -a "$LOCAL_DIR"/. "$HOME/.local"/
fi

# ------------------------------------------
# Default apps
# ------------------------------------------

if command -v xdg-mime &>/dev/null; then
    echo "==> Setting default applications..."
    update-desktop-database "$HOME/.local/share/applications" 2>/dev/null || true
    xdg-mime default imv-dir.desktop \
        image/png image/jpeg image/webp image/gif image/bmp image/tiff
    xdg-mime default luciole.desktop inode/directory
fi

# ------------------------------------------
# Done
# ------------------------------------------

echo
echo "=========================================="
echo " Dotfiles installation complete!"
echo "=========================================="

if ((${#MISSING_PACKAGES[@]} > 0)); then
    echo
    echo "==> These packages could not be installed:"

    for pkg in "${MISSING_PACKAGES[@]}"; do
        echo "    - $pkg"
    done
fi

if ((REBOOT_REQUIRED)); then
    echo
    echo "==> Display manager changed to greetd."
    echo "==> Test it before rebooting: sudo systemctl start greetd"
fi
