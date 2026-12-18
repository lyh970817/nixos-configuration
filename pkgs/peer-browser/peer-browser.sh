# PEER, REMOTE_SCRIPT and AGENT_BROWSER are set by default.nix above this.
#
# A native Chromium window on the peer's own desktop, driven from here over
# CDP through an SSH local forward. Only CDP messages cross the link; the
# pixels are drawn on the machine the user is sitting at.

PORT=19222
SESSION=peer-browser
FORWARD_UNIT=peer-browser-forward.service
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=8 -o StrictHostKeyChecking=accept-new)

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

die() {
  echo "peer-browser: $*" >&2
  exit 1
}

usage() {
  cat <<EOF
Usage: peer-browser <command>

  open [url]            Start Chromium on $PEER's screen (if not running), forward
                        its CDP port here, and navigate to url if given.
  action -- <args...>   Run an agent-browser command against that browser,
                        e.g. peer-browser action -- snapshot -i
  status                Show the peer browser, the forward and the current page.
  close                 Close the browser on $PEER and tear down the forward.
EOF
}

[ -n "$PEER" ] || die "no peer host configured (portable.peerHost is empty)"

remote() {
  # The whole script travels over stdin, so no part of it is parsed by the
  # local shell or split around && on the way.
  local rc=0
  ssh "${SSH_OPTS[@]}" "$PEER" bash -s -- "$1" "$PORT" <"$REMOTE_SCRIPT" || rc=$?
  if [ "$rc" -eq 255 ]; then
    die "cannot reach $PEER over SSH (is it awake and on Tailscale?)"
  fi
  return "$rc"
}

cdp_up() {
  curl --noproxy '*' --silent --fail --max-time 2 \
    "http://127.0.0.1:$PORT/json/version" >/dev/null
}

ab() {
  "$AGENT_BROWSER" --session "$SESSION" --cdp "$PORT" "$@"
}

ensure_forward() {
  if systemctl --user is-active --quiet "$FORWARD_UNIT" && cdp_up; then
    return 0
  fi
  systemctl --user stop "$FORWARD_UNIT" 2>/dev/null || true
  systemctl --user reset-failed "$FORWARD_UNIT" 2>/dev/null || true
  # A user-manager unit so the tunnel outlives this command; the service
  # manager's PATH need not carry ssh, hence the absolute path.
  systemd-run --user --quiet --collect --unit="$FORWARD_UNIT" \
    --property=Restart=on-failure --property=RestartSec=2 \
    "$(command -v ssh)" -NT "${SSH_OPTS[@]}" \
    -o ExitOnForwardFailure=yes -o ServerAliveInterval=15 -o ServerAliveCountMax=3 \
    -L "127.0.0.1:$PORT:127.0.0.1:$PORT" "$PEER"
  for _ in $(seq 1 50); do
    cdp_up && return 0
    sleep 0.2
  done
  die "forward to $PEER:$PORT did not come up; see 'journalctl --user -u $FORWARD_UNIT'"
}

require_open() {
  cdp_up || die "no peer browser connected; run 'peer-browser open' first"
}

cmd="${1:-}"
[ $# -gt 0 ] && shift

case "$cmd" in
  open)
    state="$(remote start)" || exit 1
    ensure_forward
    if [ $# -gt 0 ]; then
      ab open "$1" >/dev/null
    fi
    echo "peer-browser: Chromium on $PEER ($state), CDP at 127.0.0.1:$PORT"
    echo "page: $(ab get url 2>/dev/null || echo '?')"
    ;;
  action)
    [ "${1:-}" = "--" ] && shift
    [ $# -gt 0 ] || die "usage: peer-browser action -- <agent-browser command...>"
    require_open
    exec "$AGENT_BROWSER" --session "$SESSION" --cdp "$PORT" "$@"
    ;;
  status)
    peer_state="$(remote status)" || exit 1
    fwd_state="$(systemctl --user is-active "$FORWARD_UNIT" 2>/dev/null || true)"
    echo "browser on $PEER: ${peer_state:-inactive}"
    echo "forward 127.0.0.1:$PORT: ${fwd_state:-inactive}"
    if cdp_up; then
      echo "cdp: reachable"
      echo "page: $(ab get url 2>/dev/null || echo '?')"
    else
      echo "cdp: unreachable"
    fi
    ;;
  close)
    if cdp_up; then
      "$AGENT_BROWSER" --session "$SESSION" close >/dev/null 2>&1 || true
    fi
    remote stop || true
    systemctl --user stop "$FORWARD_UNIT" 2>/dev/null || true
    systemctl --user reset-failed "$FORWARD_UNIT" 2>/dev/null || true
    echo "peer-browser: closed on $PEER, forward removed"
    ;;
  -h | --help | help | "")
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
