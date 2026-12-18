# NixOS Configuration
# Modular configuration with Flakes and Home Manager
{
  config,
  pkgs,
  lib,
  ...
}:

{
  imports = [
    # Generated machine facts, read out-of-tree under --impure so the tracked
    # config carries no machine name or source-host hardware facts.
    /etc/nixos/hardware-configuration.nix
    /etc/nixos/local.nix

    # System modules
    ./modules/system/nix.nix
    ./modules/system/boot.nix
    ./modules/system/networking.nix
    ./modules/system/locale.nix
    ./modules/system/portable.nix
    ./modules/system/lid.nix
    ./modules/system/earlyoom.nix
    ./modules/system/watchdog.nix
    ./modules/system/peer-home-mount.nix
    ./modules/system/tmp-aging.nix

    # Desktop environment
    ./modules/desktop/hyprland.nix
    ./modules/desktop/xdg-portal.nix

    # Hardware support
    ./modules/hardware/arb33p-thermal.nix
    ./modules/hardware/audio.nix
    ./modules/hardware/bluetooth.nix
    ./modules/hardware/dynabook-hotkeys.nix
    ./modules/hardware/video.nix

    # System services
    ./modules/services/greetd.nix
    ./modules/services/yandex-disk.nix
    ./modules/services/sync-power-policy.nix
    ./modules/services/restic-backup.nix
    ./modules/services/mihomo.nix
    ./modules/services/sub-store.nix
    ./modules/services/keyd.nix
    ./modules/services/gnome-keyring.nix
    ./modules/services/ydotool.nix
    ./modules/services/openssh.nix

    # Programs
    ./modules/programs/input-method.nix
    ./modules/programs/firefox.nix
    ./modules/programs/development.nix
    ./modules/programs/claude-desktop.nix
    ./modules/programs/codex.nix

    # User accounts
    ./users/andongni.nix
  ];

  # Allow unfree packages
  nixpkgs.config.allowUnfree = true;

  # Enable firmware
  hardware.enableRedistributableFirmware = true;

  services.envfs.enable = true;

  environment.systemPackages = with pkgs; [
    openssl
  ];

  # Docker (dev-only; home role only)
  virtualisation.docker.enable = lib.mkIf (config.portable.role == "home") true;

  fonts.packages = with pkgs; [
    wqy_microhei
    wqy_zenhei
  ];

  # System-level font directory (required for some applications)
  fonts.fontDir.enable = true;

  # NixOS version
  system.stateVersion = "25.05";
}
