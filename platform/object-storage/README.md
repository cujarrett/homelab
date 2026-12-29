# ObjectStorage

An object store for files. It lives on its own, apart from any one Api. Bind it to an `Api` with `objectStorageRefs`.

## What it provisions

- `public-cloud`: an **AWS S3 bucket** named `platform-{namespace}-{name}`.
- `private-cloud`: an **in-cluster bucket** with the same name, capped at `storageSize`. It speaks the S3 API, so app code is the same.

ObjectStorage owns only the bucket. The referencing `Api` creates its own access and binding when it declares the ref.

## Parameters

| Parameter | Required | Default | Description |
|---|---|---|---|
| `backend` | no | `public-cloud` | `public-cloud`=AWS S3, `private-cloud`=in-cluster. Fixed at create. |
| `storageSize` | on `private-cloud` | - | Most the bucket can hold, `1Gi` to `100Gi`. Writes past it are refused. |
| `dataRetention` | no | `retain` | What happens to the bucket when the XR is deleted. `retain` keeps the bucket and its files. `delete` erases both for good. On `private-cloud`, `delete` waits until the bucket is empty. |

A new ObjectStorage with the same name as a kept bucket:

- `public-cloud`: reconnects to it.
- `private-cloud`: stays not Ready until a person deletes or renames the kept bucket.

## Binding secret

The referencing `Api` writes the Secret, named `{api-name}-{ref-name}`, in the Api's namespace. It mounts at `/bindings/object-storage-{ref-name}/`.

| Key | Value |
|---|---|
| `type` | `s3` |
| `provider` | `aws` or `in-cluster` |
| `bucket` | Bucket name (`platform-{namespace}-{ref-name}`) |
| `region` | `us-east-1` |
| `role-arn` | `public-cloud` only. IAM role ARN (scoped to this bucket, created by Api) |

The app reads `AWS_PROFILE_OBJECT_STORAGE_<REF>` and uses the standard AWS SDK. Full design: [Platform Workload Identity](../docs/workload-identity.md).

- **Reach:** this bucket only.
- **Actions:** get, put, delete and list.

## Example

```yaml
apiVersion: platform.local.lab/v1alpha1
kind: ObjectStorage
metadata:
  name: foo-assets
  namespace: foo
spec:
  parameters:
    backend: private-cloud   # or public-cloud
    storageSize: 1Gi
# Bucket "platform-foo-foo-assets" is created in the cluster.
# Binding Secret "{api-name}-foo-assets" is written to namespace "foo" by the referencing Api.
```

Then reference it from an `Api`:

```yaml
spec:
  parameters:
    objectStorageRefs:
      - name: foo-assets
        backend: private-cloud
```

Instance files live in [`homelab-workspaces/`](https://github.com/cujarrett/homelab-workspaces).

## Operations

```bash
# XR status. SYNCED=composition ran, READY=all children healthy
kubectl get objectstorages foo-assets -n foo

# Detailed conditions, showing why something is not ready
kubectl get objectstorage foo-assets -n foo -o jsonpath='{.status.conditions}' | python3 -m json.tool

# Binding secret, to confirm every key is present (written by Api, not ObjectStorage)
# Secret is named {api-name}-{ref-name}, e.g. foo-foo-assets for Api "foo" + ref "foo-assets"
kubectl get secret foo-foo-assets -n foo \
  -o go-template='{{range $k,$v := .data}}{{$k}}: {{$v | base64decode}}{{"\n"}}{{end}}'
```
