# Homelab Cluster Context

## Purpose

- **Learning lab for a Fortune 100 self-service IDP.** The goal is the skills, patterns and thinking behind an internal developer platform for app teams, built on KRM.
- **App teams are mock.** The owner is the only real user. Design for imagined app teams anyway: golden paths, self-service KRM, no one-off shortcuts.
- **The cleanest design wins.** Propose it before any workaround.
- **Agree on outages and data risk before building.** Say what goes down, for how long, and what you recommend.
- **Keep this repo thin.** Before adding a file, doc or manifest, look for something to reuse or delete. Point out dead or duplicate content when you see it.

## Rules

- **`storefront-records` and `storefront-reviews` need a PR to main.** Start their commands with `git checkout -b <branch>`.
- **Read a sibling repo's `AGENTS.md` before editing that repo.**
- **Never end a YAML comment with `:`.** Editors read it as a key and mis-colour the block. A colon mid-line is fine.
- **Break long YAML values onto short lines.** Use a `>-` block with one list item or clause per line, so a diff shows what changed.
- **Use `k` in commands shown in chat.** Doc files use `kubectl`.
- **Run `kubectl` and `k` directly in the terminal.** The local machine has Tailscale and a kubeconfig. Never wrap them in `ssh pi@...`.
- **Never let a command print a Talos machine config or a Secret's value.** `talosctl patch mc --dry-run`, `talosctl get mc` and `talosctl rotate-ca` all print private keys. Send the output to a file only you can read, and show only lines that hold no secret.
- **When debugging, show each command inline as you run it,** with what it does and why. The user is learning the workflow.
- **After changing XRDs or Compositions, remind the user to sync `platform-definitions`** with `argocd app sync platform-definitions --grpc-web`.
- **Use `foo`, `bar` or `baz` as placeholder names in platform READMEs and XRD examples.** Never put a real instance name, such as `nms-events` or `mattjarrett-com`, in `platform/*/README.md` or in `platform/*/xrd.yaml` description fields.
- **Write every table row and list item in full.** Never "Same as above" or "See above".
- **Platform READMEs and XRD descriptions say what the platform does, never how.**
  - XRD `description` fields name no infrastructure technology, such as "NATS", "Redis", "S3" or "NACK".
  - README prose names no internal resource, namespace or controller, such as "managed by NACK" or `kubectl get consumer -n nats`.
  - User-facing descriptions leave out internal naming rules, such as "uppercased to become the stream name".
  - Exceptions: env var names injected into containers, and wildcard syntax a parameter needs.
  - The composition is the platform team's implementation file. Details are fine there.

### Screen sizes

- **14 inch MacBook Pro: pages fit without scrolling wherever possible.** That is 1512 x 861 inside the browser, footer included.
- **iPhone 14 Pro: every page is painless.** That is 393 x 660 inside Safari, with no sideways scrolling and the main action on the first screen.
- **Apple Studio Display: the page scales up to fill it.** That is 2560 x 1300 inside the browser. Sizes are in rem and the root font size grows with the window.
- Check all three sizes before calling a layout change done.

### Pre-commit safety check

Run `/security-review` before offering a commit message. Report a clean result as one line, `Clean. No findings.`, overriding the skill's own format.

## Philosophy: Grug-Brained Development

