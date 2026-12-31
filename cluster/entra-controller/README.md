# Entra Apps Made by Hand

[entra-controller](https://github.com/cujarrett/entra-controller) makes the Entra apps of workloads. Three platform apps have to exist first, so they are made by hand. None has a client secret. Each trusts a pod's SPIFFE identity.

## Make an app

```bash
az ad app create --display-name <name> --sign-in-audience AzureADMyOrg
az ad sp create --id <appId-from-previous-command>
```

Then trust the pod that signs in as it:

```bash
az ad app federated-credential create --id <appId> --parameters '{
  "name": "workload-identity",
  "issuer": "https://oidc.mattjarrett.dev",
  "subject": "spiffe://homelab.local/ns/<namespace>/sa/<service-account>",
  "audiences": ["api://AzureADTokenExchange"]
}'
```

## entra-controller

Trusts `spiffe://homelab.local/ns/entra-controller/sa/entra-controller`.

1. Grant the Graph permission `Application.ReadWrite.OwnedBy`. It lets the controller change only apps it owns. Consent takes a Global Administrator or Application Administrator.

   ```bash
   az ad app permission add --id <appId> \
     --api 00000003-0000-0000-c000-000000000000 \
     --api-permissions 18a4783c-866b-4cc7-a460-3d5e5662c884=Role
   az ad app permission admin-consent --id <appId>
   ```

2. Check that Entra saved the grant, because `admin-consent` can report success early. An empty `value: []` means wait and check again.

   ```bash
   az rest --method GET \
     --url "https://graph.microsoft.com/v1.0/servicePrincipals/<sp-object-id>/appRoleAssignments"
   ```

3. Put the client ID and the service principal's object ID in [kustomization.yaml](./kustomization.yaml).
4. Make the service principal an owner of the `platform-temporal` app and of its service principal. Entra lets only an owner add a role to that app or grant it.

## platform-temporal

People and workers sign in to it. Trusts `spiffe://homelab.local/ns/temporal/sa/temporal-web`, the Temporal UI.

- **Application ID URI:** `api://<tenant-id>/platform-temporal`, with version 2 access tokens. Temporal checks both.
- **Redirect URI:** the `TEMPORAL_AUTH_CALLBACK_URL` in [temporal.yaml](../argocd/temporal.yaml).
- **Scope:** `Temporal.Use`, also listed under the app's own API permissions, because the UI asks for `.default`.
- **Assignment required:** yes, so only people and apps with a role get a token.
- **Role:** `Temporal.temporal-system.admin`, for applications and users. Matt and `platform-temporal-namespace-controller` hold it.

## platform-temporal-namespace-controller

That controller signs in as it. Trusts `spiffe://homelab.local/ns/temporal-namespace-controller/sa/temporal-namespace-controller`.
