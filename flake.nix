{
  # Org overlay for a personal DAWO test fleet: one M1 MacBook (dual boot with
  # macOS) and, for testing first, the same configuration as an ARM VM in UTM.
  #
  # It follows the DAWO layering (docs/handbook/src/concepts/layers.md): this
  # repository pins DAWO-Core, adds the hardware the core does not ship, and
  # names the actual machines. Devices follow THIS repository for updates.
  description = "DAWO test fleet: M1 MacBook on Apple Silicon";

  inputs = {
    dawo-core = {
      url = "git+https://codeberg.org/DAWO/DAWO-Core";
      # One Sextant for the laptops' agent and the console (Sextant's
      # deploy.md, "Laptops that run DAWO-Core").
      inputs.sextant.follows = "sextant";
    };
    nixpkgs.follows = "dawo-core/nixpkgs";

    # The fleet console, run on AWS (server/sextant-aws.nix, infra/cdk).
    sextant.url = "git+https://codeberg.org/DAWO/DAWO-Sextant?ref=refs/tags/v1.0.1";

    # Community Apple Silicon support (Asahi kernel, m1n1/U-Boot, firmware).
    # Not part of DAWO; nothing in DAWO-Core targets aarch64 yet.
    apple-silicon = {
      url = "git+https://github.com/nix-community/nixos-apple-silicon";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    { self, nixpkgs, dawo-core, apple-silicon, sextant, ... }:
    let
      core = dawo-core.modules.nixos;

      mkHost =
        name: modules:
        nixpkgs.lib.nixosSystem {
          # DAWO-Core refuses an `inputs` special argument on purpose; it only
          # expects the host's name.
          specialArgs.hostConfig = { inherit name; };
          modules = [
            dawo-core.inputs.home-manager.nixosModules.home-manager
            { home-manager.extraSpecialArgs.hostConfig = { inherit name; }; }
            ./hosts/common.nix
          ]
          ++ modules;
        };

      # The DAWO module set every device here gets (as dawo-generic-x86 in the
      # core, minus its x86 hardware module and its NVMe LUKS disk layout).
      dawoModules = with core; [
        boot-loader
        boot-plymouth-bzk
        profiles-dawo-generic
        maid-dawo-generic
      ];
      # The Sextant server. Built on Sextant's own nixpkgs, which its console
      # is tested and patched against. `site` is the instance's site.json.
      mkSextantServer =
        site:
        sextant.inputs.nixpkgs.lib.nixosSystem {
          modules = [
            sextant.nixosModules.default
            ./server/sextant-aws.nix
            {
              nixpkgs.hostPlatform = "aarch64-linux";
              dawo.sextantAws = site;
            }
          ];
        };
    in
    {
      lib = { inherit mkSextantServer; };

      nixosConfigurations = {
        # The real laptop. Partitions come from the Asahi installer, not disko.
        dawo-macbook-m1 = mkHost "dawo-macbook-m1" (
          dawoModules
          ++ [
            apple-silicon.nixosModules.apple-silicon-support
            ./hardware/apple-silicon.nix
            ./hosts/dawo-macbook-m1/hardware-configuration.nix
            { networking.hostName = "dawo-macbook-m1"; }
          ]
        );

        # Same configuration in a UTM virtual machine on the Mac (Apple
        # virtualisation or QEMU backend), to try DAWO before touching the disk.
        dawo-macbook-m1-vm = mkHost "dawo-macbook-m1-vm" (
          dawoModules
          ++ [
            ./hardware/utm-vm.nix
            { networking.hostName = "dawo-macbook-m1-vm"; }
          ]
        );

        # Only to check that the server evaluates; the real one is built on
        # the instance from its own site.json.
        sextant-aws-example = mkSextantServer (
          builtins.fromJSON (builtins.readFile ./infra/site.example.json)
        );
      };
    };
}
