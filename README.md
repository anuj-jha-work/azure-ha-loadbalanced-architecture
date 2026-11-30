# NexusCloud — Zone-Redundant High-Availability Deployment on Azure

**Live Deployment:** http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com

## What This Is

A single-point-of-failure is the most common reason a web application goes down. This deployment eliminates that by running two Nginx nodes across two physically isolated Azure Availability Zones in `centralindia`, load-balanced through an Azure Standard Public Load Balancer. Backend VMs have no direct public IP — all traffic enters through the load balancer and is filtered through a custom Network Security Group before it ever reaches the servers. Shared cluster state lives in Azure Blob Storage so either node can be replaced without data loss.

## Architecture

| Component | Detail |
| :--- | :--- |
| **Load Balancer** | Azure Standard Public LB (`lb-prod-gateway`), static IP `4.247.155.197`, HTTP port 80 health probe at 5-second intervals |
| **Compute** | `vm-web-01` — Zone 1, `10.0.1.4` / `vm-web-02` — Zone 2, `10.0.1.5` · Ubuntu 24.04 LTS · Nginx · `Standard_B2ats_v2` |
| **Networking** | VNet `vnet-prod-ha` (`10.0.0.0/16`), subnet `10.0.1.0/24`, NSG `nsg-web-tier` — inbound TCP 80 and 22 only, no public IPs on backend NICs, outbound via LB SNAT |
| **Storage** | Storage account `stghanode15219` (`Standard_LRS`), blob container `shared-assets`, `cluster-meta.json` |
| **Automation** | Fully provisioned via Azure CLI and `az vm run-command` |

## Failover Verification

Stopped Nginx on `vm-web-01`. The load balancer's HTTP health probe detected the failure within two probe cycles (~10 seconds) and automatically redirected 100% of traffic to `vm-web-02` in Zone 2. The public endpoint stayed reachable throughout with no change to the DNS name or IP.

## Azure Portal — Live Infrastructure

**Virtual Machines across Availability Zones**

Both VMs running in `rg-ha-loadbalancer-prod`, Central India, with `Standard_B2ats_v2` compute.

![Virtual Machines](./docs/screenshots/Vitual%20Machine.png)

**Virtual Network & Subnet Isolation**

`vnet-prod-ha` (`10.0.0.0/16`) with one subnet (`10.0.1.0/24`) in `rg-ha-loadbalancer-prod`.

![Virtual Network](./docs/screenshots/Virtual%20Network.png)

**Load Balancer Backend Pool**

`lb-prod-gateway` backend pool `pool-web-nodes` showing both `vm-web-01` (`10.0.1.4`, Zone 1) and `vm-web-02` (`10.0.1.5`, Zone 2) in Running state.

![Load Balancer Backend Pools](./docs/screenshots/Backend%20Pools.png)

**Live Application — Node 1 / Zone 1 (Primary)**

![NexusCloud Portal — Node 1 Zone 1](./docs/screenshots/Node1.png)

**Live Application — Node 2 / Zone 2 (Secondary)**

![NexusCloud Portal — Node 2 Zone 2](./docs/screenshots/Node2.png)
