{
  stdenvNoCC,
  coreutils,
  ...
}:
stdenvNoCC.mkDerivation {
  name = "nix-develop-sandbox";
  version = "0.0.1";

  src = ./nix-develop-sandbox.sh;

  dontUnpack = true;
  dontBuild = true;

  installPhase = ''
    mkdir -p $out/bin
    cp $src $out/bin/nix-develop-sandbox.sh
    ${coreutils}/bin/chmod +wx $out/bin/nix-develop-sandbox.sh
  '';

  postFixup = ''
    patchShebangs --host $out/bin/nix-develop-sandbox.sh
  '';
}
