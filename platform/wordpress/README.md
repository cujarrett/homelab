# Wordpress

A Wordpress is a self-contained WordPress site with its own MariaDB database.

## What it provisions

| Piece | What it does |
|---|---|
| Database | MariaDB with its own volume. Credentials come from the XR UID, so no secret lives in Git. |
| WordPress | Apache and PHP, with a volume for `wp-content` (uploads, themes, plugins). The first run seeds `wp-content` from the image. |
| Route | HTTPS on `host`. Login is rate limited. `xmlrpc.php` and direct PHP paths are blocked. |
| Network rules | WordPress reaches only its database, DNS, WordPress.org, its own host and the hosts in `consumes`. A call anywhere else is blocked and raises AppCalledBlockedHost. The database accepts only its own WordPress and backup pods. |
| Encryption | Traffic to the database is encrypted. The database refuses any caller without a workload identity. |
| Code editor | Off (`DISALLOW_FILE_EDIT`). Plugin and theme installs and updates still work from the admin UI. |
| Nightly backup | The database and `wp-content`, at 1am Central, into the site's own Garage bucket. The newest 3 backups stay, counting any you take by hand. Backup space grows with `storageSize` and `dbStorageSize`. Off when `dataRetention` is `delete`. |
| Plugin updates | A plugin auto-updates only once its release is 3 days old, so a hijacked release is usually pulled first. |

Your workspace owns the namespace through its `namespace.yaml`.

## Parameters

| Parameter | Required | Default | Description |
|---|---|---|---|
| `host` | yes | - | Hostname clients call. Must match `siteurl` and `home` in the database. Changing it needs a database search-replace. A new public name shows a 404 page until the platform team adds it to the tunnel. |
| `consumes` | no | `[]` | Outside hosts the site's plugins call over HTTPS, as a list of `host:` entries. |
| `size` | no | `sm` | Compute for WordPress and MariaDB. See the size tiers below. |
| `storageSize` | no | `10Gi` | `wp-content` volume size. Can be raised later, never lowered. |
| `dbStorageSize` | no | `5Gi` | Database volume size. Can be raised later, never lowered. |
| `slo.availability` | no | `99.9` | Percent of requests that must succeed over 28 days. Health checks count, so downtime with no visitors still shows. |
| `slo.latencyMs` | no | `1000` | 95% of requests must finish within this many milliseconds, over 28 days. One of `25`, `50`, `100`, `250`, `500`, `1000`, `2500`. |
| `dataRetention` | no | `retain` | `retain` keeps the data after the XR is deleted. `delete` wipes it. Fixed at create. |

### Size tiers

| Size | WP CPU request/limit | WP Memory request/limit | DB CPU request/limit | DB Memory request/limit |
|---|---|---|---|---|
| `sm` | 50m / 1000m | 640Mi / 640Mi | 50m / 500m | 288Mi / 288Mi |
| `md` | 100m / 1500m | 1280Mi / 1280Mi | 50m / 500m | 288Mi / 288Mi |
| `lg` | 150m / 2000m | 2Gi / 2Gi | 100m / 1000m | 1Gi / 1Gi |

At every size, the database's mesh proxy gets 192Mi of memory.

## Example instance

```yaml
apiVersion: platform.local.lab/v1alpha1
kind: Wordpress
metadata:
  name: foo
  namespace: foo
spec:
  parameters:
    host: foo.local.lab
    storageSize: "10Gi"
    dbStorageSize: "1Gi"
    size: sm
    dataRetention: retain
```

