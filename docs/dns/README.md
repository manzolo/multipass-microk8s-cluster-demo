# Local DNS server

The cluster has its own DNS server: the VM `k8s-dns-server`, running
`dnsmasq`. It answers for the `.loc` domain (`DNS_SUFFIX`) and forwards every
other name to public resolvers. Every VM created by the project is registered
on it as `<vm-name>.loc` and uses it as its resolver.

## Menu

![DNS Server](menu.png)

| Entry | What it does |
|-------|--------------|
| Add DNS Configuration | Makes the **host** resolve `*.loc` through the cluster DNS server |
| Remove DNS Configuration | Removes that configuration from the host |
| Start / Stop DNS server | Starts or stops the DNS VM |
| Shell | Opens a shell on the DNS VM |

## Resolving `.loc` names on the host

*Add DNS Configuration* writes a `systemd-resolved` drop-in on the host
(`sudo` is required):

```ini
# /etc/systemd/resolved.conf.d/multipass-dns.conf
[Resolve]
DNS=<ip of k8s-dns-server>
Domains=~loc
```

`Domains=~loc` makes it a routing domain: only `*.loc` lookups go to the
cluster DNS server, every other lookup keeps using your normal resolver.

Check it:

```bash
resolvectl query k8s-main.loc
```

Remove the configuration before destroying the cluster, otherwise `.loc`
lookups on the host wait for a server that no longer exists.

## On the DNS VM

![DNS shell](shell.png)

```bash
cat /etc/dnsmasq.d/local.conf        # the records, one address=/name/ip per line
cat /etc/dnsmasq.d/dns-public.conf   # upstream servers and local domain
sudo dnsmasq --test                  # syntax check
sudo systemctl restart dnsmasq
```
