#!/usr/bin/env bash
# ==============================================================================
# Azure Zone-Redundant High-Availability Load Balanced Architecture Deployment
# ==============================================================================
# Provisions:
#   - Resource Group (rg-ha-loadbalancer-prod in centralindia)
#   - VNet (10.0.0.0/16) & Web Subnet (10.0.1.0/24)
#   - NSG (nsg-web-tier) allowing HTTP (80) & SSH (22) with default deny-all
#   - Zone-Redundant Standard Public IP (Static) & Standard Load Balancer
#   - HTTP Health Probe (probe-http-80, 5s interval) & LB Rule (rule-http-80)
#   - Two Ubuntu 24.04 LTS VMs across Availability Zones 1 & 2 (no Public IPs)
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

VM1_NAME="${VM1_NAME:-vm-web-01}"
VM1_ZONE="${VM1_ZONE:-1}"
VM1_PRIVATE_IP="${VM1_PRIVATE_IP:-10.0.1.4}"
VM1_CLOUD_INIT="${REPO_ROOT}/cloud-init/node1.yaml"

VM2_NAME="${VM2_NAME:-vm-web-02}"
VM2_ZONE="${VM2_ZONE:-2}"
VM2_PRIVATE_IP="${VM2_PRIVATE_IP:-10.0.1.5}"
VM2_CLOUD_INIT="${REPO_ROOT}/cloud-init/node2.yaml"

VM_SIZE="${VM_SIZE:-Standard_B1s}"
VM_IMAGE="${VM_IMAGE:-Canonical:ubuntu-24_04-lts:server:latest}"
ADMIN_USER="${ADMIN_USER:-azureuser}"

# -----------------------------
# Preflight Checks
# -----------------------------
for cmd in az; do
  if ! command -v "${cmd}" >/dev/null 2>&1; then
    echo "Error: '${cmd}' CLI is required but not installed." >&2
    exit 1
  fi
done

for file in "${VM1_CLOUD_INIT}" "${VM2_CLOUD_INIT}"; do
  if [[ ! -f "${file}" ]]; then
    echo "Error: cloud-init file not found: ${file}" >&2
    exit 1
  fi
done

echo "==> Checking Azure CLI authentication..."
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
# 2. Network Security Group (Zero-Trust Inbound Perimeter)
# -----------------------------
echo "==> Creating Network Security Group: ${NSG_NAME}"
az network nsg create \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${NSG_NAME}" \
  --location "${LOCATION}" \
  --output none

echo "==> Configuring NSG rules (Allow HTTP :80 and SSH :22; default deny-all enforced)"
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

echo "==> Creating HTTP Health Probe: ${PROBE_NAME} (HTTP :80 /health, 5s interval)"
az network lb probe create \
  --resource-group "${RESOURCE_GROUP}" \
  --lb-name "${LB_NAME}" \
  --name "${PROBE_NAME}" \
  --protocol Http \
  --port 80 \
  --path "/health" \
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
# 5. Zone-Redundant Backend NICs & VMs (Zero Public IPs)
# -----------------------------
create_backend_node() {
  local vm_name="$1"
  local zone="$2"
  local private_ip="$3"
  local cloud_init_file="$4"
  local nic_name="nic-${vm_name}"

  echo "==> Creating NIC ${nic_name} (Private IP: ${private_ip}, attached to ${BACKEND_POOL_NAME})"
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

  echo "==> Provisioning VM ${vm_name} in Availability Zone ${zone} (No Public IP)"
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
    --custom-data "${cloud_init_file}" \
    --output none
}

create_backend_node "${VM1_NAME}" "${VM1_ZONE}" "${VM1_PRIVATE_IP}" "${VM1_CLOUD_INIT}"
create_backend_node "${VM2_NAME}" "${VM2_ZONE}" "${VM2_PRIVATE_IP}" "${VM2_CLOUD_INIT}"

# -----------------------------
# 6. Summary Output
# -----------------------------
PUBLIC_IP=$(az network public-ip show \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${PUBLIC_IP_NAME}" \
  --query "ipAddress" \
  --output tsv)

FQDN=$(az network public-ip show \
  --resource-group "${RESOURCE_GROUP}" \
  --name "${PUBLIC_IP_NAME}" \
  --query "dnsSettings.fqdn" \
  --output tsv)

echo ""
echo "=============================================================================="
echo " Deployment Complete"
echo "=============================================================================="
echo " Resource Group : ${RESOURCE_GROUP} (${LOCATION})"
echo " Static IP      : ${PUBLIC_IP}"
echo " Public URL     : http://${FQDN}"
echo " Backend Nodes  : ${VM1_NAME} (Zone ${VM1_ZONE}, ${VM1_PRIVATE_IP})"
echo "                  ${VM2_NAME} (Zone ${VM2_ZONE}, ${VM2_PRIVATE_IP})"
echo " Health Probe   : http://${FQDN}/health (${PROBE_NAME}, 5s interval)"
echo "=============================================================================="
