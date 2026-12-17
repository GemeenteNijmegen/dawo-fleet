{ lib, ... }:
{
  # Everything in this fleet is Apple Silicon.
  nixpkgs.hostPlatform = lib.mkForce "aarch64-linux";

  # Exactly one desktop (desktop-select asserts it). KDE Plasma, as the core's
  # pilot hosts use.
  dawo.desktop.plasma.enable = true;

  dawo.apps = {
    office.enable = true;
    comms.enable = true;
    media.enable = true;
  };

  # Devices follow this repository, which pins the core. Change this to the
  # GitHub repository once it exists (an SSH URL plus a deploy key if private).
  dawo.autoUpdate.options.repoUrl = lib.mkDefault "https://github.com/GemeenteNijmegen/dawo-fleet.git";

  # No TPM on a Mac and no lanzaboote path for Asahi: Secure Boot stays off.
  dawo.secureboot.enable = false;

}
