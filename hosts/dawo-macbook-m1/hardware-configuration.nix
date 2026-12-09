# PLACEHOLDER. Replace this file with the one `nixos-generate-config --root /mnt`
# writes during the install on the MacBook (it knows the real EFI partition
# UUID the Asahi installer created). Kept here so the flake evaluates.
{ ... }:
{
  boot.initrd.availableKernelModules = [ "usb_storage" "sdhci_pci" ];
  fileSystems."/" = { device = "/dev/disk/by-label/nixos"; fsType = "ext4"; };
  fileSystems."/boot" = {
    device = "/dev/disk/by-uuid/0000-0000";
    fsType = "vfat";
    options = [ "fmask=0022" "dmask=0022" ];
  };
}
