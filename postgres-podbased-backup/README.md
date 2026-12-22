# PostgreSQL Pod-based Backup

Create a PostgreSQL backup using a temporary db-tools pod running inside AKS. The action runs `make ci <environment> aks_db_job_backup` in the calling repository, so the caller's Makefile must provide the `ci` and `aks_db_job_backup` targets (see [Using the scripts from Makefiles](#using-the-scripts-from-makefiles)).

The pod creates the backup inside the Azure data plane and uploads it to Azure Blob Storage. The operation scripts clean up the pod and SAS secret when they complete.

Related actions: `postgres-podbased-list-backup` and `postgres-podbased-restore-backup`.

## What the action does

1. Checks out the calling repository.
2. Logs in to Azure (`azure/login`) with the supplied client, tenant and subscription IDs.
3. Installs `kubectl` and configures the kubelogin environment.
4. Runs `make ci <environment> aks_db_job_backup`.
5. Sends a Teams notification on failure ("Postgres Backup Failed") and on success ("Postgres Backup Succeeded") using `send-to-teams-channel`.

## Permissions and authentication

For GitHub Actions OIDC, grant the workflow:

```yaml
permissions:
  id-token: write
```

The action performs the Azure login itself, so no preceding login step is needed.

## Inputs

| Input | Description | Required |
| --- | --- | --- |
| `azure-client-id` | Azure client ID | Yes |
| `azure-subscription-id` | Azure subscription ID | Yes |
| `azure-tenant-id` | Azure tenant ID | Yes |
| `environment` | Environment to back up; passed to `make ci` | Yes |
| `teams-webhook-url` | Webhook for the destination Teams channel | No |
| `service` | Name of the service, used in Teams notification messages | No |

## Outputs

- `backup_filename` - Declared as the filename of the created backup. The action does not currently set this value, because it references a step id (`execute_operation`) that does not exist in the action.

## Example

```yaml
name: PostgreSQL - Backup

on:
  workflow_dispatch:
    inputs:
      environment:
        required: true
        type: environment

permissions:
  id-token: write

jobs:
  backup:
    name: PostgreSQL Backup
    runs-on: ubuntu-latest
    concurrency: backup_restore_action_${{ inputs.environment }}
    environment:
      name: ${{ inputs.environment }}

    steps:
      - uses: DFE-Digital/github-actions/postgres-podbased-backup@<pinned-commit-sha>
        with:
          azure-client-id: ${{ secrets.AZURE_CLIENT_ID }}
          azure-subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
          azure-tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          environment: ${{ inputs.environment }}
          service: ${{ vars.TEAMS_MSG_SERVICE_NAME || github.repository }}
          teams-webhook-url: ${{ secrets.TEAMS_WEBHOOK_URL }}
```
