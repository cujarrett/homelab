# Dashboard Colors

Lime, amber and red mean health. Attack panels also use red. They are this palette's green, yellow and red. That way a wall of dashboards reads from across the room.

## The rule

Health colors answer "is something wrong?". Every other panel answers "how much?" or "which one?" and gets cyan, blue, magenta or paper white.

Lime is for a pass or fail, such as up, ready or in sync. A healthy bar wears its metric's own color, then turns amber and red.

| Case | Rule |
|---|---|
| Pass or fail | Lime, amber, red. Only on panels that say something is fine, degrading or broken. |
| Usage against a limit | CPU cyan, memory blue, pods magenta, disk paper white. Amber and red near the limit. Any other usage bar starts blue. |
| Magnitude | A paper white number, or blue bars and lines. For counts, rates, durations, bytes, money and uptime. |
| Identity | Cyan, blue, magenta and paper white. For telling things apart, such as sites, nodes or series. Four at most on one page. |
| Attacks | Red, because an attack is bad news even when it is refused. |
| Never lime | A number that is never "bad". A lime pod count trains the eye to ignore lime. |

## The palette

Loud, flat color on near black, to match [mattjarrett.dev](https://mattjarrett.dev) and [Launchpad](https://launchpad.mattjarrett.dev). The health family never overlaps the others.

Every dashboard and kiosk page uses these exact values.

| Family | Colors | Used for |
|---|---|---|
| Health | lime `#8fff00` → amber `#ffb300` → red `#ff3b4a` | Up/down, ready/not ready, saturation, error rate and capacity remaining. |
| Magnitude | paper white `#f2f2ec` numbers, blue `#4a82ff` bars and lines | Plain values. A gradient stays inside one color. |
| Identity | cyan `#19e0e6`, blue `#4a82ff`, magenta `#ff2ec4`, paper white `#f2f2ec` | Per-site, per-node or per-series colors. Gray `#5b6678` for "other" or "free". |
| No reading | gray `#5b6678` | A health check with no data. Never lime, so a broken check can't look healthy. |
| Neutral | paper white `#f2f2ec`, `text` | A value with no scale. A name, an ID, or a state that is neither good nor bad. |
| Kiosk surfaces | card `#1b2330`, unlit segment `#2a3446`, label `#8a97ab` | The tiles, the empty part of a bar and the small text above a number. |
| Commit type | `feat` blue `#3778f5`, `fix` pink `#e64887`, `docs` purple `#983dbc`, `perf` cyan `#1cb0c2`, any other type slate `#4a4f57` | Which kind of work a change was. Never a scale and never health. Every pair stays apart for colorblind readers, so stacked bars group other types as "other". |

Purple is out of the identity colors. Next to blue it reads as the same color, and colorblind readers see no difference at all.
These three and white are the only non-health colors that stay apart from each other and from lime, amber and red.
A fifth thing shares a color with its kind, such as three workers in cyan with a gap between them and a label on each.
One exception: the Homelab machine and cluster charts may use any color.

- **Machine strips:** CPU is violet and memory is blue. Brighter means busier, and red means 90% or more.
- **CPU temperature:** orange `#ff7a00`.
- **Cluster lines:** fleet-hub is blue and prod-a is magenta, with a red limit line at 90%.

Avoid `palette-classic`, because it hands out greens, yellows and reds. Show a top-N list as a table with one row and one small trend line each, because many lines on one chart can't be told apart. A status series (2xx/3xx/4xx/5xx) can use lime, amber and red.

## Website

[mattjarrett.dev](https://mattjarrett.dev) uses loud, flat colors. No pastels.
The health rule above is for dashboards. The site can use any bold color, including green, yellow, orange and red.

| Color | Hex |
|---|---|
| Lime | `#c8ff2e` |
| Cyan | `#19e0e6` |
| Blue | `#4a82ff` |
| Violet | `#7b2fff` |
| Magenta | `#ff2ec4` |
| Red | `#ff3b4a` |
| Orange | `#ff9d0a` |
| Yellow | `#ffd500` |

- **Backgrounds:** near black `#0c0d0f` panels on a `#262c36` page.
- **Posts:** each has its own title color and second chart color, set in `posts.ts`.
- **Live cluster charts:** the home page section is a small dashboard, so green `#1fdb5c`, yellow `#ffd500` and red `#ff3b4a` mean health there.

## What counts as health

Ask one question. Could this panel's color ever mean "go look at the cluster"?

Health, so the ramp applies:

| Kind | Examples |
|---|---|
| Ready counts | Certs ready, deployments available, nodes ready, ArgoCD synced. |
| Failure counts where only zero is good | Failed pods, out-of-sync apps, terminating namespaces, released PVs. |
| Usage against a ceiling | CPU %, memory %, PVC usage, disk usage. The healthy step takes the metric's own color. |
| Rates with a budget | Error rate, 5xx rate, success rate, reconcile errors. |
| Capacity against a hard limit | Guest workspaces against the limit of ten. |
| Latency against a target | p99 over a threshold. |

Not health, so blue or an identity color applies:

| Kind | Examples |
|---|---|
| Totals | Pod count, ArgoCD app count, PVC count, guest resource count. |
| Throughput with no budget | Requests per hour, reconciles/s, runs per hour. |
| Durations that only grow | Node uptime, time since last outage, pod age. |
| Physical readings | Watts, rainfall, cost. |
| Neutral state | Pump idle vs running. |
| Rankings | Longest-lived anything. |

## Picking a color

The panel type sets the mechanism. The rule above sets the family.

| Panel | Health | Magnitude |
|---|---|---|
| `stat` | `colorMode: value`, `thresholds` mode with lime/amber/red steps | `colorMode: value`, `color: { mode: fixed, fixedColor: '#f2f2ec' }`, no thresholds |
| `bargauge`, table `gauge` cell | segments (`lcd`), `thresholds` mode with metric color/amber/red steps | segments (`lcd`), one fixed color |
| Table state cell | `color-text` with threshold steps or mappings on the field override | plain text |
| `timeseries`, one series | `thresholds` mode with `gradientMode: scheme` | one fixed color |
| `state-timeline` | `#2a3446` or dim lime `#8fff0059` when healthy, so failures stand out | an identity color |
| `timeseries`, a few named series | identity color per series, with dashed amber and red limit lines. No colored background zones | an identity color per series |
| Kiosk tile | the number takes the health color | a white number, with the page's one accent color on the tile's bar |

A tile stays dark and only its number takes a color, the same as the kiosk's Health page. One red number then stands out in a row of lime ones.

The top row of the Homelab dashboard fills the whole tile instead. Each tile is one area, such as Pods. Lime reads OK, red names the failing check, and gray means no reading.

## The default that bites

A stat panel with no `color` block gets Grafana's default thresholds: base `green`, `red` at 80. A new count panel then shows a meaningless green number, and turns red at 80.

Always set `color` on a magnitude panel. Delete the inherited `thresholds` block too, so the intent is clear in the JSON.

## Tables

A table never gets its own scroll bar, because it catches the page scroll. Pick one:

- **Short list:** a `limit` transformation, with the panel tall enough for every row.
- **Long list:** `enablePagination: true` in the table options, which shows pages.

## Auditing

This prints every panel's color config across all dashboards.

```bash
cd cluster/monitoring
python3 - <<'EOF'
import glob, json, yaml
for f in sorted(glob.glob('grafana-dashboard-*.yaml')):
    dash = json.loads(list(yaml.safe_load(open(f))['data'].values())[0])
    print('##', f)
    def walk(panels):
        for p in panels:
            if p.get('type') == 'row':
                walk(p.get('panels', [])); continue
            d = p.get('fieldConfig', {}).get('defaults', {})
            steps = [f"{s.get('value')}:{s.get('color')}" for s in d.get('thresholds', {}).get('steps', [])]
            print(f"  [{p.get('type')}] {p.get('title')!r} mode={d.get('color', {}).get('mode')} {steps}")
    walk(dash.get('panels', []))
EOF
```

Look for two things: a magnitude panel in lime or `green`, and a health panel that drifted to blue.
