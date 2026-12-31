# Platform

Declare what your app needs in an XR file. The platform builds it, connects it and hands credentials to the pod. Apps file no tickets.

## Philosophy

- **Declare resources, not steps.** The platform handles roles, startup order, mounts and credential rotation.
- **Credentials arrive as files.** `/bindings/sql/host` reads the same on every backend, so a backend switch never changes the app. This follows [servicebinding.io](https://servicebinding.io).
- **Data outlives apps.** Create `Sql`, `NoSql` and `ObjectStorage` once, then reference them by name.
- **The platform issues no static identity credential.** Every AWS and Entra identity it creates comes from the pod's short-lived identity token (SVID). A third-party API key is a value, so it arrives as a file.
- **Every image we build says how it was built.** The cluster blocks any of our images without a signed SLSA Build Level 3 record. See [Image Provenance](./docs/image-provenance.md).
- **Nothing is reachable until declared.** Sharing a cluster or a namespace grants nothing.
- **Apps never see Istio.** No Istio kinds, SPIFFE strings or Envoy appear in a workspace file.
- **Nobody invents an `aud`, `iss`, scope, redirect URI or role GUID.** The platform derives them for registrations it owns. The owner supplies them for any other.

## Offerings

| XR | What it provisions | `private-cloud` | `public-cloud` | Ready within |
|---|---|---|---|---|
| [`Api`](api/README.md) | Deployment · Service · Route | - | - | 90 s |
| [`Spa`](spa/README.md) | Static frontend via nginx | - | - | 30 s |
| [`Wordpress`](wordpress/README.md) | WordPress site with its own database | - | - | 90 s |
| [`Sql`](sql/README.md) | Relational database | Postgres on Longhorn, run by [CloudNativePG](https://cloudnative-pg.io/) | AWS RDS Postgres | 60 s |
| [`Cache`](cache/README.md) | Cache cluster (owned by Api) | Redis | AWS ElastiCache | 20 s |
| [`NoSql`](nosql/README.md) | Key-value / document store | ExtendDB *(planned)* | AWS DynamoDB | 20 s |
| [`ObjectStorage`](object-storage/README.md) | Object store | Garage | AWS S3 | 10 s |
| [`Topic`](topic/README.md) | Durable message stream | NATS JetStream | - | 5 s |
| [`Subscription`](subscription/README.md) | Durable consumer cursor | NATS JetStream | - | 5 s |
| [`ManagedSecret`](managed-secret/README.md) | A console-set value, delivered as files | - | AWS Secrets Manager | 5 s |
| [`FederatedGraph`](federated-graph/README.md) | Federated GraphQL router and composed schema | - | - | 90 s |
| [`GraphApi`](graph-api/README.md) | One team's subgraph, joined to a FederatedGraph | - | - | 90 s |
| [`WorkflowSpace`](workflow-space/README.md) | Durable workflow space, used by an Api through `workflowSpaceRef` | Temporal in the cluster | Temporal Cloud | 5 s |

**Ready within** is a service target: 95% of new resources are ready in that many seconds, measured over 28 days. The `Sql` and `Cache` targets cover `private-cloud`.

## How resources connect

An `Api` links to other resources by name with `sqlRef`, `nosqlRef`, `objectStorageRefs`, `topicRef`, `subscriptionRef`, `managedSecretRefs` and `workflowSpaceRef`. A `Spa` can sit in front of an `Api` as its companion.

`cache.enabled` gives an `Api` its own `Cache`, created and deleted with it. Everything else lives on its own, so deleting an `Api` leaves its database alone.

## Service binding

Each binding is a directory of files under `/bindings/`, one value per file. The app starts only once every file is there, so it needs no retry logic.

```
/bindings/
  sql/                  type  provider  host  port  database  username  password  (private-cloud)
  sql/                  type  provider  host  port  database  username  (public-cloud, plus three the sidecar reads)
  cache/                type  provider  host  port                                (private-cloud)
  cache/                type  provider  host  port  role-arn                      (public-cloud)
  nosql/                type  provider  table-name  region  role-arn
  object-storage-foo/   type  provider  bucket  region                            (private-cloud)
  object-storage-foo/   type  provider  bucket  region  role-arn                  (public-cloud)
```

Each `objectStorageRefs` entry mounts at `object-storage-<ref-name>/`. A `managedSecretRefs` value lands at `/secrets/<ref-name>/<key>` instead. Every other kind binds once per `Api`. File values are in [Api → Binding secrets](./api/README.md#binding-secrets).

The composition mounts the binding Secret with `optional: true`, so the pod can schedule before the Secret exists. An init container then holds the app until the files appear. A first deploy takes as long as provisioning. Later restarts are immediate.

Bindings without a `role-arn` hold real values. **Read them on every use, not once at startup.** The kubelet updates mounted Secrets in about a minute, so a rotated `password` reaches a running pod with no restart.

```go
host, _ := os.ReadFile("/bindings/sql/host")
pass, _ := os.ReadFile("/bindings/sql/password")
```

## AWS credential binding

AWS-backed bindings hold a role ARN, never a key. That covers `NoSql`, and `ObjectStorage`, `Sql` or `Cache` on `backend: public-cloud`.

A `private-cloud` `ObjectStorage` gives the app the same kind of profile, holding a key for that one bucket. The key belongs to one Api and is deleted with it.

1. The [`workload-identity-sidecar`](https://github.com/cujarrett/workload-identity-sidecar) trades the pod's SVID with AWS STS for 1-hour credentials, every 50 minutes.
2. It writes them to a shared volume as named AWS profiles.
3. The app picks a profile by env var.

Each binding's IAM role accepts only this pod's exact identity. A different namespace, service account or cluster is refused.

| Binding | Profile env var | Example |
|---|---|---|
| ObjectStorage, NoSql | `AWS_PROFILE_<KIND>_<REF>`, uppercased, with `-` becoming `_` | `AWS_PROFILE_OBJECT_STORAGE_FOO_ASSETS`, `AWS_PROFILE_NOSQL_FOO` |
| Cache | `AWS_PROFILE_CACHE`, since an Api owns at most one | `AWS_PROFILE_CACHE` |

```go
cfg, _ := config.LoadDefaultConfig(ctx,
    config.WithSharedConfigProfile(os.Getenv("AWS_PROFILE_OBJECT_STORAGE_FOO_ASSETS")))
s3 := s3.NewFromConfig(cfg)
```

Full design: [Platform Workload Identity](./docs/workload-identity.md).

## Environments and feature branches

The namespace is the environment. Give each engineer or branch its own namespace. `foo-api` can then run in `foo-alice` and `foo-bob` at once. AWS names include the namespace, so the two never share anything. A new namespace needs the platform team to allow it before its first sync.

| Resource | Name pattern | Example |
|---|---|---|
| IAM role | `crossplane-{ns}-{name}-*` | `crossplane-foo-alice-foo-api-nosql` |
| S3 bucket | `platform-{ns}-{name}` | `platform-foo-alice-foo-assets` |

### Test / QA / Prod tiers

Use `private-cloud` below QA to avoid AWS cost. Only `backend:` changes between tiers. The `Api` stays the same.

| Tier | Namespace pattern | Backend | Notes |
|---|---|---|---|
| Feature branch | `{app}-{branch}` or `{app}-{engineer}` | `private-cloud` | Short-lived; cheap; spun up per-branch |
| Test | `{app}-test` | `private-cloud` | Persistent; no AWS cost |
| QA | `{app}-qa` | `public-cloud` | Real AWS; shared QA dataset |
| Prod | `{app}-prod` | `public-cloud` | Real AWS; production data |

### Sql and shared databases

Several Apis can share one `Sql`. On `public-cloud`, list each in the Sql's `consumerServiceAccounts`, and each gets its own role and binding secret. On `private-cloud`, each branch gets its own isolated Postgres at near-zero cost.
