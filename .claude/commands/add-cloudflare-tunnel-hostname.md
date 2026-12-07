---
description: Add a new public hostname to the Cloudflare tunnel
---

# Add a Cloudflare tunnel hostname

A new hostname needs a DNS record and a tunnel ingress entry.
- No DNS record: `NXDOMAIN`.
- No ingress entry: the name resolves, then the tunnel's catch-all returns 404.

Every hostname routes to `https://traefik.kube-system.svc.cluster.local:443` with `originServerName` set to the hostname. The Gateway serves a cert for any `*.mattjarrett.dev` name. A new zone needs its name in [cluster/traefik/certificates.yaml](../../cluster/traefik/certificates.yaml) first, or the tunnel returns 502.

## Inputs

Ask the user for the hostname. Read the token from `local-only/cloudflare.txt` and never echo it.

The token needs Account → **Cloudflare Tunnel** → Edit and Zone → **DNS** → Edit. A token without the DNS scope sees zero zones:

```bash
CF_TOKEN=$(tr -d ' \n\r' < local-only/cloudflare.txt)
curl -s "https://api.cloudflare.com/client/v4/zones?name=<zone>" -H "Authorization: Bearer $CF_TOKEN" | jq '.result | length'
```

Zero means the user adds the DNS record in the dashboard (step 2).

## 1. Tunnel ingress entry

Get the IDs. `tunnel-token` is double-base64 JSON with `a` (account) and `t` (tunnel).

```bash
CREDS=$(kubectl get secret cloudflare-tunnel-token -n cloudflare -o jsonpath='{.data.tunnel-token}' | base64 -d | base64 -d)
ACCOUNT_ID=$(echo "$CREDS" | jq -r .a)
TUNNEL_ID=$(echo "$CREDS" | jq -r .t)
```

The API replaces the whole config. Fetch it, insert, and PUT it all back, so existing entries keep their `originRequest`.

```bash
curl -s "https://api.cloudflare.com/client/v4/accounts/${ACCOUNT_ID}/cfd_tunnel/${TUNNEL_ID}/configurations" \
  -H "Authorization: Bearer $CF_TOKEN" > /tmp/cf-config.json

python3 - <<'PY'
import json
d = json.load(open('/tmp/cf-config.json'))
cfg = d['result']['config']
ing = cfg['ingress']
assert ing[-1].get('service') == 'http_status:404', "catch-all not last - aborting"
new = {"hostname": "<new-hostname>", "service": "https://traefik.kube-system.svc.cluster.local:443",
       "originRequest": {"noTLSVerify": False, "originServerName": "<new-hostname>"}}
cfg['ingress'] = ing[:-1] + [new] + [ing[-1]]
json.dump({"config": cfg}, open('/tmp/cf-put.json', 'w'))
print(f"{len(ing)} -> {len(cfg['ingress'])} entries")
PY

curl -s -X PUT "https://api.cloudflare.com/client/v4/accounts/${ACCOUNT_ID}/cfd_tunnel/${TUNNEL_ID}/configurations" \
  -H "Authorization: Bearer $CF_TOKEN" -H "Content-Type: application/json" \
  --data @/tmp/cf-put.json | jq .success
```

Then confirm no existing hostname was dropped, and that the live sites still serve.

## 2. DNS record

A proxied `CNAME` from the subdomain to `<TUNNEL_ID>.cfargotunnel.com`.

```bash
ZONE_ID=$(curl -s "https://api.cloudflare.com/client/v4/zones?name=<zone>" \
  -H "Authorization: Bearer $CF_TOKEN" | jq -r '.result[0].id')

curl -s -X POST "https://api.cloudflare.com/client/v4/zones/${ZONE_ID}/dns_records" \
  -H "Authorization: Bearer $CF_TOKEN" -H "Content-Type: application/json" \
  -d "{\"type\":\"CNAME\",\"name\":\"<subdomain>\",\"content\":\"${TUNNEL_ID}.cfargotunnel.com\",\"proxied\":true}" \
  | jq '.success, .errors'
```

Without the DNS scope, the user adds it under **DNS → Add record**.

## 3. Cached NXDOMAIN

A lookup made before the record existed stays cached. If `dig +short <hostname> @1.1.1.1` answers but the local resolver does not, wait for the cache to expire.

## 4. Verify

Use a browser user-agent. Spa nginx returns 403 to any `curl/` user-agent.

```bash
UA="Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/126.0 Safari/537.36"
curl -s -o /dev/null -w "%{http_code}\n" -A "$UA" https://<hostname>/
```

Then add the hostname to [Cluster → Public](../../docs/cluster.md#public).

If its namespace is new to that list, add it to `homelab:public_namespace:info` in [prometheusrule-security.yaml](../../cluster/monitoring/prometheusrule-security.yaml). The public CVE alerts only watch those namespaces.
