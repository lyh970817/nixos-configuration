{
  config,
  pkgs,
  osConfig,
  ...
}:

let
  role = osConfig.portable.role;
  peerHost = osConfig.portable.peerHost;

  # Runs on home after the laptop hands off its monitor-derived mode. Herdr is
  # preferred; the tmux fallback has its own socket so its server-global theme
  # can never collide with home-local main/secondary sessions.
  remoteTerminalSession = pkgs.writeShellApplication {
    name = "remote-terminal-session";
    runtimeInputs = [ pkgs.tmux ];
    text = ''
      case "''${THEME_MODE:-}" in
        dark | light) ;;
        *)
          echo "remote-terminal-session: THEME_MODE must be dark or light" >&2
          exit 64
          ;;
      esac

      if command -v remote-herdr-client >/dev/null 2>&1 \
        && remote-herdr-client; then
        exit 0
      fi

      exec tmux -L laptop new-session -A -d -s remote \
        -e THEME_MODE="$THEME_MODE" ";" attach -t remote
    '';
  };

  # Runs inside the already-themed Kitty window on the laptop. It retries the
  # connection to home, handing the exact laptop viewer mode to the remote
  # session. If home is unavailable, the same terminal remains useful as a
  # local shell without changing its captured laptop theme.
  #
  # Home's OpenSSH port (modules/services/openssh.nix) is tried first because it
  # negotiates zlib, which Tailscale SSH does not: Herdr forwards
  # terminal-browser frames as raw RGBA that compresses 10-70x. ssh exits 255
  # for its own failures; one that quick means that endpoint is unusable (not
  # rebuilt yet, key not authorized, host key changed), so the same attempt
  # continues over Tailscale SSH instead. A 255 after a longer run is a dropped
  # session and goes round the retry loop like any other failure.
  homeTerminalConnect = pkgs.writeShellApplication {
    name = "home-terminal-connect";
    runtimeInputs = [
      pkgs.openssh
      pkgs.coreutils
    ];
    text = ''
      case "''${THEME_MODE:-}" in
        dark | light) ;;
        *)
          echo "home-terminal-connect: THEME_MODE must be dark or light" >&2
          exit 64
          ;;
      esac

      PEER=${pkgs.lib.escapeShellArg peerHost}

      if [ -z "$PEER" ]; then
        exec "''${SHELL:-${pkgs.bash}/bin/bash}"
      fi

      REMOTE="theme-hold $THEME_MODE remote-terminal-session"
      COMPRESSED=(
        -p ${toString osConfig.portable.homeSshPort}
        -o Compression=yes
        -o BatchMode=yes
        -o ConnectTimeout=5
      )

      for _ in 1 2 3; do
        started=$SECONDS
        status=0
        ssh -t "''${COMPRESSED[@]}" "$PEER" "$REMOTE" || status=$?
        if [ "$status" -eq 0 ]; then
          exit 0
        fi
        if [ "$status" -eq 255 ] && [ $((SECONDS - started)) -lt 15 ]; then
          if ssh -t "$PEER" "$REMOTE"; then
            exit 0
          fi
        fi
        sleep 2
      done

      # Home unreachable/offline: fall back to a local shell.
      exec "''${SHELL:-${pkgs.bash}/bin/bash}"
    '';
  };

  # Laptop Super+Enter resolves the laptop monitor before Kitty starts, then
  # the child above transports that immutable mode through SSH to home.
  homeTerminal = pkgs.writeShellApplication {
    name = "home-terminal";
    text = ''
      if ! mode="$(theme-mode)"; then
        echo "home-terminal: cannot determine the laptop monitor theme" >&2
        exit 1
      fi
      case "$mode" in
        dark | light) ;;
        *)
          echo "home-terminal: invalid laptop monitor theme: $mode" >&2
          exit 1
          ;;
      esac

      export THEME_MODE="$mode"
      exec ${pkgs.kitty}/bin/kitty --class kitty-float home-terminal-connect
    '';
  };

  # Attaches (or creates) the local 'remote' Herdr session — the one SSH
  # sessions from the laptop land in — from a terminal launched right here on
  # home. Non-modal: Super+Enter keeps meaning "my local session"; this is a
  # separate, deliberate action for the rare occasion of walking over to the
  # home desk and wanting to see what the laptop session was doing.
  #
  # The caller must supply the laptop's current monitor-derived mode before
  # Kitty starts. This deliberately bypasses remote-herdr-client, so viewing
  # the session locally never makes openers think a remote viewer is attached.
  attachRemote = pkgs.writeShellApplication {
    name = "attach-remote";
    runtimeInputs = [ pkgs.herdr ];
    text = ''
      case "''${THEME_MODE:-}" in
        dark | light) ;;
        *)
          echo "attach-remote: THEME_MODE must be supplied by laptop-terminal" >&2
          exit 64
          ;;
      esac
      exec herdr --session remote
    '';
  };

  # Home Super+Ctrl+Enter represents the laptop viewer even though the window
  # is displayed on home. Resolve the live laptop mode before opening Kitty;
  # an unreachable laptop or invalid reply is an error, never a cached guess.
  laptopTerminal = pkgs.writeShellApplication {
    name = "laptop-terminal";
    runtimeInputs = [ pkgs.openssh ];
    text = ''
      PEER=${pkgs.lib.escapeShellArg peerHost}
      if [ -z "$PEER" ]; then
        echo "laptop-terminal: no laptop peer is configured" >&2
        exit 1
      fi

      if ! mode="$(ssh "$PEER" theme-mode)"; then
        echo "laptop-terminal: cannot determine the laptop monitor theme from $PEER" >&2
        exit 1
      fi
      case "$mode" in
        dark | light) ;;
        *)
          echo "laptop-terminal: invalid monitor theme from $PEER: $mode" >&2
          exit 1
          ;;
      esac

      export THEME_MODE="$mode"
      exec ${pkgs.kitty}/bin/kitty --class kitty-float attach-remote
    '';
  };

  # The nvim-treesitter plugin (main branch, pinned in
  # dotfiles/nvim/lazy-lock.json) ships latex queries written for the grammar
  # rev its own lockfile pins; nixpkgs' older 7e0ecdc parser lacks nodes like
  # curly_group_text, so highlights.scm fails with "Impossible pattern" on
  # every markdown buffer containing math. Rebuild the grammar at the plugin's
  # pinned rev (lockfile.json in the lazy-installed plugin) with the same
  # nixpkgs builder; bump this rev when a lazy-lock.json update moves the
  # plugin's latex pin.
  latexGrammar = pkgs.vimPlugins.nvim-treesitter.builtGrammars.latex.overrideAttrs {
    version = "0.0.0+rev=7b06f6e";
    src = pkgs.fetchFromGitHub {
      owner = "latex-lsp";
      repo = "tree-sitter-latex";
      rev = "7b06f6ed394308e7407a1703d2724128c45fc9d7";
      hash = "sha256-HbRjblLBExpBkBBjHyEHfnK0oootjAsqkwjmGH3/UYI=";
    };
  };

  # render-markdown.nvim with table cell wrapping (its open PR #617,
  # max_table_width). The upstream pin 4663eb3 (2026-08-11, matching the
  # lazy-lock.json entry it replaces) postdates the PR head by 27 commits, so
  # the PR is carried as a patch rebased onto the pin: upstream had replaced
  # request/offset.lua with request/inline.lua, which already stores the
  # inlined virtual text the PR needs. dotfiles/nvim/lua/plugins/markdown.lua
  # loads this store path via lazy's `dir` (lazy cannot fetch refs/pull/*
  # commits, and the PR head alone would downgrade two months of fixes).
  # Delete patch + block when upstream merges #617 and the lazy pin moves past
  # it.
  renderMarkdownWrap = pkgs.applyPatches {
    name = "render-markdown.nvim-4663eb3-pr617";
    src = pkgs.fetchFromGitHub {
      owner = "MeanderingProgrammer";
      repo = "render-markdown.nvim";
      rev = "4663eb3ecd538bd5062628fb6d95bbe6bdca78f6";
      hash = "sha256-t9mgh+4/5BWUSeXea8757xWhxJDe4XCzJAi1KumG0co=";
    };
    patches = [ ./render-markdown-pr617-table-wrap.patch ];
  };

  # Lua fragment included by dotfiles/hypr/hyprland.lua. The Hyprland .conf
  # format is removed in 0.57, so this is Lua rather than keyword lines.
  roleLua =
    if role == "remote" then
      ''
        -- Remote role: Super+Enter and boot connect to home using the laptop monitor theme; Super+Shift+Enter opens local Herdr in that same local mode.
        local onHyprlandStart = ...
        hl.bind("SUPER + Return", hl.dsp.exec_cmd("btop-workspace exec home-terminal"))
        hl.bind("SUPER + SHIFT + Return", hl.dsp.exec_cmd("btop-workspace exec kitty --class kitty-float herdr"))
        onHyprlandStart(function()
          hl.exec_cmd("btop-workspace exec home-terminal")
        end)
        -- Remote laptop: lid close turns the screen off via DPMS without
        -- suspending. logind ignores the lid; see modules/system/lid.nix.
        hl.bind("switch:on:Lid Switch", hl.dsp.dpms({ action = "off" }), { locked = true })
        hl.bind("switch:off:Lid Switch", hl.dsp.dpms({ action = "on" }), { locked = true })
        -- Manual escape hatch for the DPMS-off state. Nothing else restores the
        -- panel: there is no idle daemon here, so a bouncy lid sensor that
        -- reports a close without the matching open leaves the screen dark
        -- indefinitely. Fn+F12 is the only Fn combo the X30W-K emits that
        -- nothing binds — it arrives as a plain AT KEY_SCROLLLOCK (code 70)
        -- that keyd forwards untouched, and Scroll_Lock is in no modifier_map
        -- in the us layout, so it cannot latch a modifier. Deliberately "on"
        -- only, never a toggle: a toggle here could blank the screen and would
        -- then be the only way out.
        hl.bind("Scroll_Lock", hl.dsp.dpms({ action = "on" }), { locked = true })
        -- Remote laptop: every external output mirrors the built-in panel.
        -- eDP-1 is the one screen being looked at, so a second display is
        -- always a duplicate of it rather than extra desk space. Listed per
        -- connector (the X30W-K exposes exactly these three) because a
        -- catch-all output = "" would also match eDP-1 and ask it to mirror
        -- itself.
        for _, output in ipairs({ "HDMI-A-1", "DP-1", "DP-2" }) do
          hl.monitor({ output = output, mode = "preferred", position = "auto", scale = 1, mirror = "eDP-1" })
        end
        -- Re-assert the e-ink panel's own rule, which hyprland.lua sets before
        -- it includes this file. Measured on Hyprland 0.56.1: the LAST matching
        -- monitor rule wins, with no precedence for desc: over a connector
        -- name. Without this line the mirror rules above would capture the
        -- Paperlike whenever it lands on one of those three connectors, costing
        -- both its native mode and the light-mode trigger that
        -- scripts/monitor-switch.sh derives from its presence. Keep identical
        -- to the copy in dotfiles/hypr/hyprland.lua.
        hl.monitor({
          output = "desc:DSC Paperlike H D",
          mode = "2200x1650@40",
          position = "0x0",
          scale = 1.666667,
        })
      ''
    else
      ''
        -- Home role: local sessions snapshot the home monitor theme; the laptop attachment queries and snapshots the laptop monitor theme before Kitty starts.
        hl.bind("SUPER + Return", hl.dsp.exec_cmd("btop-workspace exec kitty --class kitty-float tmux new-session -A -s main"))
        hl.bind("SUPER + SHIFT + Return", hl.dsp.exec_cmd("btop-workspace exec kitty --class kitty-float tmux new-session -A -s secondary"))
        hl.bind("SUPER + CTRL + Return", hl.dsp.exec_cmd("btop-workspace exec laptop-terminal"))
      '';

