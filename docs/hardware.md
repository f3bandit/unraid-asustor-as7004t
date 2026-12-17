# AS7004T hardware notes

What the AS7004T looks like from Linux, and how each part of the front panel and the fans was found.
All values were read on a running AS7004T under Unraid 7.4.1.

## Board

| Item | Value |
|---|---|
| DMI product / board | `Shark Bay Platform` / `Flathead Creek` (Intel reference names, not ASUSTOR's) |
| BIOS | Phoenix SecureCore, `SBD_3.0.0.247 X64`, 07/24/2019 |
| CPU | Intel Haswell (i3-4330 stock; an i5-4570 also works) |
| Graphics | Intel HD 4600, `i915`, `/dev/dri` present. Quick Sync handles H.264; HEVC is beyond this generation |
| Super I/O | ITE IT8728F at `0x2e` (fans, temperatures, GPIO, LED blink) |
| Network | 2 × Broadcom BCM57781 (`tg3`), 1 GbE each |
| ADM DOM | ADATA USB module, ID `125f:601a`, on BIOS USB Port #2 |

The DMI names are generic, which is why the asustor platform driver's auto-detection (it matches
`ASUSTOR Inc.` / `AS-…` names) doesn't recognise this model. Only the patched `asustor_it87` sensor driver
is needed here.

## Boot

- **The official Unraid Installer hangs** in its GRUB menu on this firmware (blinking cursor, top left).
  The Installer's kernel is an EFI stub, so it can be started straight from the UEFI Shell, skipping GRUB.
  That is what this repo's stick image does.
- **The installed Unraid's GRUB works fine.** Only the Installer's GRUB hangs.
- **USB sticks are not listed in the BIOS boot menu.** The firmware lists boot entries such as
  `USB HDD`, `Other HDD` and `Internal Shell`, but not individual sticks. Starting from the UEFI Shell avoids this.
- **The UEFI Shell runs `startup.nsh` by itself**, after a short countdown. Both the installer stick and the
  installed SSD carry one, so the NAS ends up in Unraid with nobody at the keyboard.
- **Boot entry.** The setup script adds an entry for the SSD's EFI partition (`\EFI\BOOT\BOOTX64.EFI`)
  with `efibootmgr` and puts it first.
- **Disk layout after the Installer's internal boot** (480 GB SSD):

  | Partition | Size | Use |
  |---|---|---|
  | 1 | 1 MB | BIOS boot |
  | 2 | 510 MB | EFI (FAT, label `EFI`): GRUB, `grub_version`, `startup.nsh` |
  | 3 | ~15.5 GB | ZFS `flash`, mounted as `/boot` |
  | 4 | the rest | the `boot` pool (btrfs), usable as a cache pool |

- **License stick:** MBR partition table, one FAT32 partition labeled `UNRAID`. A stick formatted with
  no partition table gave `ENOFLASH3`/`ENOFLASH4`.

## LCD and buttons

