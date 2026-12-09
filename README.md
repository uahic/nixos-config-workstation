# NixOS Config for my primary AI-Development/Gaming Workstation

Unwanted packages (modules) can be commented out in the configuration.nix file

## Packages

### System Tools
- `wget`, `curl` — network utilities
- `git` — version control
- `vim` + `vim-nix` — editor
- `htop`, `iotop` — system monitoring
- `tree` — directory listing
- `stow` — dotfile management
- `mtr` — network monitoring
- `alejandra` — Nix formatter
- `pre-commit` — Git hooks

### Desktop & GUI
- GNOME — desktop environment (with GDM)
- `terminator` — terminal emulator
- `librewolf` — Firefox-based privacy browser (uBlock Origin, DuckDuckGo)
- `gimp` — image editor
- `mupdf` — PDF viewer
- `libreoffice` — office suite
- `evolution` — email client
- `obsidian` — markdown notes
- `vscode-fhs` — Visual Studio Code
- GNOME extensions: AppIndicator, Dash to Dock
- `ckb-next` — Corsair keyboard/mouse driver
- Flatpak support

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
- Waydroid — Android in a container

### AI / ML
- Ollama (CUDA, listening on `0.0.0.0:11434`)

### Remote Desktop
- Sunshine — game streaming server (NVENC/CUDA, Wayland)

### Web Dev
- `pnpm` — Node.js package manager
- `nix-ld` — run unpatched binaries

---

# Structure

```
nixos-config/
├── modules/          # NixOS system modules
├── dotfiles/         # Dotfiles managed via stow
│   ├── tmux/
│   └── vscode/
├── shells/modules/   # Reusable devShell modules
│   ├── cuda-python.nix   # Python + uv + CUDA base shell
│   ├── qt-dev.nix        # Qt runtime libs + env vars
│   └── latex.nix
├── configuration.nix
└── flake.nix
```

For DeepLearning projects, reusable shells are exported via `lib.mkCudaPythonShell` and `lib.mkQtDevShell` and can be consumed by project flakes:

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

# Notes

For games in steam (enable borderless window) + this as launch options:
```
SDL_VIDEO_MINIMIZE_ON_FOCUS_LOSS=0 PROTON_NO_GRAB=1 %command%
```
