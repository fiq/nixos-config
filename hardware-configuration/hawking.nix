{ config, lib, pkgs, inputs, musnix, modulesPath, ... }:

{
  #boot.kernelPackages = pkgs.linuxPackages_6_8;
  # Deliberately the new-feature branch (`latest` == `bleeding_edge`, 610.x):
  # NVIDIA's Wayland work lands here first, which matters for the niri session.
  # Trade-off: regressions land here first, and after any rebuild that bumps
  # this you must REBOOT. A userspace/module mismatch breaks EGL, which pushes
  # GTK onto the software renderer — that is what leaked 18.7G of wl_shm
  # buffers into waybar on 2026-08-01.
  #
  # Swap the two lines below to fall back to NVIDIA's production branch
  # (== `stable`, 595.x) if `latest` ships a regression. Reboot after either.
  hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.latest;
  # hardware.nvidia.package = config.boot.kernelPackages.nvidiaPackages.production;
  networking.hostName = "hawking";
  # Full desktop: X + SDDM + GUI apps, GNOME + Plasma, tiling (sway/niri/hyprland), Minecraft launchers
  services.x-desktop-base.enable = true;
  services.x-desktop-environments.enable = true;
  services.x-tiling-environments.enable = true;
  # niri is the preferred session; GNOME/Plasma stay selectable in SDDM
  services.displayManager.defaultSession = "niri";
  services.x-minecraft.enable = true;
  # FIXME - bump raf for tcpdump
  users.extraGroups.root.members = [ "raf" ];
  users.extraGroups.docker.members = [ "raf" ];
  users.extraGroups.dialout.members = [ "raf" ];
 
  imports =
    [ (modulesPath + "/installer/scan/not-detected.nix")
      ./capabilities/x-audio.nix
      ./capabilities/x-authoring.nix
      ./capabilities/x-android-dev.nix
      ./capabilities/x-bt.nix
      ./capabilities/x-btrfs.nix
      ./capabilities/x-desktop-base.nix
      ./capabilities/x-dlna-client.nix
      ./capabilities/x-geneology.nix
      ./capabilities/x-genai.nix
      ./capabilities/x-minecraft.nix
      ./capabilities/x-musician.nix
      ./capabilities/x-desktop-environments.nix
      ./capabilities/x-printing.nix
      ./capabilities/x-rtl-sdr.nix
      ./capabilities/x-security-dev.nix
      ./capabilities/x-tiling-environments.nix
      ./capabilities/x-video.nix
      ./capabilities/x-vrdesktop.nix
      ./capabilities/x-yubi.nix
    ];

#      ./x-pulseaudio.nix
  boot.initrd.availableKernelModules = [ "xhci_pci" "ahci" "nvme" "usb_storage" "usbhid" "sd_mod" ];
  boot.kernelModules = [ "kvm-amd" "mt7921e" ];
  boot.kernelParams = [ "nvidia-drm.modeset=1" ];
  boot.extraModulePackages = [ ];
  nixpkgs.config.cudaSupport  = true;
  boot.loader.systemd-boot.extraEntries = {
    "freebsd.conf" = ''
      title FreeBSD
      efi /efi/FreeBSD/loader.efi
      sort-key z_freebsd
    '';
  };

  fileSystems."/" = {
    device = "/dev/disk/by-label/NixOS";
    fsType = "ext4";
  };

  # tailscale - TODO: move into capability
  services.tailscale.enable = true;
  networking.firewall = {
    enable = true;
    interfaces."${config.services.tailscale.interfaceName}".allowedTCPPorts = [ 4444 23469 ];
    # Allow ports: ssh 
    # To audit: 8090, 8400
    interfaces."enp7s0".allowedTCPPorts = [ 22 9999 8765 8080 3000 5173 8010 8765 8010 9999 1236 ];
    allowedUDPPorts = [ config.services.tailscale.port ];
  };
 
#  fileSystems."/home" = {
#    device = "/dev/disk/by-label/Home";
#    fsType = "ext4";
#  };

  fileSystems."/home" = {
    device = "/dev/disk/by-label/ExtendedMounts";
    options = [ "subvol=@home" "compress=zstd:3" ];
    fsType = "btrfs";
  };


  fileSystems."/boot/efi" = {
    device = "/dev/disk/by-label/ESP";
    fsType = "vfat";
  };

  fileSystems."/mnt/ml-data" = {
    device = "/dev/disk/by-label/MINION";
    fsType = "vfat";
    options = [
      "users"
      "nofail"
     ];
  };


  swapDevices = [ ];

  # Enables DHCP on each ethernet and wireless interface. In case of scripted networking
  # (the default) this is the recommended approach. When using systemd-networkd it's
  # still possible to use this option, but it's recommended to use it in conjunction
  # with explicit per-interface declarations with `networking.interfaces.<interface>.useDHCP`.
  networking.useDHCP = lib.mkDefault true;
  # networking.interfaces.enp7s0.useDHCP = lib.mkDefault true;
  # networking.interfaces.wlp6s0.useDHCP = lib.mkDefault true;

  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";

  services.xserver.videoDrivers = [ "nvidia" ];

  # The AD104 card runs the pro-audio profile, and PipeWire numbers its sinks
  # pro-output-N by codec discovery order, which shuffles between boots — so
  # WirePlumber's saved default lands on the wrong monitor after a reboot.
  # node.nick comes from the display ELD and is stable, so pin the U2718Q as
  # default via a priority boost instead of the shuffling node name.
  # The old rule set node.priority.session, which WirePlumber ignores; the key
  # that counts is priority.session (now set by x-audio). Pro Audio is forced
  # here so every port exists whichever one the monitor ends up on.
  services.x-audio = {
    enable = true;
    deviceProfiles."alsa_card.pci-0000_01_00.1" = "pro-audio";
    nodePriorities = [
      {
        match = {
          "node.name" = "~alsa_output\\.pci-0000_01_00\\.1\\.pro-output-.*";
          "node.nick" = "DELL U2718Q";
        };
        priority = 1500;
      }
      # snd-aloop virtual device; must never win the default.
      { match = { "node.name" = "~alsa_(input|output)\\.platform-snd_aloop.*"; }; priority = 1; }
    ];
  };

  # Disk space: / (nvme0n1p2, 353G) holds the nix store; /home (nvme1n1, 1.8T)
  # has room. Keep build scratch off /, and GC before the store fills mid-build.
  nix.settings = {
    build-dir = "/home/nix-build";
    min-free = 20 * 1024 * 1024 * 1024;
    max-free = 60 * 1024 * 1024 * 1024;
  };
  systemd.tmpfiles.rules = [
    "d /home/nix-build 0755 root root -"
  ];
  services.journald.settings.Journal.SystemMaxUse = "1G";

  # Docker and nvidia container support
  virtualisation.docker = {
    enable = true;
    enableOnBoot = true;
#    daemon.settings = {
#      features.cdi = true;
#      runtimes = {};
#      runtimes = {
#        nvidia = {
#          path = "${pkgs.nvidia-container-toolkit}/bin/nvidia-container-runtime";
#          runtimeArgs = [];
#        };
#      };
#    };
#    rootless = {
#      enable = true;
#      setSocketVariable = false;
#      daemon.settings = {
#	daemon.settings.features.cdi = true;
#        runtimes = {
#          nvidia.path = "${pkgs.nvidia-container-toolkit}/bin/nvidia-container-runtime";
#          runtimeArgs = [];
#        };
#      };
#    };
  };
  hardware.nvidia-container-toolkit.enable = true;

  nixpkgs.config.allowUnfreePredicate = pkg:
    builtins.elem (lib.getName pkg) [
      "nvidia-x11"
      "nvidia-settings"
    ];

  hardware.nvidia = {
    modesetting.enable = true;
    powerManagement.enable = false;
    open = true;
    
    nvidiaSettings = true;
    prime = {
      offload = {
        enable = true;
        enableOffloadCmd = true;
      };
      
      nvidiaBusId = "PCI:1:0:0";
      amdgpuBusId = "PCI:16:0:0";
    };
  };

  # hawking specific pkgs
  environment.systemPackages = with pkgs; [
    libcap 
    mumble
    nvidia-container-toolkit
    nvidia-docker
    unsloth-desktop
#    sidequest
    wine
  ];
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;

  # Steam
  programs.steam = {
    enable = true;
    package = pkgs.steam.override {
      extraEnv.STEAM_FORCE_DESKTOPUI_SCALING = "1.75";
      extraLibraries = pkgs: [ pkgs.pkgsi686Linux.pipewire.jack pkgs.alsa-lib pkgs.libpulseaudio ]; # Adds pipewire jack (32-bit)
      extraPkgs = pkgs: [ pkgs.wineasio ]; # Adds wineasio
    };
  };
  hardware.steam-hardware.enable = true;

  hardware.sane.brscan4.enable = true;

  # Enable authoring and writing tools
  services.x-authoring.enable = true;


  # Enable bluetooth tools
  services.x-bt = {
    enable = true;
    # Keep avahi off docker0/br-* — see x-bt.nix for why.
    avahiInterfaces = [ "enp7s0" "wlp6s0" ];
  };

  # Enable btrfs tools
  services.x-btrfs.enable = true;
  # VLC discovery of feynman's minidlna
  services.x-dlna-client = {
    enable = true;
    servers = [ "192.168.50.129" ];
  };


  # Enable Guitar and midi Kit
  services.x-musician.enable = true;

  # RTL SDR custom module
  services.x-rtl-sdr.enable = true;

  # Setup android and godot dev tools
  services.x-android-dev.enable = true;

  # Setup gramps
  services.x-geneology.enable = true;

  # Local GenAI tooling
  services.x-genai = {
    enable = true;
    enableCuda = true;
    enableOllama = true;
    enableLlamaCpp= true;
  };

  # Enable pulse audio custom module
  #  services.x-pulseaudio.enable = true;

  # Enable cups
  services.x-printing.enable = true;

  # wivrn
  services.x-vrdesktop.enable = true;
  services.x-vrdesktop.enableCuda= true;

  # Video Editing
  services.x-video.enable = true;

  # Enable yubi module
  services.x-yubi.enable = true;


  # Setup android and godot dev tools
  services.x-security-dev.enable = true;

}
