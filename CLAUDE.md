# CLAUDE.md

Guidance for coding agents (and contributors) working in this repository.

## Project overview

Bash automation that builds a local MicroK8s cluster on Multipass VMs, with an
interactive whiptail menu and a set of application stacks. User documentation
is in `README.md` and `docs/`.

## Commands

```bash
./menu.sh                      # interactive menu
./create_kube_vms.sh           # create the cluster, then verify it
./verify_cluster.sh            # health checks, exit status 0 only if all pass
./destroy_kube_vms.sh --yes    # delete the cluster VMs (--all: also LB and Rancher)

# lint, the same check CI runs
shellcheck -x *.sh new-release script/*.sh script/*/*.sh test-script/*.sh docs/video/*.sh

./new-release [-d] [-y] [patch|minor|major]   # git-flow release; run from a clean, up-to-date develop
```

There is no unit test suite: a change is verified by creating a cluster and
running `./verify_cluster.sh`. Multipass needs hardware virtualization, so
this cannot run on GitHub-hosted runners.

## Layout

- `script/bootstrap.sh`: sourced by every entry point. Enables strict mode,
  moves to the project root, loads the modules below and the configuration.
- `script/functions/`: the library
  - `common.sh`: logging (`msg_info`, `msg_warn`, `msg_error`, `msg_fatal`,
    `msg_debug`), `report`, `retry_command`, Multipass helpers (`vm_exists`,
    `vm_state`, `get_vm_ip`, `list_worker_nodes`, `list_cluster_vms`,
    `kubectl_main`), cluster tables
  - `load_env.sh`: `.env`, `.env.local`, environment precedence, defaults
  - `vm.sh`: create, clone and remove VMs, MicroK8s install, client VM
  - `dns.sh`: dnsmasq VM, DNS records, host resolver configuration
  - `node.sh`: add, join and remove workers, readiness waits
  - `stack.sh`: list, apply, delete and wait for stacks
  - `cluster.sh`: create, destroy, start, stop, `verify_cluster`
  - `nginx.sh`, `rancher.sh`, `motd.sh`: optional components and login banners
- `script/menu/`: one whiptail menu per area, only UI code
- `script/remote/install_microk8s.sh`: runs inside a VM
- `config/*.yaml`: one manifest per stack; `config/nginx_lb.template`
- `test-script/`: source of the `manzolo/microk8s-cluster-tester` image

## Conventions

- Code, comments and messages in English.
- Configuration variables are upper case and always have a default in
  `load_env.sh`. Document new ones in `.env` and in the README table.
- Multipass instances are matched by exact name (`vm_exists`, `vm_state`),
  never with `grep` on `multipass list`. Never call `multipass purge`: it
  would also purge instances that do not belong to this project. Use
  `remove_vm`.
- Commands that run inside a VM go through `multipass exec <vm> -- bash -s`
  with a quoted here-document, and receive values as arguments.
- `multipass exec` reads standard input: inside a `while read` loop it eats
  the rest of the input. Loop over arrays (`mapfile`) instead.
- The Multipass snap cannot read the host `/tmp`: send generated files through
  standard input (`... | multipass exec <vm> -- sudo tee <file>`), and
  `multipass transfer` only files that live in the repository.
- Workers are clones of the main node. `add_node` drops the cloned Calico
  identity before the join and waits for the new one (`wait_for_pod_network`):
  without it, pods scheduled in the first seconds get an address of the main
  node block and are unreachable. `verify_cluster` checks for such pods.
- Web interfaces that are slow to start need a `readinessProbe`, otherwise the
  stack is reported ready before its port answers (see pgAdmin, RabbitMQ).
- A stack is `config/<name>.yaml`, namespace `<name>`, switch
  `DEPLOY_<NAME>`. Only `${DNS_SUFFIX}` is substituted in manifests.
- Functions return non-zero on failure and print the reason with `msg_error`;
  only entry points and prerequisite checks exit.
- ShellCheck must be clean, without `|| true` in CI.

## VM names (defaults)

`k8s-dns-server`, `k8s-main`, `k8s-node1..N`, `template-node-cluster`
(stopped clone used to create workers), `nginx-lb`, `rancher`, `k8s-client`.
