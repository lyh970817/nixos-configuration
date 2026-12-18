{
  lib,
  stdenvNoCC,
  stdenv,
  fetchurl,
  autoPatchelfHook,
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
    # Over SSH the image data per window is capped: herdr re-sends every
    # update as uncompressed RGBA, ~50 MB/s for an animating page, and a cap
    # of 8 keeps that near 14 MB/s without stalling; caps of 1-3 stall for
    # seconds. The cap is read per window, so local windows of the same daemon
    # stay uncapped.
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
    if [ -n "\''${SSH_CONNECTION:-}" ]; then
      export TERMINAL_BROWSER_IMAGE_RATE="\''${TERMINAL_BROWSER_IMAGE_RATE:-8}"
    fi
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
