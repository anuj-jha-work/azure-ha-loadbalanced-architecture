# NexusCloud Enterprise Portal — Zone-Redundant High-Availability Architecture on Microsoft Azure

[![Azure](https://img.shields.io/badge/Microsoft%20Azure-Central%20India-0078D4?logo=microsoftazure&logoColor=white)](https://azure.microsoft.com/)
[![Load Balancer](https://img.shields.io/badge/Azure%20LB-Standard%20Zone--Redundant-0089D6)](https://learn.microsoft.com/en-us/azure/load-balancer/load-balancer-overview)
[![Compute](https://img.shields.io/badge/Ubuntu%2024.04%20LTS-Standard__B2ats__v2-E95420?logo=ubuntu&logoColor=white)](https://ubuntu.com/)
[![Storage](https://img.shields.io/badge/Azure%20Blob%20Storage-stghanode15219-0078D4)](https://learn.microsoft.com/en-us/azure/storage/blobs/)
[![Automation](https://img.shields.io/badge/IaC-Azure%20CLI%20%2B%20Run%20Command-4EAA25?logo=gnubash&logoColor=white)](./scripts/deploy_azure_infra.sh)

A production-grade, stateless, zone-redundant web architecture deployed on **Microsoft Azure (`centralindia`)**. The **NexusCloud Enterprise Portal** runs across two Ubuntu 24.04 LTS Nginx nodes isolated in **Availability Zone 1** and **Availability Zone 2** inside a private VNet (`10.0.1.0/24`) with **zero direct public IP addresses**, fronted by an **Azure Standard Public Load Balancer** and backed by shared **Azure Blob Storage**.

---

## Live Deployment Endpoint

| Component | Configuration |
| :--- | :--- |
| **Live Public Endpoint** | [`http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com`](http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com) |
| **Static Public IP** | `4.247.155.197` (Standard SKU, Zone-Redundant) |
| **Resource Group & Region** | `rg-ha-loadbalancer-prod` (`centralindia`) |
| **Virtual Network / Subnet** | `vnet-prod-ha` (`10.0.0.0/16`) / `subnet-web` (`10.0.1.0/24`) |
| **Network Security Group** | `nsg-web-tier` (Strict TCP `80`, `22` inbound; default deny-all) |
| **Load Balancer & Probe** | `lb-prod-gateway` (`fe-ip-gateway`, `pool-web-nodes`, `probe-http-80` @ 5s, `rule-http-80`) |
| **Compute Nodes** | `vm-web-01` (Zone 1, `10.0.1.4`) & `vm-web-02` (Zone 2, `10.0.1.5`) — `Standard_B2ats_v2` |
| **Shared Blob Storage** | `stghanode15219` (`Standard_LRS`, container `shared-assets/cluster-meta.json`) |

---

## End-to-End Architecture Diagram

```mermaid
flowchart LR
    Client["Client Browser"] --> DNS["Public DNS / Static IP (:80)<br/>anuj-ha-cluster-18837.centralindia.cloudapp.azure.com<br/>4.247.155.197"]
    DNS --> LB["Azure Standard Public Load Balancer<br/>lb-prod-gateway<br/>Frontend: fe-ip-gateway · Rule: rule-http-80"]
    LB -.->|"HTTP :80 Health Probe<br/>probe-http-80 (5s interval)"| VNetNSG["VNet (vnet-prod-ha: 10.0.0.0/16)<br/>& NSG Zero-Trust Rules (nsg-web-tier)<br/>Allow TCP 80 & 22 · Default Deny-All"]
    LB -->|"5-Tuple Hash Routing<br/>pool-web-nodes"| VNetNSG

    subgraph Subnet["subnet-web (10.0.1.0/24) — Zero Direct Public IPs"]
        VNetNSG --> VM1["Availability Zone 1<br/>vm-web-01 (10.0.1.4)<br/>Ubuntu 24.04 LTS · Nginx"]
        VNetNSG --> VM2["Availability Zone 2<br/>vm-web-02 (10.0.1.5)<br/>Ubuntu 24.04 LTS · Nginx"]
    end

    VM1 -->|"Stateless Metadata Fetch"| Blob["Shared Azure Blob Storage<br/>stghanode15219 (Standard_LRS)<br/>shared-assets/cluster-meta.json"]
    VM2 -->|"Stateless Metadata Fetch"| Blob
    VM1 -.->|"Outbound SNAT via fe-ip-gateway"| LB
    VM2 -.->|"Outbound SNAT via fe-ip-gateway"| LB
```

---

## Live Proof & Visual Verification

The captures below verify live ingress through `http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com` with private VNet IP isolation (`10.0.1.4` and `10.0.1.5`, no direct public IPs) and live Azure Blob Storage connectivity (`stghanode15219`).

### Zone 1 — Primary Server (`vm-web-01`, Classic Blue Theme)
![NexusCloud Enterprise Portal - Server Node 01 Zone 1](./docs/screenshots/Node1.png)

### Zone 2 — Secondary Failover Server (`vm-web-02`, Classic Teal Theme)
![NexusCloud Enterprise Portal - Server Node 02 Zone 2](./docs/screenshots/Node2.png)

---

## 5 Core Cloud Engineering Pillars Implemented

### 1. Multi-Zone Compute Redundancy
- Two Ubuntu 24.04 LTS VMs (`Standard_B2ats_v2`) are pinned to separate physical datacenter fault domains in `centralindia`: **`vm-web-01`** in **Availability Zone 1** (`10.0.1.4`) and **`vm-web-02`** in **Availability Zone 2** (`10.0.1.5`).
- Paired with a zone-redundant Standard Public IP (`4.247.155.197`) and Standard Load Balancer, eliminating single-datacenter power, cooling, or network failure domains.

### 2. Layer-4 Load Balancing & Automated Failover
- **`lb-prod-gateway`** distributes incoming TCP port `80` traffic across **`pool-web-nodes`** using Azure's **5-tuple hash** (`Source IP, Source Port, Destination IP, Destination Port, Protocol`).
- **`probe-http-80`** polls HTTP port `80` every **5 seconds**; stopping Nginx or deallocating `vm-web-01` triggers automatic health-probe removal and zero-downtime traffic failover to `vm-web-02`.

### 3. Zero-Trust Network Isolation
- All compute resides inside **`vnet-prod-ha`** (`10.0.0.0/16`) / **`subnet-web`** (`10.0.1.0/24`) protected by **`nsg-web-tier`**, allowing strictly inbound **HTTP (`80`)** and **SSH (`22`)** while dropping all other inbound traffic via Azure's default deny-all rule.
- Backend VM NICs have **zero direct public IP addresses**, forcing 100% of external ingress through `lb-prod-gateway`, while **`--disable-outbound-snat false`** provides controlled outbound internet access via Load Balancer SNAT.

### 4. Stateless Web Tier with Shared Cloud Storage
- Azure Storage Account **`stghanode15219`** (`Standard_LRS`) hosts shared cluster metadata in a public Blob container (**`shared-assets/cluster-meta.json`**).
- Externalizing shared metadata to Blob Storage decouples state from individual VMs so either node can be replaced, scaled, or cycled independently without data loss.

### 5. Infrastructure-as-Code Automation
- End-to-end provisioning is automated in [`scripts/deploy_azure_infra.sh`](./scripts/deploy_azure_infra.sh) using **Azure CLI (`az`)** and **`az vm run-command`**, alongside single-command teardown in [`scripts/cleanup_azure_infra.sh`](./scripts/cleanup_azure_infra.sh).

---

## Repository Structure

```text
azure-ha-loadbalanced-architecture/
├── README.md                         # Architecture documentation, live proof & interview Q&A
├── .gitignore                        # Standard ignores (.DS_Store, Thumbs.db, *.log, .env)
├── docs/
│   └── screenshots/
│       ├── Node1.png                 # Zone 1 primary portal screenshot (Classic Blue)
│       └── Node2.png                 # Zone 2 secondary portal screenshot (Classic Teal)
├── scripts/
│   ├── deploy_azure_infra.sh         # Pure-ASCII Azure CLI end-to-end provisioning script
│   └── cleanup_azure_infra.sh        # Single-command resource group teardown script
└── web/
    ├── node1-index.html              # NexusCloud portal HTML for vm-web-01 (Zone 1)
    └── node2-index.html              # NexusCloud portal HTML for vm-web-02 (Zone 2)
```

---

## Deployment & Teardown Quickstart

### Prerequisites
- Azure CLI (`az`) authenticated via `az login`
- Active Azure subscription with `Standard_B2ats_v2` quota in `centralindia`

### Provision Infrastructure
```bash
chmod +x scripts/deploy_azure_infra.sh scripts/cleanup_azure_infra.sh
./scripts/deploy_azure_infra.sh
```

### Verify Load Balancing & Live Failover
```bash
# Check HTTP 200 OK via Load Balancer endpoint
curl -I http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com

# Verify shared cluster metadata in Azure Blob Storage
curl -s https://stghanode15219.blob.core.windows.net/shared-assets/cluster-meta.json

# Simulate Zone 1 outage on vm-web-01 and verify failover to vm-web-02
az vm run-command invoke \
  --resource-group rg-ha-loadbalancer-prod \
  --name vm-web-01 \
  --command-id RunShellScript \
  --scripts "sudo systemctl stop nginx"
```

### Teardown Demo Environment
```bash
./scripts/cleanup_azure_infra.sh
```

---

## Technical Interview Q&A

<details>
<summary><strong>1. Azure Standard Load Balancer vs. Basic Load Balancer — why Standard?</strong></summary>

- **Standard SKU** supports Availability Zones (zone-redundant frontends and cross-zone backend pools), enforces a **Secure-by-Default** network model (no implicit internet access without explicit NSG/SNAT), provides SLA-backed availability (`99.99%`), and exposes rich metrics and outbound SNAT controls.
- **Basic SKU** lacks Availability Zone support, has no SLA, does not enforce secure-by-default NSG requirements, and is retired/deprecated for production workloads.

</details>

<details>
<summary><strong>2. How does 5-tuple hash routing work in Azure Load Balancer?</strong></summary>

- By default, Azure Load Balancer computes a hash from five connection fields: **Source IP, Source Port, Destination IP, Destination Port, and Protocol (TCP/UDP)**.
- Requests sharing the same 5-tuple map consistently to the same healthy backend VM, while new client sessions (e.g., new browser tabs, incognito sessions, or distinct ephemeral source ports) distribute across `vm-web-01` and `vm-web-02`.

</details>

<details>
<summary><strong>3. Why use an HTTP health probe (`probe-http-80`) instead of a TCP probe?</strong></summary>

- A **TCP probe** only validates that the Linux kernel completes a TCP 3-way handshake on port `80`—it cannot tell if Nginx is returning `500`/`502` errors or failing to serve content.
- An **HTTP probe** sends periodic HTTP `GET` requests (every `5s`) and requires an **`HTTP 200 OK`** response. If Nginx stops or fails to return `200`, `lb-prod-gateway` automatically removes that node from rotation in `pool-web-nodes`.

</details>

<details>
<summary><strong>4. How do private backend VMs without Public IPs access the internet (Outbound SNAT)?</strong></summary>

- Under Azure Standard SKU's Secure-by-Default model, VMs without instance-level Public IPs cannot initiate outbound internet connections unless an outbound path is provided.
- Setting **`--disable-outbound-snat false`** on `rule-http-80` enables **Outbound SNAT**, translating private VM source IPs (`10.0.1.4`, `10.0.1.5`) to the Load Balancer's frontend IP (`4.247.155.197`) so nodes can download OS updates (`apt`) and reach external endpoints without exposing inbound ports.

</details>

<details>
<summary><strong>5. Why pair stateless VMs with Azure Blob Storage (`stghanode15219`)?</strong></summary>

- Storing cluster metadata (`shared-assets/cluster-meta.json`) in **Azure Blob Storage** instead of local VM disks ensures both Zone 1 and Zone 2 nodes read from a single durable source of truth.
- Because compute nodes hold no persistent state, failed VMs can be destroyed, re-imaged, or scaled horizontally across zones without risk of data divergence or loss.

</details>
