{
  description = "Home Manager configuration of daniel.luna";

  inputs = {
    # Specify the source of Home Manager and Nixpkgs.
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nixpkgs-tmux35a.url = "github:NixOS/nixpkgs/5b5b46259bef947314345ab3f702c56b7788cab8"; # NOTE: found via https://lazamar.co.uk/nix-versions/?channel=nixpkgs-25.05-darwin&package=tmux
    # jj >= 0.47.0 (majutsu requirement); bumping main nixpkgs past 2026-10-01 breaks redis on darwin.
    nixpkgs-jj.url = "github:NixOS/nixpkgs/1c872b8c508bbbfebc1b0b74777ff391ce0a574c";
    # Newer revisions currently fail to compile their pulp dependency on aarch64-darwin.
    jscpd.url = "github:kucherenko/jscpd/8d87895be0ba97f998dd907e15468349f011cdac";
  };

  outputs = { nixpkgs, home-manager, nixpkgs-tmux35a, nixpkgs-jj, jscpd, ... }:
    let
      mkHome = system:
        home-manager.lib.homeManagerConfiguration {
          pkgs = nixpkgs.legacyPackages.${system};
          extraSpecialArgs = {
            tmux35pkgs = nixpkgs-tmux35a.legacyPackages.${system};
            jjPkgs = nixpkgs-jj.legacyPackages.${system};
            jscpdPkgs = jscpd.packages.${system};
          };
          modules = [ ./home.nix ];
        };
    in {
      homeConfigurations = {
        dcluna-mac = mkHome "aarch64-darwin";
        dcluna-linux = mkHome "x86_64-linux";
      };
    };
}
