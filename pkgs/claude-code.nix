{
  lib,
  stdenv,
  fetchzip,
  makeWrapper,
  bubblewrap,
  procps,
  socat,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "claude-code";
  version = "2.1.352";

  src = fetchzip {
    url = "https://registry.npmjs.org/@anthropic-ai/claude-code-linux-x64/-/claude-code-linux-x64-${finalAttrs.version}.tgz";
    hash = "sha256-ZBz2hjjCPIWb3jQ2jU4cIx5yIryXxgVbR/Uzq7FM3io=";
  };

  nativeBuildInputs = [
    makeWrapper
  ];

  dontBuild = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall

    # The real binary keeps the basename `claude`: the kernel names the
    # process (/proc/<pid>/comm) after the exec'd file, and herdr identifies a
    # Claude pane from that name alone. wrapProgram would leave it as
    # `.claude-wrapped`, forcing herdr onto /proc/<pid>/cmdline, which it skips
    # while the process sits in uninterruptible sleep (e.g. paging in from
    # swap) and then drops the pane as an agent.
    install -Dm755 claude "$out/libexec/claude-code/claude"
    install -Dm644 LICENSE.md "$out/share/doc/claude-code/LICENSE.md"
    install -Dm644 README.md "$out/share/doc/claude-code/README.md"
    install -Dm644 package.json "$out/share/doc/claude-code/package.json"

    makeWrapper "$out/libexec/claude-code/claude" "$out/bin/claude" \
      --inherit-argv0 \
      --set DISABLE_AUTOUPDATER 1 \
      --set-default FORCE_AUTOUPDATE_PLUGINS 1 \
      --set DISABLE_INSTALLATION_CHECKS 1 \
      --prefix PATH : ${
        lib.makeBinPath (
          [
            procps
          ]
          ++ lib.optionals stdenv.hostPlatform.isLinux [
            bubblewrap
            socat
          ]
        )
      }

    runHook postInstall
  '';

  meta = {
    description = "Agentic coding tool that lives in your terminal, understands your codebase, and helps you code faster";
    homepage = "https://github.com/anthropics/claude-code";
    downloadPage = "https://www.npmjs.com/package/@anthropic-ai/claude-code";
    license = lib.licenses.unfree;
    mainProgram = "claude";
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    platforms = [ "x86_64-linux" ];
  };
})
