{ config, pkgs, lib, ... }:

let
  sddm-theme-zeros = pkgs.stdenvNoCC.mkDerivation {
    pname = "sddm-theme-zeros";
    version = "1.0.0";
    src = ./sddm/theme;
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      mkdir -p $out/share/sddm/themes/zeros
      cp -r $src/. $out/share/sddm/themes/zeros/
      runHook postInstall
    '';
  };
in
{
  # Machine-specific bits (hardware-configuration import, hostName, swap +
  # hibernation offset, device-specific quirks) live under devices/<host>/.
  # The flake selects which devices/* module to merge in per host.

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = [ "ntfs" "exfat" ];
  
  # 6.18 LTS: MT7922 BT fix e3ac0d9f1a20 needs >= 6.18.33; 26.05 ships 6.18.44.
  boot.kernelPackages = pkgs.linuxPackages_6_18;
  hardware.enableRedistributableFirmware = true;

  boot.kernelParams = [
    "pcie_aspm.policy=powersave"
    "kvm.enable_virt_at_load=0"
  ];

  networking.networkmanager.enable = true;
  # LocalSend discovery (UDP multicast) + transfer/registration (TCP) on 53317.
  networking.firewall.allowedTCPPorts = [ 53317 ];
  networking.firewall.allowedUDPPorts = [ 53317 ];
  networking.firewall.trustedInterfaces = [ "docker0" "br-+" ];
  time.timeZone = "Asia/Kolkata";

  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;

  # Classic (BR/EDR) keyboards (Keychron K8 Pro) reconnect by paging IN to the
  # host. On kernel 6.18 the kernel advertises mgmt connection-control, and
  # bluez 5.86 then deliberately clears global page scan ("connectable") at
  # controller power-on, relying on per-device accept lists. That leaves
  # classic keyboards unable to reconnect at boot until something else sets
  # connectable. Force page scan back on, and make the adapter bondable +
  # pairable at boot so reconnection and new pairings both work pre-login.
  hardware.bluetooth.settings = {
    General = {
      AlwaysPairable = true;
      FastConnectable = true;
    };
  };
  systemd.services.bluetooth-page-scan = {
    description = "Force BR/EDR page scan (connectable) on after bluetoothd init";
    after = [ "bluetooth.service" ];
    bindsTo = [ "bluetooth.service" ];
    wantedBy = [ "bluetooth.target" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = pkgs.writeShellScript "bluetooth-force-connectable" ''
        # bluetoothd clears global connectable once during controller init when
        # the kernel supports mgmt connection-control. Re-assert it until it
        # sticks (verify after a settle delay, not just at set time).
        for i in $(seq 1 45); do
          if ${pkgs.bluez}/bin/btmgmt --index 0 info 2>/dev/null |
             grep -q 'current settings:.* connectable'; then
            sleep 2
            if ${pkgs.bluez}/bin/btmgmt --index 0 info 2>/dev/null |
               grep -q 'current settings:.* connectable'; then
              exit 0
            fi
          fi
          ${pkgs.bluez}/bin/btmgmt --index 0 connectable on >/dev/null 2>&1
          sleep 1
        done
        echo "connectable still off after 45s" >&2
        exit 1
      '';
    };
  };

  services.pulseaudio.enable = false;
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
    jack.enable = true;
    extraConfig.pipewire."92-low-latency" = {
    "context.properties" = {
      "default.clock.rate" = 48000;
      "default.clock.quantum" = 64;
      "default.clock.min-quantum" = 32;
      "default.clock.max-quantum" = 256;
    };
  };
  };

  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };
  services.printing.enable = true;

  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
    withUWSM = true;
  };

  services.displayManager.sddm = {
    enable = true;
    wayland.enable = true;
    package = pkgs.kdePackages.sddm;
    theme = "zeros";
    extraPackages = with pkgs.kdePackages; [
      qtsvg
      qtmultimedia
      qtvirtualkeyboard
    ];
  };
  services.flatpak.enable = true;
  systemd.services.flatpak-repo = {
    wantedBy = [ "multi-user.target" ];
    path = [ pkgs.flatpak ];
    script = ''
      flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo
    '';
  };

  # Mutable SDDM background dir (the theme reads from here; the theme dir in
  # /nix/store is read-only). World-readable so the sddm user can load the image;
  # owned by malay:users so custom-set-wallpaper can write without sudo.
  systemd.tmpfiles.rules = [
    "d /var/lib/sddm-backgrounds 0755 malay users -"
    # Replaces what envfs used to synthesize for #!/bin/bash shebangs.
    "L+ /bin/bash - - - - ${pkgs.bash}/bin/bash"
  ];

  xdg.portal.enable = true;
  security.polkit.enable = true;
  services.gnome.gnome-keyring.enable = true;
  programs.seahorse.enable = true;
  services.power-profiles-daemon.enable = true;
  hardware.i2c.enable = true;
  virtualisation.docker.enable = true;
  virtualisation.libvirtd.enable = true;
  virtualisation.virtualbox.host.enable = true;
  services.udisks2 = {
    enable = true;
    # kernel ntfs3 fails (fsconfig ENOENT) on this kernel; use ntfs-3g (FUSE) first
    settings."mount_options.conf".defaults.ntfs_drivers = "ntfs,ntfs3";
  };
  programs.nix-ld = {
    enable = true;
    libraries = with pkgs; [
      # Keep the nix-ld defaults and add TONE3000's runtime dependencies.
      zlib
      zstd
      stdenv.cc.cc
      curl
      openssl
      attr
      libssh
      bzip2
      libxml2
      acl
      libsodium
      util-linux
      xz
      systemd
      webkitgtk_4_1
      libsoup_3
      gtk3
      alsa-lib
      freetype
      fontconfig
      libx11
      glib.out
      pipewire.jack
    ];
  };
  programs.appimage = {
    enable = true;
    binfmt = true;
    package = pkgs.appimage-run.override {
      extraPkgs = pkgs: [ pkgs.webkitgtk_4_1 pkgs.libsoup_3 ];
    };
  };

  # --- Fonts ---
  fonts.packages = with pkgs; [
    nerd-fonts.jetbrains-mono
    nerd-fonts.caskaydia-mono
    noto-fonts
    noto-fonts-color-emoji
  ];

  environment.sessionVariables = {
    XDG_CURRENT_DESKTOP   = "Hyprland";
    XDG_SESSION_TYPE      = "wayland";
    NIXOS_OZONE_WL        = "1";
    QT_QPA_PLATFORMTHEME  = "qt6ct";
  };

  # --- User ---
  users.users.malay = {
    isNormalUser = true;
    description = "Malay";
    extraGroups = [ "networkmanager" "wheel" "video" "i2c" "docker" "libvirtd" "kvm" "vboxusers" ];
    packages = with pkgs; [ ];
  };

  services.tailscale.enable = true;

  programs.firefox.enable = true;
  nixpkgs.config.allowUnfree = true;
  environment.systemPackages = with pkgs; [
    vim
    wget
    git
    glib
    distrobox
    sddm-theme-zeros
  ];

  nix.settings.experimental-features = [ "nix-command" "flakes" ];

  nix.gc = {
    automatic = true;
    dates = "daily";
    options = "--delete-older-than 7d";
  };

  system.stateVersion = "25.11";
}
