#!/usr/bin/env bash
# Sets up NUT on node 1, which reads the UPS over USB. On low battery it runs shutdown-node.
# Run it from the repo root. Running it again replaces the settings.
set -euo pipefail

ssh root@node-1 'DEBIAN_FRONTEND=noninteractive apt-get install -y nut-server nut-client' </dev/null
ssh root@node-1 'install -m 755 /dev/stdin /usr/local/bin/shutdown-node' <proxmox/shutdown-node
ssh root@node-1 'install -m 755 /dev/stdin /usr/local/bin/ups-metrics' <proxmox/ups-metrics
ssh root@node-1 'install -m 644 /dev/stdin /etc/cron.d/ups-metrics' <proxmox/ups-metrics.cron
ssh root@node-1 'install -m 640 -g nut /dev/stdin /etc/nut/ups.conf' <proxmox/ups.conf

ssh root@node-1 bash -s <<'REMOTE'
set -euo pipefail
# The braces make bash read the whole script before a command can swallow the rest of it.
{
save() { install -m 640 -g nut /dev/stdin "/etc/nut/$1"; }

save nut.conf <<<"MODE=standalone"

# NUT needs a login even on one machine. It listens on localhost only, and the password stays on this node.
password=$(openssl rand -hex 16)
save upsd.users <<CONF
[upsmon]
  password = $password
  upsmon primary
CONF
save upsmon.conf <<CONF
MONITOR ups@localhost 1 upsmon $password primary
MINSUPPLIES 1
SHUTDOWNCMD /usr/local/bin/shutdown-node
POWERDOWNFLAG /etc/killpower
CONF

# The package lets NUT open the UPS, but only for a UPS plugged in afterwards. This applies it now.
udevadm control --reload
udevadm trigger --settle --action=change --subsystem-match=usb --attr-match=idVendor=0764

systemctl restart nut-driver-enumerator.service
systemctl restart nut-driver@ups.service
systemctl restart nut-server.service nut-monitor.service
for _ in $(seq 20); do
  # OL is wall power, OB is battery. NUT says WAIT until its first full reading.
  status=$(upsc ups ups.status 2>/dev/null) || true
  [[ $status == O[LB]* ]] && break
  sleep 2
done
[[ $status == O[LB]* ]] || { echo "FAIL: no reading from the UPS"; exit 1; }
upsc ups 2>/dev/null | grep -E '^(battery.charge|battery.runtime|battery.runtime.low|ups.load|ups.status|ups.delay.*):'
systemctl is-active --quiet nut-monitor && echo "ok: node 1 watches the UPS"
} </dev/null
REMOTE
