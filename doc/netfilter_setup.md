---
title: "Custom Netfilter Setup"
description: "How nEdge Lite receives packets from netfilter: the rules installed by the setup scripts in each mode, and how to write your own iptables or nftables rules."
outline: [2, 3]
---
# Custom Netfilter Setup

nEdge Lite inspects the packets that netfilter rules send to an NFQUEUE. With the systemd service you do not need to write these rules: the service runs the setup script of the [mode](/modes.md) at every start. Read this page to understand what the scripts install, to run them by hand, or to write your own rules, for example to fit nEdge Lite into an existing firewall.

## Understanding NFQUEUE

NFQUEUE is a netfilter target that queues packets to userspace applications for processing. nEdge Lite uses NFQUEUE to:

1.  Receive packets from the kernel
2.  Perform Deep Packet Inspection
3.  Apply policy decisions
4.  Return verdicts (accept/drop) to the kernel

### Key Concepts

**Queue ID**: Each NFQUEUE has a numeric ID (0-65535). nEdge Lite listens on the queue IDs given with `-q` (`--queue-id`).

**Connection Marking (CONNMARK)**: Instead of marking individual packets, nEdge Lite marks entire connections using conntrack. This ensures all packets in a connection follow the same policy.

**Packet Flow**:

```text
PREROUTING  → restore CONNMARK → [verdict 2? DROP]
FORWARD (or INPUT/OUTPUT, or PREROUTING in router mode) → [verdict 0? NFQUEUE → nEdge Lite]
POSTROUTING → [connection verdict still 0? save CONNMARK]
```

