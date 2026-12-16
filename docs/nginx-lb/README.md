# NGINX load balancer

An optional VM (`nginx-lb`) running NGINX as a reverse proxy in front of the
cluster. It gives every service a name, `http://<service>.loc`, and spreads
the requests across the NodePort of all nodes:

```
http://demo-go.loc  ->  nginx-lb  ->  k8s-main:31001, k8s-node1:31001, k8s-node2:31001
```

## Menu

![Nginx load balancer](menu.png)

| Entry | What it does |
|-------|--------------|
| Create Nginx Load Balancer | Creates the VM, installs NGINX, registers the service names in the cluster DNS |
| Refresh Nginx Configuration | Regenerates the upstream groups. Use it after adding or removing a node |
| Start / Stop | Starts or stops the VM |
| Destroy Nginx Load Balancer | Removes the DNS records and deletes the VM |

## Names served

| Name | Service | NodePort |
|------|---------|----------|
| `demo-go.loc` | demo-go | 31001 |
| `demo-php.loc` | demo-php | 31002 |
| `static-site.loc` | static-site | 31003 |
| `phpmyadmin.loc` | phpMyAdmin (mariadb stack) | 31011 |
| `mongodb.loc` | Mongo Express (mongodb stack) | 31012 |
| `pgadmin.loc` | pgAdmin (postgres stack) | 31013 |
| `kibana.loc` | Kibana (elk stack) | 31014 |
| `redis.loc` | Redis Commander (redis stack) | 31090 |
| `rabbitmq.loc` | RabbitMQ management | 31567 |
| `jenkins.loc` | Jenkins | 31080 |

A name answers only if its stack is deployed. To use the names from the host
browser, add the host DNS configuration (see [DNS](../dns/README.md)); from
inside any cluster VM they work out of the box.

## On the load balancer VM

![Nginx load balancer shell](shell.png)

```bash
sudo nginx -t
sudo cat /etc/nginx/sites-available/cluster-balancer
sudo systemctl status nginx
```

The configuration is generated from `config/nginx_lb.template`.
