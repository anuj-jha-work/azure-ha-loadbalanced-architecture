#!/usr/bin/env bash
# ==============================================================================
# NexusCloud Enterprise Portal - Azure Infrastructure Teardown Script
# ==============================================================================
# Deletes the entire Resource Group asynchronously to stop all cloud charges.
# ==============================================================================

set -euo pipefail

RESOURCE_GROUP="${RESOURCE_GROUP:-rg-ha-loadbalancer-prod}"

echo "==> Initiating asynchronous deletion of Resource Group: ${RESOURCE_GROUP}"
az group delete -n "${RESOURCE_GROUP}" --yes --no-wait
echo "==> Deletion requested. Monitor progress with: az group show -n ${RESOURCE_GROUP}"
