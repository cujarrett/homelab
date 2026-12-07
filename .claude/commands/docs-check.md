---
description: Verify docs against each other and against the live schema, before asking anyone to read them
---

Run this after editing anything under `docs/`, `platform/docs/` or a `README.md`, before calling a doc ready.

Checks 1 to 3 are scripts that catch broken structure. Check 4 is a full read that catches false claims. A doc is not ready until all four pass. Report failures as a list, fix them, then re-run.

## 1. Dead links

Covers links to a file, links to a heading, and links into the gitignored `local-only/`.

```bash
cd "$(git rev-parse --show-toplevel)"
/usr/bin/python3 - <<'EOF'
import re, pathlib
slug = lambda h: re.sub(r'[^a-z0-9 -]', '', h.lower()).strip().replace(' ', '-')
bad = []
for f in pathlib.Path('.').rglob('*.md'):
    if 'node_modules' in f.parts or f.parts[0] in ('local-only', '.claude'): continue
    for p, a in re.findall(r'\]\((\.\.?/[^)#]*)(?:#([a-z0-9-]+))?\)', f.read_text()):
        t = (f.parent / p).resolve()
        if 'local-only' in t.parts: bad.append(f'LOCALONLY   {f} -> {p}')
        elif not t.exists(): bad.append(f'DEADFILE    {f} -> {p}')
        elif a and t.suffix == '.md' and a not in {slug(h) for h in re.findall(r'^#{1,6}\s+(.*)$', t.read_text(), re.M)}:
            bad.append(f'DEADANCHOR  {f} -> {p}#{a}')
print('\n'.join(bad) or 'links ok')
EOF
```

## 2. YAML examples that do not match the XRD

Each example is matched to its XRD by `kind:`. A `spec:` snippet with no `kind:` is checked against every XRD.

```bash
cd "$(git rev-parse --show-toplevel)"
/usr/bin/python3 - <<'EOF'
import re, pathlib
key = re.compile(r'^\s*(?:- )?([a-zA-Z][a-zA-Z0-9]*):', re.M)
meta = {'apiVersion', 'kind', 'metadata', 'name', 'namespace', 'labels', 'annotations', 'spec'}
xrds = {}
for p in pathlib.Path('platform').glob('*/xrd.yaml'):
    t = p.read_text()
    xrds[re.search(r'^\s+kind:\s*(\w+)', t.split('names:', 1)[1], re.M).group(1)] = set(key.findall(t))
every = set().union(*xrds.values())
bad = []
for f in [*pathlib.Path('platform').glob('docs/*.md'), *pathlib.Path('platform').glob('*/README.md'), pathlib.Path('platform/README.md')]:
    for block in re.findall(r'^```ya?ml\n(.*?)^```', f.read_text(), re.M | re.S):
        for obj in re.split(r'^---\s*$', block, flags=re.M):
            m = re.search(r'^kind:\s*(\w+)', obj, re.M)
            schema = xrds.get(m.group(1)) if m else (every if re.match(r'\s*spec:', obj) else None)
            if not schema: continue
            bad += [f'NOTINXRD  {f}: {k}' for k in sorted(set(key.findall(obj)) - schema - meta)]
print('\n'.join(bad) or 'fields ok')
EOF
```

A key the XRD lacks is a mistake, or a proposed change the doc must label as one.

## 3. Wording that goes stale

```bash
cd "$(git rev-parse --show-toplevel)"
grep -rniE "equirement [0-9]|[Oo]ption [0-9]|rinciple [0-9]|not (currently |yet )?(in place|installed|built|shipped|implemented)|not yet|will be (added|built)|once [a-z-]+ lands" \
  --include="*.md" docs/ platform/ | grep -v "^docs/runbooks/" || echo "wording ok"
```

- **"Requirement 6":** breaks when the list changes. Name the thing instead.
- **"Not built yet":** check whether the thing now exists in the repo. If it does, delete the sentence.

## 4. Full read against the repo

Scripts cannot tell you a sentence is false. Read every doc you touched, the whole file, plus the docs in `platform/docs/` that share its subject. Check each claim against what governs it:

- **"X is not built":** does the file, policy or Application exist now?
- **"The field is called Y":** grep the XRD or composition, not memory.
- **"The flow works this way":** read the composition's `range`, `if` or patch that does it.
- **A field named in two docs:** grep the other docs for it. Both must say the same thing.
- **"Never", "always", "only":** find the policy, CEL rule or schema that enforces it. Check no other doc describes an exception. A claim with neither gets softened or enforced.
- **One subject per doc:** when a fact appears in two docs, keep it in one and link from the other.
- **Removed or renamed terms:** grep every doc for the old name.

A fix corrects or deletes the claim. It never adds a sentence about something unused, rejected or removed.

This read is the only check that has caught a doc describing a replaced schema or a design that was never built.
