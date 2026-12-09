# NixOS Config for my primary AI-Development/Gaming Workstation

Unwanted packages (modules) can be commented out in the configuration.nix file

## Packages

### System Tools
- `wget`, `curl` — network utilities
- `git` — version control
- `git-crypt` — transparent encryption of `local.nix`
- `vim` + `vim-nix` — editor
- `htop`, `iotop` — system monitoring
- `tree` — directory listing
- `stow` — dotfile management
- `mtr` — network monitoring
- `iptables`, `cifs-utils`, `nfs-utils` — firewall / network share tools
- `alejandra` — Nix formatter
- `pre-commit` — Git hooks
- `sops`, `ssh-to-age` — secrets (sops-nix, `secrets/hermes.env`)
- zsh + oh-my-zsh, direnv + nix-direnv (Home Manager)

### Desktop & GUI
- GNOME — desktop environment (with GDM)
- `terminator` — terminal emulator
- `librewolf` — Firefox-based privacy browser, default browser (uBlock Origin, DuckDuckGo)
- `mullvad-browser` — Tor-Browser-based privacy browser
- `gimp` — image editor
- `mupdf` — PDF viewer
- `libreoffice` — office suite
- `evolution` — email client
- `obsidian` — markdown notes
- `vscode-fhs` — Visual Studio Code
- GNOME extensions: AppIndicator, Dash to Dock
- `ckb-next` — Corsair keyboard/mouse driver
- Flatpak support
- `wl-clipboard` — Wayland clipboard CLI

### Audio
- PipeWire (with ALSA, PulseAudio, JACK compatibility)

### Music Composition Software
- `muse-sounds-manager` — MuseScore sounds

### Gaming
- Steam (with Proton GE)
- `lutris` — game manager
- `protonup-qt` — Proton version manager
- `protontricks`, `winetricks`, `wine` — Windows compatibility
- `nvtop` — GPU monitoring

### Containers & Virtualisation
- Podman (with Docker compatibility)
- `podman-compose`, `podman-tui`
- Waydroid — Android in a container (nftables variant)

### AI / ML (`modules/ai.nix`)
- Strata — local model server on `127.0.0.1:8099` (user service, default backend for Hermes)
- Ollama — CUDA, on `0.0.0.0:11434` (firewalled to the LAN), own nixpkgs input
- Hermes Agent — Home Manager module, dashboard on `127.0.0.1:9119`, desktop app, Memory Wiki + Obsidian plugins
- Brave — headless browser with CDP on `127.0.0.1:9222` for Hermes' browser tools
- Claude via Anthropic API — API key in `secrets/hermes.env` (sops)

### NVIDIA / GPU
- NVIDIA stable driver (modesetting, power management)
- gpu-unlock — patched GSP firmware for higher FP16/BF16 throughput on RTX 3090 (`modules/gpu-unlock.nix`)

### Network & VPN
- NetworkManager + nftables, static IP and NFS mounts from `local.nix`
- `mullvad-vpn` — Mullvad VPN client (service enabled)
- Tailscale — client only, no open firewall ports
- WireGuard `okayvpn` — `wg-quick` interface, not autostarted (config in `/etc/wireguard/okayvpn.conf`)

### Remote Desktop
- Sunshine — game streaming server (NVENC/CUDA, Wayland, LAN only)

### Security
- OpenSSH server disabled
- sudo restricted to wheel, core dumps disabled

### Web Dev
- `pnpm` — Node.js package manager
- `nix-ld` — run unpatched binaries (also used by Strata and MuseScore sounds)

---

# Structure

```
nixos-config/
├── modules/                  # NixOS system modules (imported in configuration.nix)
├── dotfiles/                 # Dotfiles managed via stow (run_stow.sh)
│   ├── tmux/
│   └── vscode/
├── shells/modules/           # Reusable devShell modules
│   ├── cuda-python.nix       # Python + uv + CUDA base shell   → lib.mkCudaPythonShell
│   ├── qt-dev.nix            # Qt runtime libs + env vars      → lib.mkQtDevShell
│   ├── node-pnpm.nix         # Node 22 + pnpm + JDK 21         → lib.mkNodePnpmShell
│   └── latex.nix             # TeX Live (flake-parts module)   → flakeModules.latex
├── secrets/
│   └── hermes.env            # sops-encrypted (API keys for Hermes Agent)
├── scripts/
│   └── format_code.sh        # alejandra formatter, used by pre-commit
├── configuration.nix
├── hardware-configuration.nix
├── overlays.nix              # nixpkgs overlays
├── local.nix                 # host-specific values (IPs, NAS), git-crypt encrypted
├── local.example.nix         # template for local.nix
├── .sops.yaml                # sops recipients
├── .gitattributes            # git-crypt filter for local.nix
├── .pre-commit-config.yaml
├── run_stow.sh
└── flake.nix
```

