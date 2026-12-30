#!/usr/bin/env bash
# install.sh: install gpu-switch and its tray icon.
#
#   sudo ./install.sh [--no-password] [--refuse-on-battery] [--auto-off SECONDS]
#                      [--dgpu SLOT --port PORT] [--igpu ADDR]
#
#   --no-password        let "wheel" members switch without typing a password
#   --refuse-on-battery  "gpu-switch on" needs --force while on battery
#   --dgpu / --port      NVIDIA slot (e.g. 0000:01:00) and the PCIe port above
#                        it (e.g. 0000:00:1c.0). Detected when the GPU is visible.
#   --igpu               integrated GPU's PCI address (e.g. 0000:00:02.0)
#   --auto-off SECONDS   tray: when the charger is pulled with the GPU on, warn
#                        and switch it off after SECONDS (default 30, 0 = never)
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")"

[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }

NOPASS=no REFUSE=no AUTO_OFF=30 DGPU_SLOT="" DGPU_PORT="" IGPU=""
while [ $# -gt 0 ]; do
  case "$1" in
    --no-password) NOPASS=yes ;;
    --refuse-on-battery) REFUSE=yes ;;
    --dgpu) DGPU_SLOT=$2; shift ;;
    --port) DGPU_PORT=$2; shift ;;
    --igpu) IGPU=$2; shift ;;
    --auto-off) AUTO_OFF=$2; shift ;;
    *) echo "unknown option $1" >&2; exit 1 ;;
  esac
  shift
done

# Keep earlier answers on a reinstall.
if [ -z "$DGPU_SLOT" ] && [ -r /etc/gpu-switch.conf ]; then
  DGPU_SLOT=$(sed -n 's/^DGPU_SLOT=//p' /etc/gpu-switch.conf)
  DGPU_PORT=$(sed -n 's/^DGPU_PORT=//p' /etc/gpu-switch.conf)
fi

# Detect the NVIDIA GPU (display class 03xx, vendor 10de) and its port.
if [ -z "$DGPU_SLOT" ]; then
  dev=$(for d in /sys/bus/pci/devices/*; do
          [ "$(cat "$d/vendor")" = 0x10de ] && case "$(cat "$d/class")" in 0x03*) basename "$d";; esac
        done | head -1)
  [ -n "$dev" ] || { echo "No NVIDIA GPU visible. If it's already removed, pass --dgpu and --port." >&2; exit 1; }
  DGPU_SLOT=${dev%.*}
  DGPU_PORT=$(basename "$(dirname "$(readlink -f "/sys/bus/pci/devices/$dev")")")
fi
[ -n "$DGPU_PORT" ] || { echo "Missing --port" >&2; exit 1; }

# Detect the integrated GPU: a display device that isn't NVIDIA.
if [ -z "$IGPU" ]; then
  IGPU=$(for d in /sys/bus/pci/devices/*; do
           v=$(cat "$d/vendor"); c=$(cat "$d/class")
           [ "$v" != 0x10de ] && case "$c" in 0x03*) basename "$d";; esac
         done | head -1)
  [ -n "$IGPU" ] || { echo "No integrated GPU found; pass --igpu" >&2; exit 1; }
fi

command -v pkexec >/dev/null || echo "warning: pkexec (polkit) not found; run gpu-switch with sudo"
command -v fuser  >/dev/null || { echo "fuser (psmisc) is required" >&2; exit 1; }

echo "NVIDIA GPU: $DGPU_SLOT (port $DGPU_PORT); integrated GPU: $IGPU"

install -Dm755 bin/gpu-switch       /usr/local/bin/gpu-switch
install -Dm755 tray/gpu-switch-tray /usr/local/bin/gpu-switch-tray
case "$AUTO_OFF" in ''|*[!0-9]*) echo "--auto-off needs a number of seconds" >&2; exit 1 ;; esac
cat > /etc/gpu-switch.conf <<EOF
# gpu-switch configuration (written by install.sh)
DGPU_SLOT=$DGPU_SLOT
DGPU_PORT=$DGPU_PORT
REFUSE_ON_BATTERY=$REFUSE
AUTO_OFF_SECONDS=$AUTO_OFF
EOF
sed -e "s/@DGPU_SLOT@/$DGPU_SLOT/g" -e "s/@IGPU@/$IGPU/g" system/00-gpu-switch.rules.in \
  > /etc/udev/rules.d/00-gpu-switch.rules
install -Dm644 system/gpu-switch-modprobe.conf /etc/modprobe.d/gpu-switch.conf
install -Dm644 system/io.github.yvmaco.gpu-switch.policy /usr/share/polkit-1/actions/io.github.yvmaco.gpu-switch.policy
if [ "$NOPASS" = yes ]; then
  install -Dm644 system/49-gpu-switch.rules /etc/polkit-1/rules.d/49-gpu-switch.rules
fi
install -Dm644 system/gpu-switch-tray.desktop /etc/xdg/autostart/gpu-switch-tray.desktop
mkdir -p /var/lib/gpu-switch
# Start in the GPU's current state.
[ -e "/sys/bus/pci/devices/$DGPU_SLOT.0" ] && touch /var/lib/gpu-switch/enabled

udevadm control --reload
udevadm trigger --subsystem-match=drm --action=change
udevadm settle -t 10 || true

# Only point KWin at the integrated GPU once its symlink is proven to exist;
# a wrong path would leave KWin with no screen to open.
if [ -e /dev/dri/gpu-switch-igpu ]; then
  install -Dm644 system/gpu-switch-environment.conf /etc/environment.d/90-gpu-switch.conf
else
  echo "warning: /dev/dri/gpu-switch-igpu was not created; KWIN_DRM_DEVICES not set." >&2
  echo "         Switching off will then need a log-out while KWin holds the GPU." >&2
fi

echo
echo "Installed. Log out and back in once (or reboot) so KWin uses only $IGPU."
echo "Then: gpu-switch status | gpu-switch off | gpu-switch on"
