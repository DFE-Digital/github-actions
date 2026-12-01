# PostgreSQL Tools

Back up, list, and restore PostgreSQL databases using a temporary tools pod in AKS. The scripts in `scripts/` are shared by this composite action and the Makefile integrations in the consumer repositories.

Supported operations:

- `backup` - Create a PostgreSQL backup and upload it to Azure Blob Storage.
- `list-backups` - List backup files in Azure Blob Storage.
- `restore` - Restore a backup to the database configured in the application's deployment.
- `restore-custom` - Restore a backup to a specified PostgreSQL server and database.

The action creates a temporary db-tools pod and runs the requested operation. The operation scripts clean up the pod and SAS secret when they complete. The caller must authenticate to Azure before invoking the action.

## Permissions and authentication

For GitHub Actions OIDC, grant the workflow:

```yaml
permissions:
  id-token: write
```

Log in to Azure in a preceding step using the same client, tenant, and subscription IDs passed to the action.

## Inputs

| Input | Description | Required |
| --- | --- | --- |
| `operation` | `backup`, `list-backups`, `restore`, or `restore-custom` | Yes |
| `azure-client-id` | Azure client ID used to configure kubelogin | Yes |
| `azure-subscription-id` | Azure subscription ID | Yes |
| `azure-tenant-id` | Azure tenant ID | Yes |
| `cluster-name` | Target AKS cluster name | Yes |
| `cluster-rg` | Resource group containing the AKS cluster | Yes |
| `namespace` | Kubernetes namespace containing the application deployment | Yes |
| `storage-account-name` | Azure storage account for database backups | Yes |
| `deployment-name` | Application deployment used to discover its database secret | Yes |
| `db-tools-pod-name` | Name for the temporary PostgreSQL tools pod | Yes |
| `container-name` | Azure Blob Storage container | Yes |
| `restore-file` | Backup file to restore; required for both restore operations | No |
| `destination-server` | Destination PostgreSQL server for `restore-custom` | No |
| `destination-database` | Destination database for `restore-custom` | No |

For `restore-custom`, provide both destination inputs. The target server and database must already exist.

## Output

- `backup_filename` - Name of the backup blob created by the `backup` operation.

## Example: backup

```yaml
permissions:
  id-token: write

steps:
  - uses: actions/checkout@v7

  - uses: azure/login@v3
    with:
      client-id: ${{ secrets.AZURE_CLIENT_ID }}
      tenant-id: ${{ secrets.AZURE_TENANT_ID }}
      subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}

  - uses: DFE-Digital/github-actions/postgres-tools@<pinned-commit-sha>
    with:
      azure-client-id: ${{ secrets.AZURE_CLIENT_ID }}
      azure-subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
      azure-tenant-id: ${{ secrets.AZURE_TENANT_ID }}
      operation: backup
      cluster-name: ${{ vars.AKS_CLUSTER_NAME }}
      cluster-rg: ${{ vars.AKS_CLUSTER_RESOURCE_GROUP }}
      namespace: ${{ vars.APP_NAMESPACE }}
      storage-account-name: ${{ vars.POSTGRES_BACKUP_STORAGE_ACCOUNT }}
      deployment-name: ${{ vars.APP_DEPLOYMENT_NAME }}
      db-tools-pod-name: ${{ vars.DB_TOOLS_POD_NAME }}
      container-name: database-backup
```

For listing, set `operation: list-backups`. For a regular restore, set `operation: restore` and provide `restore-file`. For a custom restore, use `operation: restore-custom` and also provide `destination-server` and `destination-database`.

## Using the scripts from Makefiles

The action and Makefile callers run the same scripts from this directory. A Makefile should fetch a **full commit SHA** of `DFE-Digital/github-actions` into a cache (the example repositories pin `POSTGRES_TOOLS_REF`), then set up Azure/Kubernetes credentials and call the scripts with their required environment variables.

The common operation flow is:

1. `create-backup-secret.sh` with `STORAGE_ACCOUNT_NAME`, `CONTAINER_NAME`, `NAMESPACE`, `EXPIRY`, `SAS_PERMISSIONS`, and `BLOB_URL`.
2. `create-db-tools-pod.sh` with `NAMESPACE`, `DB_TOOLS_POD_NAME`, `SECRET_REF_NAME`, and `TEMPLATE_FILE`.
3. One of `db-backup.sh`, `db-list-backups.sh`, `db-restore.sh`, or `db-restore-custom-target.sh`, with `NAMESPACE` and `DB_TOOLS_POD_NAME`. The custom restore script also requires `DESTINATION_SERVER` and `DESTINATION_DATABASE`.

Each operation script cleans up the temporary pod and SAS secret by default. Set `CLEANUP_DB_TOOLS_POD=false` only when intentionally retaining the pod for an interactive session, and use `cleanup-db-tools-pod.sh` when finished.

The shared scripts require Bash, Azure CLI, `kubectl`, `jq`, `envsubst`, and Python 3 on the runner. PostgreSQL client tools and `azcopy` run inside the tools pod.
