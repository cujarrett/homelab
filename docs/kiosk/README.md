# Kiosk

Node 1 drives the rack's 7.84" touch display, at 1280×400. It plays Grafana's `kiosk` playlist.

- **[kiosk.service](./kiosk.service):** runs `cage` on tty7 as the `kiosk` user. `cage` is a Wayland compositor that shows one app fullscreen.
- **[kiosk-browser](./kiosk-browser):** waits for Grafana, then opens Chromium on the playlist. It exits every hour, and systemd starts it again, so a stuck page clears itself.

The pages and the playlist live in Grafana's ConfigMaps. See [docs/cluster.md](../cluster.md).

## Change the URL

Edit [kiosk-browser](./kiosk-browser), then copy it to node 1 and restart the service.

```bash
scp docs/kiosk/kiosk-browser root@node-1:/usr/local/bin/kiosk-browser
ssh root@node-1 "systemctl restart kiosk"
```

## Check the display remotely

```bash
ssh root@node-1 "runuser -u kiosk -- env XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-0 grim /tmp/kiosk.png"
scp root@node-1:/tmp/kiosk.png /tmp/kiosk.png && open /tmp/kiosk.png
ssh root@node-1 "journalctl -u kiosk -n 30 --no-pager"
```

A plain dark screen means a page is loading. Take another shot after a few seconds.

## Set up a rebuilt node 1

Grafana's certificate comes from the `*.local.lab` CA. A copy of the CA lives in Parameter Store under `/pki/local-lab/`.

- **curl** in `kiosk-browser` reads the CA file directly.
- **Chromium** gets the CA from a managed policy.

```bash
ssh root@node-1 "apt install -y --no-install-recommends cage chromium grim && useradd -m -s /usr/sbin/nologin -G video,input,render kiosk"
scp local-lab-ca.crt root@node-1:/usr/local/share/ca-certificates/local-lab-ca.crt
ssh root@node-1 'mkdir -p /etc/chromium/policies/managed && printf "{\"CACertificates\": [\"%s\"]}\n" "$(grep -v CERTIFICATE /usr/local/share/ca-certificates/local-lab-ca.crt | tr -d "\n")" > /etc/chromium/policies/managed/local-lab-ca.json'
scp docs/kiosk/kiosk-browser root@node-1:/usr/local/bin/kiosk-browser
scp docs/kiosk/kiosk.service root@node-1:/etc/systemd/system/kiosk.service
ssh root@node-1 "chmod +x /usr/local/bin/kiosk-browser && systemctl daemon-reload && systemctl enable --now kiosk"
```
