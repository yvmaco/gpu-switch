# gpu-switch

Turn the NVIDIA GPU in an Optimus laptop **fully off or back on with one command**, live, without rebooting. There's a tray icon too, so I can see at a glance whether it's on and switch it from the panel.

```sh
gpu-switch off      # unload the NVIDIA driver and cut the GPU's power
gpu-switch on       # power it back up and load the driver
gpu-switch status   # what it's doing right now
```

## Why I made this

I was given an HP ENVY x360 15 (2018, i5-8250U with a GeForce MX150) that had been sitting unused for years, with a cheap third-party battery in it. That battery holds about half its rated charge, and it browns out when the laptop pulls a lot of power at once. Every watt counts.

The MX150 turned out to be one of the worst culprits:

- **The NVIDIA driver can't power it down.** Pascal cards like the MX150 don't support the driver's runtime power management (RTD3, which only works on Turing and newer). With the driver loaded, the card stays powered the whole time, even when nothing is using it.
- **nouveau isn't an option either.** On my laptop the open-source driver froze the whole machine about a second after it powered the card up.
- **Blacklisting the driver isn't enough.** Even with the modules blacklisted, KDE's compositor (KWin) loaded the NVIDIA driver at login anyway, through NVIDIA's own `nvidia-modprobe` helper, and held the card open.
- **The usual fix means a reboot.** The existing tools (envycontrol, optimus-manager and others) switch modes by rewriting config and rebooting, or at least restarting the display manager. I wanted to flip it on when I'm plugged in and need CUDA or a game, and off again when I unplug, without closing everything.

So I wrote this. When it's off, the card isn't just idle: it's removed from the PCI bus and its PCIe port drops into **D3cold**, meaning the power is actually cut.

## What it's for

It should work on any laptop that has all of these:

- **Graphics:** an Intel (or AMD) integrated GPU that drives the built-in screen, plus an NVIDIA GPU with no display wired to it. That's the usual Optimus layout with no MUX switch.
- **Power off:** a PCIe port above the NVIDIA GPU that can cut its power. Most Optimus laptops have one; `install.sh` shows you which port it found.
- **Driver:** the proprietary NVIDIA driver (`nvidia`, `nvidia-dkms` or a legacy branch like `nvidia-580xx-dkms`).
- **Desktop:** **KDE Plasma on Wayland** for live switching. On other desktops the command still works, but you may need to log out before switching off if your compositor holds the GPU open.
- **Tray icon:** any desktop with a system tray. It needs PyQt6.

**Tested on:** HP ENVY x360 15-cn0xxx (Intel UHD 620 + GeForce MX150), EndeavourOS, kernel 7.3, KDE Plasma 6.8 (Wayland), `nvidia-580xx-dkms` 580.196.

**It's not for:** laptops where the NVIDIA GPU drives the internal screen or an HDMI port you need, or desktops with a single NVIDIA card. Switching it off there would switch off your screen.

## How it works

**Switching off:**
1. Checks nothing is using the GPU. If something is, it tells you what and stops, unless you pass `--force`, which stops those programs first.
2. Unloads `nvidia_uvm`, `nvidia_drm`, `nvidia_modeset` and `nvidia`.
3. Removes the GPU from the PCI bus (`echo 1 > /sys/bus/pci/devices/…/remove`).
4. With no device under it, the PCIe port runtime-suspends, and ACPI cuts the power (D3cold).

**Switching on:**
1. Rescans the PCI bus (`echo 1 > /sys/bus/pci/rescan`), so the GPU appears again.
2. Loads the driver.
3. Programs run on it with `prime-run <program>`, as usual.

**What makes live switching possible:**
- **KWin never touches the NVIDIA GPU.** `install.sh` sets `KWIN_DRM_DEVICES` so KWin opens only the integrated GPU. Nothing in the desktop holds the NVIDIA card open, so the driver can come and go while you work. A udev rule gives the integrated GPU a colon-free name, `/dev/dri/gpu-switch-igpu`, because `KWIN_DRM_DEVICES` uses `:` as its separator and the usual by-path names are full of colons.
- **No NVIDIA framebuffer console.** `nvidia_drm` is loaded with `fbdev=0`. Otherwise the console would take the card's framebuffer and the module could never unload.

**It remembers the state across reboots.** On sets the flag file `/var/lib/gpu-switch/enabled`, and off clears it. At boot a udev rule removes the GPU straight away unless the flag is set, so it boots in whatever state you left it.

**It asks for a password only if you want it to.** Switching needs root, so `gpu-switch` re-runs itself through `pkexec`. With `--no-password`, members of the `wheel` group switch without a prompt (from the active local session only).

