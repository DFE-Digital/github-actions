# PostgreSQL Pod-based List Backups

List the PostgreSQL backup files held in Azure Blob Storage using a temporary db-tools pod running inside AKS. The action runs `make ci <environment> aks_db_job_list_backups` in the calling repository, so the caller's Makefile must provide the `ci` and `aks_db_job_list_backups` targets ((see [postgres-tools.md](https://github.com/DFE-Digital/teacher-services-cloud/devops-scripts/makefiles/postgres-tools.md)).(#using-the-scripts-from-makefiles)).

The backup names are written to the job log. Use them as the `backup-file` input of `postgres-podbased-restore-backup`. The operation scripts clean up the pod and SAS secret when they complete.

Related actions: `postgres-podbased-backup` and `postgres-podbased-restore-backup`.

## What the action does

1. Checks out the calling repository.
2. Logs in to Azure (`azure/login`) with the supplied client, tenant and subscription IDs.
3. Installs `kubectl` and configures the kubelogin environment.
4. Runs `make ci <environment> aks_db_job_list_backups`.
5. Sends a Teams notification ("Postgres List Backups Failed") if the job fails. No notification is sent on success.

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
| `environment` | Environment whose backups are listed; passed to `make ci` | Yes |
| `teams-webhook-url` | Webhook for the destination Teams channel | No |
| `service` | Name of the service, used in Teams notification messages | No |

## Outputs

None. Results are written to the job log.

## Example

```yaml
name: PostgreSQL - List backups

on:
  workflow_dispatch:
    inputs:
      environment:
        required: true
        type: environment

permissions:
  id-token: write

jobs:
  list-backups:
    name: PostgreSQL List Backups
    runs-on: ubuntu-latest
    concurrency: backup_restore_action_${{ inputs.environment }}
    environment:
      name: ${{ inputs.environment }}

    steps:
      - uses: DFE-Digital/github-actions/postgres-podbased-list-backup@<pinned-commit-sha>
        with:
          azure-client-id: ${{ secrets.AZURE_CLIENT_ID }}
          azure-subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
          azure-tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          environment: ${{ inputs.environment }}
          service: ${{ vars.TEAMS_MSG_SERVICE_NAME || github.repository }}
          teams-webhook-url: ${{ secrets.TEAMS_WEBHOOK_URL }}
```