The front panel is a separate microcontroller on the serial port `/dev/ttyS1`. It draws a 2 × 16 character
display and reports the four buttons. [mafredri/lcm](https://github.com/mafredri/lcm) implements its
protocol; `openlcmd` is the daemon from that project.

This repo's `openlcmd.patch` adds:

- **No display timeout.** Upstream turns the screen off after 15 seconds; `-timeout 0` (the default
  here) keeps it on. The screen is switched on at start, in case an earlier run left it off.
- **Rotating status pages** (`-rotate 5s`): hostname and IP, array state from
  `/var/local/emhttp/var.ini`, CPU temperature and the hottest disk (read with `smartctl -n standby`, so
  sleeping disks stay asleep), fan speed and PWM.
- **More pages:** array used and free space, Plex streams (asked from the local server with the token in its
  `Preferences.xml`), custom text (ADM's custom display text, up to 64 characters). While the plugin's alert log has
  alerts that are not cleared, the home screen shows only those.
  Up and Down flip through the pages on the home screen. `openlcmd -dump` prints every page and Info screen.
- **Menu** laid out like ADM's own LCD menu (whose daemon, `lcmd`, has Network, Storage, Temperature, Operation
  and Configuration menus): Info → Alerts, Network (each interface's address and subnet mask), Storage (the array and
  each disk), Temperature (CPU, the IT8728F's board sensors, each disk), Array state, Fan, Plex; System →
  Spin down disks, Stop array, Start array (refused with a missing disk), Fan full speed for 5 minutes,
  Shutdown / Restart (`/sbin/poweroff`, `/sbin/reboot`); Display → Screen off. Confirm prompts start on No.
  ADM's Configuration menu (server name and IP address from the buttons) is left out: changing Unraid's
  network from the panel could cut the NAS off.
- **HDD LED control** (below).

The upstream daemon also tries to power-cycle the panel through a GPIO line on other models. The log line
`power cycling disabled: gpiochip gpio_it87 not found` is expected here and harmless.

## LEDs

Each LED was tested by changing one control at a time while watching the front panel.

| LED | Driven by | Controllable |
|---|---|---|
| Power | power circuit | no, always on |
| HDD | IT8728F GPIO 47, LED blink channel 1 | **yes** |
| Network, top | eth0's network chip | link and activity only (`ethtool -p eth0` blinks it) |
| Network, bottom | eth1's network chip | link and activity only (`ethtool -p eth1` blinks it) |

The firmware maps GPIO 47 to the IT8728F's blink channel 1 and leaves it blinking at 1 Hz. ADM used to
change it once the system was up; plain Unraid never does, so without this repo it blinks forever.
Blink channel 2 is not mapped to any pin.

The `asustor_it87` driver exposes the channel as `gpled1_blink` (pin) and `gpled1_blink_freq` (mode) under
the IT8728F's hwmon directory. `openlcmd` only writes the mode:

| Mode | Pattern | Used for |
|---|---|---|
| 11 | always on | array started, healthy, idle |
| 3 | 2 Hz | disk activity (sectors read or written in the last second, from `/proc/diskstats`) |
| 1 | 1 Hz | array stopped or starting; also set when `openlcmd` exits |
| 0 | 4 Hz | a fault: a disk not `DISK_OK`, disk errors, a red/yellow disk, a pool not `ONLINE`, or an unacknowledged SMART warning |

The ITE GPIO configuration was read with `isadump` (logical device 7) without writing anything. Only
GPIO 47 is set up for LED use by the firmware, which matches the test above.

## Fans

The fan is on the IT8728F's `pwm1` / `fan1_input`.

- **The kernel's `it87` driver refuses this board**: it reports that the PWM configuration is too broken to use. The patched
  `asustor_it87` from the asustor platform driver skips that check, and the
  [Unraid plugin](https://github.com/Terebi42/unraid-asustor-pfd) ships it for Unraid's kernel.
- **Load it before Unraid's web UI starts** (`modprobe asustor_it87` above `emhttp` in the go file), so the
  sensor shows up at the same hwmon number every boot and Auto Fan finds it.
- **Measured response** with `pwm1_enable=1` (manual):

  | PWM | Speed |
  |---|---|
  | 255 | over 3300 rpm (still rising after 3 minutes) |
  | 40 | ~1370 rpm |
  | 30 | ~960 rpm |
  | 20 | ~540 rpm |
  | 0 | the fan spins **up** (~2080 rpm) |

  Higher PWM is faster. The speed changes gradually, about 35 rpm a second both up and down with the stock
  fan, so a reading taken a few seconds after changing the PWM is far from where it ends up. Avoid PWM 0.
  The plugin's **Measure my fan** waits at each step until the reading stops changing.

- **Auto Fan settings** written by the setup script: minimum PWM 60, off below 35 °C, full at 45 °C,
  checked every 2 minutes. "Off" in Auto Fan means its minimum minus 30, here PWM 30 (~960 rpm), so the
  fan never stops.
- **SSDs are excluded.** An SSD idles around 35–36 °C, right on the threshold, which made the fan speed up
  and slow down every couple of minutes.

## Buzzer

The board has a buzzer on the PC speaker. ADM's hardware library (`libdenlow`, `Intel_Milstead_Set_Buzzer`)
programs PIT channel 2 for the tone (port `0x43` = `0xB6`, divisor to `0x42`) and switches it on and off with
bits 0-1 of port `0x61`. Linux's `pcspkr` driver, built into Unraid's kernel, drives the same hardware as the
input device `PC Speaker` (`/dev/input/eventN`): write `EV_SND`/`SND_TONE` events with the frequency in Hz, 0 to
stop. `openlcmd -beep fail|hot|reset|error|once` plays the plugin's alarm patterns. The buzzer is loudest at
about 2.5 kHz (tested by ear from 1 to 4 kHz), so every pattern uses that pitch and they differ by rhythm.

## Infrared receiver

The board's infrared receiver shows up as the ACPI device `ITE8704`, an ITE consumer IR controller.
Linux drives it with `ite_cir`, which Unraid's kernel does not include (`rc-core` is there, the IR protocol
decoders are not), so the remote does nothing under Unraid. Using it would need those modules built for
each Unraid kernel, the way the asustor Platform Drivers plugin builds `asustor_it87`.

## Network

Both ports work with Unraid's bonding. `802.3ad` (LACP) needs a matching LAG on the switch; without one,
`active-backup` (the default) needs nothing on the switch side.
