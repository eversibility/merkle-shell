{
  description = "msh - content-addressed sandbox shell";

  inputs.nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";

  outputs = { nixpkgs, ... }:
  let
    systems = [ "x86_64-linux" "aarch64-linux" "x86_64-darwin" "aarch64-darwin" ];
  in {
    packages = nixpkgs.lib.genAttrs systems (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        runtimePath = pkgs.lib.makeBinPath [
          pkgs.coreutils pkgs.bubblewrap pkgs.bash pkgs.nix
          pkgs.gnused pkgs.findutils pkgs.gnugrep pkgs.git
        ];

        initScript = pkgs.writeText "msh-init" (builtins.readFile ./scripts/init.sh);

        msh = pkgs.replaceVars ./scripts/msh.sh {
          runtimePath = runtimePath;
          initScript = initScript;
          bwrap = "${pkgs.bubblewrap}/bin/bwrap";
          bashBin = "${pkgs.bash}/bin/bash";
          nixBin = "${pkgs.nix}/bin";
        };
      in {
        default = pkgs.runCommand "msh" {} ''
          mkdir -p $out/bin
          install -m755 ${msh} $out/bin/msh
        '';
      });
  };
}
