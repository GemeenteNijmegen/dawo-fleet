# Step 2: install DAWO on the M1 MacBook (dual boot with macOS)

macOS stays fully usable. You choose macOS or DAWO at start-up by holding the
power button. This follows the nixos-apple-silicon
[UEFI standalone guide](https://github.com/nix-community/nixos-apple-silicon/blob/main/docs/uefi-standalone.md),
but installs this repository instead of a hand-written configuration. When a
step here and that guide disagree, the guide is the authority for anything
touching partitions.

**Before you start**

- Make a Time Machine backup. A mistake with partitions 1, 2 or the last one can
  make the Mac unbootable until it is restored from another computer.
- Free at least 80 GB in macOS. DAWO with Plasma and its apps needs about 20 GB
  of system plus room for updates and home folders.
- A USB stick (4 GB or more), a USB-C adapter if needed, and Wi-Fi.
- Finish step 1 (the UTM test) first, so you know the configuration works.

## 1. Write the installer to a USB stick (in macOS)

Download the latest ISO from the
[nixos-apple-silicon releases](https://github.com/nix-community/nixos-apple-silicon/releases).
Find the stick's disk number with `diskutil list`, then:

```sh
diskutil unmountDisk /dev/diskN
sudo dd if=nixos-*.iso of=/dev/rdiskN bs=4m
```

## 2. Make room and add the UEFI stub (in macOS, Terminal, admin account)

```sh
curl https://alx.sh | sh
```

- Do not enable expert mode.
- `r` (resize): shrink macOS by the space you want for DAWO (at least 80 GB).
  Wait; do not use the Mac while it resizes.
- `f` (install into free space) → **UEFI environment only** → name it `DAWO`.
- Follow the final advice: shut down, hold the power button, pick `DAWO`, enter
  your password, choose *permissive security* for this volume only. macOS keeps
  full security.

You should then see U-Boot with the Asahi logo. Hold the power button to shut down.

## 3. Boot the installer

Here the Mac starts from the USB stick instead of macOS. Nothing on the disk
changes yet.

1. **Shut the Mac down completely** (Apple menu → Shut Down).
2. **Plug in the USB stick** (with a USB-C adapter if needed). Use a port
   directly on the Mac, not a hub.
3. **Start the Mac in the startup picker:** press and *hold* the power button
   until you see *Loading startup options*, then let go. You see macOS and
   `DAWO` (the name you gave in step 2).
4. **Choose `DAWO` and click Continue.** This starts the small Asahi stub,
   not DAWO itself yet. You see the Asahi logo and then text from *U-Boot*,
   a small program that boots Linux.
5. **U-Boot finds the stick by itself** and starts it. After a few seconds a
   *GRUB* menu appears; leave it alone or press Enter on the first entry.
   - If U-Boot does not start from the stick (you see an error, or it stops
     at a `=>` prompt): press any key when it counts down, type
     `bootmenu -e` and press Enter, press an arrow key straight away, select
     `USB 0` and press Enter. No `USB 0`? Press Escape, unplug and replug
     the stick, type `usb reset`, then `bootmenu -e` again.
6. **Wait for the installer to load** (about a minute). You end at a black
   screen with text and a prompt like `[nixos@nixos:~]$`. There is no mouse
   or desktop: you type everything.
   - Text too small? Type `setfont ter-v32n` and press Enter.
7. **Become administrator:** type `sudo su` and press Enter. The prompt
   changes to `[root@nixos:~]#`.
8. **Connect to Wi-Fi:**

   ```sh
   iwctl
   ```

   This opens a Wi-Fi prompt (`[iwd]#`). In it, type:

   ```
   station wlan0 scan
   station wlan0 get-networks
   station wlan0 connect "Name of your Wi-Fi"
   ```

   Type your Wi-Fi password when asked, then `exit`. Check that the
   internet works:

   ```sh
   ping -c 3 nixos.org
   ```

   Three replies means you are online. If `wlan0` is unknown, type
   `device list` inside `iwctl` to see the right name.

The keyboard is set to US layout here: on a Dutch or other layout some symbols
are in other places (for example `-` and `/`). macOS is untouched; to go back,
shut down, hold the power button and pick macOS.

## 4. Create the DAWO partition

**Only use the free space. Never touch partition 1, 2 or the last one.**

```sh
sgdisk /dev/nvme0n1 -n 0:0 -s      # new partition in the free space
sgdisk /dev/nvme0n1 -p             # list the partitions
```

The list looks like this:

```
Number  Start   End      Size       Code  Name
   1    ...              500.0 MiB  FFFF  iBootSystemContainer
   2    ...              150.0 GiB  AF0A  Container            <- macOS
   3    ...              2.3 GiB    AF0A                       <- Asahi stub
   4    ...              489.0 MiB  EF00                       <- DAWO boot partition
   5    ...              80.0 GiB   8300                       <- NEW: this one
   6    ...              5.0 GiB    FFFF  RecoveryOSContainer
```

Find the row with **Code 8300** whose size matches the space you freed. Its
number (usually second to last, here `5`) makes the partition's name:
`/dev/nvme0n1p5`. The commands below use `5`; if your number differs, change
`nvme0n1p5` to match. Not sure? Stop and ask before formatting: formatting the
wrong partition erases macOS.

**Option A, encrypted (recommended, close to DAWO's default):**

```sh
cryptsetup luksFormat /dev/nvme0n1p5
cryptsetup open /dev/nvme0n1p5 cryptroot
mkfs.ext4 -L nixos /dev/mapper/cryptroot
```

The nixos-apple-silicon guide does not cover encryption. The Mac asks for the
passphrase at every boot. If the built-in keyboard does not respond at that
prompt, a USB keyboard will, and tell me so I can add the missing driver to
the boot image.

**Option B, unencrypted (simplest):**

```sh
mkfs.ext4 -L nixos /dev/nvme0n1p5
```

## 5. Mount and install

```sh
mount /dev/disk/by-label/nixos /mnt
mkdir -p /mnt/boot
mount /dev/disk/by-partuuid/$(cat /proc/device-tree/chosen/asahi,efi-system-partition) /mnt/boot

nix-shell -p git
git clone https://github.com/GemeenteNijmegen/dawo-fleet /mnt/etc/dawo-fleet
cd /mnt/etc/dawo-fleet

# Record the real partitions (EFI UUID, and LUKS if you chose option A).
nixos-generate-config --root /mnt --show-hardware-config \
  > hosts/dawo-macbook-m1/hardware-configuration.nix
git add -A

# The Asahi kernel is compiled here. Build in /mnt, not in memory: the
# installer's /tmp is RAM and too small for a kernel build.
mkdir -p /mnt/tmp && export TMPDIR=/mnt/tmp
export NIX_CONFIG="experimental-features = nix-command flakes"
nixos-install --no-root-passwd --flake .#dawo-macbook-m1
```

The install downloads about 5 GB and builds the kernel and U-Boot, which takes
30 to 60 minutes on an M1. Then `reboot` and remove the stick.

Log in as `dawo` / `dawo` and run `passwd` at once.

## 6. Afterwards

- Send me the new `hosts/dawo-macbook-m1/hardware-configuration.nix` (or push
  it to GitHub), so the repository matches the real machine. Auto-update
  rebuilds from GitHub, and with the placeholder file it would fail to boot.
- Start macOS or DAWO by holding the power button at start-up and picking one.
- To remove DAWO later, follow *Uninstallation* in the nixos-apple-silicon guide.

## What is different from a standard DAWO laptop

| DAWO default | On this Mac |
|---|---|
| Full-disk LUKS via disko | Optional LUKS set up by hand (option A) |
| Secure Boot (lanzaboote, opt-in) | Not available; the Mac runs this volume in permissive mode |
| TPM2 or FIDO2 unlock (opt-in) | No TPM; passphrase only |
| x86_64 | aarch64, Asahi kernel; Wi-Fi, GPU and sound are supported, Touch ID is not |
| Install with nixos-anywhere or the offline ISO | Manual install from the nixos-apple-silicon ISO |
