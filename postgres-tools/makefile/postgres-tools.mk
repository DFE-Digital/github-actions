##############################################################################
# Postgres tools variable definitions, standard, set if not already set
##############################################################################

DB_TOOLS_POD_NAME ?= ${DEPLOYMENT_NAME}-postgres-db-tools-pod
# Should we look this up from state? Need to account for 1st use if we do that.
BACKUP_STORAGE_ACCOUNT_NAME ?= ${AZURE_RESOURCE_PREFIX}${SERVICE_SHORT}dbbkp${CONFIG_SHORT}sa
# We could (and should?) use a release version or tag or commit SHA for the postgres-tools scripts, but for now we will just use master.
POSTGRES_TOOLS_REF ?= master
POSTGRES_TOOLS_REPOSITORY ?= https://github.com/DFE-Digital/github-actions.git
POSTGRES_TOOLS_CACHE_DIR ?= $(CURDIR)/tmp/postgres-tools
POSTGRES_TOOLS_SCRIPTS_DIR = $(POSTGRES_TOOLS_CACHE_DIR)/postgres-tools/scripts
POSTGRES_TOOLS_TEMPLATE_FILE = $(POSTGRES_TOOLS_CACHE_DIR)/postgres-tools/templates/db-pod.yaml.tpl
export POSTGRES_TOOLS_REF POSTGRES_TOOLS_REPOSITORY POSTGRES_TOOLS_CACHE_DIR POSTGRES_TOOLS_SCRIPTS_DIR

##############################################################################



##############################################################################
# DB pod related tasks for backup and restore, start
##############################################################################

RESTORE_SAS_PERMISSIONS=r
INTERACTIVE_SAS_PERMISSIONS=rl
BACKUP_SAS_PERMISSIONS=cw

.PHONY: postgres-tools-fetch
postgres-tools-fetch:
	rm -rf ${POSTGRES_TOOLS_CACHE_DIR}
	git -c advice.detachedHead=false clone --depth=1 --single-branch --branch ${POSTGRES_TOOLS_REF} ${POSTGRES_TOOLS_REPOSITORY} ${POSTGRES_TOOLS_CACHE_DIR}

.PHONY: \
	aks_db_job_backup \
	aks_db_job_list_backups \
	aks_db_job_restore \
	aks_db_job_restore_custom \
	aks_db_job_interactive_new \
	aks_db_job_interactive_join \
	aks_db_job_cleanup

.NOTPARALLEL: aks_db_job_backup aks_db_job_list_backups aks_db_job_restore aks_db_job_restore_custom aks_db_job_interactive_new

aks_db_job_backup: aks_db_job_check_single_pod aks_db_job_prepare_backup aks_db_job_create_pod ## Back up the configured PostgreSQL database
	@NAMESPACE="$(NAMESPACE)" \
	DB_TOOLS_POD_NAME="$(DB_TOOLS_POD_NAME)" \
	CLEANUP_DB_TOOLS_POD=true \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/db-backup.sh"

aks_db_job_list_backups: aks_db_job_check_single_pod aks_db_job_prepare_interactive aks_db_job_create_pod ## List available PostgreSQL backups
	@NAMESPACE="$(NAMESPACE)" \
	DB_TOOLS_POD_NAME="$(DB_TOOLS_POD_NAME)" \
	CLEANUP_DB_TOOLS_POD=true \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/db-list-backups.sh"

aks_db_job_restore: aks_db_job_check_single_pod aks_db_job_prepare_restore aks_db_job_create_pod ## Restore a backup to the configured PostgreSQL database
	@NAMESPACE="$(NAMESPACE)" \
	DB_TOOLS_POD_NAME="$(DB_TOOLS_POD_NAME)" \
	CLEANUP_DB_TOOLS_POD=true \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/db-restore.sh"

aks_db_job_restore_custom: aks_db_job_check_single_pod aks_db_job_prepare_restore aks_db_job_create_pod ## Restore a backup to a custom PostgreSQL database
	@NAMESPACE="$(NAMESPACE)" \
	DB_TOOLS_POD_NAME="$(DB_TOOLS_POD_NAME)" \
	DESTINATION_SERVER="$(DESTINATION_SERVER)" \
	DESTINATION_DATABASE="$(DESTINATION_DATABASE)" \
	CLEANUP_DB_TOOLS_POD=true \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/db-restore-custom-target.sh"

aks_db_job_interactive_new: \
	aks_db_job_check_single_pod \
	aks_db_job_prepare_interactive \
	aks_db_job_create_pod \
	aks_db_job_interactive_join

aks_db_job_interactive_join:
	kubectl exec -it \
		-n $(NAMESPACE) \
		$(DB_TOOLS_POD_NAME) \
		-- /bin/bash

aks_db_job_cleanup: postgres-tools-fetch
	@NAMESPACE="$(NAMESPACE)" \
	DB_TOOLS_POD_NAME="$(DB_TOOLS_POD_NAME)" \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/cleanup-db-tools-pod.sh"

##############################################################################
# Common configuration
# Notes
# date function differs mac to linux, so using python3 to get UTC time in ISO format
##############################################################################

