# Kiosk

[kiosk.sh](./kiosk.sh) runs fullscreen Chromium on `ctrl-1`'s 1U display, showing the Grafana playlist.

## Display

GeeekPi 6.91" 1U rack-mount LCD in the DeskPi RackMate, driven from `ctrl-1` over micro-HDMI at its native 1424×280.

Check the touch state. It lists only root hubs while the touch lead is unplugged.

```bash
ssh pi@192.168.10.100 "lsusb && DISPLAY=:0 xinput list"
```

## Change the URL

Edit [kiosk.sh](./kiosk.sh), copy it to `ctrl-1`, then restart the tty1 session. Autologin runs `startx`, then the new script.

```bash
scp docs/kiosk/kiosk.sh pi@192.168.10.100:~/kiosk.sh
ssh pi@192.168.10.100 "sudo systemctl restart getty@tty1.service"
```

Do not `pkill chromium`. The loop relaunches it with the old URL.

## Check the display remotely

```bash
ssh pi@192.168.10.100 "DISPLAY=:0 scrot /tmp/kiosk.png" && scp pi@192.168.10.100:/tmp/kiosk.png /tmp/kiosk.png && open /tmp/kiosk.png
ssh pi@192.168.10.100 "journalctl -u getty@tty1 -n 30 --no-pager"
```

## Set up a rebuilt ctrl-1

Copy the script from the repo root on your machine.

```bash
scp docs/kiosk/kiosk.sh pi@192.168.10.100:~/kiosk.sh
ssh pi@192.168.10.100 "chmod +x ~/kiosk.sh"
```

Run the rest on `ctrl-1`. The Xorg file forces the HDMI DRM device and sets the real panel size. The EDID reports 432x243mm, and Chromium gets the viewport wrong with it.

```bash
sudo apt install -y --no-install-recommends xserver-xorg x11-xserver-utils xinit chromium unclutter
echo '192.168.10.100  grafana.local.lab' | sudo tee -a /etc/hosts
sudo sed -i '/^::1 localhost/a 192.168.10.100  grafana.local.lab' /etc/cloud/templates/hosts.debian.tmpl

sudo mkdir -p /etc/X11/xorg.conf.d
sudo tee /etc/X11/xorg.conf.d/99-pi5.conf > /dev/null << EOF
Section "Device"
    Identifier "Modesetting"
    Driver "modesetting"
    Option "kmsdev" "/dev/dri/card1"
EndSection

Section "Monitor"
    Identifier "HDMI-1"
    DisplaySize 172 34
EndSection
EOF

echo '~/kiosk.sh' > ~/.xinitrc
echo '[[ -z $DISPLAY && $(tty) == /dev/tty1 ]] && startx -- -nocursor' >> ~/.bash_profile

sudo mkdir -p /etc/systemd/system/getty@tty1.service.d
sudo tee /etc/systemd/system/getty@tty1.service.d/autologin.conf > /dev/null << 'EOF'
[Service]
ExecStart=
ExecStart=-/sbin/agetty --autologin pi --noclear %I $TERM
EOF
sudo systemctl daemon-reload && sudo systemctl restart getty@tty1
```
