# dotfiles

My personal Arch Linux / EndeavourOS desktop setup with Umbriel (window manager), Noctalia (shell), Noctalia Greeter
(login screen), and Luciole (file manager and file chooser portal).

## Installation

Run:

```bash
curl -fsSL https://dotfiles.r3p.dev/install.sh | bash
```

The installer will:

- Update the system with `pacman`
- Install the base system in `packages/arch-base.txt` (audio, network, Bluetooth, fonts) and the desktop/CLI packages
  in `packages/arch.txt` (including Umbriel, Noctalia, Noctalia Greeter, and Luciole)
- Install the NVIDIA open driver (`nvidia-open` / `nvidia-open-dkms`) when an NVIDIA GPU is present
- Check Secure Boot status on UEFI systems and offer interactive `sbctl` key enrollment (`--microsoft`) and EFI signing
- Bootstrap `paru-bin` (if neither `paru` nor `yay` is installed) and install the AUR packages in `packages/aur.txt`
  (`brave-origin-bin`, `visual-studio-code-bin`, `spotifast-bin`, `wl-screenrec`)
- Install `fnm`, Bun, and Rust (`rustup`) into the home directory with their official installers
- Configure `greetd` to start Noctalia Greeter, logging into Umbriel (using the `greeter` system user)
- Enable `NetworkManager`, `bluetooth`, `firewalld`, and `greetd`
- Set Fish as the default shell
- Install the wallpapers to `~/Pictures/Wallpapers`, the configuration files to `~/.config`, and the files in `locals/`
  to `~/.local`
- Configure Luciole as the default file manager (`inode/directory`) and `xdg-desktop-portal` FileChooser, and `imv` as the
  default image viewer

The installer downloads the repository temporarily and removes it when finished. It does not clone the dotfiles
repository into your home directory.

### Requirements

A fresh Arch Linux or EndeavourOS installation and a user with `sudo`. Everything else the installer needs, it installs
itself (on EndeavourOS, `yay` is already pre-installed and will be used automatically).

## Repository Structure

```text
.
├── configs/          copied to ~/.config/
├── locals/           copied to ~/.local/ (desktop entries)
├── packages/
│   ├── arch-base.txt       base system packages (pacman)
│   ├── arch.txt            desktop and CLI packages (pacman)
│   └── aur.txt             AUR packages (paru/yay)
├── wallpapers/       copied to ~/Pictures/Wallpapers/
├── install.sh        Arch Linux desktop installer
└── README.md
```

## Manual Installation

```bash
git clone https://github.com/r3p-dev/dotfiles.git
cd dotfiles
./install.sh
```

To update, `git pull` and run the installer again.

## Warning

This repository contains my personal system configuration. Review the scripts and configuration files before running
them on your own machine.

`install.sh` runs `sudo pacman -Syu --noconfirm`, bootstraps `paru-bin` if no AUR helper is present, and installs every
package in `packages/arch-base.txt`, `packages/arch.txt`, and `packages/aur.txt`.

Use at your own risk.
