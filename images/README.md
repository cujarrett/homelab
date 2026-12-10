# Base Images

One runtime base image per workload kind. Workloads build `FROM` one, so an OS fix lands here once and reaches them all. `rover` is a tool the platform runs itself.

| Image | Built from | For |
|---|---|---|
| `ghcr.io/cujarrett/base-nginx:1.31-alpine` | nginx Alpine, plus `apk upgrade` | Angular SPAs |
| `ghcr.io/cujarrett/base-nginx-unprivileged:1.31-alpine` | nginx-unprivileged Alpine, plus `apk upgrade` | Charts that run nginx as is, such as SPIRE's OIDC nginx |
| `ghcr.io/cujarrett/base-distroless:static-debian13` | distroless static, Debian 13 | Go services |
| `ghcr.io/cujarrett/rover:main` | Apollo's rover, plus the `supergraph` plugin | PR routers, which compose their schema at startup |

Each tag names what is inside.

- base-nginx: the tag matches its nginx tag. Renovate moves homelab and every SPA to each new nginx minor.
- base-distroless: a new Debian release gets a new tag. Each workload moves to it by hand.

## Use

Use the base as the runtime stage of the workload's Dockerfile. Renovate pins the digest on its first run.

```dockerfile
FROM ghcr.io/cujarrett/base-distroless:static-debian13
COPY --from=builder /app/foo /app/foo
ENTRYPOINT ["/app/foo"]
```

- base-nginx: copy the built files to `/usr/share/nginx/html`. Skip `apk upgrade`. The base already ran it.
- base-distroless: runs as the `nonroot` user. It has no shell.

## How a fix reaches an app

base-nginx:
1. The [base-images](../.github/workflows/base-images.yml) workflow runs nightly. When Alpine has upgrades, it builds a dated tag, such as `1.31-alpine-2026-11-10`.
2. The same run moves `1.31-alpine` to the newest dated build at least 7 days old. A bad Alpine package gets a week to be caught.
3. Renovate in each SPA repo sees the new digest and automerges it.

To skip the 7 days for one build, run the workflow with `promote` set to its dated tag. The run log records who promoted it. The promoted build stays live until a newer build turns 7 days old.

```bash
gh workflow run base-images.yml -R cujarrett/homelab -f promote=1.31-alpine-2026-11-11
```

base-distroless:
1. Renovate bumps the distroless digest in this folder after its 7-day wait.
2. The workflow rebuilds `static-debian13`.
3. Renovate in each Go repo automerges the new digest.