For DeepLearning projects, reusable shells are exported via `lib.mkCudaPythonShell`, `lib.mkQtDevShell` and `lib.mkNodePnpmShell` and can be consumed by project flakes:

```nix
{
  inputs = {
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixos-config.url = "path:/home/<your user>/nixos-config";
    nixos-config.inputs.nixpkgs.follows = "nixpkgs-unstable";
  };

  outputs = { self, nixpkgs-unstable, nixos-config }: {
    devShells.x86_64-linux.default = let
      unstable = import nixpkgs-unstable {
        system = "x86_64-linux";
        config.allowUnfree = true;
      };
      base = nixos-config.lib.mkCudaPythonShell { pkgs = unstable; inherit unstable; };
      qt = nixos-config.lib.mkQtDevShell { inherit unstable; };
    in unstable.mkShell {
      buildInputs = base.buildInputs ++ qt.buildInputs;
      shellHook = base.shellHook + qt.shellHook;
    };
  };
}
```

# Install

`local.nix` (host IPs, NAS paths, …) is encrypted with [git-crypt](https://github.com/AGWA/git-crypt). It must be unlocked before the first `nixos-rebuild`, otherwise Nix tries to import the encrypted blob and the build fails. git-crypt itself is only installed by this config, so on a fresh system it has to come from a temporary `nix shell`:

1. ```git clone <repo> ~/nixos-config && cd ~/nixos-config```
2. ```nix shell nixpkgs#git-crypt``` (opens a shell with git-crypt; run all remaining steps in it)
3. ```git-crypt unlock /path/to/nixos-config.git-crypt.key```
4. ```sudo ln -s ~/nixos-config /etc/nixos```
5. ```sudo nixos-rebuild switch --flake .```
6. ```nix-shell -p pre-commit --run "pre-commit install"```
7. ```bash run_stow.sh```

Until the first switch has installed git-crypt system-wide, plain `git status`/`git checkout` outside that shell fail with `git-crypt: command not found`.

Without the key: replace `local.nix` with a copy of `local.example.nix` and fill in your own values.

# Common Commands

| Command | Description |
|---------|-------------|
| `sudo nixos-rebuild switch --flake .` | Build and activate immediately |
| `sudo nixos-rebuild boot --flake .` | Build and activate on next boot |
| `sudo nixos-rebuild test --flake .` | Activate without making it the boot default |
| `sudo nixos-rebuild dry-activate --flake .` | Show what would change without applying |
| `sudo nixos-rebuild build --flake .` | Build only, no activation |
| `nixos-rebuild build-vm --flake .` | Build a QEMU VM (login: user `eumel`, password `test`) |
| `nix flake update` | Update all flake inputs |
| `nix flake update nixpkgs` | Update only nixpkgs |
| `nix-collect-garbage -d` | Delete all old generations |
| `nix-collect-garbage --delete-older-than 30d` | Delete generations older than 30 days |
| `sudo nix-env --list-generations --profile /nix/var/nix/profiles/system` | List all system generations |

# Design Decisions

**Why stow instead of home-manager for dotfiles:**
home-manager can manage dotfiles via `home.file`, which sets symlinks automatically during `nixos-rebuild switch`. However, it marks the target files as read-only. VSCode writes back to `settings.json` during normal usage (e.g. when changing settings via UI), which breaks under home-manager. stow is used instead to keep the files writable while still linking them from this repo.

**Why `local.nix` is encrypted with git-crypt instead of gitignored:**
Flakes only see files tracked by git, so an ignored `local.nix` would make `import ../local.nix` fail. git-crypt keeps the file tracked (encrypted on the remote, plaintext in the working tree), so evaluation stays pure without `--impure`. sops-nix is not an option here: it decrypts at runtime, but IPs, gateway and NFS mounts are needed at evaluation time.

**Why `~/.ssh/config` is a copy, not a Home Manager symlink:**
Home Manager links `~/.ssh/config` into the Nix store, where it is owned by `nobody`. ssh rejects that with `Bad owner or permissions`, which breaks every SSH connection (including `git push`). The activation step `copySshConfig` in `modules/home.nix` therefore replaces the symlink with a real file (mode 600). It must run `after = ["linkGeneration"]`; `lib.mkAfter` does not order activation steps. `moveSshConfig` moves the previous copy to `~/.ssh/config.prev` before Home Manager checks link targets, so hand edits are not lost. Edit SSH hosts in `modules/home.nix`, not in `~/.ssh/config`.

# Notes

For games in steam (enable borderless window) + this as launch options:
```
SDL_VIDEO_MINIMIZE_ON_FOCUS_LOSS=0 PROTON_NO_GRAB=1 %command%
```
