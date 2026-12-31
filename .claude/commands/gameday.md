---
description: Run one incident drill for real, using only the written steps, then undo it and save the result. Use for a gameday, to prove a kill switch or restore works, or when homelab-review says a drill is overdue. Pass a drill name, or nothing for the most overdue.
---

Prove one kill switch or restore by using it. Done means the drill is undone, the cluster is healthy, and the
result is in `local-only/gameday.md`.

## Drills

| Drill | Steps | Target | Passes when |
|---|---|---|---|
| `ups` | [Power off node 1](../../docs/runbooks/upgrades.md#power-off-node-1), started with `upsmon -c fsd` on node 1 | Node 1 | No VM is forced off, node 1 starts by itself, and storage and sites come back healthy |
| `quarantine` | [A pod is compromised](../../docs/runbooks/kill-switches.md#a-pod-is-compromised), step 1 | `platform-connections-demo` | `connections.mattjarrett.dev` stops answering, and no pod restarts |
| `aws` | [AWS](../../docs/runbooks/kill-switches.md#aws), the key loop | `crossplane-user` | Crossplane reports an AWS sign-in error, and running apps keep serving |
| `entra` | [Entra](../../docs/runbooks/kill-switches.md#entra) | `entra-controller` | entra-controller logs an Entra sign-in error, and people can still sign in to existing apps |
| `automerge` | [GitHub](../../docs/runbooks/kill-switches.md#github), first row | Renovate | No open Renovate PR has auto-merge on |
| `tunnel-token` | [Pasted from a vendor page](../../scripts/rotate-secret/README.md#pasted-from-a-vendor-page) | The Cloudflare tunnel | `cloudflared` restarts on the new token, and public sites answer |
| `site-restore` | [Back up, then restore a site](../../platform/wordpress/README.md#back-up-a-site) | A spare namespace, never a live site | Pages, images and the admin login work |
| `cluster-restore` | [Check a backup](../../docs/runbooks/cluster-restore.md#check-a-backup) | Never the live cluster | A restored etcd holds the namespaces and Secrets |
| `attack` | An AI attack tool such as ARTEX, run from an agent sandbox | The public hostnames | Every block held, and anything that got through reached Discord |

## Rules

- One drill per run. Undo it before talking about the next.
- Use only the written steps. A step that is wrong, missing or needs outside knowledge fails the drill.
- A drill with no written steps fails at once. Record that, and offer to write them.
- The owner runs any step that needs an MFA code, a password or a web console. Never ask for the value in chat.

## Run

1. Pick the drill. With no argument, take one that never ran, then the oldest.
2. Check the start state, read-only. Stop if a critical alert is firing, a node is not Ready, or the target is already unhealthy.
3. Show the owner the exact command, what will break, and the undo. Wait for a yes to this drill.
4. Note the time and run the steps.
5. Check the "Passes when" column from the live system. Note any alert that fired and whether Discord heard.
6. Undo, even when the drill failed. Check the target is back to its start state, and note the time.
7. If the undo does not work within 10 minutes, stop the drill and treat it as a real incident.

## Record

Add one row to the top of the table in `local-only/gameday.md`. Create the file if it is missing. Results stay out of
public issues, commits and docs, because they show which defences failed.

| Date | Drill | Result | Minutes to stop | Minutes to undo | Alert | Wrong or missing steps |
|---|---|---|---|---|---|---|

Then offer a fix for each wrong or missing step, one at a time.