**The tray icon** asks `gpu-switch status --json` every 3 seconds and calls `gpu-switch on/off` to switch, so the tray and the command line always agree.
- **Green N:** on.
- **Grey crossed-out N:** off, power cut.
- **Orange:** half-way.
- **Blue:** switching.
- **Right-click:** a menu with the state, and a switch.
- **Left-click:** a notification with the state and a "Turn on" or "Turn off" button. A tray icon can't place its own menu on Wayland, so a notification is the dependable choice.
- **One copy only:** it runs once per login, and a second copy just exits.

**Charger pulled while the GPU is on:** the tray shows a notification: *"Turning the NVIDIA GPU off in 30 s unless the charger is plugged back in"*. It has **Keep it on** and **Turn off now** buttons, and it names any programs that would be stopped.
- Plug back in within 30 s and it cancels.
- Otherwise it switches the GPU off, stopping whatever was using it.
- That's for my battery, which can brown out when the GPU and CPU pull power together.
- Change the delay with `--auto-off SECONDS` (`0` turns it off).

## Install

```sh
git clone https://github.com/yvmaco/gpu-switch
cd gpu-switch
sudo ./install.sh --no-password
```

Then **log out and back in once** (or reboot), so KWin picks up `KWIN_DRM_DEVICES`. After that, switching is live.

Options:

| Option | What it does |
|---|---|
| `--no-password` | `wheel` members switch without a password prompt |
| `--auto-off SECONDS` | how long the tray waits after the charger is pulled before switching the GPU off (default 30, `0` = never) |
| `--refuse-on-battery` | `gpu-switch on` refuses on battery unless you add `--force`. I use this, because my battery can't take it. |
| `--dgpu 0000:01:00 --port 0000:00:1c.0` | Give the NVIDIA slot and its PCIe port yourself. Needed only if the GPU is already hidden when you install. |
| `--igpu 0000:00:02.0` | Give the integrated GPU's address yourself |

Requirements: `bash`, `psmisc` (for `fuser`), `polkit`, `python-pyqt6` and `libnotify` (`notify-send`, for the tray) and `nvidia-prime` (for `prime-run`).

## Use

```text
$ gpu-switch status
NVIDIA GPU:   off
PCI device:   removed
Driver:       not loaded
Port power:   D3cold (0000:00:1c.0)
Power source: AC

$ gpu-switch on
gpu-switch: on. Run programs on it with: prime-run <program>

$ prime-run glxinfo | grep renderer
OpenGL renderer string: NVIDIA GeForce MX150/PCIe/SSE2

$ gpu-switch off
gpu-switch: off (port power: D3cold)
```

If a program is still using the GPU when you switch it off:

```text
$ gpu-switch off
gpu-switch: in use by: steam(4242). Close them, or use --force to stop them.
```

## If something goes wrong

- **No desktop after logging in** (very unlikely): `install.sh` only sets `KWIN_DRM_DEVICES` after checking that `/dev/dri/gpu-switch-igpu` exists. If KWin still can't start, press Ctrl+Alt+F3, log in and run `sudo rm /etc/environment.d/90-gpu-switch.conf`, then log in again.
- **"the desktop itself is using the GPU":** KWin started before `KWIN_DRM_DEVICES` was set. Log out and back in once.
- **"could not unload nvidia_drm":** something still has the GPU open. `fuser -v /dev/nvidia* /dev/dri/*` shows what.

## Uninstall

```sh
sudo ./uninstall.sh
```

This switches the GPU back on, removes every file the installer added, and tells you to log out and back in.

## Files it installs

| File | Purpose |
|---|---|
| `/usr/local/bin/gpu-switch` | the command |
| `/usr/local/bin/gpu-switch-tray` | the tray icon |
| `/etc/gpu-switch.conf` | the GPU's PCI slot, its port, and the battery settings |
| `/etc/udev/rules.d/00-gpu-switch.rules` | keeps the GPU off at boot unless switched on; names the integrated GPU |
| `/etc/modprobe.d/gpu-switch.conf` | `nvidia_drm modeset=1 fbdev=0` |
| `/etc/environment.d/90-gpu-switch.conf` | `KWIN_DRM_DEVICES` |
| `/usr/share/polkit-1/actions/io.github.yvmaco.gpu-switch.policy` | lets `pkexec` run it |
| `/etc/polkit-1/rules.d/49-gpu-switch.rules` | no-password rule (only with `--no-password`) |
| `/etc/xdg/autostart/gpu-switch-tray.desktop` | starts the tray icon at login |
| `/var/lib/gpu-switch/enabled` | present = on |

## License

MIT
