#!/usr/bin/env bash
# ==============================================================================
# NexusCloud Enterprise Portal - Azure Zone-Redundant Infrastructure Deployment
# ==============================================================================
# Provisions:
#   - Resource Group: rg-ha-loadbalancer-prod (centralindia)
#   - NSG: nsg-web-tier (TCP 80 & 22 inbound; default deny-all)
#   - VNet: vnet-prod-ha (10.0.0.0/16) & Subnet: subnet-web (10.0.1.0/24)
#   - Standard Zone-Redundant Static Public IP & Load Balancer (lb-prod-gateway)
#   - HTTP Health Probe (probe-http-80, 5s interval) & LB Rule (rule-http-80)
#   - Azure Storage Account (stghanode15219) & Blob container (shared-assets)
#   - Two Ubuntu 24.04 LTS VMs (Standard_B2ats_v2) across Zones 1 & 2 (no Public IP)
#   - Nginx & NexusCloud HTML portal deployed via az vm run-command
# ==============================================================================

set -euo pipefail

# -----------------------------
# Configuration
# -----------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

RESOURCE_GROUP="${RESOURCE_GROUP:-rg-ha-loadbalancer-prod}"
LOCATION="${LOCATION:-centralindia}"

VNET_NAME="${VNET_NAME:-vnet-prod-ha}"
VNET_CIDR="${VNET_CIDR:-10.0.0.0/16}"
SUBNET_NAME="${SUBNET_NAME:-subnet-web}"
SUBNET_CIDR="${SUBNET_CIDR:-10.0.1.0/24}"
NSG_NAME="${NSG_NAME:-nsg-web-tier}"
SSH_SOURCE_CIDR="${SSH_SOURCE_CIDR:-*}"

PUBLIC_IP_NAME="${PUBLIC_IP_NAME:-pip-lb-prod-gateway}"
DNS_LABEL="${DNS_LABEL:-anuj-ha-cluster-18837}"
LB_NAME="${LB_NAME:-lb-prod-gateway}"
FRONTEND_IP_NAME="${FRONTEND_IP_NAME:-fe-ip-gateway}"
BACKEND_POOL_NAME="${BACKEND_POOL_NAME:-pool-web-nodes}"
PROBE_NAME="${PROBE_NAME:-probe-http-80}"
LB_RULE_NAME="${LB_RULE_NAME:-rule-http-80}"

STORAGE_ACCOUNT="${STORAGE_ACCOUNT:-stghanode15219}"
BLOB_CONTAINER="${BLOB_CONTAINER:-shared-assets}"
META_BLOB_NAME="${META_BLOB_NAME:-cluster-meta.json}"

VM1_NAME="${VM1_NAME:-vm-web-01}"
VM1_ZONE="${VM1_ZONE:-1}"
VM1_PRIVATE_IP="${VM1_PRIVATE_IP:-10.0.1.4}"
VM1_HTML="${REPO_ROOT}/web/node1-index.html"

VM2_NAME="${VM2_NAME:-vm-web-02}"
VM2_ZONE="${VM2_ZONE:-2}"
VM2_PRIVATE_IP="${VM2_PRIVATE_IP:-10.0.1.5}"
VM2_HTML="${REPO_ROOT}/web/node2-index.html"

VM_SIZE="${VM_SIZE:-Standard_B2ats_v2}"
VM_IMAGE="${VM_IMAGE:-Canonical:ubuntu-24_04-lts:server:latest}"
ADMIN_USER="${ADMIN_USER:-azureuser}"

# -----------------------------
# Preflight Checks
# -----------------------------
if ! command -v az >/dev/null 2>&1; then
  echo "Error: Azure CLI ('az') is required but not installed." >&2
  exit 1
fi

for html_file in "${VM1_HTML}" "${VM2_HTML}"; do
  if [[ ! -f "${html_file}" ]]; then
    echo "Error: HTML portal file not found: ${html_file}" >&2
    exit 1
  fi
done

echo "==> Verifying Azure CLI session..."
az account show --output table

# -----------------------------
# 1. Resource Group
# -----------------------------
echo "==> Creating Resource Group: ${RESOURCE_GROUP} (${LOCATION})"
az group create \
  --name "${RESOURCE_GROUP}" \
  --location "${LOCATION}" \
  --output none

# -----------------------------
# 2. Network Security Group (Zero-Trust Inbound Rules)
# -----------------------------
echo "==> Creating Network Security Group: ${NSG_NAME}"
az network nsg create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${NSG_NAME}" \
  --location "${LOCATION}" \
  --output none

