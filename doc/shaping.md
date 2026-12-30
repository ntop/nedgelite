---
title: "Per-User Shaping"
description: "Limit the download and upload rate of every user of a policy: one limit per IP address, applied with Linux tc or nftables."
outline: [2, 3]
---
# Per-User Shaping

nEdge Lite can limit the bandwidth of each **user** of a policy: every IPv4 address (or IPv6 /64 prefix) of the pools using that policy gets its own download and upload limit. For example, with a limit of 5 Mbit/s on the *Students* policy, every student's device can download at 5 Mbit/s, however many students are online.

The limits are written in the policy file, next to the markers. nEdge Lite works out the users and runs a **hook script** that programs the Linux datapath (tc or nftables). Shaping is keyed by IP address in the kernel, so it applies to every packet of a user, from the first one, whatever the application.

## Enabling Shaping

Shaping is enabled by choosing a hook script with `--shaper-hook`. Two scripts are provided:

| Script | How | Notes |
|--------|-----|-------|
| `/usr/share/nedgelite/scripts/shaper/shaper-htb.sh` | tc HTB, one class per user | **Recommended.** Real shaping: packets over the rate are queued, not dropped, and connections of the same user share the rate fairly |
| `/usr/share/nedgelite/scripts/shaper/shaper-meter-nft.sh` | nftables meters (policing) | No tc needed. Packets over the rate are dropped, so TCP stays somewhat below the limit and short bursts can exceed it |

In `/etc/nedgelite/nedgelite.conf`:

```text
--lan=eth1
--wan=eth2
--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh
```

The script receives `--lan` and `--wan` and uses them to find the interfaces to shape, so set them even when not using systemd. Without `--shaper-hook`, the `shaping` keys of the policy file are ignored.

The HTB script needs `tc` with the `flower` classifier and, in router and host mode, the `ifb` kernel module. The meter script needs `nft`.

## Policy Configuration

Add a `shaping` key to a policy:

```json
{"policy": {"id": 2, "root": 0, "name": "Students", "default_marker": "pass",
            "markers": {"categories": {"Game": "drop"}},
            "shaping": {"per_user": {"down_kbps": 5000, "up_kbps": 1000}}}}
{"pool": {"id": 11, "name": "Students", "ip": ["10.0.2.0/23"]}, "policy": {"id": 2}}
```

**Fields**:

- `down_kbps`: download limit of each user, in kbit/s (traffic towards the user).
- `up_kbps`: upload limit of each user, in kbit/s (traffic from the user).

Each value ranges from 0 to 100000000 (100 Gbit/s); `0` (or a missing key) means no limit in that direction.

**Inheritance**: a policy without a `shaping` key uses the one of its nearest parent (`root`) that has one. To remove an inherited limit, give the child an empty object: `"shaping": {}`.

**Users**:

