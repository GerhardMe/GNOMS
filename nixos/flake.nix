{
  description = "Gerhard's NixOs Manager System";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # nixpkgs master: newest package bumps, days ahead of nixos-unstable
    # (which waits for Hydra). Only used for the packages in fastOverlay.
    nixpkgs-master.url = "github:NixOS/nixpkgs/master";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, nixpkgs-master, home-manager, ... }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      # Fast-moving packages taken from nixpkgs master instead of
      # nixos-unstable. Applied to both the system and home-manager.
      fastOverlay = final: prev:
        let
          master = import nixpkgs-master {
            inherit (prev.stdenv.hostPlatform) system;
            config.allowUnfree = true;
          };
        in {
          claude-code = master.claude-code;
        };
      # user/ holds your profile: ./user when running from a synced copy in
      # /etc/nixos, ../user when evaluating inside the repo.
      profile = import (if builtins.pathExists ./user
        then ./user/userprofile.nix
        else ../user/userprofile.nix);
    in {
      # NixOS system configuration
      nixosConfigurations = {
        "${profile.hostname}" = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [
            ./configuration.nix
            home-manager.nixosModules.home-manager

            # Configure Home Manager user to import home.nix
            ({ config, lib, pkgs, ... }: {
              home-manager.users."${profile.username}" = { imports = [ ./home.nix ]; };
            })

            # fastOverlay for the system, and for home-manager (which builds
            # its own pkgs, since useGlobalPkgs is off)
            {
              nixpkgs.overlays = [ fastOverlay ];
              home-manager.sharedModules = [ { nixpkgs.overlays = [ fastOverlay ]; } ];
            }
          ];
        };

        # Bootable installer ISO (never evaluates the host config above)
        installer = nixpkgs.lib.nixosSystem {
          inherit system;
          modules = [ ../installer/iso.nix ];
        };
      };

      # Build with: nix build ./nixos#iso
      packages.x86_64-linux.iso =
        self.nixosConfigurations.installer.config.system.build.isoImage;
    };
}
