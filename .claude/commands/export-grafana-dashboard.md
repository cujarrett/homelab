---
description: Sync a Grafana dashboard saved in the UI back to its ConfigMap in the repo. Pass the full dashboard URL as the argument.
argument: '<grafana-dashboard-url>'
---

Sync the Grafana dashboard at `$ARGUMENTS` to its ConfigMap in the repo.

Fetch from the Grafana API. It returns the `panels` format that provisioning needs. The UI Export button gives the `elements` format, which fails provisioning.

## 1. Write the ConfigMap

The UID is the segment after `/d/` in `https://grafana.local.lab/d/<uid>/<slug>`.

```bash
python3 - << 'EOF'
import subprocess, json, sys, re

uid = "<uid>"

out = subprocess.run(["curl", "-sk", f"https://grafana.local.lab/api/dashboards/uid/{uid}"],
                     capture_output=True, text=True, check=True).stdout
dash = json.loads(out)["dashboard"]
dash.pop("id", None)
dash.pop("version", None)

cm_file = subprocess.run(["grep", "-rl", f'"uid": "{uid}"', "cluster/monitoring/"],
                         capture_output=True, text=True).stdout.strip()
if not cm_file:
    sys.exit(f"ERROR: No ConfigMap found for uid={uid}")

content = open(cm_file).read()
match = re.search(r'^(.*\.json: \|-?\n)', content, re.MULTILINE)
if not match:
    sys.exit("ERROR: Could not find the JSON block marker in ConfigMap")

indented = "\n".join("    " + line for line in json.dumps(dash, indent=2).splitlines())
open(cm_file, "w").write(content[:match.end()] + indented + "\n")
print(f"Updated {cm_file}")
EOF
```

## 2. Apply and check

```bash
k apply -f cluster/monitoring/<dashboard-configmap>.yaml
```

Grafana reloads it with no restart. Open the dashboard and confirm it loads.

## 3. Check the rules

Check the dashboard against [Cluster → Grafana Dashboards](../../docs/cluster.md#grafana-dashboards). A panel edited in the UI comes back with Grafana's default green and red thresholds, so check its colors.

Find out whether the dashboard is on the kiosk playlist. If it is, the kiosk rules apply too.

```bash
curl -sk https://grafana.local.lab/api/playlists/adc6g24/items | grep -c '<uid>'
```
