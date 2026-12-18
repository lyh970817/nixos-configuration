{ config, lib, ... }:

# OpenSSH on home, alongside Tailscale SSH, for one reason: compression. The
# laptop's terminal attaches to home's Herdr over SSH, and Herdr re-sends pane
# graphics (terminal-browser) as uncompressed base64 RGBA at 14-50 MB/s.
# Tailscale SSH offers only `compression: none`; zlib cuts that stream 10-70x
# (measured 2026-12-18). home-terminal-connect tries this port first and falls
# back to Tailscale SSH on port 22, which stays the path for everything else.
#
# Exposure: tailnet only. The port is not in allowedTCPPorts, so the physical
# NIC drops it; "tailscale0" is a trusted interface (modules/system/networking.nix)
# and lets it through. AllowUsers repeats the restriction inside sshd by
# source address, so a firewall mistake still admits nobody off the tailnet.
# Keys only; ~/.ssh/authorized_keys on home is managed by hand.
let
  inherit (config.portable) homeSshPort;
in
lib.mkIf (config.portable.role == "home") {
  services.openssh = {
    enable = true;
    # Port 22 on the tailnet address is answered by tailscaled itself.
    ports = [ homeSshPort ];
    openFirewall = false;
    settings = {
      PasswordAuthentication = false;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
      # Tailscale's CGNAT and ULA ranges.
      AllowUsers = [
        "andongni@100.64.0.0/10"
        "andongni@fd7a:115c:a1e0::/48"
      ];
    };
  };
}
