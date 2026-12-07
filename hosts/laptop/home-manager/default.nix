{config, ...}: {
  imports = [
    ./packages.nix
    ./music.nix
  ];

  programs.firefox.configPath = "${config.xdg.configHome}/mozilla/firefox";
}
