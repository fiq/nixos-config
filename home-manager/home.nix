{ config, pkgs, lib, inputs, isArm, isDarwin, isAsahi, role, ... }:
let
  claude = import ./claude.nix { inherit pkgs; };
  isAarch64Darwin = isArm && isDarwin;
  isAarch64Linux = isArm && !isDarwin;
  omniwmPython = pkgs.python3.withPackages (ps: [ ps.tomli-w ]);

  # ---- ROLE: how much GUI this config gets ----------------------------------
  # role is set per entry in home-manager/default.nix (free choice, not tied
  # to a machine):
  #   full-desktop  everything
  #   tiling        everything except guiHeavyApps
  #   server        CLI only: no guiHeavyApps, no guiApps, and no GUI programs
  #                 (firefox, vscode, wezterm; see the `lib.mkIf guiAll` below)
  guiAll = role != "server";
  guiHeavy = role == "full-desktop";

  # Big GUI apps: full-desktop only.
  guiHeavyApps = [
    pkgs.jetbrains.idea
    pkgs.slack
  ] ++ lib.optionals (!isAarch64Darwin) [
    pkgs.gimp3
  ];

  # Other GUI apps: full-desktop and tiling, not server.
  guiApps = [
    pkgs.google-chrome
    pkgs.keepassxc
    pkgs.kitty
    pkgs.signal-desktop
    pkgs.warp-terminal
  ] ++ lib.optionals (isDarwin) [
    pkgs.rectangle
  ];
  # ---------------------------------------------------------------------------
