---
description: 'Scaffold a new Go HTTP API for the homelab platform. Use when creating a new Go API service, new go app, new go service, new backend.'
argument: '<app-name>'
---

# New Go API

Ask the user for:
1. **App name**: kebab-case. It becomes the repo, binary and image name, such as `my-app`.
2. **Workspace**: the homelab-workspaces namespace to deploy to, such as `my-vinyl`.
3. **Port**: default `8080`.

## Procedure

1. Copy every file in [.claude/assets/new-go-api/](../assets/new-go-api/) into `./<app-name>/`. `ci.yml` goes to `.github/workflows/ci.yml`. `api.yaml` goes to `homelab-workspaces/<workspace>/<app-name>.yaml`.
2. In every copied file, replace `APP_NAME`, `APP_PORT` and `APP_WORKSPACE`.
3. Run `cd <app-name> && go mod init github.com/cujarrett/<app-name> && go mod tidy`.
4. For a new workspace:
   - create `homelab-workspaces/<workspace>/namespace.yaml`, copied from an existing workspace
   - add the namespace to the `workloads` project's `destinations` and `clusterResourceWhitelist` in [cluster/argocd/projects.yaml](../../cluster/argocd/projects.yaml)
   - add it to every namespace list in [cluster/kyverno/workspace-rbac.yaml](../../cluster/kyverno/workspace-rbac.yaml)

## After scaffolding

Remind the user to:
1. Sync the homelab changes before committing the workspace.
2. Commit the workspace files in `homelab-workspaces`. The `deploy` job edits them.
3. Create the GitHub repo and push.
4. Set `HOMELAB_WORKSPACES_APP_KEY` and rerun a failed deploy. [GitHub Tokens → New repo](../../docs/github-tokens.md#new-repo) has the command.
5. Once the `test` job has run, turn on Dependabot alerts, auto-merge and the required `test` check. Renovate merges its own PRs only after that check passes.

   ```bash
   REPO=cujarrett/<app-name>
   gh api -X PUT repos/$REPO/vulnerability-alerts
   gh api -X PATCH repos/$REPO -F allow_auto_merge=true -F delete_branch_on_merge=true
   echo '{"required_status_checks":{"strict":false,"contexts":["test"]},"enforce_admins":false,"required_pull_request_reviews":null,"restrictions":null}' |
     gh api -X PUT repos/$REPO/branches/main/protection --input -
   ```
