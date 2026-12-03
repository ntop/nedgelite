---
title: "Netfilter Setup"
description: "nEdge Lite relies on Linux netfilter (iptables) to intercept packets for inspection. This section explains how to configure netfilter for different deploymen..."
outline: [2, 3]
---
# Netfilter Setup

nEdge Lite relies on Linux netfilter (iptables) to intercept packets for inspection. This section explains how to configure netfilter for different deployment scenarios, however reading this section is usually not required when using the provided scripts as explained in the Quick Start Guide section.

## Understanding NFQUEUE

NFQUEUE is a netfilter target that queues packets to userspace applications for processing. nEdge Lite uses NFQUEUE to:

1.  Receive packets from the kernel
2.  Perform Deep Packet Inspection
3.  Apply policy decisions
4.  Return verdicts (accept/drop) to the kernel

### Key Concepts

**Queue ID**: Each NFQUEUE has a numeric ID (0-65535). nEdge Lite listens on specific queue IDs specified with the `-q` option.

**Connection Marking (CONNMARK)**: Instead of marking individual packets, nEdge Lite marks entire connections using conntrack. This ensures all packets in a connection follow the same policy.

**Packet Flow**:

```text
PREROUTING  → restore CONNMARK → [verdict 2? DROP]
FORWARD (or INPUT/OUTPUT, or PREROUTING in router mode) → [verdict 0? NFQUEUE → nEdge Lite]
POSTROUTING → [connection verdict still 0? save CONNMARK]
```