Before the drop and queue rules, the setup scripts let DHCP through (UDP 67/68 ↔ 67/68, DHCPv6 546/547 ↔ 546/547), and in bridge mode the broadcast and multicast frames: they are never inspected nor dropped, whatever the policy (see [Traffic That Always Passes](/policies.md#traffic-that-always-passes)).

The mark is saved to the connection only while its verdict is still 0. Once a connection is decided, only nEdge Lite changes its mark (for example when [`--reeval precise`](/policies.md#existing-connections) recomputes the verdict after a policy change).

### Connection Marks

nEdge Lite stores three fields in the 32-bit mark:

| Bits | Mask | Field |
|------|------|-------|
| 0–7 | `0x000000ff` | **verdict**: `0` not decided yet (sent to NFQUEUE), `1` pass, `2` drop, `255` dropped by the policies but passed because of the [Passive mode](/policies.md#passive-mode) |
| 8–23 | `0x00ffff00` | nDPI **application protocol** id (the application if detected, else the master protocol) |
| 24–31 | `0xff000000` | **routing id** of the connection's policy ([Multi-WAN Routing](/multiwan.md), `0` = main routing table) |

Rules that test the verdict must therefore mask the mark: iptables `-m mark --mark 2/0xff`, nftables `meta mark and 0xff == 2`. `conntrack -L` prints the mark in decimal: the verdict is the mark modulo 256, the protocol id is `(mark >> 8) & 0xffff`. For example `mark=30466` is `0x7702`: protocol 119 (Facebook), verdict 2 (drop).

## The Setup Scripts

The scripts are in `/usr/share/nedgelite/scripts`. The service chooses and runs one of them from `nedgelite.conf` (see [How a Mode Is Set Up](/modes.md#how-a-mode-is-set-up)); you can also run them by hand. They all accept:

| Option | Meaning |
|--------|---------|
| `-6`, `--ipv6` | Also install the IPv6 rules |
| `-q`, `--queue <first>[:<num>]` | Queue(s), in the syntax of nEdge Lite's `-q`. Default `0`. `0:4` balances the connections over queues 0–3 (iptables `--queue-balance 0:3`, nftables `queue num 0-3`) |

Every script first removes the rules installed before by any of them, so running another script switches mode cleanly. The iptables rules are tagged with the comment `nedgelite`; the nftables rules are in the tables `ip nedgelite` and `ip6 nedgelite`.

### Host Mode

`default_setup.sh <interface> [-6] [-q <queues>]` ([Host Mode](/host_mode.md)): only the traffic to and from this host on `<interface>` is inspected.

```bash
# Restore the connection mark on incoming and locally generated packets
iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
iptables -t mangle -A OUTPUT -j CONNMARK --restore-mark

# DHCP always passes
iptables -t mangle -A PREROUTING -p udp --sport 67:68 --dport 67:68 -j RETURN
iptables -t mangle -A OUTPUT -p udp --sport 67:68 --dport 67:68 -j RETURN
iptables -A INPUT -i eth0 -p udp --sport 67:68 --dport 67:68 -j RETURN
iptables -A OUTPUT -o eth0 -p udp --sport 67:68 --dport 67:68 -j RETURN

# Verdict 2 -> drop
iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
iptables -t mangle -A OUTPUT -m mark --mark 2/0xff -j DROP

# Undecided connections -> nEdge Lite
iptables -A INPUT -i eth0 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0 --queue-bypass
iptables -A OUTPUT -o eth0 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0 --queue-bypass

# Save the mark to the connection while it is undecided
iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

At its first run (no nEdge Lite rule installed yet) the script flushes the filter and mangle tables, so that the queue rules come first in INPUT and OUTPUT. `default_setup_nft.sh` is the nftables version, used on OpenWrt.

### Bridge Mode

`bridge_setup.sh <lan_interface> <wan_interface> [-6] [-q <queues>]` ([Bridge Mode](/bridge_mode.md)): the two interfaces are bridged and the bridged traffic is inspected.

```bash
# Create the bridge (an existing br0 is reused)
ip link add name br0 type bridge
ip link set dev $LAN_IF master br0
ip link set dev $WAN_IF master br0
ip link set dev br0 up

# Pass the bridged frames through iptables
modprobe br_netfilter

# Mark and queue rules (main rules)
iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
iptables -t mangle -A PREROUTING -p udp --sport 67:68 --dport 67:68 -j RETURN   # DHCP always passes
iptables -t mangle -A FORWARD -p udp --sport 67:68 --dport 67:68 -j RETURN
iptables -t mangle -A FORWARD -m pkttype ! --pkt-type unicast -j RETURN       # broadcast, multicast
iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
iptables -t mangle -A FORWARD -m mark ! --mark 0/0xff -j RETURN
iptables -t mangle -A FORWARD -m physdev --physdev-in $LAN_IF -j NFQUEUE --queue-num 0 --queue-bypass
iptables -t mangle -A FORWARD -m physdev --physdev-in $WAN_IF -j NFQUEUE --queue-num 0 --queue-bypass
iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

Broadcast and multicast frames are not queued: the kernel drops the bridged ones sent to an NFQUEUE, whatever the verdict, which would break DHCP, mDNS and the like across the bridge.

**Warning**: the script flushes all the iptables tables and resets the connection tracking table. Without `--router`, `bridge_setup_nft.sh` sets up the same bridge with nftables (used on OpenWrt). nftables has no `physdev` match: the bridged traffic is selected by the bridge name (`iifname "br-nedgelite" queue num 0 bypass`, the ip hooks see the bridge as the input interface). If the LAN port already belongs to a bridge (for example `br-lan` on OpenWrt), that bridge is used, and the traffic between all its ports is inspected.

### Router Mode

`bridge_setup_nft.sh <lan_interface> <wan_interface>[,<wan_interface>...] --router [-6] [-q <queues>]` ([Router Mode](/router_mode.md)): the traffic routed between the LAN and the WANs is inspected. No bridge is created. The rules, in the table `ip nedgelite`:

```text
chain mangle_pre  (prerouting, priority mangle)
  meta mark set ct mark                     # restore the connection mark
  udp sport 67-68 udp dport 67-68 accept    # DHCP always passes
  meta mark and 0xff == 2 drop              # verdict 2 -> drop
  fib daddr type { local, broadcast, multicast } return   # traffic to the router itself: not inspected
  meta mark and 0xff != 0 return            # decided connections
  iifname { "enp1s0", "enp2s0", "enp3s0" } queue num 0 bypass
chain mangle_post (postrouting, priority mangle)
  ct mark and 0xff == 0 ct mark set mark    # save the mark while undecided
```

Packets are queued in PREROUTING, before the routing decision, so that the routing id set by nEdge Lite selects the WAN. The script resets the connection tracking table, and refuses to run when flow offloading is enabled: offloaded connections skip netfilter and would never be inspected or dropped.

### Removing the Rules

```shell
sudo /usr/share/nedgelite/scripts/remove_setup.sh
```

removes the rules of all the setup scripts (iptables rules tagged `nedgelite`, nftables tables `ip nedgelite` and `ip6 nedgelite`) and nothing else. Add `--bridge` to also delete the bridge created by `bridge_setup.sh` (`br0`) or `bridge_setup_nft.sh` (`br-nedgelite`). Without the rules, traffic is no longer inspected and connections dropped so far are let through.

## Writing Your Own Rules

Any set of rules works as long as it follows the [packet flow](#key-concepts) above: restore the mark, drop verdict 2, queue the packets of undecided connections, save the mark while the connection is undecided. Let DHCP through before the drop and queue rules, so that clients get an address whatever the policy, and on a bridge do not queue broadcast and multicast frames (see [Bridge Mode](#bridge-mode)).

To run the service with your own rules, leave `--lan` and `--wan` out of `nedgelite.conf`: the service then runs no setup script. Load your rules before nEdge Lite starts, for example from `/etc/nedgelite/pre` (see [Managing the Service](/service.md#what-the-service-does-at-start)). Note that the shaping scripts find the interfaces to shape from `--lan` and `--wan`, so [per-user shaping](/shaping.md) needs a custom hook in that case.

### Basic Rules

A minimal set, inspecting all the traffic in PREROUTING (for example on a router):

```shell
sudo iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
sudo iptables -t mangle -A PREROUTING -p udp --sport 67:68 --dport 67:68 -j RETURN
sudo iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
sudo iptables -t mangle -A PREROUTING -m mark --mark 0/0xff -j NFQUEUE --queue-num 0 --queue-bypass
sudo iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

- The `--sport 67:68 --dport 67:68` rule lets DHCP through whatever the policy (both ports must be DHCP ports). For DHCPv6 use `ip6tables` with `546:547`.

- `--restore-mark` copies the connection mark to the packet mark.
- `--save-mark` copies the packet mark to the connection. The `-m connmark --mark 0/0xff` condition saves it only while the connection is undecided, so that a policy re-evaluation is not overwritten by packets already in flight.
- `--queue-num 0` must match nEdge Lite's `-q`.
- `--queue-bypass` lets the packets through while nEdge Lite is not running.

On a router, exclude the traffic addressed to the router itself before the NFQUEUE rule if it must not be inspected (`-m addrtype --dst-type LOCAL -j RETURN`), and configure NAT separately. For multi-WAN routing use the router mode script.

### Multiple Queues

Balance the connections over several queues with `--queue-balance` (first and last queue), and start nEdge Lite with the same queues (first queue and number of queues):

```shell
sudo iptables -t mangle -A PREROUTING -m mark --mark 0/0xff -j NFQUEUE --queue-balance 0:3 --queue-bypass
sudo nedgelite -q 0:4
```

`--queue-balance` keeps all the packets of a connection on the same queue. See [Performance Tuning](/performance.md#multiple-queues).

### IPv6

Add the same rules with `ip6tables`. IPv6 connection tracking is part of the `nf_conntrack` module (on kernels older than 4.19, load `nf_conntrack_ipv6` first). nEdge Lite handles IPv4 and IPv6 without options.

### Interface-Specific Filtering

Filter only specific interfaces:

```shell
# Only inspect traffic on eth0
sudo iptables -t mangle -A PREROUTING -i eth0 -j CONNMARK --restore-mark
sudo iptables -t mangle -A PREROUTING -i eth0 -m mark --mark 2/0xff -j DROP
sudo iptables -t mangle -A PREROUTING -i eth0 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0
sudo iptables -t mangle -A POSTROUTING -o eth0 -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

### Direction-Specific Filtering

Inspect only incoming or outgoing traffic:

```shell
# Only inspect incoming traffic (from WAN)
sudo iptables -t mangle -A PREROUTING -i wan0 -j CONNMARK --restore-mark
sudo iptables -t mangle -A PREROUTING -i wan0 -m mark --mark 2/0xff -j DROP
sudo iptables -t mangle -A PREROUTING -i wan0 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0
sudo iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

### Subnet-Specific Filtering

Apply filtering only to specific IP ranges:

```shell
# Only inspect traffic from 192.168.1.0/24
sudo iptables -t mangle -A PREROUTING -s 192.168.1.0/24 -j CONNMARK --restore-mark
sudo iptables -t mangle -A PREROUTING -s 192.168.1.0/24 -m mark --mark 2/0xff -j DROP
sudo iptables -t mangle -A PREROUTING -s 192.168.1.0/24 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0
sudo iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

### VLANs

nEdge Lite works with VLAN-tagged traffic in bridge mode. To bridge VLAN subinterfaces:

```shell
sudo ip link add name br0 type bridge
sudo ip link set dev br0 up
sudo ip link add link eth0 name eth0.10 type vlan id 10
sudo ip link add link eth0 name eth0.20 type vlan id 20
sudo ip link set dev eth0.10 master br0
sudo ip link set dev eth0.20 master br0
sudo ip link set dev eth0.10 up
sudo ip link set dev eth0.20 up
```

`br_netfilter` passes bridged frames through iptables. To also inspect the VLAN-tagged frames of a trunk port bridged as a whole, enable `net.bridge.bridge-nf-filter-vlan-tagged`:

```shell
sudo sysctl -w net.bridge.bridge-nf-filter-vlan-tagged=1
```

## Viewing and Debugging

### View Current Rules

```shell
# View mangle table
sudo iptables -t mangle -L -n -v

# View specific chain
sudo iptables -t mangle -L PREROUTING -n -v
```

### View NFQUEUE Statistics

```shell
# Check queue statistics (requires nfqueue-utils)
cat /proc/net/netfilter/nfnetlink_queue
```

### View Connection Tracking

```shell
# View all connections
sudo conntrack -L

# View connections with a given mark (decimal)
sudo conntrack -L -m 30466

# View connections with labels (when -L is used)
sudo conntrack -L -o labels

# View statistics
sudo conntrack -S
```

For problems, see [No Packets Reaching nEdge Lite](/troubleshooting.md#no-packets-reaching-nedge-lite) in Troubleshooting.
