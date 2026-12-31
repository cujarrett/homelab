# crossplane-entra App Registration

Crossplane's Azure AD provider signs in as the Entra app registration `crossplane-entra`. Its client secret lives in the `azuread-creds` Secret in `crossplane-system`. Crossplane does not manage this app, so create it first. If it is lost or recreated, redo the four steps below.

## 1. Create the app registration

```bash
az ad app create --display-name "crossplane-entra" --sign-in-audience AzureADMyOrg
az ad sp create --id <appId-from-previous-command>
```

It needs no redirect URI, since nothing signs into it. The service principal is required. Permission grants and federated credentials attach to it.

## 2. Grant Graph API permission

```bash
az ad app permission add --id <appId> \
  --api 00000003-0000-0000-c000-000000000000 \
  --api-permissions 18a4783c-866b-4cc7-a460-3d5e5662c884=Role
az ad app permission admin-consent --id <appId>
```

| Item | Detail |
|---|---|
| Permission | `Application.ReadWrite.OwnedBy`. |
| Who consents | A Global Administrator or Application Administrator. |
| Exit code | `admin-consent` can report success before Entra has saved the grant. Check it directly. |

```bash
az rest --method GET \
  --url "https://graph.microsoft.com/v1.0/servicePrincipals/<sp-object-id>/appRoleAssignments"
```

An empty `value: []` means the grant has not landed yet. Wait and check again.

## 3. Create a client secret

```bash
az ad app credential reset --id <appId> --display-name "crossplane" --years 1 --query "password" -o tsv
```

- **Expiry:** set one and track it. Nothing rotates it on its own.
- **Output:** capture it straight into a shell variable. Never let it land in a file that outlives the command.

## 4. Store it in Parameter Store

External Secrets renders `azuread-creds` from this parameter. See [External Secrets](../../docs/external-secrets.md) to stage the value without it touching shell history.

```bash
aws ssm put-parameter --name /homelab/crossplane-system/azuread-credentials --type SecureString --overwrite \
  --region us-east-1 --value "$(cat local-only/eso/value.txt)" && rm -P local-only/eso/value.txt
```

The value is `{"clientId":"<app-registration-client-id>","clientSecret":"<the-secret-value>","tenantId":"<entra-tenant-id>"}`.

To rotate, follow [Rotate Secret → Entra client secret](../../scripts/rotate-secret/README.md#entra-client-secret). The provider rereads the Secret on its next reconcile, so no restart is needed.

## Owners on every Application

`crossplane-entra` can create an Entra app, but it can update or delete only apps it owns. The API never sets an owner on its own, whether the CLI or Crossplane calls it. So every `Application` a composition creates needs an explicit owner.

```yaml
spec:
  forProvider:
    owners:
      - <crossplane-entra-service-principal-object-id>
```

Without it, the app is created once and can never be changed.

## entra-controller

[entra-controller](../entra-controller/) manages the Entra apps of workloads. It signs in as its own app registration, made by hand like `crossplane-entra`. It trades its pod's SPIFFE identity for a token, so it has no client secret.

1. Create the app and its service principal with step 1, under the name `entra-controller`.
2. Grant the same Graph permission with step 2.
3. Trust the pod's identity:

   ```bash
   az ad app federated-credential create --id <appId> --parameters '{
     "name": "workload-identity",
     "issuer": "https://oidc.mattjarrett.dev",
     "subject": "spiffe://homelab.local/ns/entra-controller/sa/entra-controller",
     "audiences": ["api://AzureADTokenExchange"]
   }'
   ```

4. Put the client ID and the service principal's object ID in [deployment.yaml](../entra-controller/deployment.yaml).
5. Make the service principal an owner of the `platform-temporal` app and of its service principal. Entra lets only an owner add a role to that app or grant it.

## Temporal's apps

Temporal needs two Entra apps. Both are made by hand, once. `entra-controller` makes only the apps of workloads.

| App | What it is for |
|---|---|
| `platform-temporal` | Signing in to Temporal. People use it to open the Temporal UI. Workers ask Entra for a token to it, and Temporal checks that token |
| `platform-temporal-namespace-controller` | The controller's own identity. It signs in with it to create and delete Temporal namespaces |

A role on `platform-temporal` decides which Temporal namespace a worker can use. `entra-controller` adds one role for each WorkflowSpace, such as `Temporal.launchpad.write`.

### platform-temporal

| Setting | Value |
|---|---|
| Client ID | `aaa9a694-3d1e-40d7-9f9e-8db46c54fbdd` |
| Object IDs | App `d2e3b1a2-0e41-4b0f-b9d7-b5fcd8aeabea`, service principal `8e72d411-99ad-44d9-9d96-306c6ba1a7f3`. Both are in the `--shared-role` flag of [deployment.yaml](../entra-controller/deployment.yaml) |
| Application ID URI | `api://<tenant-id>/platform-temporal`, the audience Temporal checks |
| Access token version | 2, the issuer Temporal checks |
| Redirect URI | `https://temporal.local.lab/auth/sso/callback` |
| Scope | `Temporal.Use`. The app also lists it under its own API permissions, because the UI asks for `.default` |
| Assignment required | Yes, so only people and apps with a role get a token |
| Role | `Temporal.temporal-system.admin`, for applications and users. Temporal treats it as admin of every namespace |
| Role holders | Matt, and `platform-temporal-namespace-controller` |
| Owners | The `entra-controller` service principal, on the app and on its service principal. `crossplane-entra` owns both too, until the provider is uninstalled |
| Federated credential | For the Temporal UI. The same command as `entra-controller`, with the name `temporal-web` and the subject `spiffe://homelab.local/ns/temporal/sa/temporal-web` |

### platform-temporal-namespace-controller

It has no secret. It trades its pod's SPIFFE identity for a token.

| Setting | Value |
|---|---|
| Client ID | `3b4815e2-c1d2-4f4e-af2d-2b6c0f09015b` |
| Federated credential | The same command as `entra-controller`, with the subject `spiffe://homelab.local/ns/temporal-namespace-controller/sa/temporal-namespace-controller` |

## What is NOT managed here

- **`azuread-creds` value:** in Parameter Store, rendered by External Secrets. Never in Git.
- **The Entra tenant:** and who holds admin rights to grant consent.
