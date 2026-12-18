{
  lib,
  stdenv,
  fetchurl,
  makeWrapper,
  runtimeShell,
  brave,
  libseccomp,
  libsecret,
  glib,
}:

# Upstream publishes only an unversioned `latest` pointer, no checksum, so it
# can't be pinned. The FOD hash goes stale whenever Anthropic republishes —
# re-fetch and bump `sha256` together with `version`, taken from
# `claude-science --version` on the fetched binary. The store binary is
# read-only, so the app's own self-updater cannot work; updates come through
# this derivation.
stdenv.mkDerivation {
  pname = "claude-science";
  version = "0.1.76";

  src = fetchurl {
    url = "https://downloads.claude.ai/claude-science/latest/linux-x64";
    sha256 = "sha256-8TzMDiLZKYP1+/VYNgzSE82GKWlPAFZaoJ4oHQPwWKA=";
  };

  dontUnpack = true;
  dontBuild = true;
  dontStrip = true;
  # Leave the ELF byte-for-byte as shipped. It carries its app payload inside
  # the binary, and patchelf's rewrite (interpreter + runpath, including the
  # fixup phase's --shrink-rpath) crashes it at startup depending on the new
  # layout: 0.1.76 segfaulted on `--version` once patched, ran fine unpatched.
  # It runs through nix-ld instead (programs.nix-ld, both roles, as for Claude
  # Code), and the dlopen'd libraries come from the wrapper's LD_LIBRARY_PATH.
  dontPatchELF = true;

  nativeBuildInputs = [ makeWrapper ];

  installPhase = ''
    runHook preInstall

    # The raw, unpatched ELF lives in libexec; bin/ holds the wrapper.
    install -Dm755 $src $out/libexec/claude-science

    # The vendored sharp bits (sharp-linux-x64-*.node, libvips-cpp.so.*) are
    # unpacked into $HOME/.claude-science/runtime at *runtime* and carry only
    # $ORIGIN RPATHs, so they need libstdc++ from LD_LIBRARY_PATH too.
    # libseccomp/libsecret/glib are dlopen'd by the app itself, not NEEDED.
    # Do NOT set or forward TMPDIR here: the app hard-fails while creating its
    # seccomp probe directory if TMPDIR points at a path that doesn't exist.
    makeWrapper $out/libexec/claude-science $out/bin/claude-science \
      --prefix LD_LIBRARY_PATH : ${
        lib.makeLibraryPath [
          stdenv.cc.cc.lib
          libseccomp
          libsecret
          glib
        ]
      }

    # `claude-science url` only talks to an already-running daemon and fails
    # otherwise; under Terminal=false that error is invisible. `serve --detached`
    # returns 0 only once the daemon is ready and is idempotent, but never opens
    # a browser — hence both, in order.
    # Upstream `claude-science open` hands the URL to xdg-open, which lands as a
    # tab in the already-running Brave. It honours no $BROWSER override and
    # prints the URL only on stderr, so drive Brave ourselves: `url` puts the
    # link alone on stdout (upstream's own idiom). That link is single-use and
    # expires in ~3 minutes, so call `url` exactly once per launch.
    # --app="$url" opens a chromeless app-style window (no tab strip, no address
    # bar); swap it for --new-window "$url" to get a normal browser window.
    # --dangerously-no-sandbox: the app's bwrap bind allowlist is hardcoded
    # ["/usr","/lib","/lib64","/bin","/sbin","/opt","/nix"], no "/run", so on
    # NixOS bash (/run/current-system/sw/bin/bash) and nix-ld's NIX_LD
    # (/run/current-system/sw/share/nix-ld/lib/ld.so) are unreachable inside the
    # namespace: 0/20 bundled stdio connectors work sandboxed vs 20/20 with the
    # flag. Tradeoff: the daemon gets full $HOME read/write and unrestricted
    # network. Real fix is upstream binding /run.
    # Quoted heredoc: only Nix interpolates, the shell leaves the body alone.
    cat > $out/bin/claude-science-open <<'EOF'
    #!${runtimeShell}
    set -eu
    ${placeholder "out"}/bin/claude-science serve --detached --dangerously-no-sandbox
    url=$(${placeholder "out"}/bin/claude-science url)
    exec ${brave}/bin/brave --app="$url"
    EOF
    chmod 755 $out/bin/claude-science-open

    # No StartupWMClass: --app= derives the window class from the URL host and path
    # only, dropping the query and port, so every launch lands on the same
    # brave-localhost__-Default. That is stable across nonces but not distinct — any
    # other localhost app window shares it. Chromium's --class=/--wm-class= do not
    # narrow it either: they leave an --app= window's class untouched, both when
    # Brave is already running and on a cold start.
    # Quoted heredoc: only Nix interpolates, the shell leaves the body alone.
    mkdir -p $out/share/applications
    cat > $out/share/applications/claude-science.desktop <<'EOF'
    [Desktop Entry]
    Type=Application
    Name=Claude Science
    GenericName=AI Research Workbench
    Comment=Anthropic's AI workbench for scientific research
    Exec=${placeholder "out"}/bin/claude-science-open
    Terminal=false
    Categories=Science;Education;Development;
    Keywords=claude;anthropic;ai;science;research;workbench;
    StartupNotify=false
    EOF
    chmod 444 $out/share/applications/claude-science.desktop

    runHook postInstall
  '';

  meta = {
    description = "Anthropic Claude Science workbench";
    homepage = "https://claude.com/product/claude-science";
    license = lib.licenses.unfree;
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
    mainProgram = "claude-science";
  };
}
