---
description: 'Check Go code against the shared Go standard, then explain what it finds. Use after writing Go, before a Go commit, or when asked whether code is standard Go.'
argument: '[path]'
---

# Go Check

This file holds no Go rules. They live in two places, so never check from memory.

- [docs/go.md](../../docs/go.md): rules that need judgement
- [.github/golangci.yml](../../.github/golangci.yml): rules the linter checks

Homelab is checked out at `~/Developer/homelab`. Read both files from there when working in another repo.

## Procedure

1. Pick the code. With a path as the argument, check that. Otherwise check every changed Go file in the current repo, untracked ones included.
2. Run the repo's own lint command, `make lint` or `just lint`. CI runs the same one.
   - Neither uses the shared `golangci.yml` yet: say so in one line, and run `golangci-lint run -c ~/Developer/homelab/.github/golangci.yml`.
3. Read `docs/go.md` in full. Then read the picked code against each rule.
4. Drop anything no rule covers. If it matters, offer it as a new rule in one line.

## Report

- Clean: one line.
- Otherwise one line per finding: the file and line, the rule's heading as a link, and the fix.
- Then explain the one finding most worth learning, with a before and after from the code.

Change nothing until the user picks.
