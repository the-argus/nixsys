{
  pkgs,
  lib,
  banner,
  config,
  nvim-config,
  bitwarden-rofi,
  unstable,
  # nobar,
  ...
}: {
  imports = [
    ./config # configures *everything* that can't be done in nix
    ./local
    ./zsh.nix
    ./git.nix
    ./gtk.nix
    ./firefox.nix
    ./alacritty.nix
    ./kitty.nix
    ./ghostty.nix
    ./dunst.nix
    ./zathura.nix
    ./music.nix
    ./spicetify.nix
    ./waybar.nix
    ./rofi.nix
    ./blugon.nix
    ./lf.nix
    ./ntfy.nix
    # ./vscode.nix
    # ./webcord.nix
    banner.module
  ];

  banner.palette = config.system.theme.scheme;

  programs.chromium = {
    enable = true;
    # package = pkgs.callPackage ../../packages/ungoogled-chromium {};
    package = pkgs.ungoogled-chromium;

    extensions = [
      # chrome-extensions.ublock-origin
      # {
      #   # chromium web store
      #   id = "ocaahdebbfolfmndjeplogmgcagdmblk";
      #   updateUrl = "https://raw.githubusercontent.com/NeverDecaf/chromium-web-store/master/updates.xml";
      # }
      # {
      #   # ublock origin
      #   id = "cjpalhdlnbpafiamejdnhcphjbkeiagm";
      # }
      # {
      #   id = "oboonakemofpalcgghocfoadofidjkkk";
      # }
    ];
  };

  services.tailscale-systray = {
    enable = true;
    theme = "light:nobg";
  };

  # extra packages
  home.packages = with pkgs;
    [
      (nvim-config.packages.${pkgs.stdenv.hostPlatform.system}.mkNeovim {
        viAlias = true;
        vimAlias = true;
        latestZls = unstable.zls_0_16;
        bannerPalette = config.banner.palette;
      })
      # unfree :(
      # slack
      obsidian

      (
        bitwarden-rofi.packages.${pkgs.stdenv.hostPlatform.system}.default.override
        # roughly 300 hours lol
        {autoLock = 1000000;}
      )

      # nobar.packages.${pkgs.system}.default
      nextcloud-client
      # myPackages.godot_4_mono-bin
      # godot_4
      appimage-run # for trenchbroom

      ironwail

      # hevel and the swc-launch launcher for it
      myPackages.hevel
      myPackages.neuswc

      # webcord
      discord

      # gui applications---------
      pcmanfm
      qalculate-gtk
      pavucontrol
      mpv
      zathura
      # qpwgraph
      qdirstat

      signal-desktop
      signal-cli

      # cli
      unstable.claude-code

      distrobox
      bitwarden-cli
      # trash-cli
      # solo2-cli
      nix-prefetch-scripts
      repgrep
      myPackages.ctrlf
      # xhost
      ripgrep
      duf
      fd
      tealdeer
      zoxide
      myPackages.fzf-16
      direnv
      nix-index
      fastfetch
      nix-direnv
      # tigervnc

      myPackages.symlk
    ]
    ++ (lib.lists.optionals (!config.system.minimal) [
      # unfree :(
      # steam-run
      # steam-run-native

      # gui
      pinta
      obs-studio
      # element-desktop
      # myPackages.xgifwallpaper

      # tui
      cava

      # cli
      myPackages.ufetch
      transmission_4
      # ani-cli
      glow
      # myPackages.rgf
      shotgun

      # dev
      # nodejs
      # cargo
    ]);
}