The mark is saved to the connection only while its verdict is still 0. Once a connection is decided, only nEdge Lite changes its mark (for example when [`--reeval precise`](/policies.md#existing-connections) recomputes the verdict after a policy change).

### Connection Marks

nEdge Lite stores three fields in the 32-bit mark:

| Bits | Mask | Field |
|------|------|-------|
| 0–7 | `0x000000ff` | **verdict**: `0` not decided yet (sent to NFQUEUE), `1` pass, `2` drop |
| 8–23 | `0x00ffff00` | nDPI **application protocol** id (the application if detected, else the master protocol) |
| 24–31 | `0xff000000` | **routing id** of the connection's policy ([Multi-WAN Routing](/multiwan.md), `0` = main routing table) |

Rules that test the verdict must therefore mask the mark: iptables `-m mark --mark 2/0xff`, nftables `meta mark and 0xff == 2`. `conntrack -L` prints the mark in decimal: the verdict is the mark modulo 256, the protocol id is `(mark >> 8) & 0xffff`. For example `mark=30466` is `0x7702`: protocol 119 (Facebook), verdict 2 (drop).

## Setup Scripts

nEdge Lite includes setup scripts for common deployment scenarios.

### Single Interface Mode

Use this mode when protecting traffic on a single network interface (e.g., protecting local services or gateway traffic).

**Script**: `/usr/share/nedgelite/scripts/default_setup.sh`

**Usage**:

```shell
sudo /usr/share/nedgelite/scripts/default_setup.sh <interface>
```

**Example**:

```shell
sudo /usr/share/nedgelite/scripts/default_setup.sh eth0
```

**What it does** (main rules):

```bash
# Restore the connection mark on incoming and locally generated packets
iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
iptables -t mangle -A OUTPUT -j CONNMARK --restore-mark

# Verdict 2 -> drop
iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
iptables -t mangle -A OUTPUT -m mark --mark 2/0xff -j DROP

# Undecided connections -> nEdge Lite
iptables -A INPUT -i eth0 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0 --queue-bypass
iptables -A OUTPUT -o eth0 -m mark --mark 0/0xff -j NFQUEUE --queue-num 0 --queue-bypass

# Save the mark to the connection while it is undecided
iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

Add `-6` to install the same rules for IPv6. [Per-user shaping](/shaping.md) works in this mode too (the users are the remote peers of the host); multi-WAN routing does not.

### Bridge Mode

Use this mode for transparent inspection between two network segments (e.g., LAN and WAN).

**Script**: `/usr/share/nedgelite/scripts/bridge_setup.sh`

**Usage**:

```shell
sudo /usr/share/nedgelite/scripts/bridge_setup.sh <lan_interface> <wan_interface>
```

**Example**:

```shell
sudo /usr/share/nedgelite/scripts/bridge_setup.sh eth0 eth1
```

**What it does**:

```bash
# Create bridge
ip link add name br0 type bridge
ip link set dev $LAN_IF master br0
ip link set dev $WAN_IF master br0
ip link set dev br0 up
ip link set dev $LAN_IF up
ip link set dev $WAN_IF up

# Enable bridge netfilter
modprobe br_netfilter
echo 1 > /proc/sys/net/bridge/bridge-nf-call-iptables

# Configure iptables for bridge (main rules)
iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
iptables -t mangle -A FORWARD -m mark ! --mark 0/0xff -j RETURN
iptables -t mangle -A FORWARD -j NFQUEUE --queue-num 0 --queue-bypass -m physdev --physdev-in $LAN_IF
iptables -t mangle -A FORWARD -j NFQUEUE --queue-num 0 --queue-bypass -m physdev --physdev-in $WAN_IF
iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

**Warning**: the script flushes all iptables tables.

### Router Mode

Use this mode on a Linux router (a LAN interface and one or more WAN interfaces, with NAT), for example with [Multi-WAN Routing](/multiwan.md).

**Script**: `/usr/share/nedgelite/scripts/bridge_setup_nft.sh` (nftables)

**Usage**:

```shell
sudo /usr/share/nedgelite/scripts/bridge_setup_nft.sh <lan_interface> <wan_interface>[,<wan_interface>...] --router
```

**What it does** (table `ip nedgelite`):

```text
chain mangle_pre  (prerouting, priority mangle)
  meta mark set ct mark                     # restore the connection mark
  meta mark and 0xff == 2 drop              # verdict 2 -> drop
  fib daddr type local return               # traffic to the router itself: not inspected
  meta mark and 0xff != 0 return            # decided connections
  iifname { "enp1s0", "enp2s0", "enp3s0" } queue num 0 bypass
chain mangle_post (postrouting, priority mangle)
  ct mark and 0xff == 0 ct mark set mark    # save the mark while undecided
```

Packets are queued in PREROUTING, before the routing decision, so that the routing id set by nEdge Lite selects the WAN. With systemd, add `--router` to `/etc/nedgelite/nedgelite.conf`. Without `--router`, the same script sets up a bridge with nftables (used on OpenWrt).

The nftables scripts refuse to run when flow offloading is enabled: offloaded connections skip netfilter and would never be inspected or dropped.

**Bridge with VLANs**:

If using VLAN trunking, you can create VLAN subinterfaces on the bridge:

```shell
# Add VLAN 10
ip link add link br0 name br0.10 type vlan id 10
ip link set dev br0.10 up
ip addr add 192.168.10.1/24 dev br0.10
```

## Manual Configuration

For custom deployments, you can manually configure iptables.

### Basic Manual Setup

```shell
# Enable conntrack features
sudo sysctl -w net.netfilter.nf_conntrack_acct=1
sudo sysctl -w net.netfilter.nf_conntrack_timestamp=1

# Configure iptables (example for FORWARD chain)
sudo iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
sudo iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
sudo iptables -t mangle -A PREROUTING -m mark --mark 0/0xff -j NFQUEUE --queue-num 0 --queue-bypass
sudo iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

**Important Options**:

- `--restore-mark`: Copies conntrack mark to packet mark
- `--save-mark`: Copies packet mark back to conntrack. The `-m connmark --mark 0/0xff` condition saves it only while the connection is undecided, so that a policy re-evaluation is not overwritten by packets already in flight
- `--queue-num 0`: Specifies NFQUEUE ID (must match nEdge Lite's `-q` option)
- `--queue-bypass`: If nEdge Lite is not running, packets pass through (optional, but recommended for testing)

### Multiple Queue Configuration

For load balancing across CPU cores, use multiple queues:

```shell
# Configure 4 queues (0-3)
sudo iptables -t mangle -A PREROUTING -j CONNMARK --restore-mark
sudo iptables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
sudo iptables -t mangle -A PREROUTING -m mark --mark 0/0xff -j NFQUEUE --queue-balance 0:3 --queue-cpu-fanout
sudo iptables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

Then start nEdge Lite with:

```shell
sudo nedgelite -q 0:4 -z tcp://127.0.0.1:1234
```

**Options explained**:

- `--queue-balance 0:3`: Distribute packets across queues 0-3
- `--queue-cpu-fanout`: Pin queues to CPU cores for better performance

### IPv6 Support

To filter IPv6 traffic, add corresponding ip6tables rules:

```shell
# Enable IPv6 conntrack
sudo modprobe nf_conntrack_ipv6

# Configure ip6tables
sudo ip6tables -t mangle -A PREROUTING -j CONNMARK --restore-mark
sudo ip6tables -t mangle -A PREROUTING -m mark --mark 2/0xff -j DROP
sudo ip6tables -t mangle -A PREROUTING -m mark --mark 0/0xff -j NFQUEUE --queue-num 0
sudo ip6tables -t mangle -A POSTROUTING -m connmark --mark 0/0xff -j CONNMARK --save-mark
```

## Advanced Scenarios

### Routers with iptables

The rules above in PREROUTING also work on a router, with NAT configured separately (`iptables -t nat -A POSTROUTING -o wan0 -j MASQUERADE`). Exclude traffic addressed to the router itself before the NFQUEUE rule if it must not be inspected (`-m addrtype --dst-type LOCAL -j RETURN`). For multi-WAN routing use the [Router Mode](#router-mode) script.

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

### Clearing Rules

To remove all iptables rules:

```shell
# Flush all chains
sudo iptables -t mangle -F

# Delete custom chains
sudo iptables -t mangle -X

# Reset policies to ACCEPT
sudo iptables -t mangle -P PREROUTING ACCEPT
sudo iptables -t mangle -P POSTROUTING ACCEPT
```

## Troubleshooting

### Packets Not Reaching nEdge Lite

1.  **Check iptables rules**:

    ```shell
    sudo iptables -t mangle -L -n -v
    ```

    Look for NFQUEUE rules and verify packet counters are increasing.

2.  **Verify queue ID**:

    Ensure iptables `--queue-num` matches nEdge Lite's `-q` option.

3.  **Check conntrack**:

    ```shell
    sudo conntrack -L | grep -o 'mark=[0-9]*' | sort | uniq -c
    ```

    Decided connections have a non-zero verdict (mark modulo 256).

### nEdge Lite Not Starting

1.  **Check if queue is already in use**:

    ```shell
    cat /proc/net/netfilter/nfnetlink_queue
    ```

2.  **Use queue-bypass**:

    Add `--queue-bypass` to iptables rules for testing.

### Performance Issues

1.  **Use multiple queues**:

    Distribute load across CPU cores (see Multiple Queue Configuration above).

2.  **Check CPU affinity**:

    Pin nEdge Lite threads to specific CPU cores.

3.  **Monitor queue depth**:

    ```shell
    watch -n 1 'cat /proc/net/netfilter/nfnetlink_queue'
    ```

## Next Steps

- Learn about all [Configuration](/configuration.md) options for nEdge Lite
- Understand [Policy Rules](/policies.md) for traffic filtering
- Explore [Advanced Features](/advanced.md) features
