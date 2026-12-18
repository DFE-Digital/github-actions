# PostgreSQL tools

The PostgreSQL tools create, list, and restore database backups using a temporary
pod in AKS. The pod runs `pg_dump`, `psql`, and AzCopy, keeping database traffic
and uploads in the Azure data plane.

The implementation is shared by:

- the `postgres-tools` composite action;
- the related pod-based backup, list-backup, and restore actions;
- Makefile targets in consumer repositories.

## Operations

| Operation | Make target | Behaviour |
| --- | --- | --- |
| Backup | `aks_db_job_backup` | Dumps the configured database and uploads it to Blob Storage. |
| List backups | `aks_db_job_list_backups` | Lists backups in the configured container. |
| Restore | `aks_db_job_restore` | Downloads a backup and restores the configured deployment database. |
| Restore to another database | `aks_db_job_restore_custom` | Restores a backup to an existing destination server and database. |
| Interactive | `aks_db_job_interactive_new` | Creates a pod and opens a shell. |

Standard operations use one pod in the namespace. If a pod with the configured
name already exists, the operation stops and instructs the caller to join or
remove it. Completed operations remove the pod and `backup-sas` secret unless
they are intentionally run in interactive mode.

## Composite action

The composite action derives cluster and storage configuration from
`global_config/<environment>.sh` and the environment's Terraform variables file.
It then creates the tools pod and runs the selected operation.

Pin action usage to a commit SHA in production workflows.

### Inputs

| Input | Required | Description |
| --- | --- | --- |
| `operation` | Yes | `backup`, `list-backups`, `restore`, or `restore-custom`. |
| `azure-client-id` | Yes | Azure client ID used to configure AKS access. |
| `azure-subscription-id` | Yes | Azure subscription ID. |
| `azure-tenant-id` | Yes | Azure tenant ID. |
| `service-name` | Yes | Service deployment name component. |
| `service-short` | Yes | Short service code used in the storage account name. |
| `environment` | Yes | Environment name, for example `test` or `production`. |
| `tf-vars-path` | Yes | Directory containing the environment's `*.tfvars.json` files. |
| `resource-prefix` | Yes | Azure resource prefix, for example `s189t01`. |
| `restore-file` | Restore operations | Blob filename to restore. |
| `destination-server` | Custom restore | Existing PostgreSQL server. |
| `destination-database` | Custom restore | Existing PostgreSQL database. |

The action requires `kubectl`, Azure CLI authentication, and access to the
target cluster. For GitHub Actions OIDC, grant the workflow:

```yaml
permissions:
  id-token: write
```

## Makefile integration

Consumer Makefiles should fetch the PostgreSQL tools scripts from a pinned commit
of this repository. The standard Makefile fragment is
`makefile/postgres-tools.mk`; `makefile/postgres-tools-stub.tpl` provides the
block that consumer repositories can include.

Set at least:

- `NAMESPACE`
- `DEPLOYMENT_NAME`
- `SERVICE_SHORT`
- `AZURE_RESOURCE_PREFIX`
- `POSTGRES_TOOLS_REF`
- `get-cluster-credentials`

Example targets:

```sh
make <environment> aks_db_job_backup
make <environment> aks_db_job_list_backups
make <environment> aks_db_job_restore RESTORE_FILE=<backup-file-name>
make <environment> aks_db_job_restore_custom \
  RESTORE_FILE=<backup-file-name> \
  DESTINATION_SERVER=<server> \
  DESTINATION_DATABASE=<database>
```

Interactive targets:

```sh
make <environment> aks_db_job_interactive_new
make <environment> aks_db_job_interactive_join
make <environment> aks_db_job_cleanup
```

`aks_db_job_interactive_new` creates a pod with read/list access to the backup
container. Use `aks_db_job_cleanup` when finished. Do not run standard operations
while a pod with the same name is present.

## Script flow

The scripts use these environment variables:

1. `create-backup-secret.sh`
   - `STORAGE_ACCOUNT_NAME`
   - `CONTAINER_NAME`
   - `NAMESPACE`
   - `EXPIRY`
   - `SAS_PERMISSIONS`
   - `BLOB_URL` (optional container or object URL)
2. `create-db-tools-pod.sh`
   - `NAMESPACE`
   - `DB_TOOLS_POD_NAME`
   - `SECRET_REF_NAME`
   - `TEMPLATE_FILE`
3. Operation script
   - `NAMESPACE`
   - `DB_TOOLS_POD_NAME`
   - `DESTINATION_SERVER` and `DESTINATION_DATABASE` for custom restore

The operation scripts set cleanup to `true` by default. Set
`CLEANUP_DB_TOOLS_POD=false` only when the pod must remain for interactive use,
then run `cleanup-db-tools-pod.sh`.

Runner prerequisites are Bash, Azure CLI, `kubectl`, `jq`, `envsubst`, and
Python 3. The tools pod includes PostgreSQL client tools and AzCopy.

## Consuming repository workflows

Ready-made workflow templates are in `templates/`:

- `postgresql-backup.yml`
- `postgresql-list-backups.yml`
- `postgresql-restore.yml`

The workflows are designed for the pod-based actions in this repository rather
than the composite action directly.

## Maintaining consumer repositories

`update/repos.csv` contains one repository name and test environment per row:

```csv
repo,test_env
your-consumer-repository,test
```

Repository folders are resolved beside this repository, or beneath `BASE_DIR`
when it is set.

Update workflow and Makefile templates:

```sh
./postgres-tools/update/update-repos.sh \
  -b <branch> \
  -m "<commit message>"
```

Useful flags:

- `-s` squashes commits on the target branch into one commit.
- `-p` creates or updates an open pull request. The pull request title is the
  first line of `update/pull-request.md`; the remaining text is the body.

Test updated repositories:

```sh
./postgres-tools/update/test-repos.sh
```

The test runs
`make <test_env> postgres-tools-action-inputs` in every listed repository. Each
Makefile must print exactly the seven expected non-empty `key=value` lines.
Failures are reported together and produce a non-zero exit code.

Both maintenance scripts write date-stamped reports beneath `update/reports/`.
Set `REPORT_DIR` in the script to change the destination.

## Troubleshooting

### Pod already exists

Join the pod or remove it:

```sh
make <environment> aks_db_job_interactive_join
make <environment> aks_db_job_cleanup
```

### WSL reports CRLF line-ending errors

Check and convert affected shell scripts:

```sh
file scripts/<filename>.sh
sed -i 's/\r$//' scripts/<filename>.sh
```

To convert all shell scripts that contain CRLF line endings:

```sh
find scripts -name "*.sh" -exec grep -Il $'\r' {} + | xargs sed -i 's/\r$//'
```
