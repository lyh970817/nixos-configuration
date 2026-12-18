{
  config,
  lib,
  pkgs,
  ...
}:

let
  dist = "${pkgs.terminal-browser}/lib/terminal-browser";
  skills = "${dist}/skills";

  # terminal-browser keeps its Chromium profile in ~/.config/terminal-browser-
  # <first 8 hex of sha256(install root)>, so every new store path would start
  # with an empty profile. Point this build's name at one stable profile,
  # seeded once by copying the newest hashed profile (minus caches and locks).
  # Existing directories are never removed or replaced; a real directory
  # already at the hashed name is left alone. pkgs/terminal-browser.nix fails
  # the build if upstream changes the naming scheme.
  linkProfile = pkgs.writeShellApplication {
    name = "terminal-browser-link-profile";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.findutils
    ];
    text = ''
      root=$1 cfg=$2
      stable="$cfg/terminal-browser-profile"
      key=$(printf %s "$root" | sha256sum | cut -c1-8)
      hashed="$cfg/terminal-browser-$key"
      mkdir -p "$cfg"

      if [ ! -e "$stable" ] && [ ! -L "$stable" ]; then
        newest=$(find "$cfg" -mindepth 1 -maxdepth 1 -type d -regextype posix-extended \
          -regex '.*/terminal-browser-[0-9a-f]{8}' -printf '%T@ %p\n' \
          | sort -rn | head -n 1 | cut -d' ' -f2-)
        tmp=$(mktemp -d "$cfg/.terminal-browser-profile.XXXXXX")
        if [ -n "$newest" ]; then
          shopt -s nullglob dotglob
          for entry in "$newest"/*; do
            case ''${entry##*/} in
              Cache | "Code Cache" | GPUCache | Dawn*Cache | terminal-browser.lock | Singleton* | DevToolsActivePort) ;;
              *) cp -a "$entry" "$tmp/" ;;
            esac
          done
          echo "terminal-browser: seeded $stable from $newest"
        fi
        mv -T "$tmp" "$stable"
      fi

      if [ -L "$hashed" ]; then
        [ "$(readlink "$hashed")" = "$stable" ] || ln -sfnT "$stable" "$hashed"
      elif [ -e "$hashed" ]; then
        echo "terminal-browser: $hashed is a real directory; left in place, so this build uses it instead of $stable" >&2
      else
        ln -s "$stable" "$hashed"
      fi

      # A daemon of the previous build still holds the profile; the new build
      # would fall back to an empty terminal-browser-$key-2 until it exits.
      pid=$(cat "$stable/terminal-browser.lock" 2>/dev/null || true)
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null \
        && [ "$(readlink "/proc/$pid/exe" 2>/dev/null)" != "$root/electron/pixel" ]; then
        echo "terminal-browser: an older daemon (pid $pid) holds $stable; stop it before opening the new build" >&2
      fi
    '';
  };
in
{
  home.packages = [ pkgs.terminal-browser ];

  # Home Manager owns the agent skill links. Without the declined choice the
  # CLI relinks them itself on every version change, replacing these links
  # with its own and writing into ~/.claude and ~/.agents as well.
  home.file = {
    ".config/claude/skills/terminal-browser".source = "${skills}/default/terminal-browser";
    ".codex/skills/terminal-browser".source = "${skills}/codex/terminal-browser";
  };

  # A plain file, not a store link: `terminal-browser setup` rewrites it.
  home.activation.terminalBrowserSkillChoice = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${config.xdg.stateHome}/terminal-browser"
    run ${pkgs.bash}/bin/bash -c 'echo no > "$1"' _ "${config.xdg.stateHome}/terminal-browser/skills-choice"
  '';

  home.activation.terminalBrowserProfile = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run ${lib.getExe linkProfile} "${dist}" "${config.xdg.configHome}"
  '';
}
