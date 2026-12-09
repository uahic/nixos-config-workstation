# modules/ai.nix
#
# Local AI on the two RTX 3090s + Hermes Agent + Claude on demand.
#
#   Strata               127.0.0.1:8099   – local model server (default for Hermes),
#                                           installed by its own script in ~/.local/share/strata
#   Ollama (CUDA)        0.0.0.0:11434    – alternative local server (firewalled to the LAN)
#   Hermes Agent         as user eumel    – Home Manager module, state in ~/.hermes
#   Hermes Dashboard     127.0.0.1:9119   – web UI (+ Memory Wiki / Obsidian tabs)
#   Hermes Desktop       app launcher     – native UI
#   Hermes browser       127.0.0.1:9222   – headless Brave with CDP for the browser tools
#   Claude               Anthropic API    – pay-per-token, key in secrets/hermes.env
#
# Switch the local server Hermes uses with `localBackend` below. Only one
# model fits in VRAM at a time; Strata unloads Ollama's before it loads.
#
# Update Ollama on its own (it has a separate nixpkgs input):
#   nix flake update nixpkgs-ollama && sudo nixos-rebuild switch --flake .#nixos
#
# Secrets: secrets/hermes.env is sops-encrypted to your SSH key and
# decrypted at activation. Edit it with `sops secrets/hermes.env`.
#
# Usage (log out/in once after the first rebuild so PATH and HERMES_HOME apply):
#   hermes                                                      # local model
#   hermes chat --provider anthropic --model claude-sonnet-5-5  # Claude session
#   /model anthropic:claude-opus-5-5                            # switch inside a session
#   /model custom                                               # back to the local model
#   systemctl --user status strata                              # Strata server
#   xdg-open http://127.0.0.1:9119                              # dashboard
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  user = "eumel";
  home = "/home/${user}";

  # ─── Local models ──────────────────────────────────────────────────────
  # Which local server Hermes uses: "strata" or "ollama".
  localBackend = "strata";

  # Context window per request slot. Hermes refuses local endpoints with
  # less than 64K. Ollama ignores num_ctx over its /v1 API, so it is set
  # server-side; Strata's config sets the same with --max-context.
  contextLength = 131072;

  # Strata: installed and updated by its own install script; Nix only runs
  # it as a user service. Its binaries aren't built for NixOS and run
  # through nix-ld (see programs.nix-ld below).
  strata = rec {
    dir = "${home}/.local/share/strata";
    app = "${dir}/terminal/current"; # symlink, follows Strata's updates
    config = "${dir}/install/strata-iq3_xxs.json"; # written by Strata's setup
    model = "qwen3.8-flash-next-iq3_xxs"; # "model_name" in that config
    port = 8099;
    # One sequence at a time by default (requests queue). Raise together
    # with --parallel in the service below if VRAM allows.
    slots = 1;
  };

  # Ollama: its own nixpkgs input, because new model architectures need a
  # recent Ollama and the registry refuses pulls from older servers
  # ("412: requires a newer version of Ollama").
  pkgs-ollama = import inputs.nixpkgs-ollama {
    system = pkgs.stdenv.hostPlatform.system;
    config.allowUnfree = true; # CUDA
  };
  ollama = {
    # Any Ollama tag with tool calling. Q8_0 of the same model: near-lossless, ~2x VRAM.
    model = "hf.co/empero-ai/Qwen3.8-35B-A3B-Distill-GGUF:Q4_K_M";
    port = 11434;
    # Main agent + subagents. All slots share the weights; each adds a KV cache.
    slots = 4;
  };

  localEndpoint =
    if localBackend == "strata"
    then {
      inherit (strata) model slots;
      base_url = "http://127.0.0.1:${toString strata.port}/v1";
    }
    else {
      inherit (ollama) model slots;
      base_url = "http://127.0.0.1:${toString ollama.port}/v1";
    };

  # ─── Secrets ───────────────────────────────────────────────────────────
  # Until secrets/hermes.env exists (and is `git add`ed: flakes only see
  # tracked files), Hermes just runs local-only.
  hermesSecretFile = ../secrets/hermes.env;
  hasHermesSecret = builtins.pathExists hermesSecretFile;
  # Decrypts the secrets at activation. Must have no passphrase; its public
  # half is the recipient in .sops.yaml.
  sshKey = "${home}/.ssh/id_ed25519";

  # ─── Hermes plugins (pinned commits) ───────────────────────────────────
  # To update: change rev, set hash = lib.fakeHash, rebuild and paste the
  # hash from the "hash mismatch" error.

  # Memory Wiki (official): dashboard tab with subject pages, daily logs and
  # a read-only view of MEMORY.md / USER.md. Copied out of the official
  # plugins repo, where it lives in a subdirectory.
  memoryWikiSrc = pkgs.fetchFromGitHub {
    owner = "NousResearch";
    repo = "hermes-official-plugins";
    rev = "54afaf5014db23346148436c4883eb64095e8060";
    hash = "sha256-PJaSr3n5RBhMbQZrC0AQ29OurzUBj6vSyMbZgfxWAXA=";
  };
  memoryWikiPlugin = pkgs.runCommand "memory-wiki" {} ''
    cp -r ${memoryWikiSrc}/memory-wiki $out
  '';

  # Obsidian Memory (community): OBSIDIAN tab to browse, search and edit
  # vault notes, with a graph view.
  obsidianMemoryPlugin = pkgs.fetchFromGitHub {
    owner = "kyssta-exe";
    repo = "hermes-obsidian-memory";
    rev = "11239984e82caa6dbf02106ce315e3019368b5fc";
    hash = "sha256-cjafixqPnhddAzQ3IbiMHs6Zi6MXYy44ruv1GG49h40=";
  };
  # The plugin also scans this path's siblings, ~/Documents/Obsidian/,
  # ~/obsidian-vaults/ and ~/vaults/.
  obsidianVault = "/data/obsidian";

  # Codex Theme (community): Codex/ChatGPT look for Hermes Desktop only.
  # Not in extraPlugins: Hermes copies its desktop/ folder with the store's
  # read-only modes and then fails to write a marker file, so plugin.js is
  # installed directly (home.activation below).
  codexThemeSrc = pkgs.fetchFromGitHub {
    owner = "hey-yx";
    repo = "hermes-codex-theme";
    rev = "5d0e94aa5a80e02f755b1ab5783f727df7bb1ecd";
    hash = "sha256-rmPYP5BYBNYd/vrHsxsU+GxZBvMwolHQqsMQQUOpuwU=";
  };

  # ─── Browser for the Hermes browser tools ──────────────────────────────
  # Flatpak browsers are sandboxed and can't expose a debug port to the
  # host, so Hermes gets its own Brave with a separate profile
  # (~/.hermes/chrome-debug). pkgs.chromium works too (bin/chromium).
  hermesBrowser = pkgs.brave;
  hermesBrowserBin = "${hermesBrowser}/bin/brave";
  cdpPort = 9222;
  # true: invisible and always running (cron jobs at night, no login needed).
  # false: a visible window in your desktop session, to watch the agent.
  browserHeadless = true;
