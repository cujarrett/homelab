# Kiosk

Node 1 drives the rack's 7.84" touch display, at 1280×400. It plays Grafana's `kiosk` playlist, and each page fills the screen.

- **[kiosk.service](./kiosk.service):** runs `cage` on tty7 as the `kiosk` user. `cage` is a Wayland compositor that shows one app fullscreen.
- **[kiosk-browser](./kiosk-browser):** waits for Grafana, then opens Chromium on the playlist. If Grafana stops answering or Chromium exits, systemd starts it again.

The pages and the playlist live in Grafana's ConfigMaps. See [docs/cluster.md](../cluster.md).

## Power cut

While the UPS runs on battery, the display turns red and counts down to the shutdown. It also shows battery charge, power use and time until empty.

Once the shutdown starts, each VM gets a tile: waiting, stopping or off, and how long it took. Node 1 is last. A planned `shutdown-node` shows the same tiles.

- **Source:** [kiosk-browser](./kiosk-browser) reads the UPS on node 1 every 2 seconds. The page is a local file, so it stays up after Grafana stops.
- **Progress:** [shutdown-node](../../proxmox/shutdown-node) writes it to `/run/shutdown-progress`.
- **Playlist:** comes back within about 15 seconds of wall power returning.

## Critical alerts

A critical alert covers the page in red for 30 seconds. It shows what is wrong, how long it has been firing and how many others are critical. The playlist keeps running underneath.

- **New alert:** shows within 10 seconds of reaching Alertmanager.
- **Still firing:** shows again every 5 minutes.
- **Tap:** closes it early.
- **Silenced alerts and warnings:** stay off the display. Warnings count on the Health page.
- **Power cut:** has its own page, above.

[kiosk-browser](./kiosk-browser) asks Alertmanager through Grafana, so the display needs no login of its own.

## Touch

A tap anywhere shows Grafana's buttons over the top right of the page. A tap on the page hides them, and so does 20 seconds without a touch.

- **Back and next:** move through the playlist.
- **Time range:** changes the page on screen.
- **Stop playlist:** holds the page. The playlist starts again after five minutes without a touch.

A small Chromium extension does this, and shows the alerts. [kiosk-browser](./kiosk-browser) writes it on each start. It hides Grafana's top bar and finds the buttons by Grafana's own element names, so check the display after a Grafana upgrade.

## Change the URL

Edit [kiosk-browser](./kiosk-browser) and merge it to `main`. The kiosk downloads it each time it starts. Restart the service to apply it now.

```bash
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
scp docs/kiosk/kiosk.service root@node-1:/etc/systemd/system/kiosk.service
ssh root@node-1 "systemctl daemon-reload && systemctl enable --now kiosk"
```