> "Complexity very, very bad." ([grugbrain.dev](https://grugbrain.dev/))

- **Say no.** Add no feature or abstraction until it earns its place.
- **Wait for a pattern to repeat three times before abstracting.**
- **80/20 solutions.** Ugly code that works beats elegant code that is over-engineered.
- **Chesterton's Fence.** Understand why code exists before removing it.
- **Boring, obvious code wins.** A little copy-paste beats an abstraction built for two cases.

## Documentation

Applies to every `.md` file in this repo.

- **Grug first, then depth.** Every section opens with one or two plain sentences before any table, diagram or YAML.
- **Concise > long.** One representation per idea. Never a diagram that repeats the prose, or a table that repeats the diagram.
- **One numbering scheme per doc.** If steps or phases are numbered, nothing else is. Chapters are flat `#` headings with plain titles, such as "Storage".
- **Flat hierarchy.** No wrapper heading whose only content is other headings. If a chapter holds ten things, those ten things are the chapters.
- **Every chapter does one job.**
- **No meta-content.** Never document what changed from an earlier draft, critique a previous plan, or narrate the doc's own history.
- **No time-bound content.** No "tonight", "this session" or timeboxes.
- **Link to real paths**, such as `[Api](./platform/api/)`.
- **Cross-doc links use the human title and a `./` relative path**, such as `[Platform Connections → Known limits](./platform/docs/connections.md#known-limits)`.
- **Never link to a doc under `local-only/`.** It is gitignored.

## Overview
A Talos Kubernetes homelab on Proxmox VE, managed through GitOps with ArgoCD.
Every workload is a manifest under `cluster/` or `platform/` in this repo, or in the `homelab-workspaces` repo.
GitHub repo: `https://github.com/cujarrett/homelab.git` (branch `main`).

Nodes, IPs and SSH are in [Cluster → Hardware](./docs/cluster.md#hardware). Images must support `linux/amd64`.

## Reference

[Cluster](./docs/cluster.md) holds the facts about the running cluster. Read the chapter before touching what it covers.

| Before you | Read |
|---|---|
| Add, move or debug a workload, namespace or controller | [Cluster → Stack](./docs/cluster.md#stack) and [Cluster → Namespaces](./docs/cluster.md#namespaces) |
| Add or change a hostname, a DNS record or a route | [Cluster → Hostnames](./docs/cluster.md#hostnames) |
| Edit a Grafana dashboard, a Prometheus or Loki setting, or a Traefik metric query | [Cluster → Monitoring](./docs/cluster.md#monitoring) and [Dashboard Colors](./cluster/monitoring/dashboard-colors.md) |
| Schedule anything that can cause an outage | [Cluster → Maintenance window](./docs/cluster.md#maintenance-window) |
| Resize a StatefulSet PVC | [Cluster → Resizing a StatefulSet PVC](./docs/cluster.md#resizing-a-statefulset-pvc) |
| Add an ArgoCD Application or a Helm chart source | [Cluster → AppProjects](./docs/cluster.md#appprojects) |
| Change the rack display | [Kiosk](./docs/kiosk/README.md) |
| Change a Renovate wait, or decide whether a CVE fix skips it | [Security → Dependency updates](./docs/SECURITY.md#dependency-updates) |
| Change a TLS version, a key exchange or a curve list on Traefik, istiod, SSH or a Go service | [Post-Quantum](./docs/post-quantum.md) |

## Crossplane Platform

Crossplane runs with `--enable-realtime-compositions` ([cluster/argocd/crossplane.yaml](./cluster/argocd/crossplane.yaml)), so an XR sees composed-resource changes at once.

`platform/` defines thirteen platform types, each as `<plural>.platform.local.lab`. The canonical list is [Platform → Offerings](./platform/README.md#offerings). That list leaves out these facts:

- `Spa`: the composition generates the nginx config. Workload repos must not include an `nginx.conf`.
- `Wordpress`: a MariaDB StatefulSet and a WordPress Deployment. Credentials derive from the XR UID.
- `Sql`, `NoSql`, `ObjectStorage`: used by Launchpad guest demo sandboxes. `NoSql` and `ObjectStorage` stay within the AWS free tier by design.
- `ManagedSecret`: the value never becomes a Kubernetes Secret.
- `GraphApi`: nests an `Api`. It publishes its schema from the same image digest to the named `FederatedGraph`. See [Platform Graph](./platform/docs/graph.md).

[Cluster → Namespaces](./docs/cluster.md#namespaces) lists which namespaces use which XR types.

### New field or new kind
Ask what the app gets while it runs: its env vars, the API it calls, the fields that apply.
- **Same at runtime, differs in cost, size or durability:** an enum field, such as `dataRetention`.
- **Same at runtime, differs only at creation:** an enum with a CEL `self == oldSelf` rule, such as a seed language.
- **Differs at runtime:** a new kind, such as `Sql` and `NoSql`. Half the fields applying to one value is the signal.

### New offering
Agree on the whole life of an offering before building it. Propose an answer to each:
- **Create:** what an app team writes, and what they get back.
- **Change:** which fields can change later, and which are fixed at create.
- **Delete:** what happens to the data. The default is `dataRetention: retain`. Launchpad sandboxes always send `delete` and must leave nothing to clean up by hand.
- **Recreate:** what a new one with the same name finds.
- **Leftovers:** how `LeftoverData` finds kept data, and how a person restores or deletes it.
- **Done:** which e2e checks prove all of this on both backends.

### XR instances

XR files live in `homelab-workspaces/<namespace>/`. The `xrs` ApplicationSet ([cluster/argocd/xrs-appset.yaml](./cluster/argocd/xrs-appset.yaml)) makes one Application per directory. The [homelab-workspaces README](https://github.com/cujarrett/homelab-workspaces#adding-a-new-app) covers adding and removing an app.

### WordPress backup and restore
Scripts are in [scripts/wordpress/](./scripts/wordpress/). The procedure is in [WordPress](./platform/wordpress/README.md). Backups are kept outside the repo.

## Key Conventions
- Every app has ArgoCD `automated: { prune: true, selfHeal: true }`, so the cluster converges to the repo on its own.
- Most apps use `ServerSideApply: true`.
- Every repo has "Automatically delete head branches" on. Turn it on for a new repo with `gh repo edit cujarrett/<repo> --delete-branch-on-merge`. The `GitHubRepoKeepsMergedBranches` alert fires for any repo that has it off.
- Never hand-create or commit a cluster-setup Secret. Add a parameter and an `ExternalSecret` instead. See [External Secrets](./docs/external-secrets.md).
- Secrets that controllers generate (cert-manager TLS, Crossplane provider TLS, webhook CAs) hold no credential anyone chose. They stay in-cluster.
- Every `HTTPRoute` has `parentRefs: [{name: traefik-gateway, namespace: kube-system}]`. Traefik Middlewares attach as `ExtensionRef` filters.
- A host outside `*.local.lab`, `*.mattjarrett.dev`, `mattjarrett.com` and `kentjarrett.com` needs its name added to [cluster/traefik/certificates.yaml](./cluster/traefik/certificates.yaml).
- Spa compositions put `gotemplating.fn.crossplane.io/ready: "True"` on go-templating resources. This stops a false `Ready=False` on the XR.

## Go App Conventions

All homelab Go services share one layout. [.claude/assets/new-go-api/](./.claude/assets/new-go-api/) holds the canonical files, and the `/new-go-api` skill scaffolds every new Go API from them.

- **Code style:** [Go](./docs/go.md) holds the rules that need judgement, and [golangci.yml](./.github/golangci.yml) the ones a linter checks. `/go-check` runs both.
- **Build tool:** `just`. Run `just ci` (lint, test, build) before pushing. Controllers made with kubebuilder use `make`, because kubebuilder writes their Makefile.
- **Binary name matches the repo name.** The race detector is always on in tests.
- **Stdlib only.** Use `net/http` and `slog`, with no HTTP framework.
- **Graceful shutdown** through `signal.NotifyContext`.
- **A `/healthz` route on every app.** The Api startup and readiness probes hit it.
- **CI:** `.github/workflows/ci.yml` runs `test`, then `build-and-push` through the shared [build-image.yml](./.github/workflows/build-image.yml), then `deploy`, which updates the image tag in `homelab-workspaces`.
- **Renovate:** `renovate.json` at the repo root extends the shared preset at `github>cujarrett/homelab//.github/renovate-shared`. Policy lives in the preset.
- **Per-repo `AGENTS.md`:** carries that repo's conventions. An agent working there never sees this file.

## Common Commands
```bash
# Always use the full name.
# A bare "applications" also matches Crossplane's Entra applications.azuread.m.upbound.io.
# Those report SYNCED/READY, so anything filtering on Synced reads them as unhealthy.
kubectl get applications.argoproj.io -A

argocd login argocd.local.lab --username admin --insecure
argocd app sync <app-name>
```
