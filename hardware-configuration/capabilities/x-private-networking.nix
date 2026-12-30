{ lib, pkgs, config, ... }:
with lib;
let cfg = config.services.x-private-networking;
in {
  # VPNs only. The shared networking base (nftables, firewall, NetworkManager,
  # resolved) stays in configuration.nix. Host dev ports stay in host files.
  options.services.x-private-networking = {
    enable = mkEnableOption "custom private-networking (VPN) setup";
    ivpn = {
      enable = mkEnableOption "ivpn";
      guardInbound = mkOption {
        description = "Drop new inbound connections arriving over the ivpn WireGuard interface";
        type = types.bool;
        default = true;
      };
    };
    mullvad.enable = mkEnableOption "mullvad";
    tailscale = {
      enable = mkEnableOption "tailscale";
      allowedTCPPorts = mkOption {
        description = "TCP ports opened on the tailscale interface only";
        type = types.listOf types.port;
        default = [ ];
      };
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      # Mullvad - dropped for now
      services.mullvad-vpn = {
        enable = cfg.mullvad.enable;
        package = pkgs.mullvad-vpn;
      };
    }

    (mkIf cfg.ivpn.enable {
      services.ivpn.enable = true;
    })

    (mkIf (cfg.ivpn.enable && cfg.ivpn.guardInbound) {
      # Nothing may open a new connection in over the ivpn WireGuard interface. This
      # has to be its own early table: in nixos-fw the allowed ports (ssh, 8123, ...)
      # are accepted before extraInputRules, so a drop there would never be reached.
      networking.nftables.tables.vpn-guard = {
        family = "inet";
        content = ''
          chain input {
            type filter hook input priority filter - 5; policy accept;
            iifname "wgivpn" ct state { new, untracked } drop
          }
        '';
      };
    })

    (mkIf cfg.tailscale.enable {
      services.tailscale.enable = true;
      networking.firewall = {
        interfaces."${config.services.tailscale.interfaceName}".allowedTCPPorts = cfg.tailscale.allowedTCPPorts;
        allowedUDPPorts = [ config.services.tailscale.port ];
      };
    })
  ]);
}
