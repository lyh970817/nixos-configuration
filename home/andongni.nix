{ config, pkgs, ... }:

{
  # Configuration Management Strategy:
  # - Simple configs: Managed by home-manager (git, tmux, htop, starship, etc.)
  # - Theme-aware: Home Manager + monitor-driven hooks (foot, rofi, mako, fzf)
  # - Complex/Active: Symlinked from ~/.nixos-config/dotfiles (nvim, yazi, hypr)
  # - Sensitive: Manual (ssh)

  imports = [
    ./programs/shell.nix
    ./programs/git.nix
    ./programs/peer-dashboards.nix
    ./programs/ssh.nix
    ./programs/mpv.nix
    ./programs/mpv-translate.nix
    ./programs/gnome-keyring.nix
    ./programs/starship.nix
    ./programs/tmux.nix
    ./programs/htop.nix
    ./programs/btop.nix
    ./programs/foot.nix
    ./programs/kitty.nix
    ./programs/mako.nix
    ./programs/rofi.nix
    ./programs/networkmanager-dmenu.nix
    ./programs/shortcut-cheatsheet.nix
    ./programs/fzf.nix
    ./programs/newt.nix
    ./programs/r.nix
    ./programs/apptainer.nix
    ./programs/fastfetch.nix
    ./programs/codexbar.nix
    ./programs/codex-theme.nix
    ./programs/claude.nix
    ./programs/backpass.nix
    ./programs/chatgpt.nix
    ./programs/claude-desktop.nix
    ./programs/visual-verification.nix
    ./programs/explain-session.nix
    ./programs/twitter-cli.nix
    ./programs/xiaohongshu-cli.nix
    ./programs/scansci-oa.nix
    ./programs/annas-books.nix
    ./programs/kcl-fetch.nix
    ./programs/herdr.nix
    ./programs/terminal-browser.nix
    ./programs/peer-browser.nix
    ./programs/termium.nix
    ./programs/tuicr.nix
    ./programs/hyprwhspr.nix
    ./programs/quicktui.nix
    ./programs/screen-record.nix
    ./programs/launchers.nix
    ./programs/image-open.nix
    ./programs/iso-open.nix
    ./programs/html-open.nix
    ./programs/explain-preview.nix
    ./programs/explain-sync.nix
    ./programs/obsidian-explain.nix
    ./programs/pre-commit.nix
    ./programs/qutebrowser.nix
    ./programs/nvim-theme.nix
    ./programs/yazi-theme.nix
    ./programs/lsd.nix
    ./programs/dotfiles.nix
    ./programs/mutable-configs.nix
    ./directories.nix
    ./desktop/audio-mute-notify.nix
    ./desktop/btop-workspace.nix
    ./desktop/chatgpt-workspace.nix
    ./desktop/mandala-wallpaper.nix
    ./desktop/theming.nix
    ./desktop/hyprsunset.nix
    ./desktop/phosphor-switch.nix
    ./desktop/xdg.nix
    ./packages/base.nix
    ./packages/desktop.nix
    ./packages/development.nix
    ./packages/fonts.nix
  ];

  home.username = "andongni";
  home.homeDirectory = "/home/andongni";

  # Environment variables
  home.sessionVariables = {
    EDITOR = "nvim";
    TERMINAL = "kitty";
    JAVA_HOME = "${pkgs.jdk17}/lib/openjdk";
    SSH_AUTH_SOCK = "$HOME/.bitwarden-ssh-agent.sock";
    NPM_CONFIG_PREFIX = "$HOME/.npm-global";
    # Keep language-managed data and caches out of the home-directory root.
    GOPATH = "${config.xdg.dataHome}/go";
    GOBIN = "$HOME/.local/bin";
    GOMODCACHE = "$HOME/.cache/go/mod";
    GOCACHE = "$HOME/.cache/go/build";
    R_LIBS_USER = "${config.xdg.dataHome}/R/library/%v";
    SCRATCH_DIR = "$HOME/.scratch";
    PI_NO_PTY = "1";
  };

  home.sessionPath = [
    "$HOME/.npm-global/bin"
    "$HOME/.local/bin"
  ];

  # Apply the same locations to Go invocations that do not inherit the shell
  # environment, such as installer subprocesses started by desktop apps.
  xdg.configFile."go/env".text = ''
    GOPATH=${config.xdg.dataHome}/go
    GOBIN=${config.home.homeDirectory}/.local/bin
    GOCACHE=${config.home.homeDirectory}/.cache/go/build
    GOMODCACHE=${config.home.homeDirectory}/.cache/go/mod
  '';

  # Let Home Manager manage itself
  programs.home-manager.enable = true;

  # This value determines the Home Manager release
  home.stateVersion = "25.05";
}
