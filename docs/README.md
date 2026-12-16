# Documentation

Start from the [project README](../README.md) for requirements, quick start
and configuration. This folder holds the menu walkthrough and the guides for
the single components.

## The menu

```bash
./menu.sh
```

![Main menu](images/menu.png)

| Entry | What you find there |
|-------|---------------------|
| Cluster Management | Create, start, stop and destroy the cluster; add and remove worker nodes; restore the nodes that are not Ready |
| DNS Management | Route `*.loc` lookups of the host to the cluster DNS server, and undo it |
| Load Balancer Management | Create, refresh and remove the NGINX load balancer |
| Rancher Management | Create and remove the Rancher server |
| Stack Management | Inspect the stacks (status, logs, scale, restart) and switch them on and off |
| Client Management | Desktop VM reachable over RDP |
| Show Cluster | VMs, Kubernetes nodes and exposed services |
| Verify Cluster | The same health checks as `./verify_cluster.sh` |
| Uninstall All | Delete every VM of the project |

## Creating the cluster

From the menu (*Cluster Management → Create Cluster*) or directly:

```bash
./create_kube_vms.sh
```

![Install](images/install.png)

At the end the script prints the VMs, the nodes and the exposed services, then
runs the verification:

```
=== Verifying the cluster ===
Virtual machines:
  PASS k8s-dns-server is running
  PASS k8s-main is running
  PASS k8s-node1 is running
  PASS k8s-node2 is running
Kubernetes nodes:
  PASS 3/3 nodes Ready
Pod network:
  PASS every pod address belongs to the block of its node
  PASS all Kubernetes API services available
DNS records (.loc):
  PASS k8s-dns-server.loc -> 10.4.26.34
  PASS k8s-main.loc -> 10.4.26.92
  PASS k8s-node1.loc -> 10.4.26.168
  PASS k8s-node2.loc -> 10.4.26.78
Application stacks:
  PASS demo-go: workloads available
  PASS demo-go: 10.4.26.92:31001 answers
  ...

Verification passed: the cluster is healthy.
```

![Cluster info](images/cluster-info.png)

## Working on the main node

```bash
multipass shell k8s-main
```

The login banner lists the most useful `kubectl` commands. `kubectl`, `k` and
`helm` are available as aliases of the MicroK8s ones.

![Shell](images/shell_main.png)

### Kubernetes dashboard

```bash
microk8s enable community
microk8s enable dashboard-ingress --hostname k8s-main.loc --allow 0.0.0.0/0
```

![Enable dashboard](images/enable-k8s-dashboard.png)
![Dashboard](images/k8s-dashboard.png)

## Stacks

![Stack list](images/stack_list.png)
![Stack menu](images/stack_menu.png)

Guides with screenshots:

- [MariaDB](mariadb/README.md)
- [PostgreSQL](postgres/README.md)
- [MongoDB](mongodb/README.md)
- [ELK](elk/README.md) (needs more RAM, see the guide)
- [Jenkins](jenkins/README.md)
- [RabbitMQ](rabbitmq/README.md)
- [Redis](redis/README.md)

The complete list of stacks, with ports, is in the
[project README](../README.md#application-stacks).

## Components

- [DNS server](dns/README.md)
- [NGINX load balancer](nginx-lb/README.md)
- [Rancher](rancher/README.md)
