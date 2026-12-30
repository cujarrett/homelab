---
description: Weekly review of the platform, cluster and Launchpad by five reviewers (security, Kubernetes API, CNCF, developer, grug). Writes new findings to local-only/todo.md, then offers options for the top five.
---

Review the platform, cluster and Launchpad code. Done means nothing is changed yet, and every new finding is in two places:
- `local-only/todo.md`: one line with the fix. It is the only list, shared with security audits and other sessions. Its header has the rules.
- `local-only/archive/review-<date>.md`: the full finding with its evidence.

## Scope
- `platform/` (XRDs, compositions, docs), `cluster/` (Kyverno, Argo, monitoring rules)
- `launchpad-api/render.go` and `homelab-workspaces`, where they touch platform fields
- `talos/`, `proxmox/` and `docs/runbooks/`, for the security engineer only
- The live cluster, read-only
- Memory sizes belong to `/memory-review`. Leave them out.

## Start
Line 3 of `local-only/todo.md` reads `Last review: <date> <sha>`.
- No such line: review everything.
- Otherwise review only what changed since.
  ```bash
  git log --stat <sha>..HEAD -- platform cluster talos proxmox
  git -C ../launchpad-api log --oneline --since=<date> -- render.go
  git -C ../homelab-workspaces log --oneline --since=<date>
  ```
- Move every checked item to Done, with the date and commit.
- Leave "Your projects" and "Waiting on someone else" alone. They hold the owner's own work.
- An open item is raised again only when its linked file changed since `<sha>`.
  Check with `git log <sha>..HEAD -- <file>`.

## Actors
Every security finding names one.
- Guest: clicks in Launchpad. `launchpad-api` sets every field and size of a guest XR.
- Tenant team: writes XR fields in its own workspace. Today that is the owner.
- Workload: code running in a pod, inside the mesh.
- Internet attacker: reaches only the public sites, through the Cloudflare tunnel. Assume floods, scans and AI attack tools such as ARTEX.
- CVE attacker: exploits a flaw in an image, chart or node before the patch lands here.
- Person in the house: on the home network by Wi-Fi or cable, or standing at the rack.

## Decided
Never re-raise these. Raise one only if the reason below no longer holds, and say what changed.
Delete a line when the thing it covers leaves the code.
- Declared egress unchecked: guests cannot set egress fields, and only the owner writes workspace XRs.
- No namespace quota: launchpad-api fixes guest sizes, slots cap the count, and replicas stop at 5.
- WordPress DB passwords from the XR UID: the mesh lets only the bound app reach the database.
- xrs ApplicationSet can cascade-delete: only WordPress holds data, its volumes are retain, and a revert restores the rest.
- `slo` on Api and GraphApi, set by nobody: every Api gets the default targets, and the field is there for the first app that needs its own.
- Two Longhorn copies on one drive: every worker shares node 1's drive until node 2 arrives.
- Ready stays hard-coded on Topic, Subscription, FederatedGraph and the held Api Deployment: kept small on purpose.
- Public-cloud Sql and Cache: the owner keeps the public cloud flavors. Their IAM scope is still fair game.
- Spa userAuth and entraApp: unused, kept as a proof of concept for Launchpad.
- Renovate chart bumps automerge unreviewed: the 7-day wait is the defence.
- Stuck-state alerts wait 15m: the longest normal sync is 5 minutes, and the longest XR start is 3 minutes.
- A graph router admits any meshed caller that declares it: both graphs already serve the same data on a `local.lab` host.
- Five AWS provider pods for about 10 AWS objects: guest sandboxes need every provider live, and the nodes have the memory.
- A Spa answers 200 with the app shell for an unknown path with no dot: the page holds nothing private, and the `$probe` rule covers the alert's words.
- Root in the WordPress container can skip the outbound host list: an attacker needs root first, Tetragon likely sees that, and the home network stays blocked.
- Two `consumes` hosts can clash on one name, and one is silently blocked: it takes a pair like `api.foo-bar.com` and `api-foo.bar.com`, and no plugin uses one.
- One visitor can start many sandboxes: visitors behind one company VPN share an address, so a limit by address would block them.
- A made-up workspace name costs one GitHub call: Launchpad is a demo, and the hourly limit resets by itself.
- `kubectl exec` command lines sit in Loki: keep secrets out of exec commands.
- Rate limits count one IPv6 address as one visitor: Cloudflare's challenge and two-factor guard the WordPress logins.
- The public Argo CD webhook has no size cap: a flood stops only new syncs, and the apps keep running.
- Whoever serves `oidc.mattjarrett.dev` picks the keys AWS and Entra trust: that is how key federation works, and a boundary limits every role.
- Node 1's console and migration ports answer the lab network: a console needs a one-time ticket, and node 2 needs migration.
- `proxmox-updates` stops when the Proxmox advisory page cannot be read: `SecurityItemsOverdue` fires two days later.
- A quiet cluster drops out of `app-placement`: every ApplicationSet that reads it keeps its resources on deletion.
- Cluster API on fleet-hub with no Cluster object: it will build the next cluster.
- `WorkersNearlyFull` close to live use: 60% has its reason in the postmortem. Grow the workers when it fires.
- Two Services for each Sql: the short name keeps the binding host stable.
- Temporal's Postgres outside CloudNativePG: it moves with homelab#46.
- The kiosk Pods page repeats panels: Grafana cannot share a panel between two provisioned dashboards.

