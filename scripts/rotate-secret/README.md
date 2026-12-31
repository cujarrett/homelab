# rotate-secret

One paste block per cluster credential. Run each from the homelab repo root. The script writes the new value and checks the cluster has it.

| Case | What happens |
|---|---|
| Input | Comes from a pipe, or a prompt with echo off. The value never reaches shell history or the process list |
| `/homelab/...` | Parameter Store. The script waits until every Secret built from it holds the new value |
| `platform/...` | Secrets Manager. Pods read it within 15 minutes, or at once when the block restarts them |
| Last argument, such as `cloudflare/deployment/cloudflared` | Restarts that workload after the write |
| GitHub Actions secrets and App keys | See [GitHub Tokens](../../docs/github-tokens.md) |
| Launchpad token | Has its own checked script, [GitHub Token Rotate](../github-token-rotate/) |

## Sign in first

Run this alone, before any block below. It asks for the **6-digit MFA code**. Wait until it prints your account.

```bash
export AWS_PROFILE=admin && kubectl config use-context prod-a && aws sts get-caller-identity
```

Stay in the same terminal for the rest.

## Pasted from a vendor page

1. Get the new value from the page named.
2. Run its line. Paste the value only when it asks `New value for <name>:`.
3. Wait for `ok`, and for the restart if the line has one.
4. Delete the old key, if the vendor still lists it.

