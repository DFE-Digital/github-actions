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

A ready-made workflow is available at `postgres-tools/templates/postgresql-restore.yml`.

## Using the scripts from Makefiles

The action and Makefile callers run the same scripts from this directory. A Makefile should fetch a **full commit SHA** of `DFE-Digital/github-actions` into a cache (the example repositories pin `POSTGRES_TOOLS_REF`), then set up Azure/Kubernetes credentials and call the scripts with their required environment variables.

Rather than copying the recipes, service Makefiles can include `templates/Makefile-standard` from the fetched cache. Define the service variables (`NAMESPACE`, `DEPLOYMENT_NAME`, `SERVICE_SHORT`, `AZURE_RESOURCE_PREFIX`) and the `get-cluster-credentials` target, set `POSTGRES_TOOLS_REF` (a branch or tag) and add a rule that clones the repository to `$(POSTGRES_TOOLS_CACHE_DIR)` followed by `-include $(POSTGRES_TOOLS_CACHE_DIR)/postgres-tools/templates/Makefile-standard`. GNU make builds the missing include and restarts. Run `make postgres-tools-fetch` to refresh the cached copy. See `templates/Makefile-service-specific` and the consumer repositories for examples.

The common operation flow is:

1. `create-backup-secret.sh` with `STORAGE_ACCOUNT_NAME`, `CONTAINER_NAME`, `NAMESPACE`, `EXPIRY`, `SAS_PERMISSIONS`, and `BLOB_URL`.
2. `create-db-tools-pod.sh` with `NAMESPACE`, `DB_TOOLS_POD_NAME`, `SECRET_REF_NAME`, and `TEMPLATE_FILE`.
3. One of `db-backup.sh`, `db-list-backups.sh`, `db-restore.sh`, or `db-restore-custom-target.sh`, with `NAMESPACE` and `DB_TOOLS_POD_NAME`. The custom restore script also requires `DESTINATION_SERVER` and `DESTINATION_DATABASE`.

Each operation script cleans up the temporary pod and SAS secret by default. Set `CLEANUP_DB_TOOLS_POD=false` only when intentionally retaining the pod for an interactive session, and use `cleanup-db-tools-pod.sh` when finished.

The shared scripts require Bash, Azure CLI, `kubectl`, `jq`, `envsubst`, and Python 3 on the runner. PostgreSQL client tools and `azcopy` run inside the tools pod.

## Using AKS dynamically created Pod to run DB Backups and Restores

### Overview
This pod definition allows for use of an AKS pod to handle specific database related operations that are proving unreliable via Github runners, namely backup (and restore) of large databases. This should work around what are likely network \ connectivity issues between Github runners and the target resources by keeping all actions within the Azure data plane.

There are various assumptions and limitations implicit from the design of these operations:
Single instance of the pod per namespace - with the expectation this pod will typically be used for DB backup or restore operations a single instance is assumed and checked for before standard operations.

Limited access from the pod - by default a limited life SAS token is passed to the pod granting access only to the database backup container.

Limited tooling - Only AzCopy and Postgres client tools are installed, no Az CLI.

For standard backup \ restore operations the pod is run interactively which will feed back operations and errors to the user or Github runner/

### Operation

#### Standard Environment Backup

For Test or Production Cluster:
`make <Environment> aks_db_job_backup`

For development cluster:
`make <Environment> aks_db_job_backup PR_NUMBER=<PR Number> CLUSTER=<Cluster Name, eg cluster4> `

#### Standard Environment Restore (to primary database)

For Test or Production Cluster:
`make <Environment> aks_db_job_restore` RESTORE_FILE=<Filename, eg postgres-backup-2026-08-11_094602.sql>

For development cluster:
`make <Environment> aks_db_job_restore PR_NUMBER=<PR Number> CLUSTER=<Cluster Name, eg cluster4> ` RESTORE_FILE=<Filename, eg postgres-backup-2026-08-11_094602.sql>

