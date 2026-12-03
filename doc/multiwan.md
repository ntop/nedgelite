---
title: "Multi-WAN Routing"
description: "Route each pool of users over its own WANs, with priorities for failover, weights for load balancing and gateway health checks."
outline: [2, 3]
---
# Multi-WAN Routing

On a Linux router with one LAN and several WAN links, nEdge Lite can choose the WAN of every new connection from the policy of its user. For example, staff can use the fiber link with DSL as a backup, while guests use only DSL. Several WANs at the same priority share the traffic by weight (load balancing); WANs at a lower priority are used only when all the better ones are down (failover).

Routing is configured in the policy file, together with pools and policies. nEdge Lite puts a **routing id** in the connection mark, and the routing script provided with nEdge Lite installs the routing tables, the rules that select them, NAT and the gateway health checks.

Multi-WAN routing is IPv4 only and needs router mode.

## Router Mode Setup

In router mode nEdge Lite inspects the traffic routed between the LAN and the WANs, before the routing decision. In `/etc/nedgelite/nedgelite.conf`:

```text
--lan=enp1s0
--wan=enp2s0,enp3s0
--router
```

With systemd, `--router` makes the service run `bridge_setup_nft.sh <LAN> <WAN>[,<WAN>...] --router` (nftables). Without systemd, run it yourself:

```shell
sudo /usr/share/nedgelite/scripts/bridge_setup_nft.sh enp1s0 enp2s0,enp3s0 --router
```

The script queues the packets in **mangle PREROUTING**, so the routing id is in the mark when the kernel routes the packet. Traffic addressed to the router itself is not inspected.

Then enable the gateway monitor, which checks the WANs and switches to the backups:

```shell
sudo systemctl enable --now nedgelite-routing
```

**Requirements**:

- Every WAN keeps its own default route in the main table, with a different metric (for example 100 for the fiber, 200 for the DSL, with netplan `route-metric`). The main table is used for the router's own traffic, for connections of policies without a routing policy, and when nEdge Lite is not running.
- Flow offloading must be disabled (the setup script refuses to run with it).
- No other policy routing tool using packet marks may run alongside (for example OpenWrt `mwan3`).
- Connections must be initiated from the LAN (NAT, no port forwarding to LAN hosts).
- `balance user` (the default) needs Linux 5.12 or newer.

## Policy Configuration

