# Edit this configuration file to define what should be installed on
# your system.  Help is available in the configuration.nix(5) man page
# and in the NixOS manual (accessible by running `nixos-help`).

{ config, pkgs, lib, inputs, ... }:

{
  # Shared by every host. Desktop parts (X, SDDM, GUI apps, scanner, OpenRGB,
  # dictd, AppImage) live in capabilities/x-desktop-base.nix; PipeWire lives in
  # capabilities/x-audio.nix. Hosts import and enable those explicitly.
  documentation.doc.enable = true;
  documentation.man.enable = true;
  documentation.info.enable = true;

  # Config
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.settings.trusted-users = [ "raf" ];
  nix.optimise.automatic = true;

  # Use the systemd-boot EFI boot loader.
  nixpkgs.config.allowUnfree = true;
  nixpkgs.config.cudaSupport  = false;
  boot.loader.systemd-boot.enable = true;
  boot.loader.systemd-boot.memtest86.enable = lib.elem pkgs.stdenv.hostPlatform.system pkgs.memtest86plus.meta.platforms;
  boot.loader.systemd-boot.consoleMode = "2";
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.efi.efiSysMountPoint = "/boot/efi";
  hardware.enableRedistributableFirmware = true;
  boot.supportedFilesystems = [ "ntfs" ];

  # Mulvad
  services.mullvad-vpn = {
    enable = false;
    package = pkgs.mullvad-vpn;
  };

  # ivpn
  services.ivpn.enable = true;
  # One firewall backend everywhere: extraInputRules and the capability firewall
  # rules are nftables syntax and are ignored under iptables.
  networking.nftables.enable = true;
  # On every start/reload (e.g. nixos-rebuild switch) nftables:
  #   1. flushes the whole ruleset and loads only what this config declares,
  #      in one atomic step, so the host always returns to the declared state;
  #   2. then restarts the services below that add their own rules at runtime,
  #      so they put those rules back (Docker keeps containers running via
  #      liveRestore; Tailscale and the VPN reconnect for a few seconds).
  networking.nftables.flushRuleset = true;
  # - The list only names services this host actually enables, so hosts
  #   without them get no extra step.
  # - try-restart only restarts services that are already running (no-op at boot).
  # - --no-block: the rebuild does not wait for those restarts.
  # - The leading "-" makes systemd ignore a failed restart. Without it, a
  #   failure would fail the nftables unit, and stopping that unit flushes
  #   every rule.
  systemd.services.nftables.serviceConfig = let
    units = lib.optional config.virtualisation.docker.enable "docker.service"
      ++ lib.optional config.services.tailscale.enable "tailscaled.service"
      ++ lib.optional config.services.ivpn.enable "ivpn-service.service";
    reapply = "-${pkgs.systemd}/bin/systemctl try-restart --no-block ${lib.concatStringsSep " " units}";
  in lib.mkIf (units != [ ]) {
    ExecStartPost = lib.mkAfter [ reapply ];
    ExecReload = lib.mkAfter [ reapply ];
  };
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
  networking.firewall.filterForward = false;

# Pick only one of the below networking options.
  #networking.wireless.enable = true;  # Enables wireless support via wpa_supplicant.
  networking.networkmanager.enable = true;  # Easiest to use and most distros use this by default.

  # Set your time zone.
  time.timeZone = "Pacific/Auckland";

  # Open SSH
  services.openssh.enable = true;
  services.openssh.settings.PasswordAuthentication = true;
  #programs.ssh.startAgent = true;

  # Configure network proxy if necessary
  # networking.proxy.default = "http://user:password@proxy:port/";
  # networking.proxy.noProxy = "127.0.0.1,localhost,internal.domain";

  # Select internationalisation properties.
  # i18n.defaultLocale = "en_US.UTF-8";
  # console = {
  #   font = "Lat2-Terminus16";
  #   keyMap = "us";
  #   useXkbConfig = true; # use xkbOptions in tty.
  # };

  # Docker
  virtualisation.docker.rootless = {
    enable = true;
    # disabled as this prevents rootless nvidia
    # setSocketVariable = true;
  };

  virtualisation.containers.enable = true;
  users.extraGroups.docker.members = [ "raf" ];
  
  # OpenRGB (enabled by x-desktop-base)
  services.hardware.openrgb.motherboard = "amd";

  security.polkit.enable = true;

  # Locate DB 
  services.locate = {
    enable = true;
    package = pkgs.mlocate;
    interval = "hourly";
#    localuser = null;
  };


  # zsh
  programs.zsh.enable = true;

  # Configure keymap in X11
  # services.xserver.layout = "us";
  # services.xserver.xkbOptions = "eurosign:e,caps:escape";

  # Enable CUPS to print documents.
  # services.printing.enable = true;

  # Enable sound.
  # sound.enable = true;
  # hardware.pulseaudio.enable = true;

  # Enable touchpad support (enabled default in most desktopManager).
  # services.xserver.libinput.enable = true;

  # Define a user account. Don't forget to set a password with ‘passwd’.
  users.users.raf = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [ "docker" "mlocate" "plugdev" "wheel" "lp" ]; # Enable ‘sudo’ and print ("scanner" comes from x-desktop-base)
    initialHashedPassword = "resetme";
    packages = with pkgs; [
      
    ];
  };

  users.users.earthwise = {
    isNormalUser = true;
    shell = pkgs.zsh;
    extraGroups = [ "docker" "mlocate" "wheel" "lp" ];
    initialHashedPassword = "earthwise";
  };


  # List packages installed in system profile. To search, run:
  # $ nix search wget
  # GUI apps live in capabilities/x-desktop-base.nix.
  environment = {

    #etc."dict.conf".text = "server dict.org";

    systemPackages = with pkgs; [
      age
      curl
      dig
      distrobox
      docker-compose
      #docker
      beamPackages.elixir
      gcc
      gdb
      gh
      git
      gnupg
      gnumake
      helix
      home-manager
      inetutils
      jdk21
      kotlin
      lshw
      lynx 
      man-pages
      man-pages-posix
      minikube
      nix-index
      openssh
      pciutils
      podman
      psmisc
      python314
      python314Packages.virtualenv
      python314Packages.uv
      ripgrep
      silver-searcher-ng
      sops
      spring-boot-cli
      sshfs
      stdenv.cc.cc.lib
      tmux
      toybox # file and other goodies I'm sick of specifically nix-shelling
      tree
      usbutils # avoids using the busy box lsusb etc
      vim # Do not forget to add an editor to edit configuration.nix! The Nano editor is also installed by default.
      wget
    ];
  };
  # No host has a swap partition, so the kernel has nothing to reclaim to and
  # goes straight from pressure to the OOM killer. zram gives it compressed
  # headroom without touching the disk layout.
  #
  # vm.swappiness is left alone on purpose: musnix pins it to 10 for low-latency
  # audio, and that matters more on hawking than eager zram use.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 25;
  };
  # zram reads are memcpy, so don't fault in 8 pages when 1 was asked for.
  boot.kernel.sysctl."vm.page-cluster" = 0;

  # A 17.9G process dumping core stalled the desktop for minutes while
  # systemd-coredump compressed it. Bail out early on huge cores and cap the
  # store; backtraces are still journalled.
  systemd.coredump.settings.Coredump = {
    ProcessSizeMax = "512M";
    ExternalSizeMax = "512M";
    MaxUse = "1G";
    KeepFree = "2G";
  };

  # GC
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 8d";
  };

  # Some programs need SUID wrappers, can be configured further or are
  # started in user sessions.
  # programs.mtr.enable = true;
  # programs.gnupg.agent = {
  #   enable = true;
  #   enableSSHSupport = true;
  # };

  # Allow VS Code extensions that ship generic dynamically linked Linux
  # binaries, such as Claude Code, to run on NixOS.
  programs.nix-ld.enable = true;

  # List services that you want to enable:

  # Enable the OpenSSH daemon.
  # services.openssh.enable = true;

  # Open ports in the firewall.
  networking.firewall.allowedTCPPorts = [ 22 ];
  #networking.firewall.allowedUDPPorts = [ ... ];
  # Or disable the firewall altogether.
  #@networking.firewall.enable = true;
  networking.firewall.enable = true;
  services.resolved.enable = true;
  services.resolved.settings.Resolve.FallbackDNS = [ "192.168.50.1" "fdce:298d:d11e::1" ];

  # This value determines the NixOS release from which the default
  # settings for stateful data, like file locations and database versions
  # on your system were taken. It's perfectly fine and recommended to leave
  # this value at the release version of the first install of this system.
  # Before changing this value read the documentation for this option
  # (e.g. man configuration.nix or on https://nixos.org/nixos/options.html).
  system.stateVersion = "23.05"; # Did you read the comment?
}
