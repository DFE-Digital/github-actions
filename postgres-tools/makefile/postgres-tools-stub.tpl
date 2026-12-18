##############################################################################
# start postgres-tools-stub.tpl
# Postgres tools (backup, restore, interactive), shared recipes from DFE-Digital/github-actions, start
# This stub file sets up the necessary environment and fetches the postgres-tools makefile from the specified repository and branch.
# It is intended to be included in a Makefile to provide the necessary targets and recipes for PostgreSQL operations.
# Do not edit this section directly; it is a stub for including the postgres-tools makefile.
##############################################################################

##############################################################################
# This section updates values if they are not already set and will be
# service specific.
# Overide these by adding at the top of the Makefile with explicit sets if needed.
# DO NOT UPDATE HERE!
# eg NAMESPACE = $(shell jq -r '.namespace' terraform/application/config/$(CONFIG)/variables.tfvars.json)
##############################################################################

NAMESPACE ?= $(shell jq -r '.namespace' terraform/application/config/$(CONFIG).tfvars.json)
AZURE_RESOURCE_PREFIX ?= $(RESOURCE_NAME_PREFIX)
# We're ignoring PR deployment names with this config at present, other recipes derive via  ${SERVICE_NAME}-${DSUFFIX} where PR is added
DEPLOYMENT_NAME ?= ${SERVICE_NAME}-${CONFIG}

##############################################################################

POSTGRES_TOOLS_REF ?= 3186-pod-backup-make-generic
POSTGRES_TOOLS_REPOSITORY ?= https://github.com/DFE-Digital/github-actions.git
POSTGRES_TOOLS_CACHE_DIR ?= $(CURDIR)/tmp/infra
POSTGRES_TOOLS_MAKEFILE = $(POSTGRES_TOOLS_CACHE_DIR)/postgres-tools/makefile/postgres-tools.mk

# Only fetch when a postgres tools goal is requested, otherwise use the cached copy if present
ifneq ($(filter aks_db_job_% postgres-tools-%,$(MAKECMDGOALS)),)
$(POSTGRES_TOOLS_MAKEFILE):
	rm -rf $(POSTGRES_TOOLS_CACHE_DIR)
	git -c advice.detachedHead=false clone --depth=1 --single-branch --branch $(POSTGRES_TOOLS_REF) $(POSTGRES_TOOLS_REPOSITORY) $(POSTGRES_TOOLS_CACHE_DIR)
endif

-include $(POSTGRES_TOOLS_MAKEFILE)

##############################################################################
# end postgres-tools-stub.tpl
##############################################################################
