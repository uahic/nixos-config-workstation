{
  lib,
  pkgs,
  ...
}: let
  local = import ../local.nix;
in {
  home-manager.users.eumel = {pkgs, ...}: {
    home.stateVersion = "26.05";
    home.enableNixpkgsReleaseCheck = false;

    programs.zsh = {
      enable = true;
      oh-my-zsh = {
        enable = true;
        theme = "robbyrussell";
        plugins = ["git" "direnv"];
      };
    };

    # Direnv fur automatisches sourcen von flakes
    programs.direnv = {
      enable = true;
      nix-direnv.enable = true;
      enableBashIntegration = true;
      enableZshIntegration = true;
    };

    # SSH Settings
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
      matchBlocks = {
        "github.com" = {
          kexAlgorithms = ["mlkem768x25519-sha256" "curve25519-sha256"];
        };
        "${local.nasIp}" = {
          #kexAlgorithms = ["mlkem768x25519-sha256" "curve25519-sha256"];
          hostname = local.nasIp;
          user = local.nasUser;
          port = 22;
          forwardX11 = true;
        };
        "plutos-prod 85.215.210.61" = {
          hostname = "85.215.210.61";
          user = "root";
          identityFile = "~/.ssh/ionos";
          identitiesOnly = true;
        };
        "plutos-deploy" = {
          hostname = "85.215.210.61";
          user = "deployer";
          identityFile = "~/.ssh/ionos";
          identitiesOnly = true;
        };
      };
    };

    # ~/.ssh/config is a real file (copied below), not Home Manager's symlink,
    # so Home Manager would refuse to replace it ("would be clobbered").
    # Move the previous copy aside first; hand edits survive in config.prev.
    # (Same as lib.hm.dag.entryBefore, which this NixOS-level lib lacks.)
    home.activation.moveSshConfig = {
      before = ["checkLinkTargets"];
      after = [];
      data = ''
        if [ -f "$HOME/.ssh/config" ] && [ ! -L "$HOME/.ssh/config" ]; then
          mv "$HOME/.ssh/config" "$HOME/.ssh/config.prev"
        fi
      '';
    };

    # Must run after linkGeneration (which creates the symlink); ssh rejects
    # a config owned by nobody in the Nix store. lib.mkAfter does NOT order DAG entries.
    home.activation.copySshConfig = {
      after = ["linkGeneration"];
      before = [];
      data = ''
        if [ -L "$HOME/.ssh/config" ]; then
          target=$(readlink "$HOME/.ssh/config")
          rm "$HOME/.ssh/config"
          cp "$target" "$HOME/.ssh/config"
          chmod 600 "$HOME/.ssh/config"
        fi
      '';
    };

    # Swap ALT und WIN Taste in Gnome
    dconf.settings = {
      "org/gnome/settings-daemon/plugins/media-keys" = {
        custom-keybindings = [
          "/org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0/"
        ];
      };
      "org/gnome/settings-daemon/plugins/media-keys/custom-keybindings/custom0" = {
        name = "Terminator";
        command = "terminator";
        binding = "<Primary><Super>t";
      };
      "org/gnome/desktop/input-sources" = {
        xkb-options = ["altwin:swap_alt_win"];
      };
      "org/gnome/desktop/wm/preferences" = {
        focus-mode = "sloppy";
      };
    };
  };
}
