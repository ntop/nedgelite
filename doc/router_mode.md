---
title: "Router Mode"
description: "Run nEdge Lite on the Linux router of the LAN, with one WAN: what to configure on the system, the configuration file, the service, verification and first policy."
outline: [2, 3]
---
# Router Mode

In router mode nEdge Lite runs on the Linux router of the LAN: the box that routes the LAN to the internet with NAT. It inspects the traffic routed between the LAN and the WAN, before the routing decision.

```text
LAN 192.168.1.0/24 ──── enp1s0 [ router + nEdge Lite ] enp2s0 ──── Internet
```

This page is for a router with **one WAN**. With several internet links, see [Multi-WAN Routing](/multiwan.md): the system setup is different, as nEdge Lite then also takes care of NAT and of the routing towards the WANs.

## What You Configure, What nEdge Lite Does

nEdge Lite adds inspection to a router: it does not turn a Linux box into one.

| You configure (Step 1) | The setup script does (Step 3) |
|------------------------|--------------------------------|
| The addresses of the LAN and WAN interfaces | IP forwarding |
| The default route through the WAN | Connection tracking accounting and timestamps |
| NAT (masquerade) towards the WAN | The rules that send new connections to nEdge Lite and drop the blocked ones |
| DHCP and DNS for the LAN clients, if the box serves them | |

If the box already works as a router (the LAN clients reach the internet through it), skip to [Step 2](#step-2-configure-nedge-lite).

## Before You Start

- **Flow offloading disabled**: offloaded connections skip netfilter and would never be inspected or dropped. The setup script refuses to run while it is enabled.
- **No other tool changing packet marks** for policy routing (for example OpenWrt `mwan3`).
- **nEdge Lite and its license installed** ([Installation](/install.md)). On OpenWrt, follow `packages/openwrt/README.md` in the nEdge Lite sources instead: OpenWrt is already a router.

## Step 1: Set Up the Router

The example uses Ubuntu with netplan, `enp1s0` as LAN (`192.168.1.1/24`) and `enp2s0` as WAN (address from the provider's DHCP). Adapt it to your distribution.

**Interfaces and default route** (`/etc/netplan/60-router.yaml`, then `sudo netplan apply`):

```yaml
network:
  version: 2
  ethernets:
    enp1s0:                 # LAN
      addresses: [192.168.1.1/24]
    enp2s0:                 # WAN: address and default route from DHCP
      dhcp4: true
```

**NAT** (`/etc/nftables.conf`, then `sudo systemctl enable --now nftables`):

```text
#!/usr/sbin/nft -f
flush ruleset

table ip nat {
  chain postrouting {
    type nat hook postrouting priority srcnat; policy accept;
    oifname "enp2s0" masquerade
  }
}
```

::: warning
`flush ruleset` deletes **all** the nftables tables, including the one of nEdge Lite. At boot `nftables.service` runs before nEdge Lite, so this is fine; if you restart `nftables` later, restart nEdge Lite after it (`sudo systemctl restart nedgelite`).
:::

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

The clients get the box (`192.168.1.1`) as gateway and DNS server when they renew their lease (or reconnect); `journalctl -u dnsmasq -f` shows a `DHCPACK` line for each of them. DHCP is never filtered by nEdge Lite, so the clients get an address whatever the policy, also when the default policy drops (see [Traffic That Always Passes](/policies.md#traffic-that-always-passes)).

- `bind-dynamic` makes dnsmasq listen only on the LAN interface, so it runs next to the local resolver of systemd-resolved (Ubuntu); without it, dnsmasq fails to start with `failed to create listening socket for port 53: Address already in use`. It also picks up the LAN address if it appears after dnsmasq started.
- `DHCP packet received on enp1s0 which has no address` in the log means the LAN interface has no IPv4 address: fix the netplan configuration above.
- `Failed to set DNS configuration: Link lo is loopback device` (from `resolvconf`) is harmless.

Check from a LAN client that the internet is reachable through the box before going on.

## Step 2: Configure nEdge Lite

Create `/etc/nedgelite/nedgelite.conf` (the package installs only an annotated sample, `nedgelite.conf.example`, next to it):

```text
--lan=enp1s0
--wan=enp2s0
--router
--queue-id=0
```

Add `--ipv6` to inspect IPv6 traffic too.

## Step 3: Start the Service

```shell
sudo systemctl enable --now nedgelite
```

At every start the service runs `bridge_setup_nft.sh enp1s0 enp2s0 --router`, which enables IP forwarding and creates the nftables table `ip nedgelite`:

- the first packets of every new connection arriving on the LAN or the WAN go to nEdge Lite, in **PREROUTING**, before the routing decision;
- traffic addressed to the router itself is not inspected;
- connections blocked by nEdge Lite are dropped, the others go through in the kernel without being inspected again.

Your NAT, routes and other rules are not touched. The rules are listed in [Custom Netfilter Setup](/netfilter_setup.md#router-mode).

::: warning
The setup script resets the connection tracking table at every start of the service: open connections, including their NAT mappings, are interrupted and the applications reconnect. Restart the service at a quiet time.
:::

## Step 4: Verify

1.  The service is running:

    ```shell
    sudo systemctl status nedgelite
    ```

2.  The LAN still reaches the internet.

3.  The connections are decided. Every decided connection has a non-zero mark, and the verdict is the mark modulo 256 (`1` pass, `2` drop):

    ```shell
    sudo conntrack -L | grep -o 'mark=[0-9]*' | sort | uniq -c
    ```

4.  The rules are installed:

    ```shell
    sudo nft list table ip nedgelite
    ```

The [Web UI](/web_ui.md) dashboard shows the mode, **Router**, once traffic has been inspected.

## Step 5: Your First Policy

The policy file `/etc/nedgelite/rules.conf` passes everything at the first start. To block BitTorrent and social networks for the LAN `192.168.1.0/24`, replace its content with:

```text
{"policy": {"id": 0, "name": "Default", "default_marker": "pass", "markers": {}}}
{"policy": {"id": 1, "name": "LAN", "default_marker": "pass", "markers": {"protocols": {"BitTorrent": "drop"}, "categories": {"SocialNetwork": "drop"}}}}
{"pool": {"id": 1, "name": "LAN", "ip": ["192.168.1.0/24"]}, "policy": {"id": 1}}
```

and reload it:

```shell
sudo systemctl reload nedgelite
```

See [Policy Rules](/policies.md) for everything a policy can match, or manage the policies from the [Web UI](/web_ui.md).

## Optional Features

| Feature | In `nedgelite.conf` | Guide |
|---------|---------------------|-------|
| Web UI and REST API | `--http-port=192.168.1.1:8099` (the LAN address) | [Web UI](/web_ui.md) |
| Per-user shaping | `--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh` | [Per-User Shaping](/shaping.md). Download is shaped on the LAN egress, upload on an IFB fed by the LAN ingress |
| Flows in ntopng | `--zmq-flow-endpoint=tcp://<ntopng>:5556` | [ntopng Integration](/ntopng_integration.md) |
| Several CPU cores | `--queue-id=0:4` | [Performance Tuning](/performance.md#multiple-queues) |
| A second WAN | `--wan=enp2s0,enp3s0` + routing objects | [Multi-WAN Routing](/multiwan.md) |

Never expose the Web UI on the WAN address.

## Leaving Router Mode

To switch to another mode, change `nedgelite.conf` and restart the service: the rules of router mode are removed automatically. Your router configuration (addresses, routes, NAT, DHCP) is not touched.
