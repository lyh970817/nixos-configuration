# Drives a Chromium window on the peer's desktop from this host over CDP.
# Reuses the agent-browser that terminal-browser bundles rather than
# packaging a second copy.
{
  lib,
  writeShellApplication,
  openssh,
  curl,
  systemd,
  coreutils,
  terminal-browser,
  peerHost ? "",
}:

writeShellApplication {
  name = "peer-browser";
  runtimeInputs = [
    openssh
    curl
    systemd
    coreutils
  ];
  text = ''
    PEER=${lib.escapeShellArg peerHost}
    REMOTE_SCRIPT=${./remote.sh}
    AGENT_BROWSER=${terminal-browser}/lib/terminal-browser/agent-browser/bin/agent-browser
  ''
  + builtins.readFile ./peer-browser.sh;
}
