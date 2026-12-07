# Dependency Updates

Renovate opens dependency updates for every repo. It waits 7 days after a release, then merges on its own. Hijacked or broken releases are usually pulled within that week, before they reach the cluster.

Every repo extends the [shared preset](../.github/renovate-shared.json) with one line. This repo adds cluster-only rules in [renovate.json](../renovate.json). Each rule's `description` says why it waits less, or why a person merges it.

```json
{ "extends": ["github>cujarrett/homelab//.github/renovate-shared"] }
```

# Automerge

A pull request merges on its own when all of these hold:

- **Update type:** minor, patch, digest, pin or the daily lockfile refresh. Majors always wait for a person.
- **Checks:** every required status check passed. No repo requires a review, so the check is the gate.
- **Age:** the rule's `minimumReleaseAge` has passed.
- **Exclusions:** no rule sets `automerge: false` for the package.

Two alerts catch an update that never lands. `RenovateUpdateHeld` fires when an update sits on the Dependency Dashboard over 8 days. `BaseImageDrift` fires when a repo pins a `base-*` digest its tag no longer serves.

# Skipping the wait

Renovate's own CVE fixes for code packages wait 3 days. An image CVE fix can skip the 7-day wait only when all three hold:

- The CVE is exploited or scores 9+.
- The image is [public](./cluster.md#public). cloudflared and Traefik count.
- The running process loads the vulnerable code.

`ExploitedCVERunning` and `CriticalCVEPublic` flag candidates. Run `/cve-check <CVE>` to decide.
