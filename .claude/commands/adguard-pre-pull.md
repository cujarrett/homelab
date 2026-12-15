---
description: Pre-pull the AdGuard image on ctrl-1 before merging its Renovate PR. Use for any AdGuard image bump, or when the adguard pod is stuck in ImagePullBackOff.
---

`ctrl-1` resolves DNS only through AdGuard. The `Recreate` rollout stops AdGuard before the new image is pulled, so a cold pull fails.

1. Read the new tag from the open Renovate PR.
2. Pull it on `ctrl-1` and confirm it is there:

   ```bash
   ssh pi@192.168.10.100 "sudo ctr -n k8s.io image pull docker.io/adguard/adguardhome:<new-tag> && sudo ctr -n k8s.io image ls | grep adguardhome"
   ```

3. Ask the user "merge or don't merge?" and stop. Merge only after they say merge.
4. Confirm it is healthy:

   ```bash
   k get pods -n adguard
   k get app adguard -n argocd
   ```
