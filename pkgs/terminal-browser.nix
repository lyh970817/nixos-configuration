{
  lib,
  callPackage,
  stdenvNoCC,
  stdenv,
  fetchurl,
  autoPatchelfHook,
  coreutils,
  jq,
  alsa-lib,
  at-spi2-atk,
  at-spi2-core,
  cairo,
  cups,
  dbus,
  expat,
  glib,
  gtk3,
  libdrm,
  libgbm,
  libGL,
  libxkbcommon,
  nspr,
  nss,
  pango,
  systemdLibs,
  xorg,
}:

let
  viewerIsRemote = callPackage ./viewer-is-remote.nix { };
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "terminal-browser";
  version = "0.19.0";

  src = fetchurl {
    url = "https://terminal-browser.sh/install/dl/stable/v${finalAttrs.version}/terminal-browser-linux-x64.tar.gz";
    hash = "sha256-kkRmG3kFxS3x1Up7HoZHsxasgeMXPIspcbZXl3LR2ns=";
  };

  nativeBuildInputs = [ autoPatchelfHook ];

  buildInputs = [
    (lib.getLib stdenv.cc.cc)
    alsa-lib
    at-spi2-atk
    at-spi2-core
    cairo
    cups
    dbus
    expat
    glib
    gtk3
    libdrm
    libgbm
    libxkbcommon
    nspr
    nss
    pango
    systemdLibs
    xorg.libX11
    xorg.libXcomposite
    xorg.libXdamage
    xorg.libXext
    xorg.libXfixes
    xorg.libXrandr
    xorg.libxcb
  ];

  # Chromium dlopens these for GPU offscreen rendering and device discovery.
  runtimeDependencies = [
    libGL
    systemdLibs
  ];

  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    mkdir -p "$out/lib" "$out/bin"
    cp -a . "$out/lib/terminal-browser"
    main="$out/lib/terminal-browser/browser/dist/main.js"

    # The patched Electron keeps cookies under a Secret Service key whenever
    # one is reachable, and a later start without an unlocked keyring (an SSH
    # login after a reboot) silently and permanently drops every cookie. The
    # basic store keeps logins readable from any session, as 0.13 did.
    substituteInPlace "$main" --replace-fail \
      'import_electron9.app.commandLine.appendSwitch("disable-features", "FedCm");' \
      'import_electron9.app.commandLine.appendSwitch("disable-features", "FedCm");
    import_electron9.app.commandLine.appendSwitch("password-store", "basic");'

    # A split pane (`--split`, and any open from a non-interactive caller)
    # re-runs the launcher as a command typed into the new pane's shell, whose
    # environment comes from the terminal, not from the caller. Carry the
    # image cap across so an explicit TERMINAL_BROWSER_IMAGE_RATE survives and
    # the new pane does not decide again.
    cli="$out/lib/terminal-browser/cli/dist/main.js"
    substituteInPlace "$cli" --replace-fail \
      'return [...runner, "open", ...argv];' \
      'return [...(process.env.TERMINAL_BROWSER_IMAGE_RATE ? ["${coreutils}/bin/env", "TERMINAL_BROWSER_IMAGE_RATE=" + process.env.TERMINAL_BROWSER_IMAGE_RATE] : []), ...runner, "open", ...argv];'

    # home/programs/terminal-browser.nix links the profile directory this
    # names (sha256 of the install root); fail the build if the scheme moves.
    grep -qF 'createHash("sha256").update(stableIdentity(INSTALL_ROOT.root)).digest("hex").slice(0, 8)' "$main"
    grep -qF 'APP_DIR_NAME = `terminal-browser''${INSTALL_ROOT.dev ? "-dev" : ""}-''${suffix}`' "$main"

    # Replaces the upstream launcher in place, because the CLI re-executes
    # $TERMINAL_BROWSER_DIST_ROOT/bin/terminal-browser for split panes. The
    # store copy is pinned here, so `upgrade` (which reinstalls into
    # ~/.local/share via curl | bash) is refused. Telemetry and crash reports
    # default to off. Like upstream's launcher it exports the path it was
    # started by, which tab restore re-runs.
    #
    # A remote viewer's image data per window is capped: herdr re-sends every
    # update to every attached client as base64 RGBA. Measured 2026-12-18
    # (synthetic scrolling page, half-width pane on the laptop's 1890x1045
    # px window): the stream is ~4/3 of the cap, 24 -> ~32 MB/s, 32 -> ~40;
    # at 64 or uncapped herdr itself falls 2+ s behind even with a local
    # sink. Home's OpenSSH port (zlib, ~12x on this content) carried 24 with
    # no backlog and one core of zlib at 50-60%; at 32 zlib peaked at 100%
    # and lagged up to 1 s. Tailscale SSH (no compression) tops out near
    # 32 MB/s on the LAN, so 16 there. Off the LAN (peer relay ~2 Mbit/s,
    # DERP ~1) nothing fits and 8 just keeps it moving. herdr feeds every
    # client from one stream and a slow client held a fast one back by
    # 1.5 s, so the slowest attached remote viewer sets the cap; the link
    # is read from the attached clients (viewer-is-remote --links), never
    # from the pane's SSH_CONNECTION, which herdr fixes at server start.
    # With nobody remote the variable stays unset ("auto", uncapped).
    #
    # Only window-opening commands decide, and only then is `tailscale
    # status` (direct LAN path or not) consulted; the cap is fixed per window
    # when it opens. To override: TERMINAL_BROWSER_IMAGE_RATE=<MB/s|uncapped>
    # on the command for one window (passed through --split re-execs, see the
    # main.js patch above), or `terminal-browser config set render.imageRate
    # <MB/s>` for every window, which this script then leaves alone (the
    # variable would otherwise beat the setting).
    rate="$out/lib/terminal-browser/bin/ssh-image-rate.sh"
    cat > "$rate" <<'EOF'
    tb_image_rate() {
      local settings links status kind ip addr cap capped=""
      case "''${1:-}" in
        action | ls | shutdown | config | help | capabilities | setup | claude-bridge | clear-browsing-data | upgrade | -h | --help | -v | --version) return 0 ;;
      esac
      settings="''${TERMINAL_BROWSER_CONFIG_DIR:-''${XDG_CONFIG_HOME:-$HOME/.config}/terminal-browser}/settings.json"
      if [ -f "$settings" ] && ${jq}/bin/jq -e '(.["render.imageRate"] // "auto") != "auto"' "$settings" >/dev/null 2>&1; then
        return 0
      fi
      links="$(${viewerIsRemote}/bin/viewer-is-remote --links 2>/dev/null)" || return 0
      case "$links" in
        *openssh* | *tailscale*)
          status="$(${coreutils}/bin/timeout 5 /run/current-system/sw/bin/tailscale status --json 2>/dev/null)" || status=""
          ;;
      esac
      while read -r kind ip; do
        cap=8
        case "$kind" in
          openssh | tailscale)
            addr="$(${jq}/bin/jq -r --arg ip "$ip" \
              'first(.Peer[]? | select(any(.TailscaleIPs[]?; . == $ip)) | .CurAddr // empty) // empty' \
              <<<"$status" 2>/dev/null)" || addr=""
            case "$addr" in
              10.* | 192.168.* | 172.1[6-9].* | 172.2[0-9].* | 172.3[01].*)
                if [ "$kind" = openssh ]; then cap=24; else cap=16; fi
                ;;
            esac
            ;;
        esac
        if [ -z "$capped" ] || [ "$cap" -lt "$capped" ]; then capped=$cap; fi
      done <<<"$links"
      if [ -n "$capped" ]; then
        export TERMINAL_BROWSER_IMAGE_RATE="$capped"
      fi
    }
    if [ -z "''${TERMINAL_BROWSER_IMAGE_RATE:-}" ]; then
      tb_image_rate "$@"
    fi
    unset -f tb_image_rate
    EOF

    launcher="$out/lib/terminal-browser/bin/terminal-browser"
    cat > "$launcher" <<EOF
    #!${stdenv.shell}
    if [ "\''${1:-}" = upgrade ]; then
      echo "terminal-browser is pinned in pkgs/terminal-browser.nix; bump it there and rebuild." >&2
      exit 1
    fi
    case "\$0" in
      /*) export TERMINAL_BROWSER_LAUNCHER="\$0" ;;
    esac
    . "$rate"
    export TERMINAL_BROWSER_DIST_ROOT="$out/lib/terminal-browser"
    export TERMINAL_BROWSER_NO_TELEMETRY="\''${TERMINAL_BROWSER_NO_TELEMETRY:-1}"
    export TERMINAL_BROWSER_AGENT="\''${TERMINAL_BROWSER_AGENT:-$out/lib/terminal-browser/bin/agent-browser}"
    export ELECTRON_RUN_AS_NODE=1
    exec "$out/lib/terminal-browser/electron/pixel" "$out/lib/terminal-browser/cli/dist/main.js" "\$@"
    EOF
    chmod +x "$launcher"
    ln -s "$launcher" "$out/bin/terminal-browser"

    # `action` passes --cdp only on its first agent-browser call. agent-browser
    # folds HTTP(S)_PROXY/ALL_PROXY into the launch options of calls without
    # --cdp, so with a proxy exported (as in agent shells) the next call sees
    # changed options, restarts its daemon and drives a fresh headless
    # Chromium instead of the open browser. Attaching to a local CDP port
    # needs no proxy, so the launcher's TERMINAL_BROWSER_AGENT points `action`
    # at this proxy-free wrapper. peer-browser passes --cdp on every call.
    agent="$out/lib/terminal-browser/bin/agent-browser"
    cat > "$agent" <<EOF
    #!${stdenv.shell}
    unset HTTP_PROXY HTTPS_PROXY ALL_PROXY NO_PROXY http_proxy https_proxy all_proxy no_proxy \
      AGENT_BROWSER_PROXY AGENT_BROWSER_PROXY_BYPASS
    exec "$out/lib/terminal-browser/agent-browser/bin/agent-browser" "\$@"
    EOF
    chmod +x "$agent"

    runHook postInstall
  '';

  meta = {
    description = "A real Chromium browser inside the terminal, drawn with the kitty graphics protocol";
    homepage = "https://github.com/zenbu-labs/terminal-browser";
    license = lib.licenses.mit;
    mainProgram = "terminal-browser";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
})