#### Interactive Use of Pod

##### Connecting to an existing pod (eg when there has been an error in a backup \ restore job)

For Test or Production Cluster:
`make <Environment> aks_db_job_interactive_join`

For development cluster:
`make <Environment> aks_db_job_interactive_join PR_NUMBER=<PR Number> CLUSTER=<Cluster Name, eg cluster4> `

##### Creating a new pod

For Test or Production Cluster:
`make <Environment> aks_db_job_interactive_new`

For development cluster:
`make <Environment> aks_db_job_interactive_new PR_NUMBER=<PR Number> CLUSTER=<Cluster Name, eg cluster4> `

##### Killing (backup \ restore related) Pods

A choice has been made to limit the pod to a single instance per namespace to prevent duplicate actions. The pod created to handle the backup should be killed after completion but if it errors it is likely to not complete this step. In this case it should manually be killed off (or used for investigation and then killed). If a pod is manually created it will not be automatically killed, this will need to be done manually.

For Test or Production Cluster:
`make <Environment> aks_db_job_backup`

For development cluster:
`make <Environment> aks_db_job_backup PR_NUMBER=<PR Number> CLUSTER=<Cluster Name, eg cluster4> `

### Non-Standard Operation

Currently non-standard operations such a backing up a PTR will need to be run via an interactive pod.

#### Backups of non-standard Servers (eg PTRs)

1. Get the current DATABASE_URL while connected to a pod `echo $DATABASE_URL`
2. Change the server name to the PTR version and export it back out for use in later commands...
`export DATABASE_URL="postgres://postgres:<existing password>@<ptr name>.postgres.database.azure.com:5432/<database>?sslmode=require"`
3. Run pg_dump, either use the same command as in the backup script or customise it to suit the use case eg

```
pg_dump \
  -d "$DATABASE_URL" \
  -E utf8 \
  --clean \
  --compress=1 \
  --if-exists \
  --no-owner \
  --verbose \
  --no-password \
  -f pg_backup.gz \
  2>&1 | tee pg_dump.log
```

4. Obtain a SAS URL with create permission for the target storage account, EXPORT SAS_TOKEN=="<token>" (the default for an interactive session is read only).

5. Join with the blob url and backup file name (pick a new name based on data time, postgres-backup-2026-08-24_082726.sql), `https://<storage account>.blob.core.windows.net/<container name>/<backup filename>?<SAS Token>, export to a environment variable, eg export `AZURE_STORAGE_SAS_URL=<URL+SAS>`

5. Use AzCopy to copy the backup file to the storage account
```
    azcopy cp ./pg_backup.gz "$AZURE_STORAGE_SAS_URL"
```

### Troubleshooting

Adding VERBOSE=1 to the command will show select variables values that may be of interest in troubleshooting as well as echo the commands from the makefile. eg `make <Environment> aks_db_job_interactive_join VERBOSE=1`

#### CRLF Issues running on Windows WSL
Typical errors will be something like:
```
: invalid option nameup-secret.sh: line 2: set: pipefail
make: *** [Makefile:482: aks_db_job_prepare_interactive] Error 2
```
By default git converts line endings based on the OS and direction (eg on checkout to Windows, CRLF are used which are converted to LF on push to remote). This is generally good but does mean bash (or other) scripts running on WSL will likely fail with errors along the lines of the above.
As we typically want the standard git behaviour the best option seems to be to explicitly change the line endings for script files as required.
Test with `file scripts/<filename.sh>` if you see `shell script, ASCII text executable, with CRLF line terminators` then you'll need to convert it.

This command will handle a single file.
```
sed -i 's/\r$//' scripts/<filename.sh>
```

This modifies files that actually contain CRLF line endings, avoiding unnecessary file changes.
```
find ./scripts -name "*.sh" -exec grep -Il $'\r' {} + | xargs sed -i 's/\r$//'
```