Routing uses three objects of the policy file, and a `routing_policy` key in the policies:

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
{"pool": {"id": 10, "name": "Staff",  "ip": ["10.0.1.0/24"]}, "policy": {"id": 1}}
{"pool": {"id": 13, "name": "Guests", "ip": ["10.0.9.0/24"]}, "policy": {"id": 2}}
```

Here, staff use the fiber, then DSL, then LTE. Guests use only DSL, and the main table when DSL is down. Everybody else shares fiber and DSL 3:1, with LTE as backup.

### routing

Global options, at most one object, all optional:

- `balance`: how connections are spread over gateways at the same priority:
  - `user` (default): all connections of a LAN address use the same WAN. Sites that bind a session to the client address keep working.
  - `pair`: per source/destination address pair.
  - `connection`: per connection. Best spread, but a user's connections leave from different public addresses.
- `monitor_interval`: seconds between health checks, 1–60 (default 5).
- `monitor_failures`: failed checks before a gateway is down, and good checks before it is up again, 1–10 (default 3).

### gateway

One object per WAN:

- `name`: unique name, 1–15 characters among letters, digits, `_` and `-`. Names that differ only by case, or by `-` versus `_`, count as the same name. References from routing policies are case sensitive.
- `dev`: the WAN interface.
- `via`: the next hop address, or `auto` to use the interface's default route in the main table (for DHCP links).
- `monitor`: addresses pinged through the interface; the gateway is up while at least one of them answers. An empty list (or no key) means always up.

### routing_policy

- `id`: 1–255, unique. This is the routing id stored in the connection mark.
- `name`: description.
- `gateways`: one or more `{"name", "priority", "weight"}` entries. `priority` ≥ 1, lower is preferred. `weight` 1–255 (default 1) is the share of traffic among the gateways of the same priority.
- `on_all_down`: what to do when no gateway of the policy is up: `blackhole` (default: the traffic is dropped) or `main` (the main routing table is used).

### routing_policy in a policy

`"routing_policy": {"id": N}` selects the routing policy of the users of a policy. A policy without it uses the one of its nearest parent (`root`); with none in the chain, the main routing table is used. Policy `0` can have one too: it applies to hosts in no pool.

### Validation

The whole file is checked on every change: every routing policy referenced by a policy must be defined, every gateway named by a routing policy must be defined, ids and names must be unique and values in range. A file that fails is rejected (at startup nEdge Lite exits; on reload or push the running configuration is kept). Interfaces are not checked against the system: a missing `dev` is reported by the routing script.

## How It Works

On the first packet of a connection nEdge Lite finds the pool (source MAC, destination MAC, source IP, destination IP, as for the policies) and puts the routing id of its policy in bits 24–31 of the mark (see [Connection Marks](/netfilter_setup.md#connection-marks)). This happens before DPI, so the WAN depends on the user, not on the application.

When the routing objects change (and at startup), nEdge Lite writes them to `/run/nedgelite/routing.conf` and runs the routing script (`--routing-hook`, default `/usr/share/nedgelite/scripts/routing/nedgelite-routing apply`). The script installs:

- one routing table per routing id, **1000 + id** (1001–1255), with a default route over the gateways that are up at the best priority (a multipath route when there are several);
- an `ip rule` per routing id matching the routing byte of the mark (`fwmark 0x1000000/0xff000000 lookup 1001`), followed by a `blackhole` rule unless `on_all_down` is `main`;
- a `lookup main suppress_prefixlength 0` rule before them, so LAN and connected routes still come from the main table;
- NAT (masquerade) towards the WANs, in the nftables table `ip nedgelite_routing`;
- the kernel settings for `balance`, IP forwarding and loose reverse path filtering on the WANs.

The monitor (`nedgelite-routing.service`) pings the `monitor` addresses of each gateway through its interface. When a gateway goes down it rewrites the tables that use it, and deletes the connections NATed to that WAN, so clients reconnect through the backup at once instead of waiting for timeouts. When the gateway comes back, new connections use it again.

## Changes and Live Connections

| Change | Effect |
|--------|--------|
| Gateway down or up | New connections use the gateways that are up. Connections on a dead WAN are deleted by the monitor |
| Gateways, priorities, weights changed | New connections at once |
| A user moved to a policy with another routing policy | New connections use the new WAN. Live connections keep their WAN (their NAT address cannot change). With `--reeval flush` they are deleted, so applications reconnect through the new WAN |
| Routing policy removed | Its connections are deleted |
| Last routing object removed | nEdge Lite runs `nedgelite-routing stop`: rules and tables are removed, the WAN masquerade is kept |

## Checking Routing

```shell
# Gateways state, rules and tables
sudo /usr/share/nedgelite/scripts/routing/nedgelite-routing status

# Routing id of the live connections: bits 24-31 of the mark
sudo conntrack -L | grep -o 'mark=[0-9]*'

# Which routing id an address gets
curl -sk -H "Authorization: Bearer $TOKEN" https://127.0.0.1:8099/api/v1/lookup/10.0.1.20
```

The [REST API](/rest_api.md) also returns the gateway states (`GET /api/v1/routing/status`) and the system interfaces, with their default gateways, to help write the `gateway` objects (`GET /api/v1/system/interfaces`).

nEdge Lite logs `Routing script ... apply: done` when the configuration is installed, and retries every 30 seconds when the script fails. If routing ids are configured but packets are queued in FORWARD (bridge mode, or a router set up without `--router`) or in INPUT/OUTPUT (single interface), nEdge Lite logs a warning: the mark would be set after the routing decision, so routing has no effect.

To remove routing and NAT completely:

```shell
sudo systemctl disable --now nedgelite-routing
sudo /usr/share/nedgelite/scripts/routing/nedgelite-routing stop --nat
```

## Next Steps

- Limit each user's bandwidth with [Per-User Shaping](/shaping.md)
- Add users to pools at runtime with the [REST API](/rest_api.md)
