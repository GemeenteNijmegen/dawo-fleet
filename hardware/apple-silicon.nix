{ lib, ... }:
{
  # Apple Silicon (M1/M2) via nixos-apple-silicon. Read with
  # https://github.com/nix-community/nixos-apple-silicon/blob/main/docs/uefi-standalone.md
  hardware.asahi.enable = true;

  # The Asahi U-Boot cannot store EFI variables; DAWO-Core's boot-loader sets
  # this to true, which would make every boot-loader install fail here.
  boot.loader.efi.canTouchEfiVariables = lib.mkForce false;

  # GPU: the Asahi Mesa driver comes with the module; Plasma runs on it.
  # Wi-Fi/Bluetooth firmware is read from the Asahi EFI partition at boot.
  # Wi-Fi stays on DAWO-Core's wpa_supplicant backend, which brcmfmac supports.
}
