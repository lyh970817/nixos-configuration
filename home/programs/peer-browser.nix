{ pkgs, osConfig, ... }:

let
  peerBrowser = pkgs.callPackage ../../pkgs/peer-browser {
    peerHost = osConfig.portable.peerHost;
  };
in
{
  home.packages = [ peerBrowser ];

  home.file = {
    ".config/claude/skills/peer-browser".source = ./peer-browser-skill;
    ".codex/skills/peer-browser".source = ./peer-browser-skill;
  };
}
