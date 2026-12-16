# Multipass MicroK8s Cluster Demo

[![CI](https://github.com/manzolo/multipass-microk8s-cluster-demo/actions/workflows/ci.yml/badge.svg)](https://github.com/manzolo/multipass-microk8s-cluster-demo/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)
[![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04%20%7C%2024.04%20%7C%2026.04-E95420?logo=ubuntu)](https://ubuntu.com/)
[![MicroK8s](https://img.shields.io/badge/MicroK8s-1.35%20%7C%201.37-326CE5?logo=kubernetes)](https://microk8s.io/)

A local, multi-node Kubernetes playground: [MicroK8s](https://microk8s.io) on
[Multipass](https://multipass.run/) virtual machines, created with one command
and managed from an interactive menu.

It is meant for learning and experimenting: everything runs on your machine,
uses demo credentials, and can be destroyed and rebuilt in minutes.

Inspired by [Olawepo Olayemi](https://sejuba.medium.com/installing-kubernetes-microk8-cluster-on-multipass-vms-59978830692d).

## Demo video

<p align="center">
<a href="https://github.com/manzolo/multipass-microk8s-cluster-demo/releases/download/videos-1/01-cluster-tour.en.mp4"><img src="docs/video/posters/01-cluster-tour.jpg" width="640" alt="A Kubernetes cluster on Multipass in five minutes"></a><br>
<b>A Kubernetes cluster on Multipass in five minutes</b> (2 min): create, verify, use and destroy the cluster<br>
<a href="https://github.com/manzolo/multipass-microk8s-cluster-demo/releases/download/videos-1/01-cluster-tour.en.mp4">English</a> · <a href="https://github.com/manzolo/multipass-microk8s-cluster-demo/releases/download/videos-1/01-cluster-tour.it.mp4">Italiano</a>
</p>

Recorded for real in a virtual machine from the scripts in [`docs/video/`](docs/video/README.md):
the cluster's creation (about six minutes) is fast-forwarded.

## Features

- Multi-node cluster: one main node plus any number of workers
- Local DNS server, so VMs and services answer at `<name>.loc`
- 17 ready-made application stacks (databases, messaging, monitoring, CI/CD, apps)
- Optional NGINX load balancer, Rancher server and desktop client VM
- Interactive menu for day-to-day operations
- Health verification with a meaningful exit status, usable in scripts

## Requirements

- Linux host with hardware virtualization enabled
- [Multipass](https://multipass.run/install) 1.15 or later (`multipass clone` is required)
- `envsubst` (package `gettext-base`) and, for the menu, `whiptail`
- About 9 GB of free RAM and 40 GB of disk for the default cluster
- Optional: `remmina` for the RDP session to the client VM

## Quick start

```bash
git clone https://github.com/manzolo/multipass-microk8s-cluster-demo.git
cd multipass-microk8s-cluster-demo

./create_kube_vms.sh     # create the cluster (about 6 minutes)
./verify_cluster.sh      # check that everything is healthy
./menu.sh                # manage it interactively
./destroy_kube_vms.sh    # delete the cluster VMs
```

The scripts can be run from any directory.

## Commands

| Command | What it does |
|---------|--------------|
| `./menu.sh` | Interactive menu: cluster, DNS, load balancer, Rancher, stacks, client VM |
| `./create_kube_vms.sh` | Create DNS server, main node, workers and the enabled stacks, then verify |
| `./verify_cluster.sh` | Check VMs, nodes, pod network, DNS records, stacks and their ports. Exit status 0 only if all pass |
| `./destroy_kube_vms.sh` | Delete the cluster VMs. `--yes` skips the confirmation, `--all` also removes load balancer and Rancher |
| `script/lab/deploy_pods.sh` | Lab: scale `demo-go` in steps and watch the pods spread across the nodes |

`create_kube_vms.sh`, `destroy_kube_vms.sh` and `verify_cluster.sh` accept `--help`. Set `DEBUG=1` for verbose output.

## Architecture

```
┌─────────────────────────────────────────────────────────────────────────┐
│                           Host machine                                  │
│              (optionally resolves *.loc through the DNS VM)             │
└───────────────────────────────┬─────────────────────────────────────────┘
                                │
┌───────────────────────────────┴─────────────────────────────────────────┐
│                        Multipass VM network                             │
│                                                                         │
│  ┌─────────────┐   ┌─────────────┐   ┌─────────────┐   ┌─────────────┐  │
│  │ DNS server  │   │  Main node  │   │  Worker 1   │   │  Worker N   │  │
│  │k8s-dns-serv.│◄──│  k8s-main   │──►│  k8s-node1  │   │  k8s-nodeN  │  │
│  │  dnsmasq    │   │control plane│   │   kubelet   │   │   kubelet   │  │
│  └─────────────┘   └─────────────┘   └─────────────┘   └─────────────┘  │
│                                                                         │
│  ┌─────────────┐   ┌─────────────┐   ┌─────────────┐                    │
│  │  nginx-lb   │   │   rancher   │   │ k8s-client  │   optional         │
│  │reverse proxy│   │ web console │   │ desktop+RDP │                    │
│  └─────────────┘   └─────────────┘   └─────────────┘                    │
└─────────────────────────────────────────────────────────────────────────┘
```

`create_kube_vms.sh` works in this order:

1. **DNS server**: a small VM running `dnsmasq`. It answers for the `.loc`
   domain and forwards everything else to public resolvers. Every VM created
   later is registered on it and uses it as resolver.
2. **Main node**: MicroK8s is installed with the `hostpath-storage` add-on.
3. **Worker template**: the main node is cloned once, so workers start with
   MicroK8s already installed.
4. **Workers**: each one is cloned from the template and joins the cluster.
5. **Add-ons and stacks**: `metrics-server` is enabled, then the stacks
   switched on in the configuration are deployed and waited for.
6. **Verification**: the same checks as `./verify_cluster.sh`.

## Configuration

Settings are read in this order, the last one wins:

1. `.env`: project defaults, committed
2. `.env.local`: your overrides, not committed (created on first run)
3. variables exported in the shell

```bash
# one-off override from the shell
UBUNTU_VERSION=26.04 MICROK8S_VERSION=1.37 INSTANCES=3 ./create_kube_vms.sh
```

| Variable | Default | Meaning |
|----------|---------|---------|
| `UBUNTU_VERSION` | `24.04` | Ubuntu release of the VMs |
| `MICROK8S_VERSION` | `1.35` | MicroK8s snap channel |
| `INSTANCES` | `2` | Number of worker nodes |
| `MAIN_CPU`, `MAIN_RAM`, `MAIN_HDD_GB` | `2`, `2Gb`, `10Gb` | Size of the main node (workers are clones of it) |
| `DNS_SUFFIX` | `loc` | Local domain |
| `VM_MAIN_NAME`, `VM_NODE_PREFIX`, `DNS_VM_NAME` | `k8s-main`, `k8s-node`, `k8s-dns-server` | VM names |
| `DEPLOY_<STACK>` | `false` | Deploy a stack during creation, e.g. `DEPLOY_MARIADB=true` |
| `READY_TIMEOUT`, `ROLLOUT_TIMEOUT` | `600`, `300` | Seconds to wait for MicroK8s and for a stack |
| `DEMO_REPLICAS` | `6` | Replicas of the demo applications |

`.env` documents every setting.

### Tested combinations

| Ubuntu | MicroK8s |
|--------|----------|
| 22.04 | 1.35 |
| 24.04 | 1.35 |
| 26.04 | 1.37 |

Other releases offered by `multipass find` and other channels listed by
`snap info microk8s` should work, but are not tested.

## Application stacks

A stack is one manifest in `config/`, deployed in a namespace with the same
name and exposed on a fixed NodePort of every node (`http://<node-ip>:<port>`).

| Stack | `DEPLOY_` variable | NodePort | Content |
|-------|--------------------|----------|---------|
| `demo-go` | `DEPLOY_DEMO_GO` | 31001 | Sample Go web application |
| `demo-php` | `DEPLOY_DEMO_PHP` | 31002 | Sample PHP web application |
| `static-site` | `DEPLOY_STATIC_SITE` | 31003 | Static site served by NGINX |
| `mariadb` | `DEPLOY_MARIADB` | 31011 | MariaDB + phpMyAdmin |
| `mongodb` | `DEPLOY_MONGODB` | 31012 | MongoDB + Mongo Express |
| `postgres` | `DEPLOY_POSTGRES` | 31013 | PostgreSQL + pgAdmin |
| `elk` | `DEPLOY_ELK` | 31014 | Elasticsearch + Kibana (needs 4 GB or more per node) |
| `redis` | `DEPLOY_REDIS` | 31090 | Redis + Redis Commander |
| `rabbitmq` | `DEPLOY_RABBITMQ` | 31567, 31672 | RabbitMQ (management UI, AMQP) |
| `jenkins` | `DEPLOY_JENKINS` | 31080 | Jenkins |
| `gitea` | `DEPLOY_GITEA` | 31053, 31054 | Gitea (web, SSH) |
| `grafana` | `DEPLOY_GRAFANA` | 31110 | Grafana |
| `ghost` | `DEPLOY_GHOST` | 31055 | Ghost |
| `nextcloud` | `DEPLOY_NEXTCLOUD` | 31050 | Nextcloud |
| `minio` | `DEPLOY_MINIO` | 31070 | MinIO |
| `node-red` | `DEPLOY_NODE_RED` | 31111 | Node-RED |
| `cluster-tester` | `DEPLOY_CLUSTER_TESTER` | none | Job that tests MariaDB, PostgreSQL and Redis from inside the cluster (enable it after those three) |

Stacks can be switched on and off on a running cluster from
**Stack Management → Enable / Disable Stacks** in the menu.

To add a stack, drop `config/<name>.yaml` (namespace `<name>`) in the folder:
it appears in the menu and is controlled by `DEPLOY_<NAME>`.

> **Demo credentials.** The manifests contain fixed, well-known passwords
> (for example `root` / `root` for MariaDB). They are fine on a private
> Multipass network and must never be reused anywhere else.

## Storage

Volumes use the MicroK8s `hostpath-storage` add-on: the data of a volume lives
on the node where it was created, and its pod can only run there.

Removing a worker that holds volumes therefore destroys their data and leaves
the pods that use them `Pending`. The menu shows which volumes are on the node
and asks for confirmation before removing it. Shared storage is on the
[roadmap](#roadmap).

## Optional components

All of them are created from the menu.

- **Host DNS** (*DNS Management → Add DNS Configuration*): tells
  `systemd-resolved` on the host to send only `*.loc` lookups to the cluster
  DNS server, so `http://k8s-main.loc:31001` works in your browser. Needs
  `sudo`; *Remove DNS Configuration* undoes it. Remove it before destroying
  the cluster.
- **NGINX load balancer**: a VM that proxies `http://demo-go.loc`,
  `http://phpmyadmin.loc` and the other service names to the NodePorts of all
  nodes. Use *Refresh Nginx Configuration* after adding or removing a node.
- **Rancher**: a VM running Rancher in Docker. The menu prints the link with
  the bootstrap password. See [docs/rancher](docs/rancher/README.md).
- **Client VM**: an XFCE desktop with Firefox reachable over RDP, useful to
  browse the `.loc` names without touching the host DNS.

## Documentation

- [docs/README.md](docs/README.md): menu walkthrough and per-stack guides
- [CLAUDE.md](CLAUDE.md): code layout, for contributors and coding agents

## Troubleshooting

- **A node is `NotReady` after starting the cluster**: menu → *Cluster
  Management → Restore Cluster Health*.
- **Checks fail right after *Start Cluster***: pods and add-ons need a minute
  or two to come back. Run `./verify_cluster.sh` again.
- **`A cluster already exists`**: run `./destroy_kube_vms.sh` first.
- **A stack is not ready in time**: slow image pulls are the usual cause.
  Raise `ROLLOUT_TIMEOUT` or run `./verify_cluster.sh` again a little later.
- **`*.loc` names do not resolve on the host**: add the host DNS
  configuration from the menu, then check with `resolvectl query k8s-main.loc`.
- **Something else**: `DEBUG=1 ./verify_cluster.sh` shows what is being run.

## Roadmap

Ideas for the next versions:

- Shared storage: an optional NFS VM with a `ReadWriteMany` storage class
  (today volumes use `hostpath-storage` and stay on the node where they were created)
- Ingress controller and MetalLB, as an alternative to NodePorts

## Demo

[![Watch demo on YouTube](https://img.youtube.com/vi/60-j3D5CzHg/0.jpg)](https://www.youtube.com/watch?v=60-j3D5CzHg)

![Shell](docs/images/shell_main_enter.png)
![MariaDB](docs/mariadb/html.png)

## License

[MIT](LICENSE)
