# Sql

A Sql is a Postgres database with its own lifecycle. An `Api` binds to it with `sqlRef.name` and gets its connection details as a [servicebinding.io](https://servicebinding.io) Secret.

## Backends

- **`private-cloud`:** Postgres in the cluster, run by [CloudNativePG](https://cloudnative-pg.io/) on a persistent volume. Only an `Api` that names it in `sqlRef` can connect. The Sql name can be 41 characters at most.
- **`public-cloud`:** AWS RDS Postgres with AWS sign-in. The binding holds no password.

The app uses the same code for both. It reads the same keys and opens a plain Postgres connection. On `public-cloud`, a sidecar in the pod handles sign-in and encryption.

> **`public-cloud` is switched off for everyone.** It bills by the hour and nothing here needs it. [Turning it on](#turn-public-cloud-on) takes a commit.

## Binding secret

The Secret lands in the Sql's namespace and mounts at `/bindings/sql/`.

- **`private-cloud` name:** `{sql-name}`.
- **`public-cloud` name:** one per consumer, `{consumer}-sql`, such as `foo-api-sql`. Each Api can read only its own.

| Key | Value | Backend |
|---|---|---|
| `type` | `postgresql` | all |
| `provider` | `in-cluster` or `aws` | all |
| `host` | Database hostname on `private-cloud`. `127.0.0.1` on `public-cloud`, where the sidecar listens | all |
| `port` | `5432` | all |
| `database` | The Sql name as-is (`private-cloud`), or with dashes turned to underscores (`public-cloud`) | all |
| `username` | `app` | all |
| `password` | Database password | `private-cloud` only |
| `role-arn` | IAM role ARN, for the sidecar | `public-cloud` only |
| `endpoint` | The real database address, for the sidecar | `public-cloud` only |
| `certificates` | Amazon's root certificate, for the sidecar | `public-cloud` only |

`public-cloud` sign-in works like this.

1. The app connects to `127.0.0.1:5432` with no password.
2. The [`workload-identity-sidecar`](https://github.com/cujarrett/workload-identity-sidecar#postgres) connects to RDS and checks its certificate.
3. The sidecar trades the pod's identity for short-lived AWS credentials, and signs in with a 15-minute token.

AWS has no sign-in proxy that runs outside its own network, so the sidecar includes one. Without it, each app would need its own AWS code.

RDS also needs an admin password. The platform keeps it in its own Secret. A one-time Job uses it to create the `app` user, which can only sign in with a token.

## Network

The database has a public address, because this cluster is outside AWS. Four checks guard it.

- **Firewall:** the `platform-sql` security group admits one address, the homelab's. It admits nobody while unused.
- **Encryption:** RDS refuses a connection without TLS.
- **Sign-in:** the `app` user has no password. Each Api's AWS role opens its own database only.
- **Mesh:** only an Api that names the Sql in `sqlRef` can reach its address.

A private link, such as a VPN, would replace the public address. Nothing in the app or its binding would change.

## Turn public-cloud on

Test it end to end. This takes about 20 minutes and a few cents.

1. In [public-cloud-sql.yaml](../../cluster/kyverno/public-cloud-sql.yaml), set `allowedNamespaces` to `['platform-e2e']`. Commit, push and wait for ArgoCD.
2. From the home network, run `export AWS_PROFILE=admin`, then `just test-e2e-sql-cloud` in `platform/`. It opens the firewall, wakes the RDS provider, tests, deletes everything and closes both again.
3. Set `allowedNamespaces` back to `[]`. Commit and push.

If you forget a step, [a time limit](../../cluster/kyverno/public-cloud-time-limit.yaml) deletes any public-cloud Sql after 2 hours. It needs the RDS provider awake.

A real workload needs that time limit lifted, a firewall that follows the homelab's address, and `replicas: 1` for the RDS provider.

## Parameters

| Parameter | Required | Default | Description |
|---|---|---|---|
| `backend` | no | `private-cloud` | `private-cloud` for in-cluster Postgres. `public-cloud` for AWS RDS Postgres. Fixed at create. |
| `size` | no | `sm` | RDS instance size, `public-cloud` only. `xs`: `db.t4g.micro`. `sm`: `db.t4g.small`. `md`: `db.t4g.medium`. `lg`: `db.t4g.large`. |
| `dataRetention` | no | `retain` | What happens to the data when the XR is deleted. `retain` keeps the volume on `private-cloud`, and takes a final RDS snapshot on `public-cloud`. A new Sql with the same name starts empty until a person restores the data. `delete` wipes the data. Fixed at create. |
| `storageSize` | yes | - | `1Gi` to `100Gi`, such as `1Gi`. `public-cloud` needs at least `20Gi`. You can raise it later but never lower it. |
| `consumerServiceAccounts` | `public-cloud` | - | Api names that bind this database. Each must match an Api `metadata.name` in the same namespace. Each gets its own IAM role and binding secret. |

## Example

```yaml
apiVersion: platform.local.lab/v1alpha1
kind: Sql
metadata:
  name: foo-db
  namespace: foo
spec:
  parameters:
    backend: private-cloud   # in-cluster Postgres - no AWS resources provisioned
    storageSize: 1Gi
```

```yaml
apiVersion: platform.local.lab/v1alpha1
kind: Sql
metadata:
  name: foo-db
  namespace: foo
spec:
  parameters:
    backend: public-cloud   # provisions AWS RDS Postgres
    size: sm   # xs=db.t4g.micro | sm=db.t4g.small | md=db.t4g.medium | lg=db.t4g.large
    storageSize: 20Gi
    consumerServiceAccounts:
      - foo-api   # each entry gets its own IAM role and binding secret
```

Then reference it from an `Api`.

```yaml
spec:
  parameters:
    sqlRef:
      name: foo-db
      backend: public-cloud   # only for a public-cloud Sql
```

Instance files live in [`homelab-workspaces/`](https://github.com/cujarrett/homelab-workspaces).

## Public-cloud provisioning

The database and the consumer roles come up first. Each binding secret follows once the setup Job has made the `app` user.

| Topic | Detail |
|---|---|
| Roles | One per consumer. Each trusts only `spiffe://homelab.local/ns/{namespace}/sa/{consumer}`. |
| Sharing | Many Apis can share one database. Each lists itself in `consumerServiceAccounts`. |
| Permission | Only `rds-db:connect` as the `app` user. |

```json
"Action": "rds-db:connect",
"Resource": "arn:aws:rds-db:{region}:{account}:dbuser:{database id}/app"
```

See [Platform Workload Identity](../docs/workload-identity.md) for the full identity design.

## Kept data

With `dataRetention: retain`, deleting the XR leaves the data behind. `LeftoverData` lists it in Discord every day until someone restores or deletes it.

### private-cloud

The volume stays as a `Released` PersistentVolume. To restore it, attach it before you create the new Sql:

```bash
NS=foo DB=foo-db SIZE=1Gi
kubectl get pv | grep "$NS/$DB-postgres-1"
PV=<volume name from the first column>

# Free the volume from its old claim
kubectl patch pv $PV --type=json -p '[{"op":"remove","path":"/spec/claimRef"}]'

# The labels and annotations tell CloudNativePG to use this volume as it is
kubectl apply -f - <<EOF
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: $DB-postgres-1
  namespace: $NS
  labels: {cnpg.io/cluster: $DB-postgres, cnpg.io/instanceName: $DB-postgres-1, cnpg.io/pvcRole: PG_DATA}
  annotations: {cnpg.io/nodeSerial: "1", cnpg.io/pvcStatus: ready}
spec:
  accessModes: [ReadWriteOnce]
  storageClassName: longhorn-retain
  volumeName: $PV
  resources: {requests: {storage: $SIZE}}
EOF
```

Then create the Sql again with the same name, size and `dataRetention: retain`. The rows are back once it is Ready, with a new password in the binding Secret.

To delete it instead, remove both objects. Deleting only the PersistentVolume leaves the files on disk.

```bash
kubectl delete pv $PV
kubectl delete volumes.longhorn.io $PV -n longhorn-system
```

### public-cloud

The final snapshot is named `platform-{namespace}-{name}-{first 8 characters of the XR uid}`. A restore makes a database that Crossplane does not manage. The tag keeps it in the daily alert, so nobody forgets it.

```bash
SNAP=<snapshot name>
aws rds restore-db-instance-from-db-snapshot --db-snapshot-identifier $SNAP \
  --db-instance-identifier $SNAP-restored --db-instance-class db.t4g.micro \
  --no-publicly-accessible --tags Key=crossplane-kind,Value=restored

# To delete the snapshot instead
aws rds delete-db-snapshot --db-snapshot-identifier $SNAP
```

## Operations

```bash
# XR status - SYNCED=composition ran, READY=all children healthy
kubectl get sqls foo-db -n foo

# Detailed conditions - shows exactly WHY something is not ready
kubectl get sql foo-db -n foo -o jsonpath='{.status.conditions}' | python3 -m json.tool

# Binding secrets - one per consumer, named {consumer}-sql
kubectl get secret foo-api-sql -n foo \
  -o go-template='{{range $k,$v := .data}}{{$k}}: {{$v | base64decode}}{{"\n"}}{{end}}'

# Connect to in-cluster Postgres directly (database name = Sql name)
kubectl exec -it -n foo foo-db-postgres-1 -c postgres -- psql -d foo-db

# RDS instance status (public-cloud backend)
aws rds describe-db-instances --query "DBInstances[?DBName=='foo_db'].[DBInstanceIdentifier,DBInstanceStatus]"
```
