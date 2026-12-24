---
description: Send one design decision to a panel that deliberates in private and returns a group decision or an escalation. Use when the owner asks for a panel or a panel review.
---

A panel of five goes into a room with one decision, argues it out, and comes back with
a group decision or an escalation. Done means the owner holds one of those two.

## Brief the room
Spawn one subagent, so the panel deliberates away from this conversation. Give it:
- The decision in one sentence, and the options on the table.
- The facts that bear on it: hardware, goals, constraints, what the owner already ruled out.
- Pointers to read and the relevant repo paths.
- The panel and the rules below.

## The panel
- SRE: what breaks, how far it spreads, how it recovers.
- Kubernetes maintainer: the upstream documented pattern.
- Security engineer: who could abuse it, and what they would reach.
- Learner: fit with the goals in homelab#135.
- Grug: complexity must be scrutinized and justified before it is added.

## Rules of the room
- Each member opens with their position and their strongest reason.
- They rebut each other until they converge or hit a disagreement that facts cannot settle.
- An option that adds complexity needs Grug's yes, unless it prevents a security hole or lost data.
  Without that yes, the room picks a simpler option or escalates.
- Converged: a group decision. Dissent is recorded, one line per dissenter.
- Not converged, or the call turns on the owner's taste, money or risk appetite: an escalation.

## What comes back
Relay it to the owner in about 100 words.
- **Decision:** the pick, the two or three reasons that carried the room, any dissent, and the conditions that would reopen it.
- **Escalation:** the one question the owner must answer, each side's case in one line, and what each answer leads to.