in
{
  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.allowUnfreePredicate = pkg: builtins.elem (lib.getName pkg) [
    "vscode"
  ];

  nixpkgs.overlays = [
    inputs.nix-vscode-extensions.overlays.default
  ];

  # Firefox chooses its audio backend (cubeb) by probing at startup. On Linux,
  # if pipewire's libjack is reachable (the old global
  # services.pipewire.jack.enable, or launching via `pw-jack`) cubeb picks JACK:
  # Firefox then registers as a JACK DSP client, emits no audible sound, and
  # never appears in pavucontrol. Pin it to PulseAudio so it stays on Pulse
  # either way. Status "default" leaves it overridable in about:config.
  #
  # Darwin has no JACK and uses the audiounit backend, so the pin must not
  # apply there -- forcing "pulse" on macOS would break audio outright.
  #
  # No profiles are declared, so home-manager does not manage profiles.ini and
  # existing profiles are left alone.
  programs.firefox = lib.mkIf guiAll {
    enable = true;
    configPath = ".mozilla/firefox";
    policies.Preferences = lib.optionalAttrs (!isDarwin) {
      "media.cubeb.backend" = {
        Value = "pulse";
        Status = "default";
      };
    };
  };

  # OmniWM (macOS niri-style tiling WM). programs.omniwm.settings is left
  # at its default ({}) so the module does not manage settings.toml itself
  # -- the activation script below merges the committed base
  # (dotfiles/omniwm-settings.toml) with an optional, untracked
  # ~/.config/omniwm/settings-mutable.toml (same pattern as .zshrc-mutable)
  # and writes the result. Per-machine or experimental tweaks go in
  # settings-mutable.toml instead of touching this repo; see
  # dotfiles/omniwm-merge-settings.py for the merge rules.
  programs.omniwm.enable = isAarch64Darwin;
  home.activation = lib.optionalAttrs isAarch64Darwin {
    omniwmSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      $DRY_RUN_CMD mkdir -p "$HOME/.config/omniwm"
      $DRY_RUN_CMD ${omniwmPython}/bin/python3 ${./dotfiles/omniwm-merge-settings.py} \
        ${./dotfiles/omniwm-settings.toml} \
        "$HOME/.config/omniwm/settings-mutable.toml" \
        "$HOME/.config/omniwm/settings.toml"
    '';
  };
  programs.java.enable = true;
  programs.java.package = pkgs.jdk21;
  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "22.11"; # Please read the comment before changing.

  # The home.packages option allows you to install Nix packages into your
  # environment.
  # CLI tools for every role; GUI apps come from the ROLE block at the top.
  home.packages = claude.packages ++ [
    pkgs.cmake
    pkgs.emacs
    pkgs.git
    pkgs.gpt-cli
    pkgs.ffmpeg
    pkgs.figlet
    pkgs.fzf
    pkgs.jq
    pkgs.libsndfile
    pkgs.mc
    pkgs.mecab
    pkgs.mpg123
    pkgs.neovim
    pkgs.protobuf
    pkgs.ripgrep
    pkgs.rustup
    pkgs.silver-searcher-ng
    pkgs.tmux
    pkgs.tree
    pkgs.vim-full
    pkgs.vimPlugins.vim-colorschemes
    pkgs.watch
    pkgs.wget 
  ] ++ lib.optionals guiAll guiApps
    ++ lib.optionals guiHeavy guiHeavyApps
    ++ lib.optionals (isAsahi || isDarwin) [
    # asahi does not have my genai config enabled 
    pkgs.codex
  ]
    # icebox: save/restore agent sessions in tmux (Linux only, reads /proc)
    ++ lib.optionals (!isDarwin) [
    inputs.agent-session-icebox.packages.${pkgs.stdenv.hostPlatform.system}.default
  ]; 

#  ++ lib.optionals (!isAarch64Linux) [ pkgs.slack ];

  # Home Manager is pretty good at managing dotfiles. The primary way to manage
  # plain files is through 'home.file'.
  home.file = {
    # # Building this configuration will create a copy of 'dotfiles/screenrc' in
    # # the Nix store. Activating the configuration will then make '~/.screenrc' a
    # # symlink to the Nix store copy.
    # ".screenrc".source = dotfiles/screenrc;
    ".p10k.zsh".source = dotfiles/p10k.zsh;
    ".tmux.conf".source = dotfiles/tmux.conf;
    ".claudeignore".text = claude.ignoreText;

    # # You can also set the file content immediately.
    # ".gradle/gradle.properties".text = ''
    #   org.gradle.console=verbose
    #   org.gradle.daemon.idletimeout=3600000
    # '';
  };

  home.language = {
    base = "en_US.UTF-8";
    collate = "C";
  };

  # You can also manage environment variables but you will have to manually
  # source
  #
  #  ~/.nix-profile/etc/profile.d/hm-session-vars.sh
  #
  # or
  #
  #  /etc/profiles/per-user/(raf|innovation)/etc/profile.d/hm-session-vars.sh
  #
  # if you don't want to manage your shell through Home Manager.
  home.sessionVariables = {
    EDITOR = "vim";
    ZSH_TMUX_AUTOSTART = "true";
    ZSH_TMUX_AUTOCONNECT = "true";
    ZSH_TMUX_FIXTERM = "true";
    TERMINFO_DIRS = "${pkgs.ncurses}/share/terminfo";
  };
  # Enable helix
  programs.helix.enable = true;

  # Enable nushell (installed only; login shell stays zsh)
  programs.nushell = {
    enable = true;
    loadSessionVariables = true;
  };

  # setup fzf
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    enableNushellIntegration = true;
  };


  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;

  # Aliaes
  home.shellAliases = {
    pyenv-init = "nix develop github:fiq/nix-pyenv-flake --impure";
    ns="nix search --experimental-features 'nix-command flakes' nixpkgs";
  };

  # zsh
  programs.zsh = {
    enable = true;
    defaultKeymap = "emacs";
    shellAliases = claude.shellAliases;
    plugins = [
      {
        name = "powerlevel10k-config";
        src = ./dotfiles;
        file = "p10k.zsh";
      }
    ];
    oh-my-zsh = {
      enable = true;
      plugins = ["git" "tmux" "themes" "bundler" "dotenv" "rake" "rbenv" "ruby"]; 
      };
    syntaxHighlighting.enable = true;
    enableCompletion = true;
    autosuggestion.enable = true;
    historySubstringSearch.enable = true;
    zplug = {
      enable = true;
      plugins = [
        {
          name = "romkatv/powerlevel10k";
          tags = [ "as:theme" "depth:1" ];
        }
      ];
    };
    initContent = ''
export NVM_DIR="$HOME/.nvm"
[ -s "$NVM_DIR/nvm.sh" ] && \. "$NVM_DIR/nvm.sh"  # This loads nvm
[ -s "$NVM_DIR/bash_completion" ] && \. "$NVM_DIR/bash_completion"  # This loads nvm bash_completion

export NIX_CONFIG="experimental-features = nix-command flakes"

# prompt
#source ''${ZDOTDIR:-~}/.p10k.zsh
[ -s "$HOME/.zshrc-mutable" ] && \. "$HOME/.zshrc-mutable" # local overrides
   '';
  };


  # vscode
  programs.vscode = lib.mkIf guiAll {
    enable = true;
    profiles.default = {
      extensions = (with pkgs.vscode-extensions; [
        dracula-theme.theme-dracula
        vscodevim.vim
        yzhang.markdown-all-in-one
        vscjava.vscode-java-pack
        genieai.chatgpt-vscode
      ]) ++ claude.vscodeExtensions;

      userSettings = {
        # Use a stable wrapper path for VS Code that prefers the npm-installed
        # Claude CLI when present and otherwise falls back to the system one.
        "claudeCode.claudeProcessWrapper" = "/home/raf/.nix-profile/bin/claude-vscode-wrapper";

        "ollamaAgent.host" = "localhost";
        "ollamaAgent.port" = "11434";
        "ollamaAgent.enableProjectIndex" = "true";
        "ollamaAgent.model" = "qwen3-coder-30b-16k";

        "ollamaAgentChat.model" = "qwen3-coder-30b-16k";
        "ollamaAgentChat.provider" = "ollama";
        "ollamaAgentChat.capabilities" = ["tool_use"];
      };
    };
    mutableExtensionsDir = true;
  };
  

  # wezterm
  programs.wezterm = lib.mkIf guiAll {
    enable = true;
    extraConfig = ''

return {
  font = wezterm.font("SauceCodePro Nerd Font Mono"),
  font_size = 15,
  color_scheme = "Catppuccin Macchiato",
  window_background_opacity = 0.95,
  window_padding = {
    top = 0,
    bottom = 0,
    left = 0,
    right = 0,
  },
}

    '';
  };

  # macOS: copy app bundles into ~/Applications/Home Manager Apps/ instead
  # of symlinking them. Spotlight does not follow symlinks into /nix/store,
  # so linked apps are invisible to Spotlight/Launchpad. Copying resolves
  # the bundles to real directories that Spotlight indexes natively.
  # Upstream option (PR nix-community/home-manager#8031). Conflicts with
  # the default linkApps behaviour, so disable that.
  #
  # Darwin-only; the option itself asserts platform.
  targets.darwin.linkApps.enable = lib.mkIf isDarwin false;
  targets.darwin.copyApps.enable = lib.mkIf isDarwin true;

  # The upstream pre-flight check touches .DS_Store inside every bundle; that
  # fails on signed bundles (Chrome, OmniWM) without the App Management
  # permission. It then shells out to `launchctl managername` and, for any
  # answer but "Aqua", reports it as "running over SSH" and aborts -- which is
  # what happens when the terminal emulator itself sits outside the Aqua
  # launchd session (ours reports "Background"). The rsync below is a no-op
  # for unchanged bundles, so skip the check.
  targets.darwin.copyApps.enableChecks = lib.mkIf isDarwin false;
}
