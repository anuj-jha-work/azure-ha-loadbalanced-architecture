# Azure Zone-Redundant Load Balanced Web Cluster

A high-availability two-node web setup deployed on Microsoft Azure in the `centralindia` region under resource group `rg-ha-loadbalancer-prod`.

**Live URL:** http://anuj-ha-cluster-18837.centralindia.cloudapp.azure.com

## Architecture Summary

Incoming HTTP traffic hits the static public IP (`4.247.155.197`) attached to an Azure Standard Public Load Balancer (`lb-prod-gateway`). The load balancer forwards port 80 requests through a Network Security Group (`nsg-web-tier`) to two Ubuntu 24.04 LTS Nginx servers placed in separate availability zones:

- `vm-web-01` in Availability Zone 1 (`10.0.1.4`)
- `vm-web-02` in Availability Zone 2 (`10.0.1.5`)

Neither VM has a direct public IP address. All inbound web traffic enters through the load balancer, which monitors both nodes on port 80 using an HTTP health probe (`probe-http-80` at a 5-second interval) and routes traffic to the healthy node if one goes down. Outbound internet access for package updates uses SNAT through the load balancer frontend. Shared cluster metadata (`shared-assets/cluster-meta.json`) is stored in an Azure Blob Storage account (`stghanode15219`) so the web tier stays stateless.

## Live Deployment Screenshots

### Node 1 Portal View (`vm-web-01` — Zone 1)
![Node 1 Portal View](./docs/screenshots/Node1.png)

### Node 2 Portal View (`vm-web-02` — Zone 2)
![Node 2 Portal View](./docs/screenshots/Node2.png)

## Setup Summary

1. **Resource Group & Networking:** Created `rg-ha-loadbalancer-prod` in `centralindia`, a virtual network (`vnet-prod-ha`, `10.0.0.0/16`) with a web subnet (`subnet-web`, `10.0.1.0/24`), and an NSG (`nsg-web-tier`) allowing inbound TCP ports `80` and `22` while denying all other inbound traffic by default.
2. **Load Balancer & Public IP:** Provisioned a static zone-redundant Standard Public IP (`4.247.155.197`, DNS label `anuj-ha-cluster-18837`) and Standard Load Balancer (`lb-prod-gateway`) with a backend pool (`pool-web-nodes`), a 5-second HTTP probe (`probe-http-80`), and a port 80 load-balancing rule (`rule-http-80`) with outbound SNAT enabled.
3. **Zone-Redundant VMs & Nginx:** Created `vm-web-01` (Zone 1, `10.0.1.4`) and `vm-web-02` (Zone 2, `10.0.1.5`) running Ubuntu 24.04 LTS without public IPs, installed Nginx on both nodes, and deployed the portal pages in [`web/node1-index.html`](./web/node1-index.html) and [`web/node2-index.html`](./web/node2-index.html).
4. **Shared Blob Storage:** Created storage account `stghanode15219` (`Standard_LRS`) with a public blob container (`shared-assets`) holding `cluster-meta.json`.
