# Unraid on the ASUSTOR AS7004T

Everything needed to run [Unraid](https://unraid.net) on an ASUSTOR AS7004T (AS70 series, Intel Haswell)
in place of ADM, installed on an internal drive and with the front panel working:

| Part | What you get |
|---|---|
| **Installer** | A boot stick image that gets the Unraid Installer past the AS7004T's UEFI, rebuilt automatically for every new Unraid Installer release |
| **Internal boot** | Unraid on an internal SATA SSD; the USB stick only carries the license |
| **Auto boot** | A UEFI boot entry plus a `startup.nsh` fallback, so the NAS boots with no keyboard |
| **LCD** | The front screen shows IP, array state, temperatures and fan speed, and never turns off |
| **Buttons** | Menu on the LCD: info pages, Shutdown and Restart |
| **HDD LED** | Shows array health and disk activity |
| **Fans** | Speed follows the hard drive temperatures |
| **HDMI console** | Never blanks |
| **ADM DOM** | Hidden from Unraid |

Tested on an AS7004T with Unraid 7.4.1, BIOS `SBD_3.0.0.247` (Phoenix SecureCore), an i5-4570 and 16 GB RAM.
The AS7002T and AS7008T use the same board family but are untested.

> This is a community project. It is not made or supported by ASUSTOR or Lime Technology.
> Installing Unraid erases the drive you install it to. Back up anything you need first.

## What you need

- An Unraid license (Starter, Unleashed or Lifetime; a trial works for testing).
- **A USB stick for the license**, 1 GB or more, from a known brand. It stays plugged in.
- **A second USB stick for the installer**, 4 GB or more. It is erased.
- **A SATA SSD for Unraid** (the boot drive). Any size from 32 GB; the space Unraid doesn't use becomes a cache pool.
- A keyboard and an HDMI monitor for the install.
- Network access for the NAS during the install (the installer downloads Unraid OS).

## 1. BIOS settings

Press **F2** at power-on for the BIOS (it can take a few tries). Press **F11** for the boot menu.

| Setting | Where | Value |
|---|---|---|
| Hide the ADM DOM | Advanced → South Bridge Configuration → SB USB Config → USB Per-Port Disable Control → **USB Port #2** | Disabled |

The DOM is the small USB module inside the NAS that holds ADM. Disabling its port keeps Unraid from seeing it
and leaves ADM untouched, so you can switch it back on later. The setup script also hides the DOM in software
in case the port is left on.

## 2. Make the installer stick

Download `as7004t-unraid-installer-<version>-online.img.zip` from the
[latest release](../../releases/latest), unzip it and write the `.img` to the installer stick with
[Rufus](https://rufus.ie) (choose **DD Image** mode when asked), [balenaEtcher](https://etcher.balena.io)
or `dd`.

**Why not the official image as is?** On this board the official Installer stops in its GRUB menu with a
blinking cursor in the top-left corner. This image is the official one plus a way around GRUB: an
extra partition holds copies of the Installer's kernel and initrd, and a `startup.nsh` starts them
directly from the board's built-in UEFI Shell. The official files are not changed.
The build script is in [`installer/`](installer/build-installer.sh) if you'd rather build it yourself
(see [Building](#building)).

## 3. Install Unraid on the SSD

1. Put the SSD in a drive bay. Bay 1 is fine; Unraid doesn't care which.
2. Plug in the installer stick, the keyboard and the monitor. Leave the license stick out for now.
3. Power on and press **F11**. Pick **Internal Shell**. USB sticks don't appear in this board's boot
   list, so the UEFI Shell is how the stick gets started.
4. The shell counts down and runs `startup.nsh`, which starts the Installer. If you pressed a key and
   landed at the `Shell>` prompt, type `unraid.nsh` and press Enter. (`unraid-gfx.nsh` starts it
   without `nomodeset`, in case the text console gives you trouble.)
5. In the Installer, choose **internal boot** and pick the SSD. The default boot partition size is fine.
   Let it finish all of its steps.
6. Power off and remove the installer stick.

## 4. License stick

Unraid with internal boot reads the license from a USB stick (or the TPM; this board has none).
Prepare the license stick on a PC:

- Partition table **MBR** (a stick with no partition table, "superfloppy", gives `ENOFLASH4`).
- One **FAT32** partition labeled **`UNRAID`**.

Plug it into a USB port, power on and follow Unraid's own registration in the web UI. Some
browsers don't install the key: if it won't take in one, try another (it worked in Edge).

## 5. First boot

Find the NAS's IP address on your router or on the HDMI console and open it in a browser. Unraid's
onboarding walks you through the root password and the rest. Then open a terminal (the `>_` icon at the
top right of the web UI) and continue below.

## 6. Hardware setup

In the Unraid terminal:

```bash
cd /tmp
curl -fsSLO https://github.com/f3bandit/unraid-asustor-as7004t/releases/latest/download/as7004t-postinstall.tar.gz
tar xzf as7004t-postinstall.tar.gz
bash as7004t-postinstall/as7004t-setup.sh --dry-run   # shows what it will do
bash as7004t-postinstall/as7004t-setup.sh
```

The script:

1. Installs the **asustor platform drivers** plugin (patched `it87` fan driver) and **Dynamix Auto Fan Control**.
2. Installs `openlcmd`, the LCD, button and HDD LED daemon, to `/boot/config/plugins/openlcmd/`.
3. Adds a block to `/boot/config/go`: loads the fan driver before Unraid starts, hides the DOM, starts
   the LCD daemon and keeps the HDMI console on.
4. Sets up Auto Fan on the IT8728F: fans follow the hard drives, SSDs are left out.
5. Adds `consoleblank=0` to the default boot entry.
6. Adds a UEFI boot entry for the SSD, puts it first, and copies a `startup.nsh` to the SSD's EFI
   partition. If the board ever falls back to the UEFI Shell, it boots Unraid by itself.
7. Sets the AS7004T case icon on the Dashboard.

It keeps a `.pre-as7004t` copy of every file it changes, and running it again updates its own lines
instead of adding them twice. Options: `--skip-boot` (leave the boot entries alone), `--no-icon`,
`--force` (run on a board that doesn't report itself as an AS7004T).

Reboot once afterwards. Then:

- **Fans:** Settings → Fan Auto Control shows the settings. Defaults: off below 35 °C, full at 45 °C,
  minimum PWM 60, checked every 2 minutes.
- **Acknowledge old SMART warnings** on the Dashboard (the thumbs-down icon → Acknowledge). An
  unacknowledged warning makes the HDD LED blink fast.

## The front panel

| Part | Behaviour |
|---|---|
| **LCD** | Pages rotate every 5 seconds: hostname and IP, array state, CPU and hottest disk temperature, fan speed. The screen stays on. |
| **Buttons** | Enter opens the menu. **Info**: each status page on demand. **System**: Shutdown and Restart, each asks to confirm. |
| **HDD LED** | Solid: array started, healthy, idle. 2 Hz: disks busy. 1 Hz slow: array stopped, booting or shutting down. 4 Hz fast: a disk error, missing disk, pool fault or unacknowledged SMART warning. |
| **Power LED** | Wired to the power circuit; always on while the NAS is on. |
| **Network LEDs** | Driven by the network chips: top = LAN 1 (eth0), bottom = LAN 2 (eth1). Show link and activity. |

Hardware details, measurements and how each part was found are in [docs/hardware.md](docs/hardware.md).

## AS7004T Front panel tools (plugin)

One plugin for the front panel, the fan and the CPU: the LCD status pages and menus, the front buttons,
the HDD LED, a quiet fan curve with fan protection, unexpected-reset alerts, the CPU clock cap and the CPU
vulnerability mitigations setting, with a settings page under
**Settings → User Utilities → AS7004T Front Panel Tools**:

| Section | Settings |
|---|---|
| **LCD screen** | Screen-off timeout (minutes, 0 = always on), how long each page shows, which pages show (host name and IP, array state, array used and free space, temperatures, fan, Plex streams, custom text up to 64 characters), °C, °F or both. Up and Down flip through the pages |
| **Front buttons** | Enter opens a menu laid out like ASUSTOR's own: **Info** (Alerts; Network: each interface's address and subnet mask; Storage: the array and each disk; Temperature: CPU, board sensors and each disk; Array state; Fan; Plex), **System** (Spin down disks, Stop array, Start array, Fan full speed for 5 minutes, Shutdown, Restart) and **Display** (Screen off). Array and disk actions and Shutdown/Restart can each be hidden; confirm prompts on or off |
| **HDD LED** | LED control on or off, 2 Hz blink while the disks are busy, fast blink on a problem |
| **Fan curve** | On or off, installed fan (stock Y.S. Tech FD121225SB, Noctua NF-F12 industrialPPC-3000, other), minimum speed, the hard-drive and CPU temperatures where the fan speeds up, how often it checks. **Measure my fan** finds where the installed fan stalls and starts again and suggests a minimum |
| **Fan protection** | **Fan guard**: if the fan reads 0 rpm while driven, its speed is raised until it spins, with a notification; 0 rpm at full speed is reported as a failed fan. **Overheat failsafe**: full fan speed and a notification past a CPU or drive limit (90 °C / 55 °C by default) |
| **Buzzer** | The board's buzzer (the PC speaker ADM used for its beeps): three long beeps for a failed fan, four quick beeps for overheating (repeated every minute by default; any front button silences them), two beeps after an unexpected reset, one when the fan guard had to raise the fan speed, five beeps for any other new alert (such as a disk error) and one for a new warning. On or off, repeat time, test button |
| **Alerts** | Fan stalled or failed, overheating, unexpected resets (Unraid's own unclean-shutdown check, with the last 80 log lines before the reset when **Mirror syslog to flash** is on) and disk problems Unraid reports (disabled, missing or wrong disk, read/write errors, pool not online, SMART warnings not acknowledged) go in an alert log on the flash drive. While any alert is not cleared, the LCD shows only the alerts. Clear them on the settings page, one by one or all; a problem still going on comes back. Cleared alerts stay in the log, marked with when they were cleared |
| **Dashboard** | The **AS7004T Fan** tile (fan speed, CPU and hottest-drive temperatures, fan curve state, CPU cap and power, last reset, active alerts) replaces Unraid's Airflow tile, which lists all three fan headers although the case holds one fan |
| **Case picture** | Installs the AS7004T picture with Unraid's other device images and sets it as the System tile's case model on first install (unless another case was picked) |
| **CPU clock cap** | On or off, highest clock, turbo. On by default (2600 MHz, turbo off): a CPU rated higher than the factory Core i3-4330, such as an 84 W i5-4570 or i7-4790, can reset the NAS under heavy all-core load like Plex credits detection. **Test the highest safe clock** runs that load at rising clocks and recommends a clock for the installed CPU (expect one reset; needs Python 3 from the Python Toolkit plugin, and internet for numpy) |
| **CPU vulnerability mitigations** | On (kernel default) or off. Off adds `mitigations=off` to the boot entries (GRUB or syslinux) for the next boot: faster disk and network work on this Haswell CPU, but programs on the NAS, including Docker containers, could then use Spectre/Meltdown-type flaws to read memory they should not see. Uninstalling the plugin turns them back on |

It needs the **asustor Platform Drivers** plugin by Terebi42 (from Apps) for the `asustor_it87` driver;
without it the LCD and buttons still work, and the settings page says that fan and LED control are off.

Install it from **Apps** (search AS7004T) once it is listed there, or from **Plugins → Install Plugin** with:

```
https://raw.githubusercontent.com/f3bandit/unraid-asustor-as7004t/main/tools/as7004t.tools.plg
```

After installing, its icon under **Plugins** opens the settings page.

It replaces the go-file lines from earlier setups that started `openlcmd` and the fan curve: when it
finds them it comments them out (the go file is saved first as `go.pre-as7004t-tools`). Use its fan
curve instead of Dynamix Auto Fan, or switch the curve off in its settings to keep Auto Fan: two fan
controllers fight over the fan, and the Dashboard tile warns when Auto Fan is running.

## Phosphor theme (optional)

A webGUI theme in the colours of f3bandit's Phosphor frontend: dark panels over a faint amber hex
background, Phosphor's fonts, cards, tabs and buttons, accent-coloured meters, and the same look on
Unraid's newer pages (API settings, update pop-up) and on the login page. Pick the accent (amber, red,
green, blue, purple) and the background (hexagons, bold hexagons, inverted honeycomb, none) under
**Settings → User Preferences → Phosphor Theme**. Made for the **Black** display theme.

Install it from **Plugins → Install Plugin** with:

```
https://raw.githubusercontent.com/f3bandit/unraid-asustor-as7004t/main/theme/phosphor.theme.plg
```

No Unraid file is changed on disk. The login page gets one added line, in the copy Unraid keeps in memory;
the plugin adds it again at every boot and removes it on uninstall.

**If something looks wrong:**

- The theme switches itself off after every Unraid update. Check the webGUI, then turn it back on with
  **Approve** on its settings page.
- Create the file `/boot/config/plugins/phosphor.theme/DISABLE` (or the `DISABLE` file in the
  `config/plugins/phosphor.theme` folder of the flash share) to turn it off, even if the webGUI won't load.
- Remove it under **Plugins** to go back to the stock look.

## Building

The [Build installer](.github/workflows/build.yml) action checks every Monday for a new release of the
[Unraid Installer](https://github.com/unraid/bootable-unraid-installer/releases). When there is one, it
builds the stick image and the post-install package and publishes them as a release named
`unraid-<version>`. Run it by hand from the **Actions** tab to build now.

To build on your own Linux machine:

```bash
sudo installer/build-installer.sh                    # latest Installer, online image
sudo installer/build-installer.sh --version 7.4.0    # a given version
sudo installer/build-installer.sh --image ~/Downloads/unraid-installer-7.4.0-bundled.img.zip
openlcmd/build.sh dist                               # needs Go
```

`--image` patches an image you downloaded yourself, for example the **bundled** Installer, which carries
Unraid OS on the stick and needs no network during the install. The releases here use the **online**
Installer, which contains no Unraid OS files; Unraid OS is downloaded from Lime Technology during the
install.

## Repository layout

| Path | Contents |
|---|---|
| `installer/build-installer.sh` | Builds the AS7004T stick image from an official Unraid Installer release |
| `openlcmd/` | `openlcmd.patch` and `build.sh`: the LCD daemon, built from mafredri/lcm plus this patch |
| `postinstall/as7004t-setup.sh` | Hardware setup on the installed NAS |
| `tools/` | The AS7004T Front panel tools plugin: `as7004t.tools/` (settings page, Dashboard tile, start script, fan curve, fan measurement, CPU cap test), `as7004t.tools.plg`, `build.sh` |
| `theme/` | The Phosphor theme plugin: `phosphor.theme/` (the files it installs), `phosphor.theme.plg`, `build.sh` |
| `postinstall/files/` | `start.sh` for the LCD daemon, the internal-boot `startup.nsh`, the case icon |
| `docs/hardware.md` | Board, LCD, buttons, LEDs, fans, BIOS and boot notes |
| `.github/workflows/build.yml` | The automatic build |

## Troubleshooting

| Problem | Fix |
|---|---|
| Blinking cursor, top left, after picking the stick | That's the official Installer's GRUB. Use this repo's image and start it from **Internal Shell**. |
| `ENOFLASH3` / `ENOFLASH4` | The license stick isn't MBR + FAT32 labeled `UNRAID`. Repartition it. |
| NAS stops at `Shell>` after a BIOS reset | Type `fs0:` then `startup.nsh`, or re-run `as7004t-setup.sh` to restore the boot entry. |
| Fans run at full speed | `lsmod | grep asustor_it87`. If it's missing, the platform driver plugin has no build for your Unraid kernel yet; update the plugin. |
| Fans keep speeding up and slowing down | A drive sits right at the 35 °C threshold. SSDs are excluded by the setup script; exclude any other warm drive under Settings → Fan Auto Control. |
| LCD shows nothing | `cat /var/log/openlcmd.log`, then `/boot/config/plugins/openlcmd/start.sh`. |
| Drive names changed | Auto Fan's exclude list uses names like `sde`. Re-run the setup script or pick the SSD again in Fan Auto Control. |

## Credits

- **Unraid OS** and the **Unraid Installer** by [Lime Technology](https://unraid.net)
  ([bootable-unraid-installer](https://github.com/unraid/bootable-unraid-installer), GPL-2.0).
  Unraid OS itself is not redistributed here.
- **lcm / openlcmd** by [Mathias Fredriksson (mafredri)](https://github.com/mafredri/lcm), MIT.
  `openlcmd.patch` builds on it; the Front panel tools plugin runs that build.
- **asustor-platform-driver** (patched `asustor_it87`, LED blink control) by
  [mafredri and contributors](https://github.com/mafredri/asustor-platform-driver), GPL.
  The blink-mode research behind the HDD LED is from that project.
- **asustor platform drivers plugin for Unraid** by [Terebi42](https://github.com/Terebi42/unraid-asustor-pfd).
- **Dynamix System Autofan** by Bergware and gfjardim ([unraid/dynamix](https://github.com/unraid/dynamix)); the Front panel
  tools fan curve was made to replace it on this NAS.
- **Aurora Theme** by [Tunefish](https://github.com/Tunefish92/Aurora-Theme): the Phosphor theme's way of
  restyling Unraid's newer components and the login page comes from studying it.
- **Inter** by the Inter Project Authors ([rsms/inter](https://github.com/rsms/inter)), SIL Open Font License 1.1, and
  **DejaVu Sans Mono** ([dejavu-fonts](https://dejavu-fonts.github.io)), Bitstream Vera license; both ship with the theme
  (`theme/phosphor.theme/fonts/LICENSES.txt`).
- Phosphor theme (design from f3bandit's Phosphor frontend) and the AS7004T port, installer, setup script, LCD pages, HDD LED and Auto Fan setup by [f3bandit](https://github.com/f3bandit).

## License

The scripts and docs in this repository are MIT licensed (see [LICENSE](LICENSE)). `openlcmd.patch` is a
change to mafredri/lcm and is under that project's MIT license. The built installer image contains the
Unraid Installer under its own license (GPL-2.0).
