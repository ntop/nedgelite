---
title: "Choosing a Mode"
description: "nEdge Lite runs in one of four modes: bridge, router, multi-WAN router or host. Compare them and pick the one that fits your network."
outline: [2, 3]
---
# Choosing a Mode

nEdge Lite inspects the traffic that Linux netfilter hands over to it. Where it sits in your network decides which traffic that is. There are four modes. Multi-WAN is router mode with several WANs and routing objects in the policy file, but the system setup differs, so it has its own guide:

| | Bridge | Router | Multi-WAN | Host |
|---|---|---|---|---|
| **Where nEdge Lite runs** | An inline box between the LAN and the upstream router | The router of the LAN | The router of the LAN, with several internet links | The server or PC to protect |
| **What is inspected** | All the traffic crossing the bridge | All the traffic routed between the LAN and the WAN | All the traffic routed between the LAN and the WANs | Only the traffic to and from this host |
| **System setup by you** | None: transparent, no IP addresses | A working router: addresses, default route, NAT | Addresses and one default route per WAN (NAT is provided) | None |
| **Interfaces** | Two ports (LAN, WAN) + management | A LAN and a WAN | A LAN and two or more WANs | One |
| **`nedgelite.conf`** | `--lan`, `--wan` | `--lan`, `--wan`, `--router` | `--lan`, `--wan=a,b,...`, `--router` | `--wan` only |
| **Policies, Web UI, ntopng** | Yes | Yes | Yes | Yes |
| **[Per-user shaping](/shaping.md)** | Yes | Yes | Yes | Yes (users are the remote peers) |
| **WAN per policy, failover, load balancing** | No | No | Yes | No |
| **IPv6** | Yes (`--ipv6`) | Yes (`--ipv6`) | Inspection yes, routing IPv4 only | Yes (`--ipv6`) |

```text
Bridge:     LAN ──[ enp1s0  nEdge Lite  enp2s0 ]── upstream router ── Internet
Router:     LAN ──[ enp1s0  nEdge Lite  enp2s0 ]── Internet
Multi-WAN:  LAN ──[ enp1s0  nEdge Lite  enp2s0, enp3s0 ]── two or more internet links
Host:             [ server: nEdge Lite  enp1s0 ]── network
```

## Which one?

- **You want to filter a whole network and keep your current router** → [Bridge Mode](/bridge_mode.md). Put the box on the cable between the LAN switch and the router. Nothing else changes.
- **The box running nEdge Lite is (or will be) the router** of the LAN, with one internet link → [Router Mode](/router_mode.md).
- **Same, with several internet links**, for failover, load balancing or a WAN per group of users → [Multi-WAN Routing](/multiwan.md).
- **You want to protect a single machine**, for example a server, or just try nEdge Lite → [Host Mode](/host_mode.md). Other devices on the network are not inspected.

## How a mode is set up

You do not configure netfilter yourself. The mode is chosen in `/etc/nedgelite/nedgelite.conf` by the interfaces you set, and at every start the `nedgelite` service runs the matching setup script:

| Options | Mode | Setup script |
|---------|------|--------------|
| `--lan`, `--wan`, `--router` | Router, Multi-WAN | `bridge_setup_nft.sh <LAN> <WAN>[,<WAN>...] --router` |
| `--lan`, `--wan` | Bridge | `bridge_setup.sh <LAN> <WAN>` |
| `--wan` | Host | `default_setup.sh <WAN>` |

The script also gets `-6` when `--ipv6` is set and the queues of `--queue-id`. When you switch mode, the rules of the previous mode are removed automatically. See [Managing the Service](/service.md) for the details, and [Custom Netfilter Setup](/netfilter_setup.md) to write your own rules instead.

Whatever the mode, the steps are the same:

1. Install nEdge Lite and its license ([Installation](/install.md)).
2. Write `/etc/nedgelite/nedgelite.conf` for the mode.
3. Start the service: `sudo systemctl enable --now nedgelite`.
4. Write your [policies](/policies.md), in the policy file or from the [Web UI](/web_ui.md).
