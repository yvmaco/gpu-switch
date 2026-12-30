#!/usr/bin/env bash
# uninstall.sh: remove gpu-switch. The GPU is switched on first, so the
# machine is left the way it was before gpu-switch.
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo" >&2; exit 1; }

if [ -x /usr/local/bin/gpu-switch ]; then
  /usr/local/bin/gpu-switch on --force || echo "warning: could not switch the GPU on first"
fi
pkill -x gpu-switch-tray 2>/dev/null || true
rm -f /usr/local/bin/gpu-switch /usr/local/bin/gpu-switch-tray \
      /etc/gpu-switch.conf /etc/udev/rules.d/00-gpu-switch.rules \
      /etc/modprobe.d/gpu-switch.conf /etc/environment.d/90-gpu-switch.conf \
      /usr/share/polkit-1/actions/io.github.yvmaco.gpu-switch.policy \
      /etc/polkit-1/rules.d/49-gpu-switch.rules /etc/xdg/autostart/gpu-switch-tray.desktop
rm -rf /var/lib/gpu-switch
udevadm control --reload
echo "Removed. Log out and back in so KWin can use every GPU again."
