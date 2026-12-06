---
description: Re-render the Homelab 2.0 rack drawings (front, side, back) from docs/homelab-2/rack.html. Use after changing the rack design, parts or kiosk labels, or when #135's pictures look stale.
---

[rack.html](../../docs/homelab-2/rack.html) is the one source for the rack pictures in homelab#135. It holds three SVG views. The URL hash picks which one renders first.

## Steps

1. Edit `docs/homelab-2/rack.html` for the change. Open it in a browser to check it.

2. Render all three views with headless Chrome. Each window height crops to one view.

```bash
cd docs/homelab-2
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
for v in front:789 side:1216 back:744; do
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --window-size=1400,${v#*:} --screenshot="$PWD/rack-${v%%:*}.png" "file://$PWD/rack.html#${v%%:*}" 2>/dev/null
done
```

3. Read each PNG and check that the view fills the frame with nothing cut off. If a view grew, raise its height above.

4. Bump the `&v=` cache key on the three image links in #135, so GitHub shows the new pictures:

```bash
body=$(mktemp)
gh issue view 135 -R cujarrett/homelab --json body -q .body > "$body"
# edit the &v= value on the three rack-*.png links
gh issue edit 135 -R cujarrett/homelab --body-file "$body"
```

The links only show the new pictures once the PNGs are merged to `main`.

5. Give the commit commands for `rack.html` and whichever PNGs changed.