echo "==> Adding NSG inbound allow rules for HTTP (80) and SSH (22)"
az network nsg rule create \
  --resource-group "${RESOURCE_GROUP}" \
  --nsg-name "${NSG_NAME}" \
  --name "Allow-HTTP-Inbound" \
  --priority 100 \
  --direction Inbound \
  --access Allow \
  --protocol Tcp \
  --source-address-prefixes "*" \
  --source-port-ranges "*" \
  --destination-address-prefixes "*" \
  --destination-port-ranges 80 \
  --output none

az network nsg rule create \
  --resource-group "${RESOURCE_GROUP}" \
  --nsg-name "${NSG_NAME}" \
  --name "Allow-SSH-Inbound" \
  --priority 110 \
  --direction Inbound \
  --access Allow \
  --protocol Tcp \
  --source-address-prefixes "${SSH_SOURCE_CIDR}" \
  --source-port-ranges "*" \
  --destination-address-prefixes "*" \
  --destination-port-ranges 22 \
  --output none

# -----------------------------
# 3. Virtual Network & Subnet
# -----------------------------
echo "==> Creating VNet (${VNET_NAME}: ${VNET_CIDR}) and Subnet (${SUBNET_NAME}: ${SUBNET_CIDR})"
az network vnet create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${VNET_NAME}" \
  --location "${LOCATION}" \
  --address-prefixes "${VNET_CIDR}" \
  --subnet-name "${SUBNET_NAME}" \
  --subnet-prefixes "${SUBNET_CIDR}" \
  --nsg "${NSG_NAME}" \
  --output none

# -----------------------------
# 4. Standard Zone-Redundant Public IP & Load Balancer
# -----------------------------
echo "==> Creating Static Zone-Redundant Public IP: ${PUBLIC_IP_NAME} (${DNS_LABEL})"
az network public-ip create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${PUBLIC_IP_NAME}" \
  --location "${LOCATION}" \
  --sku Standard \
  --allocation-method Static \
  --zone 1 2 3 \
  --dns-name "${DNS_LABEL}" \
  --output none

echo "==> Creating Standard Load Balancer: ${LB_NAME}"
az network lb create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${LB_NAME}" \
  --location "${LOCATION}" \
  --sku Standard \
  --public-ip-address "${PUBLIC_IP_NAME}" \
  --frontend-ip-name "${FRONTEND_IP_NAME}" \
  --backend-pool-name "${BACKEND_POOL_NAME}" \
  --output none

echo "==> Creating HTTP Health Probe: ${PROBE_NAME} (HTTP :80, 5s interval)"
az network lb probe create \
  --resource-group "${RESOURCE_GROUP}" \
  --lb-name "${LB_NAME}" \
  --name "${PROBE_NAME}" \
  --protocol Http \
  --port 80 \
  --path "/" \
  --interval 5 \
  --threshold 2 \
  --output none

echo "==> Creating Load Balancing Rule: ${LB_RULE_NAME} (TCP :80, Outbound SNAT enabled)"
az network lb rule create \
  --resource-group "${RESOURCE_GROUP}" \
  --lb-name "${LB_NAME}" \
  --name "${LB_RULE_NAME}" \
  --protocol Tcp \
  --frontend-port 80 \
  --backend-port 80 \
  --frontend-ip-name "${FRONTEND_IP_NAME}" \
  --backend-pool-name "${BACKEND_POOL_NAME}" \
  --probe-name "${PROBE_NAME}" \
  --disable-outbound-snat false \
  --idle-timeout 4 \
  --output none

# -----------------------------
# 5. Azure Storage Account & Shared Blob Container
# -----------------------------
echo "==> Creating Azure Storage Account: ${STORAGE_ACCOUNT} (Standard_LRS)"
az storage account create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${STORAGE_ACCOUNT}" \
  --location "${LOCATION}" \
  --sku Standard_LRS \
  --kind StorageV2 \
  --allow-blob-public-access true \
  --min-tls-version TLS1_2 \
  --output none

echo "==> Creating public Blob container '${BLOB_CONTAINER}' and uploading ${META_BLOB_NAME}"
STORAGE_KEY="$(az storage account keys list \
  --resource-group "${RESOURCE_GROUP}" \
  --account-name "${STORAGE_ACCOUNT}" \
  --query "[0].value" \
  --output tsv)"

az storage container create \
  --name "${BLOB_CONTAINER}" \
  --account-name "${STORAGE_ACCOUNT}" \
  --account-key "${STORAGE_KEY}" \
  --public-access blob \
  --output none

