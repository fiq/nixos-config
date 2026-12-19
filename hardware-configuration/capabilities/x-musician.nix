{ lib, pkgs, config, musnix, ... }:
with lib;
let
  cfg = config.services;
  # Run a JACK app on PipeWire's libjack (what `pw-jack` does), per app instead
  # of the deprecated global services.pipewire.jack.enable.
  # Desktop entries are pinned to the wrapped binaries, so a launcher never
  # picks up an unwrapped copy that sits earlier on PATH.
  withPwJack = pkg: pkgs.symlinkJoin {
    name = "${pkg.name}-pw-jack";
    paths = [ pkg ];
    nativeBuildInputs = [ pkgs.makeWrapper ];
    postBuild = ''
      for f in $out/bin/*; do
        wrapProgram "$f" --prefix LD_LIBRARY_PATH : ${config.services.pipewire.package.jack}/lib
      done
      for d in $out/share/applications/*.desktop; do
        [ -e "$d" ] || continue
        src=$(readlink -f "$d"); rm "$d"; cp "$src" "$d"; chmod u+w "$d"
        for b in $out/bin/*; do
          b=$(basename "$b")
          sed -i -E "s|^(Try)?Exec=$b( \|$)|\1Exec=$out/bin/$b\2|" "$d"
        done
      done
    '';
  };
in {
  options.services.x-musician = {
    enable = mkEnableOption "custom guitar and midi setup";
  };

  config = mkIf cfg.x-musician.enable {
    musnix = { enable = true; };
    boot.kernelModules = [ "snd-seq" "snd-rawmidi" ];
    # Kernel configuration
    # Do it the hard way, because Musnix assumes the RT kernel is wanted
    nixpkgs.overlays = [
      (self: super: {
        linuxDAW = pkgs.linuxPackagesFor (pkgs.linux_daw.override {
          structuredExtraConfig = with pkgs.lib.kernel; {
            PREEMPT = yes;
            HPET_TIMER = yes;
          };
          #ignoreConfigErrors = true;
        });
      })
    ];
    #services.pulseaudio.enable = false;
    # which hands out realtime scheduling priority to user processes on demand.
    security.rtkit.enable = true;

    services.pipewire.enable = true;

    security.pam.loginLimits = [
      { domain = "@audio"; item = "memlock"; type = "-"; value = "unlimited"; }
      { domain = "@audio"; item = "rtprio"; type = "-"; value = "99"; }
    ];

    users.users.raf.extraGroups = [ "audio" "rtkit" ];
    services.udev.extraRules = ''
      SUBSYSTEM=="sound", ATTRS{idVendor}=="12ba", ATTRS{idProduct}=="00ff", MODE="0666", GROUP="audio"
      '';


    # Use an appropriate CPU performance governor
    # Often used values: "ondemand", "powersave", "performance"
    powerManagement.cpuFreqGovernor = "performance";

    # JACK configuration
    environment.systemPackages = with pkgs; [
      musescore
      protonup-qt # for rockband
      qpwgraph
      rtaudio
      sox
      unzip
    ] ++ map withPwJack (with pkgs; [
      ardour
      carla
      guitarix
      rosegarden
      tuxguitar
    ]);

  };

}
