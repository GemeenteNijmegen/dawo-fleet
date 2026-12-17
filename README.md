# DAWO test fleet: M1 MacBook

An organisation overlay for [DAWO-Core](https://codeberg.org/DAWO/DAWO-Core)
that runs DAWO on an Apple Silicon (M1) MacBook next to macOS, using the
community [nixos-apple-silicon](https://github.com/nix-community/nixos-apple-silicon)
project for the hardware.

| Host | What it is |
|---|---|
| `dawo-macbook-m1-vm` | The same DAWO setup as an ARM virtual machine in UTM, to try it out first |
| `dawo-macbook-m1` | The real MacBook, dual boot with macOS |

Both use DAWO-Core's generic profile with KDE Plasma, the office, comms and
media app sets, and the mandatory hardening. Secure Boot and TPM unlock stay
off: a Mac has no TPM, and Asahi's boot chain has no lanzaboote path.

Status (2026-12-09): both hosts evaluate for `aarch64-linux` against
DAWO-Core `c9e2f24`. Nothing has been booted yet. Most of the system comes from
the NixOS binary cache (about 5 GB download). The Asahi kernel and U-Boot are
not cached and are compiled on the Mac during install, which takes roughly
30 to 60 minutes on an M1.

First put this repository on GitHub: see [PUBLISH-TO-GITHUB.md](PUBLISH-TO-GITHUB.md).

## Step 1: try it in a UTM virtual machine

Nothing on the Mac's disk changes in this step.

1. Install [UTM](https://mac.getutm.app/) on the Mac.
2. Download the NixOS 26.11 **minimal ISO for 64-bit ARM** from
   <https://nixos.org/download/#nixos-iso>.
3. In UTM: *Create a New Virtual Machine* → *Virtualize* → *Linux*. Pick the ISO
   as boot image. Give it 8 GB memory, 4 cores and a 64 GB disk. Tick
   *Enable display output*.
4. Start the VM. At the prompt, become root and partition the disk
   (the disk is usually `/dev/vda`; check with `lsblk`):

   ```sh
   sudo -i
   parted /dev/vda -- mklabel gpt
   parted /dev/vda -- mkpart ESP fat32 1MB 1GB
   parted /dev/vda -- set 1 esp on
   parted /dev/vda -- mkpart root ext4 1GB 100%
   mkfs.fat -F 32 -n BOOT /dev/vda1
   mkfs.ext4 -L nixos /dev/vda2
   mount /dev/disk/by-label/nixos /mnt
   mkdir -p /mnt/boot && mount -o umask=077 /dev/disk/by-label/BOOT /mnt/boot
   ```

5. Install DAWO from this repository:

   ```sh
   export NIX_CONFIG="experimental-features = nix-command flakes"
   nixos-install --no-root-passwd \
     --flake git+https://github.com/GemeenteNijmegen/dawo-fleet#dawo-macbook-m1-vm
   reboot
   ```

6. Remove the ISO from the VM's CD drive in UTM, then boot. Log in as `dawo`
   with password `dawo` (DAWO-Core's bootstrap admin) and change it right away
   with `passwd`.

Check that Plasma starts, the network works, and the DAWO apps open. Note
anything that breaks; that list is what step 2 has to watch for on real
hardware.

## Step 2: install on the MacBook

See [INSTALL-MACBOOK.md](INSTALL-MACBOOK.md). Follows the nixos-apple-silicon
[UEFI standalone guide](https://github.com/nix-community/nixos-apple-silicon/blob/main/docs/uefi-standalone.md),
using this flake instead of a hand-written configuration. Summary:
back up the Mac, run the Asahi installer
from macOS to shrink macOS and add a UEFI-only stub (macOS stays fully
usable), boot the nixos-apple-silicon installer from a USB stick, create the
root partition, run `nixos-generate-config --root /mnt`, copy its
`hardware-configuration.nix` over `hosts/dawo-macbook-m1/hardware-configuration.nix`,
and `nixos-install --flake .#dawo-macbook-m1`.

## Step 3: fleet management on AWS

See [infra/README.md](infra/README.md): an AWS CDK stack that runs the Sextant
console on a NixOS Graviton instance, with Cognito sign-in.

## Updates

Devices follow this repository through DAWO's auto-update (comin), set in
`hosts/common.nix` (`dawo.autoUpdate.options.repoUrl`). To move to a newer
DAWO-Core, run `nix flake update dawo-core`, check it evaluates, and push.

## Check it evaluates

```sh
nix eval --raw .#nixosConfigurations.dawo-macbook-m1.config.system.build.toplevel.drvPath
nix eval --raw .#nixosConfigurations.dawo-macbook-m1-vm.config.system.build.toplevel.drvPath
```

The only warning expected is DAWO-Core's note about the default bootstrap
password.