in
{
  home.packages = [
    remoteTerminalSession
    homeTerminalConnect
    homeTerminal
    attachRemote
    laptopTerminal
  ];

  xdg.configFile = {
    # Recursive so the colorscheme generated by programs/nvim-theme.nix can
    # live alongside the symlinked tree.
    "nvim" = {
      source = ../../dotfiles/nvim;
      recursive = true;
    };
    # Prebuilt latex tree-sitter parser on the runtimepath. The latex grammar
    # has no generated parser.c upstream, and :TSInstall latex breaks with
    # tree-sitter CLI 0.26.9 (it removed the `--no-bindings` flag
    # nvim-treesitter passes to `tree-sitter generate`), so Nix supplies the
    # compiled parser instead; dotfiles/nvim/lua/plugins/treesitter.lua keeps
    # latex out of ensure_installed/TSUpdate. The rev is overridden above to
    # match the plugin's queries.
    "nvim/parser/latex.so".source = "${latexGrammar}/parser";
    # Patched render-markdown.nvim source for the lazy `dir` spec in
    # dotfiles/nvim/lua/plugins/markdown.lua; see renderMarkdownWrap above.
    "nvim/vendor/render-markdown.nvim".source = renderMarkdownWrap;
    # Recursive so the generated role.lua can live alongside the symlinked tree.
    "hypr" = {
      source = ../../dotfiles/hypr;
      recursive = true;
    };
    "hypr/role.lua".text = roleLua;
    # Shell-sourceable twin of role.lua so plain dotfile scripts (which are
    # deployed verbatim and cannot be templated) can reach the per-machine
    # facts: monitor-switch.sh branches on HYPR_ROLE, btop-dashboard.sh points
    # its remote pane at HYPR_PEER_HOST. Empty peer means no peer configured,
    # which every consumer has to tolerate.
    "hypr/role.env".text = ''
      HYPR_ROLE=${role}
      HYPR_PEER_HOST="${peerHost}"
    '';
    # Recursive so the flavor generated by programs/yazi-theme.nix can live
    # alongside the symlinked tree.
    "yazi" = {
      source = ../../dotfiles/yazi;
      recursive = true;
    };
    "znt".source = ../../dotfiles/znt;
  };
}