aks_db_job_set_common_vars: get-cluster-credentials postgres-tools-fetch
	$(eval DSUFFIX=$(if $(PR_NUMBER),-pr-$(PR_NUMBER),-$(CONFIG)))
	$(eval STORAGE_ACCOUNT_NAME=${AZURE_RESOURCE_PREFIX}${SERVICE_SHORT}dbbkp${CONFIG_SHORT}sa)
	$(eval CONTAINER_NAME=database-backup)
	$(eval SAS_VALID_HOURS=2)
	$(eval TODAY=$(shell date +"%F_%H%M%S"))
	$(eval EXPIRY=$(shell python3 -c 'from datetime import datetime,timedelta,timezone; print((datetime.now(timezone.utc)+timedelta(hours=$(SAS_VALID_HOURS))).strftime("%Y-%m-%dT%H:%MZ"))'))

	$(call debug,Namespace: $(NAMESPACE))
	$(call debug,Deployment: $(DEPLOYMENT_NAME))
	$(call debug,Storage Account: $(STORAGE_ACCOUNT_NAME))
	$(call debug,Container: $(CONTAINER_NAME))

##############################################################################
# Backup
##############################################################################

aks_db_job_prepare_backup: aks_db_job_set_common_vars
	$(eval JOB_NAME=postgres-backup-$(TODAY))
	$(eval BLOB_URL=https://$(STORAGE_ACCOUNT_NAME).blob.core.windows.net/$(CONTAINER_NAME)/$(JOB_NAME).sql)

	@STORAGE_ACCOUNT_NAME="$(STORAGE_ACCOUNT_NAME)" \
	CONTAINER_NAME="$(CONTAINER_NAME)" \
	NAMESPACE="$(NAMESPACE)" \
	EXPIRY="$(EXPIRY)" \
	BLOB_URL="$(BLOB_URL)" \
	SAS_PERMISSIONS="$(BACKUP_SAS_PERMISSIONS)" \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/create-backup-secret.sh"

##############################################################################
# Restore
##############################################################################

aks_db_job_prepare_restore: aks_db_job_set_common_vars

	$(if $(RESTORE_FILE),,$(error Missing RESTORE_FILE))

	$(eval BLOB_URL=https://$(STORAGE_ACCOUNT_NAME).blob.core.windows.net/$(CONTAINER_NAME)/$(RESTORE_FILE))

	@STORAGE_ACCOUNT_NAME="$(STORAGE_ACCOUNT_NAME)" \
	CONTAINER_NAME="$(CONTAINER_NAME)" \
	NAMESPACE="$(NAMESPACE)" \
	EXPIRY="$(EXPIRY)" \
	BLOB_URL="$(BLOB_URL)" \
	SAS_PERMISSIONS="$(RESTORE_SAS_PERMISSIONS)" \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/create-backup-secret.sh"

##############################################################################
# Interactive
##############################################################################

aks_db_job_prepare_interactive: aks_db_job_set_common_vars
	$(eval BLOB_URL=https://$(STORAGE_ACCOUNT_NAME).blob.core.windows.net/$(CONTAINER_NAME))

	@STORAGE_ACCOUNT_NAME="$(STORAGE_ACCOUNT_NAME)" \
	CONTAINER_NAME="$(CONTAINER_NAME)" \
	NAMESPACE="$(NAMESPACE)" \
	EXPIRY="$(EXPIRY)" \
	BLOB_URL="$(BLOB_URL)" \
	SAS_PERMISSIONS="$(INTERACTIVE_SAS_PERMISSIONS)" \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/create-backup-secret.sh"

##############################################################################
# Pod creation
##############################################################################

aks_db_job_create_pod: SHELL := /bin/bash
aks_db_job_create_pod: postgres-tools-fetch
	$(if $(DB_TOOLS_POD_NAME),,$(error Missing DB_TOOLS_POD_NAME))

	@set -euo pipefail; \
	secret_ref_name=$$(kubectl get deployment "$(DEPLOYMENT_NAME)" -n "$(NAMESPACE)" -o json | jq -er '.spec.template.spec.containers[].envFrom[]?.secretRef?.name // empty' | head -1); \
	if [ -z "$$secret_ref_name" ]; then echo "Unable to determine SECRET_REF_NAME for $(DEPLOYMENT_NAME)" >&2; exit 1; fi; \
	SECRET_REF_NAME="$$secret_ref_name" \
	NAMESPACE="$(NAMESPACE)" \
	DB_TOOLS_POD_NAME="$(DB_TOOLS_POD_NAME)" \
	TEMPLATE_FILE="$(POSTGRES_TOOLS_TEMPLATE_FILE)" \
	bash "$(POSTGRES_TOOLS_SCRIPTS_DIR)/create-db-tools-pod.sh"

##############################################################################
# Safety checks
##############################################################################

aks_db_job_check_single_pod:
	@if kubectl get pod $(DB_TOOLS_POD_NAME) -n $(NAMESPACE) >/dev/null 2>&1; then \
		echo "DB tools pod already exists."; \
		echo "Either:"; \
		echo "  make aks_db_job_interactive_join"; \
		echo "or"; \
		echo "  make aks_db_job_cleanup"; \
		exit 1; \
	fi

##############################################################################
# Export parameters to be used by Postgres tools actions
##############################################################################

.PHONY: postgres-tools-action-inputs
postgres-tools-action-inputs: ## Print resource names for the PostgreSQL tools action
	@set -eu; \
	printf 'cluster_name=%s\n' "${CLUSTER_NAME}"; \
	printf 'cluster_rg=%s\n' "${CLUSTER_RESOURCE_GROUP_NAME}"; \
	printf 'namespace=%s\n' "${NAMESPACE}"; \
	printf 'storage_account_name=%s\n' "${BACKUP_STORAGE_ACCOUNT_NAME}"; \
	printf 'deployment_name=%s\n' "${DEPLOYMENT_NAME}"; \
	printf 'db_tools_pod_name=%s\n' "${DB_TOOLS_POD_NAME}"; \
	printf 'container_name=database-backup\n'

##############################################################################
# DB pod related tasks for backup and restore, end
##############################################################################