# Exits 0 when the human is at the far end of a mosh link or an interactive
# SSH session, i.e. when this machine's own screen is not the one being looked
# at. Shared by every opener
# that has to decide between painting a local window and pushing to the peer;
# a second copy of this detection would drift. `--links` also prints how each
# remote viewer is attached (mosh, openssh or tailscale, and its address).
{
  writeShellApplication,
  tmux,
  herdr,
  jq,
  coreutils,
  gawk,
}:

writeShellApplication {
  name = "viewer-is-remote";
  runtimeInputs = [
    tmux
    herdr
    jq
    coreutils
    gawk
  ];
  text = ''
    # Tailscale SSH runs each session under a `tailscaled be-child ssh`
    # process whose arguments record whether the client asked for a terminal.
    # Home's OpenSSH (modules/services/openssh.nix) retitles the session
    # process `sshd-session: user@pts/N`, or `user@notty` without one. Only a
    # TTY session counts: a scripted `ssh host cmd` from the peer is an agent
    # or a dispatcher, not someone looking at a screen. Prints the link kind.
    ssh_tty_session_kind() {
      local arg
      local -a argv
      mapfile -d "" -t argv 2>/dev/null < "/proc/$1/cmdline" || return 1
      case "''${argv[0]:-}" in
        "sshd-session: "*@pts/*)
          echo openssh
          return 0
          ;;
      esac
      if [ "''${argv[1]:-}" != be-child ] || [ "''${argv[2]:-}" != ssh ]; then
        return 1
      fi
      for arg in "''${argv[@]}"; do
        if [ "$arg" = --has-tty=true ]; then
          echo tailscale
          return 0
        fi
      done
      return 1
    }

    # comm and parent PID from /proc/PID/stat, without forking ps.
    proc_comm_ppid() {
      local stat rest
      stat="$(<"/proc/$1/stat")" 2>/dev/null || return 1
      rest="''${stat##*) }"
      comm="''${stat#*(}"
      comm="''${comm%) *}"
      ppid="''${rest#* }"
      ppid="''${ppid%% *}"
    }

    # Client address of an SSH session, from SSH_CONNECTION in the
    # environment of a process inside it.
    ssh_client_ip() {
      local var
      [ -n "$1" ] || return 1
      while IFS= read -r -d "" var; do
        case "$var" in
          SSH_CONNECTION=*)
            var="''${var#SSH_CONNECTION=}"
            echo "''${var%% *}"
            return 0
            ;;
        esac
      done 2>/dev/null < "/proc/$1/environ"
      return 1
    }

    # Walk a process ancestry looking for mosh-server or an interactive SSH
    # session; print "<kind> <client address>" for the link it reaches, kind
    # being mosh, openssh (home's port with zlib compression) or tailscale
    # (Tailscale SSH, uncompressed).
    ancestry_link() {
      local pid="$1" below="" comm ppid kind
      while [ -n "$pid" ]; do
        case "$pid" in
          *[!0-9]*) return 1 ;;
        esac
        [ "$pid" -gt 1 ] || return 1
        proc_comm_ppid "$pid" || return 1
        if [ "$comm" = "mosh-server" ]; then
          kind=mosh
        else
          kind="$(ssh_tty_session_kind "$pid")" || kind=""
        fi
        if [ -n "$kind" ]; then
          echo "$kind $(ssh_client_ip "$below" || echo -)"
          return 0
        fi
        below="$pid"
        pid="$ppid"
      done
      return 1
    }

    ancestry_has_remote_link() {
      ancestry_link "$1" >/dev/null
    }

    proc_starttime() {
      local proc_stat proc_fields
      proc_stat="$(<"/proc/$1/stat")" || return 1
      proc_fields="''${proc_stat##*) }"
      # shellcheck disable=SC2086 # split the post-comm stat fields by design
      set -- $proc_fields
      case "''${20:-}" in
        "" | *[!0-9]*) return 1 ;;
      esac
      printf '%s\n' "''${20}"
    }

    trusted_dir() {
      local path="$1" uid="$2"
      [ -d "$path" ] && [ ! -L "$path" ] \
        && [ "$(stat -c '%u:%a' "$path" 2>/dev/null)" = "$uid:700" ]
    }

    # A Herdr server is shared by local and remote attachments, so its name
    # alone cannot identify who is viewing it. The remote client creates one
    # PID/starttime lease for each live mosh or SSH attachment; compare
    # starttime to reject both stale files and recycled PIDs without deleting
    # foreign state.
    remote_view_lease_pids() {
      local uid runtime_dir lease_dir lease pid_line starttime_line pid starttime actual_starttime
      local -a lease_lines
      uid="$(id -u)"
      runtime_dir="''${XDG_RUNTIME_DIR:-/run/user/$uid}"
      trusted_dir "$runtime_dir" "$uid" || return 1
      lease_dir="$runtime_dir/herdr-remote-view"
      trusted_dir "$lease_dir" "$uid" || return 1

      for lease in "$lease_dir"/*; do
        [ -f "$lease" ] && [ ! -L "$lease" ] || continue
        [ "$(stat -c '%u:%a' "$lease" 2>/dev/null)" = "$uid:600" ] || continue
        mapfile -t lease_lines < "$lease" || continue
        [ "''${#lease_lines[@]}" -eq 2 ] || continue
        pid_line="''${lease_lines[0]}"
        starttime_line="''${lease_lines[1]}"
        case "$pid_line:$starttime_line" in
          pid=*:starttime=*) ;;
          *) continue ;;
        esac
        pid="''${pid_line#pid=}"
        starttime="''${starttime_line#starttime=}"
        case "$pid:$starttime" in
          *[!0-9:]* | :* | *:) continue ;;
        esac
        [ -r "/proc/$pid/stat" ] || continue
        actual_starttime="$(proc_starttime "$pid" 2>/dev/null || true)"
        [ "$actual_starttime" = "$starttime" ] || continue
        echo "$pid"
      done
    }

    herdr_pane_is_remote() {
      [ -n "''${HERDR_SOCKET_PATH:-}" ] || return 1
      herdr session list --json 2>/dev/null \
        | jq -e --arg socket "$HERDR_SOCKET_PATH" '
          (.sessions | type == "array")
          and any(
            .sessions[];
            .name == "remote"
            and .running == true
            and .socket_path == $socket
          )
        ' >/dev/null
    }

    # Direct mosh or SSH shells and any remaining tmux sessions need different
    # checks: the former descend from the remote link, while the latter need
    # their attached client PIDs inspected. With --links every remote viewer
    # is listed, one "<kind> <client address>" line each, for callers that
    # size their output to the slowest link (pkgs/terminal-browser.nix).
    viewer_is_remote() {
      local session pid
      # No tmux: the caller's own ancestry reaches the remote link directly.
      if ancestry_link "$$"; then
        [ "$list_links" = 1 ] || return 0
      fi

      # Herdr panes are children of the persistent server, not of the link.
      # Match the injected socket to the named remote session, then require a
      # live remote-view lease; HERDR_SESSION and process-name guesses are not a
      # trustworthy indication of who is attached. A final client can exit
      # after this check, so one opener may still route remotely once. Each
      # lease names a live `herdr --session remote` client, whose own ancestry
      # reaches its link.
      if herdr_pane_is_remote; then
        while read -r pid; do
          ancestry_link "$pid" || echo "unknown -"
          [ "$list_links" = 1 ] || return 0
        done < <(remote_view_lease_pids)
      fi

      # Under tmux the pane's shell descends from the tmux server, not from
      # the link, so the ancestry above stops short. Ask tmux which clients are
      # attached and test those instead. Control-mode clients (editor and
      # agent integrations) are skipped -- nobody is looking at those.
      if [ -n "''${TMUX:-}" ] \
        && session="$(tmux display-message -p '#{session_name}' 2>/dev/null)"; then
        while read -r pid; do
          if ancestry_link "$pid"; then
            [ "$list_links" = 1 ] || return 0
          fi
        done < <(
          tmux list-clients -t "$session" \
            -F '#{client_control_mode} #{client_pid}' 2>/dev/null \
            | awk '$1 == 0 { print $2 }'
        )
      fi

      return 1
    }

    list_links=0
    if [ "''${1:-}" = --links ]; then
      list_links=1
      out="$(viewer_is_remote || true)"
      [ -n "$out" ] || exit 1
      printf '%s\n' "$out"
      exit 0
    fi
    viewer_is_remote >/dev/null
  '';
}