META_TMP="$(mktemp)"
trap 'rm -f "${META_TMP}"' EXIT
cat >"${META_TMP}" <<EOF
{
  "portal": "NexusCloud Enterprise Portal",
  "resourceGroup": "${RESOURCE_GROUP}",
  "region": "${LOCATION}",
  "storageAccount": "${STORAGE_ACCOUNT}",
  "loadBalancer": "${LB_NAME}",
  "endpoint": "${DNS_LABEL}.${LOCATION}.cloudapp.azure.com",
  "zones": ["1", "2"],
  "status": "Connected"
}
EOF

az storage blob upload \
  --account-name "${STORAGE_ACCOUNT}" \
  --account-key "${STORAGE_KEY}" \
  --container-name "${BLOB_CONTAINER}" \
  --name "${META_BLOB_NAME}" \
  --file "${META_TMP}" \
  --content-type "application/json" \
  --overwrite \
  --output none

# -----------------------------
# 6. Zone-Redundant Backend NICs, VMs & Nginx Portal Setup
# -----------------------------
deploy_web_node() {
  local vm_name="$1"
  local zone="$2"
  local private_ip="$3"
  local html_file="$4"
  local nic_name="nic-${vm_name}"
  local html_b64

  echo "==> Creating NIC ${nic_name} (Private IP: ${private_ip}, Pool: ${BACKEND_POOL_NAME})"
  az network nic create \
    --resource-group "${RESOURCE_GROUP}" \
    --name "${nic_name}" \
    --location "${LOCATION}" \
    --vnet-name "${VNET_NAME}" \
    --subnet "${SUBNET_NAME}" \
    --private-ip-address "${private_ip}" \
    --network-security-group "${NSG_NAME}" \
    --lb-name "${LB_NAME}" \
    --lb-address-pools "${BACKEND_POOL_NAME}" \
    --output none

  echo "==> Provisioning VM ${vm_name} (${VM_SIZE}) in Availability Zone ${zone} (No Public IP)"
  az vm create \
    --resource-group "${RESOURCE_GROUP}" \
    --name "${vm_name}" \
    --location "${LOCATION}" \
    --zone "${zone}" \
    --size "${VM_SIZE}" \
    --image "${VM_IMAGE}" \
    --nics "${nic_name}" \
    --admin-username "${ADMIN_USER}" \
    --generate-ssh-keys \
    --output none

  echo "==> Installing Nginx and deploying portal page to ${vm_name} via az vm run-command"
  html_b64="$(base64 < "${html_file}" | tr -d '\n\r')"
  az vm run-command invoke \
    --resource-group "${RESOURCE_GROUP}" \
    --name "${vm_name}" \
    --command-id RunShellScript \
    --scripts \
      "export DEBIAN_FRONTEND=noninteractive" \
      "apt-get update -y && apt-get install -y nginx" \
      "echo '${html_b64}' | base64 -d > /var/www/html/index.html" \
      "chmod 644 /var/www/html/index.html" \
      "systemctl enable --now nginx && systemctl restart nginx" \
    --output none
}

deploy_web_node "${VM1_NAME}" "${VM1_ZONE}" "${VM1_PRIVATE_IP}" "${VM1_HTML}"
deploy_web_node "${VM2_NAME}" "${VM2_ZONE}" "${VM2_PRIVATE_IP}" "${VM2_HTML}"

# -----------------------------
# 7. Deployment Summary
# -----------------------------
PUBLIC_IP="$(az network public-ip show \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${PUBLIC_IP_NAME}" \
  --query "ipAddress" \
  --output tsv)"

FQDN="$(az network public-ip show \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${PUBLIC_IP_NAME}" \
  --query "dnsSettings.fqdn" \
  --output tsv)"

echo ""
echo "=============================================================================="
echo " NexusCloud Enterprise Portal - Deployment Complete"
echo "=============================================================================="
echo " Resource Group  : ${RESOURCE_GROUP} (${LOCATION})"
echo " Static IP       : ${PUBLIC_IP}"
echo " Public Endpoint : http://${FQDN}"
echo " Compute Nodes   : ${VM1_NAME} (Zone ${VM1_ZONE}, ${VM1_PRIVATE_IP})"
echo "                   ${VM2_NAME} (Zone ${VM2_ZONE}, ${VM2_PRIVATE_IP})"
echo " Blob Metadata   : https://${STORAGE_ACCOUNT}.blob.core.windows.net/${BLOB_CONTAINER}/${META_BLOB_NAME}"
echo " Health Probe    : ${PROBE_NAME} (HTTP :80, 5s interval)"
echo "=============================================================================="
