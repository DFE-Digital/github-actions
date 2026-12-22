# PostgreSQL Pod-based Restore Backup

Restore a PostgreSQL backup using a temporary db-tools pod running inside AKS. The action runs one of two targets in the calling repository's Makefile (see [Using the scripts from Makefiles](#using-the-scripts-from-makefiles)):

- **Custom restore** - when both `destination-server` and `destination-database` are non-empty: `make ci <environment> aks_db_job_restore_custom DESTINATION_SERVER=<server> DESTINATION_DATABASE=<database>`. The target server and database must already exist.
- **Standard restore** - otherwise: `make ci <environment> aks_db_job_restore`, which restores to the database configured in the application's deployment.

The operation scripts clean up the pod and SAS secret when they complete.

Related actions: `postgres-podbased-backup` and `postgres-podbased-list-backup` (use it to find a backup name).

## What the action does

1. Validates `backup-file`, `destination-database` and `destination-server` (see [Input validation](#input-validation)).
2. Checks out the calling repository.
3. Logs in to Azure (`azure/login`) with the supplied client, tenant and subscription IDs.
4. Installs `kubectl` and configures the kubelogin environment.
5. Runs the custom or standard restore as described above.
6. Sends a Teams notification on failure ("Postgres Restore Failed") and on success ("Postgres Restore Succeeded") using `send-to-teams-channel`.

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
| `environment` | Environment to restore; passed to `make ci` | Yes |
| `backup-file` | Backup file to restore | No (but validated; see below) |
| `destination-server` | Target PostgreSQL server for the custom restore | No |
| `destination-database` | Target PostgreSQL database for the custom restore | No |
| `teams-webhook-url` | Webhook for the destination Teams channel | No |
| `service` | Name of the service, used in Teams notification messages | No |

Provide `destination-server` and `destination-database` together. If only one is set, the action falls back to the standard restore.

## Input validation

Validation runs before any Azure login, and fails the job with an error annotation if a rule is broken.

- `backup-file` - starts with a letter or digit, contains only letters, digits, `.`, `_` or `-`, is at most 100 characters, and ends in `.gz`.
- `destination-database` and `destination-server` - may be empty (the standard restore is used); when set, 1 to 63 characters, lowercase letters, digits or `-`, starting and ending with a letter or digit.

`backup-file` is currently only validated and logged; the action does not pass it to `make`, so the Makefile target must obtain the file name some other way (for example `RESTORE_FILE`).

An empty `backup-file` still fails validation.

## Outputs

None.

## Example

```yaml
name: PostgreSQL - Restore

on:
  workflow_dispatch:
    inputs:
      environment:
        required: true
        type: environment
      backup-file:
        description: Backup file to restore
        required: true
        type: string
      destination-server:
        description: Target PostgreSQL server for the custom restore
        required: false
        type: string
      destination-database:
        description: Target PostgreSQL database for the custom restore
        required: false
        type: string

permissions:
  id-token: write

jobs:
  restore:
    name: PostgreSQL Restore
    runs-on: ubuntu-latest
    concurrency: backup_restore_action_${{ inputs.environment }}
    environment:
      name: ${{ inputs.environment }}

    steps:
      - uses: DFE-Digital/github-actions/postgres-podbased-restore-backup@<pinned-commit-sha>
        with:
          azure-client-id: ${{ secrets.AZURE_CLIENT_ID }}
          azure-subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
          azure-tenant-id: ${{ secrets.AZURE_TENANT_ID }}
          environment: ${{ inputs.environment }}
          backup-file: ${{ inputs.backup-file }}
          destination-database: ${{ inputs.destination-database }}
          destination-server: ${{ inputs.destination-server }}
          service: ${{ vars.TEAMS_MSG_SERVICE_NAME || github.repository }}
          teams-webhook-url: ${{ secrets.TEAMS_WEBHOOK_URL }}
```