in {
  imports = [inputs.sops-nix.nixosModules.sops];

  # ─── Ollama ────────────────────────────────────────────────────────────
  services.ollama = {
    enable = true;
    # Also puts this package on PATH, so the `ollama` CLI matches the server.
    package = pkgs-ollama.ollama-cuda;

    # The firewall keeps 11434 closed to the LAN; use "127.0.0.1" if nothing
    # outside this host (e.g. the openclaw microVM on br-microvms) needs it.
    host = "0.0.0.0";
    inherit (ollama) port;

    user = "ollama";
    group = "ollama";

    # Pulled (not loaded into VRAM) in the background after Ollama starts.
    loadModels = [ollama.model];

    environmentVariables = {
      # Stable PCI ordering, non-display card first.
      CUDA_DEVICE_ORDER = "PCI_BUS_ID";
      CUDA_VISIBLE_DEVICES = "1,0";

      OLLAMA_CONTEXT_LENGTH = toString contextLength;
      OLLAMA_FLASH_ATTENTION = "1"; # required for a quantized KV cache
      OLLAMA_KV_CACHE_TYPE = "q8_0"; # halves KV-cache VRAM, negligible quality loss
      OLLAMA_NUM_PARALLEL = toString ollama.slots; # each slot reserves a full context window
      OLLAMA_MAX_LOADED_MODELS = "1"; # one big model at a time across both cards
      OLLAMA_KEEP_ALIVE = "15m"; # free VRAM for games after 15 idle minutes
    };
  };

  # ─── nix-ld: libcuda for prebuilt CUDA programs (Strata) ───────────────
  # Strata dlopen()s "libcuda.so.1", which nix-ld's loader only finds in its
  # library set (on NixOS the driver lives in /run/opengl-driver/lib, not
  # /usr/lib). Same driver package as the kernel module, so versions match.
  # Merged with the list in music.nix.
  programs.nix-ld = {
    enable = true;
    libraries = [
      config.hardware.nvidia.package
      pkgs.stdenv.cc.cc.lib # libstdc++ / libgcc_s
    ];
  };

  # Keeps your systemd user manager (Strata, Hermes gateway, dashboard and
  # headless browser) running while you are logged out, e.g. for cron jobs.
  users.users.${user}.linger = true;

  home-manager.users.${user} = {
    imports = [inputs.hermes-agent.homeManagerModules.default];

    # Hermes' browser on PATH for `/browser connect`; ~/.local/bin for the
    # `strata` CLI from Strata's installer.
    home.packages = [hermesBrowser];
    home.sessionPath = ["$HOME/.local/bin"];

    # Lets `sops secrets/hermes.env` decrypt with your SSH key.
    home.sessionVariables.SOPS_AGE_KEY_CMD = "${pkgs.ssh-to-age}/bin/ssh-to-age -private-key -i ${sshKey}";

    # ─── Strata server ───────────────────────────────────────────────────
    # The server install/run-iq3_xxs.sh starts, without --open (browser tab):
    #   --lazy         load the model on the first request, not at login
    #   --idle-unload  free both 3090s after 15 idle minutes
    #   --before-load  unload Ollama's model first, so the VRAM is free
    systemd.user.services.strata = {
      Unit = {
        Description = "Strata local LLM server (OpenAI-compatible API)";
        After = ["network.target"];
      };
      Service = {
        WorkingDirectory = strata.app;
        ExecStart = lib.escapeShellArgs [
          "${strata.app}/python/bin/python3.12"
          "${strata.app}/serve/server.py"
          "--engine"
          "strata"
          "--config"
          strata.config
          "--host"
          "127.0.0.1"
          "--port"
          (toString strata.port)
          "--lazy"
          "--idle-unload"
          "900"
          "--before-load"
          "${config.services.ollama.package}/bin/ollama stop ${ollama.model} || true"
        ];
        Restart = "on-failure";
        RestartSec = 10;
      };
      Install.WantedBy = ["default.target"];
    };

    # ─── Hermes browser (Brave with CDP) ─────────────────────────────────
    systemd.user.services.hermes-browser = {
      Unit =
        {
          Description = "Brave with remote debugging for Hermes Agent";
        }
        // lib.optionalAttrs (!browserHeadless) {
          PartOf = ["graphical-session.target"];
          After = ["graphical-session.target"];
        };
      Service = {
        ExecStart = lib.concatStringsSep " " ([
            hermesBrowserBin
            "--remote-debugging-address=127.0.0.1"
            "--remote-debugging-port=${toString cdpPort}"
            "--user-data-dir=%h/.hermes/chrome-debug"
            "--no-first-run"
            "--no-default-browser-check"
          ]
          ++ lib.optional browserHeadless "--headless=new");
        Restart = "on-failure";
        RestartSec = 5;
      };
      Install.WantedBy =
        if browserHeadless
        then ["default.target"]
        else ["graphical-session.target"];
    };

    # ─── Hermes Agent ────────────────────────────────────────────────────
    # Runs as you, as upstream recommends for a personal machine (so the
    # agent has your user's permissions). Config is declarative: `hermes
    # setup` / `config set` are blocked; change it here and rebuild.
    programs.hermes-agent = {
      enable = true; # `hermes` on PATH + HERMES_HOME=~/.hermes
      desktop.enable = true; # Hermes Desktop in the app menu
    };

    # Codex Theme for Hermes Desktop, as a regular (writable) file.
    home.activation.hermesCodexTheme = lib.mkAfter ''
      install -Dm644 ${codexThemeSrc}/desktop/plugin.js "$HOME/.hermes/desktop-plugins/codex-theme/plugin.js"
    '';

    services.hermes-agent = {
      enable = true;

      # Background gateway: cron jobs, messaging platforms (tokens go into
      # secrets/hermes.env); `hermes chat` attaches to it.
      gateway.enable = true;

      # Web dashboard, loopback only (no auth needed).
      backend = {
        mode = "dashboard";
        port = 9119;
      };

      # Symlinked into ~/.hermes/plugins; also list each in
      # settings.plugins.enabled.
      extraPlugins = [
        memoryWikiPlugin
        obsidianMemoryPlugin
      ];

      # Non-secret env vars, merged into ~/.hermes/.env (world-readable store).
      environment.OBSIDIAN_VAULT_PATH = obsidianVault;

      # Secrets, decrypted by sops-nix and merged into ~/.hermes/.env. The
      # built-in `anthropic` provider is enabled by ANTHROPIC_API_KEY here.
      environmentFiles = lib.optional hasHermesSecret config.sops.secrets.hermes-env.path;

      settings = {
        # Default model: the local server picked by localBackend.
        model =
          {
            provider = "custom";
            default = localEndpoint.model;
            inherit (localEndpoint) base_url;
            context_length = contextLength;
          }
          // lib.optionalAttrs (localBackend == "ollama") {
            ollama_num_ctx = contextLength;
          };

        # Main agent + subagents within the server's slots. With one Strata
        # slot, subagents still work but run one after another.
        delegation.max_concurrent_children = lib.max 1 (localEndpoint.slots - 1);

        # Browser tools use hermes-browser in every session, not only after
        # a manual `/browser connect`.
        browser.cdp_url = "http://127.0.0.1:${toString cdpPort}";

        dashboard.theme = "midnight";

        # Names from each plugin's plugin.yaml (not the repo names).
        plugins.enabled = [
          "memory-wiki"
          "obsidian-memory"
        ];

        # Optional: fall back to Claude when the local model errors out
        # (5xx, malformed responses). Every fallback turn is billed.
        # fallback_providers = [
        #   { provider = "anthropic"; model = "claude-sonnet-5-5"; }
        # ];
      };
    };
  };

  # ─── Secrets (sops-nix) ────────────────────────────────────────────────
  # Decrypted to /run/secrets/hermes-env (tmpfs, readable only by you)
  # before Home Manager merges it into ~/.hermes/.env.
  sops = {
    age.sshKeyPaths = [sshKey];
    gnupg.sshKeyPaths = [];
    secrets = lib.mkIf hasHermesSecret {
      hermes-env = {
        sopsFile = hermesSecretFile;
        format = "dotenv";
        owner = user;
      };
    };
  };

  # `sops secrets/hermes.env` decrypts with the same SSH key (see
  # SOPS_AGE_KEY_CMD in the home-manager block above).
  environment.systemPackages = [pkgs.sops pkgs.ssh-to-age];
}
