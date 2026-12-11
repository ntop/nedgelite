---
title: "Multi-WAN Routing"
description: "Run nEdge Lite on a Linux router with several WAN links: a WAN per policy, failover and load balancing. System setup, configuration, gateways and routing policies."
outline: [2, 3]
---
# Multi-WAN Routing

With several WAN links, nEdge Lite runs on the router of the LAN and chooses the WAN of every new connection from the policy of its user. For example, staff can use the fiber link with DSL as a backup, while guests use only DSL. Several WANs at the same priority share the traffic by weight (load balancing); WANs at a lower priority are used only when all the better ones are down (failover). Inspection, policies, shaping, the Web UI and ntopng work as in [router mode](/router_mode.md).

```text
                                              ┌─ enp2s0 ──── fiber
LAN 192.168.1.0/24 ──── enp1s0 [ nEdge Lite ] ┼─ enp3s0 ──── DSL
                                              └─ enp4s0 ──── LTE
```

Routing is configured in the policy file, together with pools and policies. nEdge Lite puts a **routing id** in the connection mark, and the routing script provided with nEdge Lite installs the routing tables, the rules that select them, NAT and the gateway health checks. Multi-WAN routing is IPv4 only.

## What You Configure, What nEdge Lite Does

| You configure (Step 1) | nEdge Lite and its scripts do |
|------------------------|-------------------------------|
| The address of the LAN interface | IP forwarding |
| The address of every WAN (static or DHCP) | NAT (masquerade) towards every WAN |
| A default route per WAN in the main table, each with its own metric | One routing table per routing policy, and the rules selecting them from the connection mark |
| DHCP and DNS for the LAN clients, if the box serves them | Gateway health checks, failover and load balancing |
| | The inspection rules (as in router mode) |

## Before You Start

- **Linux 5.12 or newer** for `balance user` (the default).
- **Flow offloading disabled**: offloaded connections skip netfilter and would never be inspected or dropped. The setup script refuses to run while it is enabled.
- **No other policy routing tool using packet marks** (for example OpenWrt `mwan3`).
- **Connections initiated from the LAN**: NAT, no port forwarding to LAN hosts.
- **nEdge Lite and its license installed** ([Installation](/install.md)).

## Step 1: Set Up the Interfaces and Routes

Every WAN keeps its own default route in the main table, with a different metric (lower is preferred). The main table is used for the router's own traffic, for connections of policies without a routing policy, and while nEdge Lite is not running. With netplan (`/etc/netplan/60-router.yaml`, then `sudo netplan apply`):

```yaml
network:
  version: 2
  ethernets:
    enp1s0:                 # LAN
      addresses: [192.168.1.1/24]
    enp2s0:                 # fiber: address and default route from DHCP
      dhcp4: true
      dhcp4-overrides:
        route-metric: 100
    enp3s0:                 # DSL: static
      addresses: [198.51.100.2/24]
      routes:
        - to: default
          via: 198.51.100.1
          metric: 200
    enp4s0:                 # LTE: static
      addresses: [192.0.2.2/24]
      routes:
        - to: default
          via: 192.0.2.1
          metric: 300
```

Check with `ip route show default`: one default route per WAN. NAT is installed by the routing script (Step 5), so you do not need your own masquerade rules.

**DHCP and DNS for the LAN** (optional), for example with dnsmasq. First check that the LAN interface has its address, as dnsmasq serves only on interfaces with one:

```shell
ip -br addr show enp1s0      # must show 192.168.1.1/24
```

Then install dnsmasq (`sudo apt-get install dnsmasq`) and create `/etc/dnsmasq.d/lan.conf`, with a range in the LAN subnet:

```text
interface=enp1s0
bind-dynamic
dhcp-range=192.168.1.100,192.168.1.200,12h
```

Apply it and check that dnsmasq is running:

```shell
sudo systemctl enable dnsmasq
sudo systemctl restart dnsmasq
sudo systemctl status dnsmasq
```

The clients get the box (`192.168.1.1`) as gateway and DNS server when they renew their lease (or reconnect); `journalctl -u dnsmasq -f` shows a `DHCPACK` line for each of them.

- `bind-dynamic` makes dnsmasq listen only on the LAN interface, so it runs next to the local resolver of systemd-resolved (Ubuntu); without it, dnsmasq fails to start with `failed to create listening socket for port 53: Address already in use`. It also picks up the LAN address if it appears after dnsmasq started.
- `DHCP packet received on enp1s0 which has no address` in the log means the LAN interface has no IPv4 address: fix the netplan configuration above.
- `Failed to set DNS configuration: Link lo is loopback device` (from `resolvconf`) is harmless.

## Step 2: Configure nEdge Lite

