# Dashboard Colors

Green, yellow and red mean health, and nothing else uses them. That way a wall of dashboards reads from across the room.

## The rule

Health colors answer "is something wrong?". Every other panel answers "how much?" or "which one?" and gets cyan, blue, magenta or white.

| Case | Rule |
|---|---|
| Health ramp | Green, yellow, orange, red. Only on panels that say something is fine, degrading or broken. |
| Magnitude | Blue. For counts, rates, durations, bytes, money and uptime. |
| Identity | Cyan, blue, magenta and white. For telling things apart, such as sites, nodes or series. Four at most on one page. |
| Never green | A number that is never "bad". A green pod count trains the eye to ignore green. |

## The palette

The health family never overlaps the others.

| Family | Colors | Used for |
|---|---|---|
| Health | `green` → `yellow` → `orange` → `red` | Up/down, ready/not ready, saturation, error rate and capacity remaining. |
| Magnitude | `blue`, `continuous-blues` | Plain values. A gradient stays inside one color. |
| Identity | cyan `#38e1ff`, blue `#3d6bff`, magenta `#ff4fd8`, white `#f1f5fb` | Per-site, per-node or per-series colors. Gray `#5b6678` for "other" or "free". |
| Neutral | `text` | A value with no scale. A name, an ID, or a state that is neither good nor bad. |
| Commit type | `feat` blue `#3778f5`, `fix` pink `#e64887`, `docs` purple `#983dbc`, `perf` cyan `#1cb0c2`, any other type slate `#4a4f57` | Which kind of work a change was. Never a scale and never health. Every pair stays apart for colorblind readers, so stacked bars group other types as "other". |

Purple is out of the identity colors. Next to blue it reads as the same color, and colorblind readers see no difference at all.
These three and white are the only non-health colors that stay apart from each other and from green, yellow and red.
A fifth thing shares a color with its kind, such as three workers in cyan with a gap between them and a label on each.

Multi-series time series on `palette-classic` are exempt. That palette says "which series", not "how healthy". The exemption ends once a series color is set by hand. A hand-set `fixedColor` follows the rule, unless the series is a status (2xx/3xx/4xx/5xx, mTLS vs plaintext).

## What counts as health

Ask one question. Could this panel's color ever mean "go look at the cluster"?

Health, so the ramp applies:

| Kind | Examples |
|---|---|
| Ready counts | Certs ready, deployments available, nodes ready, ArgoCD synced. |
| Failure counts where only zero is good | Failed pods, out-of-sync apps, terminating namespaces, released PVs. |
| Saturation against a ceiling | CPU %, memory %, PVC usage, disk usage. |
| Rates with a budget | Error rate, 5xx rate, success rate, reconcile errors. |
| Capacity against a hard limit | Guest workspaces against the five fixed slots. |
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
| `stat` | `thresholds` mode with green/yellow/red steps | `color: { mode: fixed, fixedColor: blue }`, no thresholds |
| `bargauge`, `gauge` | `thresholds` mode with green/yellow/red steps | `continuous-blues`, or one fixed color |
| Table cell background | threshold steps on the field override | `continuous-blues` on the field override |
| `timeseries` | explicit `fixedColor` per status series | `palette-classic`, or an identity color per series |
| Kiosk tile | the number takes the health color | a white number, with the page's one accent color on the tile's bar |

Stat panels with `colorMode: background` color the whole tile, so they matter most. A solid green tile is the strongest "all fine" signal on the wall.

## The default that bites

A stat panel with no `color` block gets Grafana's default thresholds: base `green`, `red` at 80. A new count panel then shows a meaningless solid green tile, and turns red at 80.

Always set `color` on a magnitude panel. Delete the inherited `thresholds` block too, so the intent is clear in the JSON.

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

Look for two things: a magnitude panel with `green`, and a health panel that drifted to blue.
