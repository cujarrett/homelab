# Postmortem: Sandbox Memory Outage

Three of five Launchpad sandboxes waited 9 minutes to start during a live demo. The workers had no memory left to reserve, while node 1 had 41 GB free.

## Impact

About 10 minutes on 2026-12-24, from 20:08 to 20:19 UTC.

- **Sandboxes:** two started in about 30 seconds. Three waited until the first two expired, then ran out of time themselves.
- **Public sites:** stayed up.

## Root cause

Kubernetes places a pod by the memory it reserves, used or not. Pods had reserved 25 of the workers' 27 GB, and five sandboxes need about 4 GB.

- **Sizing:** the workers were sized from memory used, which was about a third lower.
- **Node 1:** 32 GB was held for clusters that were not built yet.
- **Repeat:** the [Node Reboot Drain Outage](postmortem-node-reboot-drain-outage.md) had the same cause three weeks earlier.

## Detection

The workers sat at about 90% reserved for four days, and no alert watched that. `PodsHaveNoRoom` fired 9 minutes in, after the pods were already stuck.

## Resolution

The sandboxes expired and freed their memory. The next day the workers grew from 10 to 18 GB each, and pods now reserve about half.

## Actions

The rule from now on: if one worker stops, every app still fits and five sandboxes still start.

- [x] Grow the workers.
- [x] Start five sandboxes at once. The slowest was ready in 33 seconds.
- [x] Alert when pods reserve over 60% of worker memory. It would have fired almost 5 days before the demo.
- [x] Start ten sandboxes, Launchpad's limit, with one worker emptied. No pod waited for memory, and the slowest was ready in 88 seconds.
