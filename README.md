# Azure Zone-Redundant High-Availability Load Balanced Architecture

[![Azure](https://img.shields.io/badge/Microsoft%20Azure-Central%20India-0078D4?logo=microsoftazure&logoColor=white)](https://azure.microsoft.com/)
[![Load Balancer](https://img.shields.io/badge/Azure%20LB-Standard%20Zone--Redundant-0089D6)](https://learn.microsoft.com/en-us/azure/load-balancer/load-balancer-overview)
[![OS](https://img.shields.io/badge/Ubuntu-24.04%20LTS-E95420?logo=ubuntu&logoColor=white)](https://ubuntu.com/)
[![Web Server](https://img.shields.io/badge/Nginx-Reverse%20Proxy-009639?logo=nginx&logoColor=white)](https://nginx.org/)
[![IaC](https://img.shields.io/badge/Automation-Azure%20CLI%20%2B%20cloud--init-4EAA25?logo=gnubash&logoColor=white)](./scripts/deploy_azure_lb.sh)

A production-grade, zone-redundant Layer-4 web ingress architecture deployed on **Microsoft Azure (`centralindia`)**. Two Ubuntu 24.04 LTS Nginx reverse-proxy nodes run across **Availability Zone 1** and **Availability Zone 2** inside a private subnet (`10.0.1.0/24`) with **zero direct public IP addresses**, exposing traffic exclusively through an **Azure Standard Public Load Balancer** with continuous HTTP health probing and outbound SNAT.

---

## Live Deployment

| Attribute | Value |
| :--- | :--- |
| **Live Public Endpoint** | [`http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com`](http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com) |
| **Static Public IP** | `4.247.155.197` (Standard SKU, Zone-Redundant) |
| **Resource Group** | `rg-ha-loadbalancer-prod` |
| **Azure Region** | `centralindia` |
| **Virtual Network / Subnet** | `vnet-prod-ha` (`10.0.0.0/16`) / `subnet-web` (`10.0.1.0/24`) |
| **Network Security Group** | `nsg-web-tier` (Strict TCP `80`, `22` inbound; default deny-all) |
| **Load Balancer** | `lb-prod-gateway` (Frontend: `fe-ip-gateway`, Pool: `pool-web-nodes`) |
| **Health Probe & LB Rule** | `probe-http-80` (HTTP `:80`, 5s interval) / `rule-http-80` (TCP `:80`) |
| **Compute Nodes** | `vm-web-01` (Zone 1, `10.0.1.4` — Primary) & `vm-web-02` (Zone 2, `10.0.1.5` — Failover) |

---

## Architecture Diagram

```mermaid
flowchart LR
    Client["Client Browser / curl"] --> DNS["Public DNS & Static IP<br/>anuj-ha-cluster-18837.centralindia.cloudapp.azure.com<br/>4.247.155.197"]
    DNS --> LB["Azure Standard Load Balancer<br/>lb-prod-gateway<br/>Frontend: fe-ip-gateway · Rule: rule-http-80 (TCP :80)"]
    LB -.->|"probe-http-80<br/>HTTP :80 every 5s"| NSG["Network Security Group<br/>nsg-web-tier<br/>Allow TCP 80 & 22 · Default Deny-All"]
    LB -->|"5-Tuple Hash Routing<br/>pool-web-nodes"| NSG

    subgraph VNet["vnet-prod-ha (10.0.0.0/16) · subnet-web (10.0.1.0/24)"]
        NSG --> VM1["Availability Zone 1<br/>vm-web-01 (10.0.1.4)<br/>Ubuntu 24.04 LTS + Nginx<br/>Node 01 Primary (No Public IP)"]
        NSG --> VM2["Availability Zone 2<br/>vm-web-02 (10.0.1.5)<br/>Ubuntu 24.04 LTS + Nginx<br/>Node 02 Failover (No Public IP)"]
    end

    VM1 -.->|"Outbound SNAT via fe-ip-gateway"| LB
    VM2 -.->|"Outbound SNAT via fe-ip-gateway"| LB
```

---

## Repository Structure

```text
azure-ha-loadbalanced-architecture/
├── README.md                     # Architecture documentation, design decisions & Q&A
├── .gitignore                    # Ignores local env files, keys, logs, and OS artifacts
├── cloud-init/
│   ├── node1.yaml                # Declarative Nginx reverse proxy config for vm-web-01 (Primary)
│   └── node2.yaml                # Declarative Nginx reverse proxy config for vm-web-02 (Failover)
├── docs/
│   └── screenshots/              # Architecture diagrams & failover verification captures
│       ├── .gitkeep
│       ├── Node1.png             # Live ingress routed to vm-web-01 (Zone 1 Primary)
│       └── Node2.png             # Live failover routed to vm-web-02 (Zone 2 Failover)
└── scripts/
    └── deploy_azure_lb.sh        # Idempotent Azure CLI deployment script
```

---

## Live Verification & Failover Screenshots

Live browser verification against `http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com` demonstrating active load-balanced ingress and zone failover across both backend nodes:

### Zone 1 — Primary Node (`vm-web-01`)
![Zone 1 Primary Node vm-web-01](./docs/screenshots/Node1.png)

### Zone 2 — Failover Node (`vm-web-02`)
![Zone 2 Failover Node vm-web-02](./docs/screenshots/Node2.png)

---

## Security & High-Availability Design Decisions

### 1. Zero Direct Public IPs on Backend Compute (Zero-Trust Ingress)
- Neither `vm-web-01` nor `vm-web-02` is assigned an instance-level Public IP.
- All inbound user traffic must traverse `fe-ip-gateway` (`4.247.155.197`) on `lb-prod-gateway` and pass `nsg-web-tier` rules before reaching `subnet-web` (`10.0.1.0/24`).
- This shrinks the internet-facing attack surface to a single managed endpoint and prevents direct host-level port scanning or bypassing of Load Balancer health/routing policies.

### 2. Strict NSG Perimeter (`nsg-web-tier`)
- Inbound traffic to `subnet-web` is restricted exclusively to **HTTP (`TCP/80`)** and **SSH (`TCP/22`)**; all other inbound traffic is blocked by Azure's default `DenyAllInBound` rule (Priority `65500`).
- In production hardened deployments, SSH (`22`) can be scoped to a corporate CIDR / Azure Bastion while keeping `80` open for Load Balancer ingress and Azure Load Balancer probe traffic (`AzureLoadBalancer` service tag).

### 3. Multi-Zone Redundancy (Availability Zone 1 + Zone 2)
- `vm-web-01` (`10.0.1.4`) is pinned to **Availability Zone 1** and `vm-web-02` (`10.0.1.5`) is pinned to **Availability Zone 2**, backed by a **Zone-Redundant Standard Public IP** and **Standard Load Balancer**.
- Each Availability Zone represents an isolated physical datacenter footprint with independent power, cooling, and networking—eliminating single-datacenter failure domains.

### 4. 5-Tuple Hash Routing & Verified Live Failover
- `rule-http-80` distributes TCP Port `80` connections across `pool-web-nodes` using Azure Load Balancer's default **5-tuple hash** `(Source IP, Source Port, Destination IP, Destination Port, Protocol)`.
- `probe-http-80` checks HTTP port `80` every **5 seconds**. When a node stops responding (e.g., Nginx stopped or VM deallocated), the Load Balancer marks the instance unhealthy after consecutive probe failures and drains new connections to the surviving zone node automatically.
- **Verified Live Failover:** Stopping Nginx on `vm-web-01` (`Node 01 Primary`) shifts subsequent requests seamlessly to `vm-web-02` (`Node 02 Failover`) with zero changes to the public DNS or static IP.

### 5. Outbound Connectivity via Load Balancer SNAT
- Because Azure **Standard** Load Balancer enforces a secure-by-default network posture (private-only VMs have no default internet egress), `rule-http-80` keeps **Outbound SNAT enabled** (`--disable-outbound-snat false`).
- Backend VMs can reach outbound package repositories (`apt` updates, security patches) using `fe-ip-gateway` for Source NAT without ever exposing inbound instance public IPs.

---

## Reproducible Deployment

### Prerequisites
- [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) (`az >= 2.50`) authenticated via `az login`
- Active Azure subscription with quota for `Standard_B1s` (or `Standard_B2s`) VMs in `centralindia`
- An SSH public key (`~/.ssh/id_rsa.pub` or generated automatically)

### Provision the Stack

```bash
chmod +x scripts/deploy_azure_lb.sh
./scripts/deploy_azure_lb.sh
```

You can override defaults via environment variables before running:

```bash
DNS_LABEL="my-ha-cluster-01" \
SSH_SOURCE_CIDR="203.0.113.10/32" \
VM_SIZE="Standard_B1s" \
./scripts/deploy_azure_lb.sh
```

### Verify Health & Live Failover

1. **Test endpoint responsiveness and backend headers:**
   ```bash
   for i in {1..10}; do
     curl -sI http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com | grep -iE "HTTP/|X-Node-Name|X-Availability-Zone"
   done
   ```

2. **Simulate Zone 1 outage on `vm-web-01`:**
   ```bash
   az vm run-command invoke \
     --resource-group rg-ha-loadbalancer-prod \
     --name vm-web-01 \
     --command-id RunShellScript \
     --scripts "sudo systemctl stop nginx"
   ```
   Wait ~10–15 seconds for `probe-http-80` (5s interval) to mark `vm-web-01` unhealthy, then curl the endpoint again—100% of traffic routes to `Node 02 Failover` (`vm-web-02`).

3. **Restore `vm-web-01`:**
   ```bash
   az vm run-command invoke \
     --resource-group rg-ha-loadbalancer-prod \
     --name vm-web-01 \
     --command-id RunShellScript \
     --scripts "sudo systemctl start nginx"
   ```

4. **Cleanup all resources (if tearing down a lab):**
   ```bash
   az group delete --name rg-ha-loadbalancer-prod --yes --no-wait
   ```

---

## Technical Interview Q&A

<details>
<summary><strong>1. Why choose Azure Standard Load Balancer (Layer 4) vs. Application Gateway (Layer 7)?</strong></summary>

- **Azure Standard Load Balancer (L4)** operates at the transport layer (TCP/UDP), forwarding packets directly via 5-tuple hashing with sub-millisecond overhead, zone-redundant static IPs, and no TLS termination cost. It is ideal when TLS/HTTP routing is handled by backend reverse proxies (like Nginx) or when maximum throughput and simplicity are priorities.
- **Azure Application Gateway (L7)** operates at the application layer (HTTP/HTTPS), enabling URL path-based routing, host-header routing, cookie-based session affinity, SSL/TLS offloading, and integrated WAF (Web Application Firewall).
- **Trade-off:** L4 Load Balancer + Nginx gives lower infrastructure cost and simpler L4 failover, whereas Application Gateway is preferred when centralized WAF and L7 path routing are required at the edge.

</details>

<details>
<summary><strong>2. How do Azure Load Balancer Health Probes work, and why use HTTP `:80` over a TCP probe?</strong></summary>

- A **TCP probe** only checks whether the OS kernel completes a three-way TCP handshake on port `80`. If Nginx is hung, misconfigured, or returning `502 Bad Gateway` / `503 Service Unavailable`, a TCP probe can still report the VM as healthy.
- An **HTTP probe (`probe-http-80`, 5s interval)** sends an actual HTTP `GET` request every 5 seconds and requires an `HTTP 200 OK` response. If the backend Nginx process or upstream returns `5xx` or times out for the configured unhealthy threshold (default 2 consecutive failures = ~10 seconds), Azure removes that VM's NIC IP from active rotation in `pool-web-nodes`.

</details>

<details>
<summary><strong>3. How do NSG rules interact with Azure Load Balancer traffic and Health Probes?</strong></summary>

- Azure Standard Load Balancer passes the **original client source IP** through to the backend VM (Direct Server Return / preserving source IP). Therefore, `nsg-web-tier` must allow `TCP/80` from `Internet` (or expected client CIDRs), not just from the Load Balancer's IP.
- Health probes originate from Azure's host infrastructure IP (`168.63.129.16`), represented by the built-in **`AzureLoadBalancer`** service tag. Azure includes default NSG rules permitting `AzureLoadBalancer` inbound traffic, and explicit allow rules for `TCP/80` ensure both client traffic and probe checks succeed while everything else hits the default deny-all rule (`DenyAllInBound`, Priority `65500`).

</details>

<details>
<summary><strong>4. What is Outbound SNAT, and why does it matter when backend VMs have no Public IPs?</strong></summary>

- On Azure **Standard** SKU networks, VMs without instance-level public IPs cannot reach the internet by default (`Secure by Default`).
- **Outbound SNAT (Source Network Address Translation)** translates private source IPs (`10.0.1.4`, `10.0.1.5`) into the Load Balancer's frontend public IP (`4.247.155.197`) using dynamically allocated ephemeral SNAT ports.
- Enabling SNAT via `rule-http-80` (or an explicit Outbound Rule for deterministic port allocation at scale) lets the private VMs install OS security patches (`apt`), pull packages, and reach external APIs without ever exposing the VMs to direct inbound internet connections.

</details>