Instance files live in [`homelab-workspaces/`](https://github.com/cujarrett/homelab-workspaces).

## Back up a site

```bash
./scripts/wordpress/backup-wordpress.sh \
  --namespace mattjarrett-com \
  --instance  mattjarrett-com
```

- Output: `wordpress-backup.sql` and `wp-content.tar.gz` in `~/Desktop/wp-backups/<instance>/<date-time>`, unless `--backup-dir` is given.
- Version drift across sites: [status-wordpress.sh](../../scripts/wordpress/status-wordpress.sh).

### Get a nightly backup

One command lists a site's backups and downloads the newest:

```bash
./scripts/wordpress/download-backup.sh foo
```

- Output: `~/Desktop/wp-backups/foo/<date-time>`, ready for a restore.
- Older backup: add its name to the end, such as `2026-12-30-0100`.

Take one now, such as before an upgrade. Wait for it to finish before you upgrade, because WordPress can't move to another node while a backup runs.

```bash
kubectl create job -n foo --from=cronjob/foo-backup backup-$(date +%H%M)
```

A failed backup raises KubeJobFailed. Read its logs, then delete the Job to clear the alert.

These backups sit on the same drive as the sites. Download one now and then to keep a copy elsewhere.

### Why the backup is built this way

A site creates its own `WordpressBackup`, a small internal kind defined in [backup/](./backup/composition.yaml). Nobody writes one by hand. It keeps the backup apart from the site's own template.

It adds six resources per site. Each one has a job:

| Piece | Why it is there |
|---|---|
| Bucket and key | Each site's key opens only its own bucket. WordPress never holds the key, so a hacked site can't read or delete its backups. |
| CronJob | Saves plain files. Longhorn's built-in backups need less code, but only Longhorn can open them. |
| Three containers | One saves the database, one packs the files, one uploads. The files stream straight to Garage, so a large site can't fill the node's disk. |
| Network policy, Sidecar and ServiceEntry | The backup pod reaches its own database and Garage, and nothing else. |

## Restore a site

Before a restore:

- XR applied, both pods `Running` (`kubectl get pods -n <namespace>`).
- A backup folder on your Mac with `wordpress-backup.sql`, plus `wp-content/` or `wp-content.tar.gz`.

```bash
./scripts/wordpress/restore-wordpress.sh \
  --backup-dir  ~/Desktop/wp-backups/mattjarrett-com/<date-time> \
  --namespace   mattjarrett-com \
  --instance    mattjarrett-com \
  --old-url     https://mattjarrett.com \
  --new-url     https://mattjarrett.com
```

| Flag | Value |
|---|---|
| `--backup-dir` | The folder holding the SQL dump and `wp-content` |
| `--namespace` | Where the XR runs |
| `--instance` | The XR's `metadata.name`. The script finds the pods by it |
| `--old-url` | The domain baked into the dump |
| `--new-url` | The real public domain. Cloudflare Tunnel routes it to the cluster. Never the `.local.lab` hostname |

The script waits for both pods to be `Ready`. Then it imports the dump, rewrites `--old-url` to `--new-url`, and extracts `wp-content` with the right ownership.

What the restore carries over:

| Item | How it carries over |
|---|---|
| URL rewrite | Covers `wp_options` (siteurl, home), `wp_posts` content and GUIDs, and `wp_postmeta`. A custom table prefix needs the script's SQL edited |
| Credentials | Come from the dump, so the old admin login works |
| Media and plugins | Restored with the whole `wp-content` tree. Plugins and themes may need reactivating in wp-admin |

Then log in at `https://mattjarrett.com/wp-admin` with the original credentials.

```bash
curl -s https://mattjarrett.com | grep -i wordpress
```

## Upgrade MariaDB

One image line in [the Wordpress composition](./composition.yaml) sets MariaDB for every site. A major update restarts every site's database at once, for about a minute.

1. Check the new major is a Long Term Support release on [MariaDB's release list](https://mariadb.org/mariadb/all-releases/). Rolling releases lose support when the next one ships.
2. Back up every site, running the [backup script](#back-up-a-site) once per site.
3. Merge the Renovate PR. `MARIADB_AUTO_UPGRADE` upgrades the system tables on first start.
4. Confirm the version and that each site serves.
   ```bash
   kubectl exec -n mattjarrett-com mattjarrett-com-mariadb-0 -- mariadb --version
   curl -s -o /dev/null -w '%{http_code}\n' https://mattjarrett.com
   ```

Data files from a new major do not open on the old one. To go back, in order:

- Revert the image.
- Delete the site's `<instance>-mariadb-data` PVC, then its `<instance>-mariadb-0` pod. Crossplane creates an empty volume.
- [Run the restore script](#restore-a-site) with the backup from step 2.

## Gotchas

**Traefik keeps broken routers.** If Traefik loaded the HTTPRoute before its `Middleware` existed, it holds that router as errored. Traefik v3 does not re-check on Kubernetes changes. Once the XR shows `READY: True`, restart Traefik.

```bash
kubectl rollout restart daemonset/traefik -n kube-system
```

**A cluster wipe can leave the PV behind.** With `longhorn-retain`, the PV goes to `Released`. Rebind it before the restore, or the script fills a fresh empty volume.

1. Clear the PV's `claimRef`: `kubectl patch pv <pv-name> --type=json -p='[{"op":"remove","path":"/spec/claimRef"}]'`
2. Mark the PVC as Crossplane's: `kubectl annotate pvc <pvc-name> -n <namespace> crossplane.io/composition-resource-name=<resource-name>`. Use `wordpress-pvc` for `<instance>-wp-content` and `mariadb-pvc` for `<instance>-mariadb-data`.
3. Confirm the XR is `SYNCED: True` before running the restore script.
