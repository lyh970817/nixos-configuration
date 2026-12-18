# Runs ON THE PEER, fed to `ssh <peer> bash -s -- <verb> <port>` over stdin,
# so it must not depend on anything this host's store provides.
set -euo pipefail

verb="$1"
port="$2"
unit=peer-browser.service
profile="$HOME/.local/share/peer-browser/profile"
chromium="/etc/profiles/per-user/$(id -un)/bin/chromium"

export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"

case "$verb" in
  start)
    if systemctl --user is-active --quiet "$unit"; then
      echo "already-running"
      exit 0
    fi

    # The SSH session carries no Wayland environment; find the compositor's
    # socket the same way show-url does.
    wayland=""
    for sock in "$XDG_RUNTIME_DIR"/wayland-*; do
      case "$sock" in *.lock) continue ;; esac
      [ -S "$sock" ] || continue
      wayland="$(basename "$sock")"
      break
    done
    if [ -z "$wayland" ]; then
      echo "peer-browser: $(hostname) has no graphical session (no Wayland socket under $XDG_RUNTIME_DIR)" >&2
      exit 3
    fi
    if [ ! -x "$chromium" ]; then
      echo "peer-browser: $chromium not found on $(hostname)" >&2
      exit 3
    fi

    mkdir -p "$profile"
    systemctl --user reset-failed "$unit" 2>/dev/null || true

    # A user-manager unit, not a child of this SSH session, so the window
    # outlives the command. A dedicated profile keeps logins across runs and
    # is required: Chromium refuses remote debugging on the default profile.
    systemd-run --user --quiet --collect --unit="$unit" \
      --setenv=WAYLAND_DISPLAY="$wayland" \
      --setenv=XDG_RUNTIME_DIR="$XDG_RUNTIME_DIR" \
      "$chromium" \
      --user-data-dir="$profile" \
      --remote-debugging-address=127.0.0.1 \
      --remote-debugging-port="$port" \
      --ozone-platform-hint=auto \
      --no-first-run \
      --no-default-browser-check \
      --hide-crash-restore-bubble \
      about:blank

    for _ in $(seq 1 100); do
      # Probe the port itself: Chromium does not write DevToolsActivePort
      # when given a fixed port.
      if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
        echo "started"
        exit 0
      fi
      if ! systemctl --user is-active --quiet "$unit"; then
        break
      fi
      sleep 0.1
    done
    echo "peer-browser: Chromium on $(hostname) did not open its debugging port; see 'journalctl --user -u $unit' there" >&2
    exit 4
    ;;
  status)
    systemctl --user is-active "$unit" 2>/dev/null || true
    ;;
  stop)
    # SIGTERM is Chromium's clean shutdown: the profile is flushed and the
    # next start shows no crash-restore prompt.
    if systemctl --user is-active --quiet "$unit"; then
      systemctl --user stop "$unit"
      echo "stopped"
    else
      echo "not-running"
    fi
    ;;
  *)
    echo "peer-browser remote: unknown verb $verb" >&2
    exit 2
    ;;
esac