Create `/etc/nedgelite/nedgelite.conf` (the package installs only an annotated sample, `nedgelite.conf.example`, next to it), listing all the WANs, comma-separated:

```text
--lan=enp1s0
--wan=enp2s0,enp3s0,enp4s0
--router
--queue-id=0
```

## Step 3: Start the Services

```shell
sudo systemctl enable --now nedgelite nedgelite-gw-monitor
```

`nedgelite` sets up the inspection rules as in [router mode](/router_mode.md#step-3-start-the-service), queueing in PREROUTING so that the routing id is in the mark when the kernel routes the packet. `nedgelite-gw-monitor` is the gateway monitor: it checks the WANs and switches to the backups.

## Step 4: Define Gateways and Routing Policies

Routing uses three objects of the policy file (`/etc/nedgelite/rules.conf`), and a `routing_policy` key in the policies. The Multi-WAN page of the [Web UI](/web_ui.md) writes the same objects, and shows the state of the gateways:

![The Multi-WAN page of the Web UI](img/web_ui_multiwan.png "Multi-WAN in the Web UI: options, gateways with their state, routing policies")

In the policy file, for the three WANs above:

```text
# Global options (optional)
{"routing": {"balance": "user", "monitor_interval": 5, "monitor_failures": 3}}

# WAN gateways
{"gateway": {"name": "fiber", "dev": "enp2s0", "via": "auto",         "monitor": ["1.1.1.1", "8.8.8.8"]}}
{"gateway": {"name": "dsl",   "dev": "enp3s0", "via": "198.51.100.1", "monitor": ["1.0.0.1", "8.8.4.4"]}}
{"gateway": {"name": "lte",   "dev": "enp4s0", "via": "192.0.2.1",    "monitor": ["9.9.9.9"]}}

# Routing policies
{"routing_policy": {"id": 1, "name": "Fiber first",
                    "gateways": [{"name": "fiber", "priority": 1},
                                 {"name": "dsl",   "priority": 2},
                                 {"name": "lte",   "priority": 3}]}}
{"routing_policy": {"id": 2, "name": "Balanced wired, LTE backup",
                    "gateways": [{"name": "fiber", "priority": 1, "weight": 3},
                                 {"name": "dsl",   "priority": 1, "weight": 1},
                                 {"name": "lte",   "priority": 2}]}}
{"routing_policy": {"id": 3, "name": "DSL only", "on_all_down": "main",
                    "gateways": [{"name": "dsl", "priority": 1}]}}

# Policies
{"policy": {"id": 0, "name": "Default",  "default_marker": "pass", "markers": {}, "routing_policy": {"id": 2}}}
{"policy": {"id": 1, "root": 0, "name": "Staff",  "default_marker": "pass", "markers": {}, "routing_policy": {"id": 1}}}
{"policy": {"id": 2, "root": 0, "name": "Guests", "default_marker": "pass", "markers": {}, "routing_policy": {"id": 3}}}

# Pools
{"pool": {"id": 10, "name": "Staff",  "ip": ["192.168.1.0/25"]}, "policy": {"id": 1}}
{"pool": {"id": 13, "name": "Guests", "ip": ["192.168.1.128/25"]}, "policy": {"id": 2}}
```

Here, staff use the fiber, then DSL, then LTE. Guests use only DSL, and the main table when DSL is down. Hosts in no pool (for example a LAN added later) share fiber and DSL 3:1, with LTE as backup.

The objects are described in the [reference](#routing-objects-reference) below.

## Step 5: Apply and Check

Reload the policy file (or save the routing configuration from the [Web UI](/web_ui.md), Multi-WAN page):

```shell
sudo systemctl reload nedgelite
```

nEdge Lite logs `Routing script ... apply: done` when the configuration is installed, and retries every 30 seconds when the script fails. Then:

```shell
# Gateways state, rules and tables
sudo /usr/share/nedgelite/scripts/routing/nedgelite-routing status

# Routing id of the live connections: bits 24-31 of the mark
sudo conntrack -L | grep -o 'mark=[0-9]*'

# Which routing id an address gets
curl -sk -H "Authorization: Bearer $TOKEN" https://127.0.0.1:3002/api/v1/lookup/192.168.1.20
```

The [REST API](/rest_api.md) also returns the gateway states (`GET /api/v1/routing/status`) and the system interfaces, with their default gateways, to help write the `gateway` objects (`GET /api/v1/system/interfaces`).

If routing ids are configured but packets are queued in FORWARD (bridge mode, or a router set up without `--router`) or in INPUT/OUTPUT (host mode), nEdge Lite logs a warning: the mark would be set after the routing decision, so routing has no effect.

## How It Works

On the first packet of a connection nEdge Lite finds the pool (source MAC, destination MAC, source IP, destination IP, as for the policies) and puts the routing id of its policy in bits 24–31 of the mark (see [Connection Marks](/netfilter_setup.md#connection-marks)). This happens before DPI, so the WAN depends on the user, not on the application.

When the routing objects change (and at startup), nEdge Lite writes them to `/run/nedgelite/routing.conf` and runs the routing script (`--routing-hook`, default `/usr/share/nedgelite/scripts/routing/nedgelite-routing apply`). The script installs:

- one routing table per routing id, **1000 + id** (1001–1255), with a default route over the gateways that are up at the best priority (a multipath route when there are several);
- an `ip rule` per routing id matching the routing byte of the mark (`fwmark 0x1000000/0xff000000 lookup 1001`), followed by a `blackhole` rule unless `on_all_down` is `main`;
- a `lookup main suppress_prefixlength 0` rule before them, so LAN and connected routes still come from the main table;
- NAT (masquerade) towards the WANs, in the nftables table `ip nedgelite_routing`;
- the kernel settings for `balance`, IP forwarding and loose reverse path filtering on the WANs.

The monitor (`nedgelite-gw-monitor.service`) pings the `monitor` addresses of each gateway through its interface. When a gateway goes down it rewrites the tables that use it, and deletes the connections NATed to that WAN, so clients reconnect through the backup at once instead of waiting for timeouts. When the gateway comes back, new connections use it again.

## Changes and Live Connections

| Change | Effect |
|--------|--------|
| Gateway down or up | New connections use the gateways that are up. Connections on a dead WAN are deleted by the monitor |
| Gateways, priorities, weights changed | New connections at once |
| A user moved to a policy with another routing policy | New connections use the new WAN. Live connections keep their WAN (their NAT address cannot change). With `--reeval flush` they are deleted, so applications reconnect through the new WAN |
| Routing policy removed | Its connections are deleted |
| Last routing object removed | nEdge Lite runs `nedgelite-routing stop`: rules and tables are removed, the WAN masquerade is kept |

## Removing Multi-WAN

Delete the routing objects from the policy file: nEdge Lite then removes the routing rules and tables, and keeps the WAN masquerade. To remove routing and NAT completely:

```shell
sudo systemctl disable --now nedgelite-gw-monitor
sudo /usr/share/nedgelite/scripts/routing/nedgelite-routing stop --nat
```

## Routing Objects Reference

### `routing`

Global options, at most one object, all optional:

- `balance`: how connections are spread over gateways at the same priority:
  - `user` (default): all connections of a LAN address use the same WAN. Sites that bind a session to the client address keep working.
  - `pair`: per source/destination address pair.
  - `connection`: per connection. Best spread, but a user's connections leave from different public addresses.
- `monitor_interval`: seconds between health checks, 1–60 (default 5).
- `monitor_failures`: failed checks before a gateway is down, and good checks before it is up again, 1–10 (default 3).

### `gateway`

One object per WAN:

- `name`: unique name, 1–15 characters among letters, digits, `_` and `-`. Names that differ only by case, or by `-` versus `_`, count as the same name. References from routing policies are case sensitive.
- `dev`: the WAN interface.
- `via`: the next hop address, or `auto` to use the interface's default route in the main table (for DHCP links).
- `monitor`: addresses pinged through the interface; the gateway is up while at least one of them answers. An empty list (or no key) means always up.

### `routing_policy`

- `id`: 1–255, unique. This is the routing id stored in the connection mark.
- `name`: description.
- `gateways`: one or more `{"name", "priority", "weight"}` entries. `priority` ≥ 1, lower is preferred. `weight` 1–255 (default 1) is the share of traffic among the gateways of the same priority.
- `on_all_down`: what to do when no gateway of the policy is up: `blackhole` (default: the traffic is dropped) or `main` (the main routing table is used).

### `routing_policy` in a policy

`"routing_policy": {"id": N}` selects the routing policy of the users of a policy. A policy without it uses the one of its nearest parent (`root`); with none in the chain, the main routing table is used. Policy `0` can have one too: it applies to hosts in no pool.

### Validation

The whole file is checked on every change: every routing policy referenced by a policy must be defined, every gateway named by a routing policy must be defined, ids and names must be unique and values in range. A file that fails is rejected (at startup nEdge Lite exits; on reload or push the running configuration is kept). Interfaces are not checked against the system: a missing `dev` is reported by the routing script.


## Leaving Multi-WAN

To go back to a single WAN, remove the routing objects (see [Removing Multi-WAN](#removing-multi-wan)), set up NAT yourself as in [router mode](/router_mode.md#step-1-set-up-the-router), and list one WAN in `--wan`. To switch to another mode, change `nedgelite.conf` and restart the service: the inspection rules are removed automatically.