- A user is an **IPv4 address**, or an **IPv6 /64 prefix** (so that the temporary privacy addresses of a device share one limit).
- Every address inside a CIDR member is a separate user: with the pool above, `10.0.2.7` and `10.0.2.8` get 5 Mbit/s each.
- Users inside CIDR members are created when they open their first connection and removed after `--shaper-idle-timeout` seconds without connections (default 600). Single-address members are users at once.
- Up to 60000 users can be shaped at the same time.
- **Off in Passive mode.** Nobody is shaped while the [enforcement mode](/policies.md#passive-mode) is Passive.
- **MAC members are not shaped.** Shaping is applied by IP address in the kernel. nEdge Lite logs a warning when a pool with MAC members uses a shaped policy, for example: `line 12: pool 3: policy 2 has per-user shaping, but MAC members are not shaped (IP members only)`. Add the devices' IP addresses (or the runtime members of the [REST API](/rest_api.md)) to shape them.
- An address belongs to one pool, and the most specific member wins: `10.0.2.99` in a *Teachers* pool is shaped with the *Teachers* policy even if `10.0.2.0/23` is in the *Students* pool.

Changes to the policy file (SIGHUP, ntopng push, REST) are applied at once: rates are updated in place, users are added or removed, and live connections follow the new limits immediately.

## Where Traffic Is Shaped

The script finds the mode from `--lan` and `--wan`:

| Mode | `--lan` / `--wan` | Download (to the user) | Upload (from the user) |
|------|-------------------|------------------------|------------------------|
| Bridge | both, ports of the same bridge | LAN port egress | WAN port egress |
| Router | both, routed interfaces (one or more WANs) | LAN egress | IFB `nl-ifb0`, fed by the LAN ingress |
| Host | `--wan` only | interface egress | IFB `nl-ifb0`, fed by the interface ingress |

In router mode the upload is shaped once, on the LAN side, so a user whose connections are balanced over several WANs still gets one limit (see [Multi-WAN Routing](/multiwan.md)).

**Host mode**: the users are the remote peers of the host (for example, the clients of a server), and their download is the traffic the host sends them. A member that is an IPv4 address of the host itself is shaped the other way round: its download is the traffic the host receives. When both ends of a connection are users, the remote peer's limit applies.

With the meter script, the rules are in the nftables table `inet nedgelite_shaper`, on the `forward` hook (input and output hooks in host mode).

## How It Works

nEdge Lite works out the shaped users from the policy file. The hook script (`--shaper-hook`) programs them into tc or nftables. The packet path is not involved: no connection mark is used, and nEdge Lite does not run on the packets that are shaped.

- **At startup** nEdge Lite runs the hook with `init` (create the qdiscs or the nftables table), then `sync`, which rebuilds the whole configuration from the state file `/run/nedgelite/shaper.state`.
- **When the policies change** (SIGHUP, ntopng push, REST API, Web UI) it runs one event per change: `policy-set`/`policy-del` for the limits, `member-add`/`member-del` for the IP members, `user-set`/`user-del` for the users. A change with more than 100 member or user events becomes a single `sync`.
- **Users inside CIDR members** are seen by the packet threads when they open their first connection. nEdge Lite then adds them with `user-set`. A periodic conntrack check removes them with `user-del` after `--shaper-idle-timeout` seconds without connections.
- **On failure** (non-zero exit status, or no answer within 10 seconds) nEdge Lite runs `sync` every 10 seconds until it succeeds.

The state file is rewritten before every batch of events, and nEdge Lite assigns the user ids. As a result, the script keeps no state of its own. When nEdge Lite stops, the script is not run, so the limits stay in place. See [Writing Your Own Hook](#writing-your-own-hook) for the events and their arguments.

## Checking Shaping

nEdge Lite logs the hook calls:

```text
Shaper hook /usr/share/nedgelite/scripts/shaper/shaper-htb.sh [LAN: eth1][WAN: eth2]
Shaper synced [policies: 2][members: 3][users: 1]
```

Show the classes and their counters (HTB script, router mode):

```shell
tc -s class show dev eth1       # download
tc -s class show dev nl-ifb0    # upload
```

The current users are listed in `/run/nedgelite/shaper.state` (`user <id> <policy> <address> <down> <up>` lines). For a single address, [`GET /api/v1/lookup/{ip}`](/rest_api.md#get-lookup-ip) returns the limit that applies to it.

If a script call fails, nEdge Lite logs the error and rebuilds the whole shaping configuration every 10 seconds until it succeeds.

## Notes

- The shaping configuration stays in place when nEdge Lite stops, so the limits keep working across a restart. To remove it: `/usr/share/nedgelite/scripts/shaper/shaper-htb.sh stop` (with `NEDGELITE_LAN` and `NEDGELITE_WAN` set as `--lan` / `--wan`).
- Shaping does not depend on the application: to limit an application rather than a user, drop it with a marker or shape it with your own rules (see [Shaping by Application](#shaping-by-application)).
- Flow offloading must stay disabled; hardware offload bypasses tc as well.

## Shaping by Application

To shape by application instead, use the application protocol stored in the connection mark (bits 8–23, see [Connection Marks](/netfilter_setup.md#connection-marks)) or [connection labels](/labels.md) in your own rules. For example, to put all Netflix traffic (nDPI protocol 133) in a low-priority class, match the protocol bits of the connection mark in nftables and set the tc class of the packets (`meta priority`):

```shell
# nftables: classify by the protocol bits of the connection mark
sudo nft add table inet qos
sudo nft add chain inet qos post '{ type filter hook postrouting priority mangle + 10; }'
sudo nft add rule inet qos post 'ct mark and 0x00ffff00 == 0x8500 meta priority set 1:20'

# tc classes on the LAN egress
sudo tc qdisc add dev eth1 root handle 1: htb default 10
sudo tc class add dev eth1 parent 1: classid 1:10 htb rate 900mbit
sudo tc class add dev eth1 parent 1: classid 1:20 htb rate 20mbit
```

Check protocol ids with `nedgelite -H`. Do not change the connection mark from your own rules: nEdge Lite and its setup scripts rely on it.

## Writing Your Own Hook

The hook is any executable. nEdge Lite runs it as `<hook> <event> [args]`, waits for it (10 s timeout) and treats a non-zero exit status as a failure. Environment: `NEDGELITE_LAN`, `NEDGELITE_WAN`, `NEDGELITE_SHAPER_STATE` (the state file path).

| Event | Arguments | Meaning |
|-------|-----------|---------|
| `init` | | create qdiscs/tables (startup) |
| `sync` | `<state file>` | rebuild everything from the state file |
| `policy-set` | `<policy_id> <down_kbps> <up_kbps>` | shaped policy created or changed |
| `policy-del` | `<policy_id>` | policy no longer shaped |
| `member-add` / `member-del` | `<policy_id> <ip or network/bits>` | IP member of a shaped policy |
| `user-set` | `<user_id> <policy_id> <user> <down_kbps> <up_kbps>` | user created or its rates changed |
| `user-del` | `<user_id> <user>` | user removed |

User ids (1–60000) are assigned by nEdge Lite, so the hook keeps no state. The state file has one line per object: `policy <id> <down> <up>`, `member <policy_id> <member>`, `user <user_id> <policy_id> <user> <down> <up>`.

## Next Steps

- Route users over several WANs with [Multi-WAN Routing](/multiwan.md)
- Add and remove users at runtime with the [REST API](/rest_api.md)