| Credential | Regenerate at |
|---|---|
| cert-manager Cloudflare token | [Cloudflare API tokens](https://dash.cloudflare.com/profile/api-tokens), Roll |
| Cloudflare tunnel token | Cloudflare dashboard, Networking → Tunnels → the tunnel → Overview → Refresh token |
| Alertmanager Discord webhook | Discord channel settings, Integrations → Webhooks |
| Apollo operator keys | [Apollo org API keys](https://studio.apollographql.com/org/matt-jarretts-team-ms9dcawbqk44ps/api-keys), `homelab-test` and `homelab-prod`, Rotate. The old key works for one more day, so delete it once the operator restarts |
| Kargo Apollo graph key | [storefront-homelab graph API keys](https://studio.apollographql.com/graph/storefront-homelab/variant/prod/settings/graph/api-keys), Create new key named `kargo`, then delete the old one |
| Temporal Cloud keys | [Create API Key](https://cloud.temporal.io/settings/api-keys/create), with the settings in [Temporal Cloud keys](#temporal-cloud-keys) |
| github-exporter PAT | [GitHub fine-grained tokens](https://github.com/settings/personal-access-tokens) |
| Discogs token | [Discogs developer settings](https://www.discogs.com/settings/developers) |

```bash
scripts/rotate-secret/rotate-secret.sh /homelab/cert-manager/cloudflare-api-token
scripts/rotate-secret/rotate-secret.sh /homelab/cloudflare/tunnel-token-prod-a cloudflare/deployment/cloudflared
scripts/rotate-secret/rotate-secret.sh /homelab/monitoring/discord-webhook-url
scripts/rotate-secret/rotate-secret.sh /homelab/apollo-operator-test/apollo-api-key apollo-operator-test/deployment/apollo-operator
scripts/rotate-secret/rotate-secret.sh /homelab/apollo-operator-prod/apollo-api-key apollo-operator-prod/deployment/apollo-operator
scripts/rotate-secret/rotate-secret.sh /homelab/kargo/apollo-graph-key
scripts/rotate-secret/rotate-secret.sh /homelab/temporal-cloud/api-key temporal-namespace-controller/deployment/temporal-namespace-controller
scripts/rotate-secret/rotate-secret.sh /homelab/monitoring/temporal-cloud-metrics-api-key
scripts/rotate-secret/rotate-secret.sh platform/github-exporter/github-exporter-token github-exporter/deployment/github-exporter
scripts/rotate-secret/rotate-secret.sh platform/my-vinyl/discogs-credentials my-vinyl/deployment/my-vinyl-api
```

### Temporal Cloud keys

Choose **Service Account** on the form. A key made under My User carries all of your own permissions.

| Parameter | Service account | If the key expires |
|---|---|---|
| `/homelab/temporal-cloud/api-key` | `homelab-platform` | The platform can't create or change Temporal Cloud namespaces |
| `/homelab/monitoring/temporal-cloud-metrics-api-key` | The one with the Metrics Read-Only role | `TemporalCloudSpend` can't fire, and `TemporalCloudMetricsDown` fires after an hour |

- **Name:** the service account and the creation date, such as `homelab-platform-2026-12-30`.
- **Expiry:** the form starts at 30 days. Pick 90. Temporal emails a warning 10 days before.

Before deleting the old platform key, check that Temporal accepts the one in the cluster. It prints `200`.

```bash
kubectl get secret temporal-cloud-api-key -n temporal-namespace-controller -o jsonpath='{.data.api-key}' | base64 -d \
  | awk '{printf "header = \"Authorization: Bearer %s\"\n", $0}' \
  | curl -s -o /dev/null -w '%{http_code}\n' -K - https://saas-api.tmprl.cloud/cloud/namespaces
```

## Basic auth passwords

`htpasswd` prompts for the new password. The user stays `admin`.

```bash
htpasswd -nB admin | scripts/rotate-secret/rotate-secret.sh /homelab/longhorn-system/basic-auth-htpasswd
htpasswd -nB admin | scripts/rotate-secret/rotate-secret.sh /homelab/monitoring/prometheus-basic-auth-htpasswd
```

## Grafana admin password

Grafana keeps its own copy, so the second command sets it there too.

```bash
scripts/rotate-secret/rotate-secret.sh /homelab/monitoring/grafana-admin-password
kubectl get secret grafana-admin-secret -n monitoring -o jsonpath='{.data.admin-password}' | base64 -d \
  | kubectl exec -i -n monitoring deploy/monitoring-grafana -c grafana -- grafana cli admin reset-admin-password --password-from-stdin
```

## ArgoCD webhook secret

GitHub signs each push with this value, so both GitHub webhooks get the new one too.

```bash
SECRET=$(openssl rand -hex 32)
printf %s "$SECRET" | scripts/rotate-secret/rotate-secret.sh /homelab/argocd/webhook-github-secret
for hook in $(gh api repos/cujarrett/homelab-workspaces/hooks --jq '.[] | select(.config.url | contains("argocd-webhook")) | .id'); do
  jq -n --arg s "$SECRET" '{secret: $s}' | gh api -X PATCH "repos/cujarrett/homelab-workspaces/hooks/$hook/config" --input - >/dev/null
done
unset SECRET
kubectl rollout restart -n argocd deployment/argocd-server deployment/argocd-applicationset-controller
```

## Visitor salt

Every visitor hashes to a new ID afterwards, so returning visitors count as new once.

```bash
openssl rand -hex 32 | scripts/rotate-secret/rotate-secret.sh /homelab/monitoring/visitor-salt monitoring/daemonset/alloy
```

## Temporal Postgres password

Postgres keeps its own copy, so the second line changes it there. Open connections stay up until the restart.

```bash
PW=$(openssl rand -hex 24)
printf "ALTER USER temporal PASSWORD '%s';" "$PW" | kubectl exec -i -n temporal temporal-postgres-0 -- psql -q -U temporal -d postgres
printf %s "$PW" | scripts/rotate-secret/rotate-secret.sh /homelab/temporal/postgres-password && unset PW
kubectl rollout restart deployment -n temporal
```

## AWS access keys

Each block makes a new key, writes it, then deletes the old one. IAM allows two keys per user. A leftover second key makes `create-access-key` fail.

```bash
OLD=$(aws iam list-access-keys --user-name crossplane-user --query 'AccessKeyMetadata[].AccessKeyId' --output text)
aws iam create-access-key --user-name crossplane-user --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
  | awk '{printf "[default]\naws_access_key_id = %s\naws_secret_access_key = %s\n", $1, $2}' \
  | scripts/rotate-secret/rotate-secret.sh /homelab/crossplane-system/aws-credentials \
  && aws iam delete-access-key --user-name crossplane-user --access-key-id "$OLD"
```

```bash
OLD=$(aws iam list-access-keys --user-name aws-orphan-scanner --query 'AccessKeyMetadata[].AccessKeyId' --output text)
aws iam create-access-key --user-name aws-orphan-scanner --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
  | awk '{printf "[default]\naws_access_key_id = %s\naws_secret_access_key = %s\n", $1, $2}' \
  | scripts/rotate-secret/rotate-secret.sh /homelab/crossplane-system/aws-orphan-scanner-credentials \
  && aws iam delete-access-key --user-name aws-orphan-scanner --access-key-id "$OLD"
```

`aws-cost-exporter` reads its key file once at startup, so the restart picks up the new key.

```bash
OLD=$(aws iam list-access-keys --user-name aws-cost-exporter --query 'AccessKeyMetadata[].AccessKeyId' --output text)
aws iam create-access-key --user-name aws-cost-exporter --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
  | awk '{printf "[default]\naws_access_key_id = %s\naws_secret_access_key = %s\n", $1, $2}' \
  | scripts/rotate-secret/rotate-secret.sh platform/aws-cost-exporter/aws-cost-exporter-credentials aws-cost-exporter/deployment/aws-cost-exporter \
  && aws iam delete-access-key --user-name aws-cost-exporter --access-key-id "$OLD"
```

`eso-reader` is the key External Secrets signs in with, so it goes straight into its Secret. A forced sync of one ExternalSecret proves the new key works before the old one is deleted.

```bash
OLD=$(aws iam list-access-keys --user-name eso-reader --query 'AccessKeyMetadata[].AccessKeyId' --output text)
aws iam create-access-key --user-name eso-reader --query 'AccessKey.[AccessKeyId,SecretAccessKey]' --output text \
  | { read -r id key; kubectl create secret generic aws-eso-creds -n external-secrets \
      --from-file=access-key-id=<(printf %s "$id") --from-file=secret-access-key=<(printf %s "$key") \
      --dry-run=client -o yaml | kubectl apply -f -; } \
  && sleep 15 \
  && kubectl annotate externalsecret alertmanager-discord -n monitoring force-sync=$(date +%s) --overwrite \
  && sleep 10 && kubectl wait --for=condition=Ready externalsecret/alertmanager-discord -n monitoring --timeout=30s \
  && aws iam delete-access-key --user-name eso-reader --access-key-id "$OLD"
```

## Entra client secret

The client and tenant IDs come from the current value. `credential reset` revokes the old secret at once.

```bash
CUR=$(aws ssm get-parameter --region us-east-1 --name /homelab/crossplane-system/azuread-credentials --with-decryption --query Parameter.Value --output text)
APP=$(jq -r .clientId <<<"$CUR"); TENANT=$(jq -r .tenantId <<<"$CUR"); unset CUR
az ad app credential reset --id "$APP" --display-name crossplane --years 1 --query password -o tsv \
  | jq -Rc --arg c "$APP" --arg t "$TENANT" '{clientId: $c, clientSecret: ., tenantId: $t}' \
  | scripts/rotate-secret/rotate-secret.sh /homelab/crossplane-system/azuread-credentials
```

## Temporal UI client secret

`--append` keeps the old secret working until the UI restarts. Once you can sign in, delete the old one in the Entra admin center, under `platform-temporal` → Certificates & secrets.

```bash
az ad app credential reset --id aaa9a694-3d1e-40d7-9f9e-8db46c54fbdd --append --display-name temporal-ui --years 1 --query password -o tsv \
  | scripts/rotate-secret/rotate-secret.sh /homelab/temporal/ui-client-secret temporal/deployment/temporal-web
```
