{ modulesPath, ... }:
{
  # A UTM virtual machine (aarch64, UEFI). Partition it with labels nixos and
  # BOOT as in the NixOS manual; the test guide walks through it.
  imports = [ (modulesPath + "/profiles/qemu-guest.nix") ];

  boot.initrd.availableKernelModules = [ "virtio_pci" "virtio_blk" "virtio_scsi" "xhci_pci" "usbhid" ];
  services.spice-vdagentd.enable = true;
  services.qemuGuest.enable = true;

  fileSystems."/" = { device = "/dev/disk/by-label/nixos"; fsType = "ext4"; };
  fileSystems."/boot" = {
    device = "/dev/disk/by-label/BOOT";
    fsType = "vfat";
    options = [ "fmask=0077" "dmask=0077" ];
  };
}