## Reviewers
Five people read the same code. Run each as its own pass, and finish one before the next.
Each pass forgets the others, so two reviewers may disagree. Write both down.

1. Security engineer: tenant breakout, injection through XR fields, unchecked images or
   egress, auth rules that admit more than they claim. Say which actor does it and what they get.
   Answer these four every week from the live system, even when no code changed:
   - Internet attacker: which hostnames are public, what sits behind each, and what stops a flood or a login guess?
   - CVE attacker: if one public pod is taken over today, what can it reach? How many days does a critical fix take to land?
   - Person in the house: which admin pages, node ports and APIs answer from the home network, and which need no login?
   - Owner in an incident: would each step in `kill-switches.md` work today? Never pull a switch in a review.
     - Every key in `k get externalsecret -A`, plus `aws-eso-creds`, has a way to kill or replace it in `kill-switches.md` or `scripts/rotate-secret/`.
     - Every name, namespace and link in the steps exists. Every manifest passes `--dry-run=server`.
     - The sign-in each step uses is allowed to run it. Ask the owner to run the read-only half when it needs MFA.
     - Losing one app, the cluster or node 1 has a written restore, and its backup is recent.
     - Every drill in `/gameday` passed in the last 90 days, by `local-only/gameday.md`. Name the most overdue one.
   Single CVEs belong to `/cve-check`, and site logs to `/security-log-review`.
2. Kubernetes API reviewer: does each XRD behave like a good Kubernetes resource?
   - Ready and status conditions that tell the truth
   - Fields that cannot change safely, with no validation rule to stop the change
   - References to other resources that nothing checks
   - XRD defaults that differ from template fallbacks
   - Deletes that cascade, and states that raise no alert
   - The same idea spelled differently across types
3. CNCF maintainer: is this the upstream documented pattern?
   - Hand-built code that a project already in the cluster does natively
   - Deprecated APIs, flags and package sources
   - A setting that fights the project's default with no reason written
4. Developer at a large company: uses the platform with no way to ask the owner.
   - A field whose description does not say what to put in it
   - A failure that does not say what to fix
   - Docs that claim more than the code enforces
5. Grug: fields, branches or templates with zero uses. Give the line count each removal saves.
   ```bash
   k get <plural>.platform.local.lab -A -o yaml | grep -c '<field>:'
   grep -rn '<field>' ../homelab-workspaces ../launchpad-api/render.go | wc -l
   ```
   Also list every hand-set number that replaces a default: worker and processor counts,
   intervals, hand-grown lists. Read the live value beside each one.
   - No reason written: a finding. Deleting the setting is the first fix to offer.
   - A limit within 20% of live use: a finding. Raise it or delete it, never tighten it.

## Each finding
- Two or three sentences: what is wrong, the worst case, the smallest fix, and a link to file:line
- Search the todo for the file and the idea first. Extend the line that covers it, or take its next number and raise that number
- Mark anything not proven as "inferred"
- Rank the fixes by size, and prefer the zero-line option (accept the risk, delete it)
- Process or code for a scale this cluster will never see is not a finding
- A fix of about 75 lines for a low worst case loses to accepting the risk
- Put its line under the section it fits: Do first, Accept or fix, Security, Reliability, or Simplify and docs
- End the archive file with "Keep as is" (what's good) and "Not reviewed"
- Set line 3 of the todo to `Last review: <today> <HEAD sha>`

## Then
Grug votes on every finding from the other four:
- A fix that adds lines needs Grug's yes. Without it, offer the smallest cut or accept the risk.
- Grug cannot veto a fix for a tenant breakout or lost data. Grug can only ask for a smaller one.

Pick the top five by worst case. Ties go to the smaller fix.
Grug's best cut always takes one of the five places.
Prove each one first, with `crossplane render`, a live `k get` or a server-side dry run.
An item that stays inferred gives its place to the next one.

Report the top five in about 100 words. Work through them one at a time.
When the owner accepts a risk or keeps something on purpose, add one line to
"Decided" in this file, with the reason, and move the item to Accepted in the todo.
