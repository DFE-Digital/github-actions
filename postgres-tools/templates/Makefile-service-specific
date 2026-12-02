##############################################################################
# Postgres tools variable definitions, service specific
##############################################################################

# Typically one of:
NAMESPACE = $(shell jq -r '.namespace' terraform/application/config/$(CONFIG).tfvars.json)
NAMESPACE = $(shell jq -r '.namespace' terraform/application/config/$(CONFIG)/variables.tfvars.json)

# Some services use RESOURCE_NAME_PREFIX, convert to AZURE_RESOURCE_PREFIX and leave the original (for this change)
AZURE_RESOURCE_PREFIX ?= $(RESOURCE_NAME_PREFIX)

# We're ignoring PR deployment names with this config at present, other recipes derive via  ${SERVICE_NAME}-${DSUFFIX} where PR is added
DEPLOYMENT_NAME ?= ${SERVICE_NAME}-${CONFIG}
