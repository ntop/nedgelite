---
title: "Bridge Mode"
description: "Install nEdge Lite as a transparent inline bridge between the LAN and the router: interfaces, configuration file, service, verification and first policy."
outline: [2, 3]
---
# Bridge Mode

In bridge mode nEdge Lite runs on a box with two network ports placed on the cable between the LAN and the upstream router. The two ports are bridged, so the box is transparent: no IP address, gateway or DHCP change on the network. All the traffic crossing the bridge is inspected.

```text
LAN switch ──── enp1s0 [ nEdge Lite ] enp2s0 ──── router ──── Internet
                         enp3s0 (management)
```

## Before You Start

- **Two ports for the bridge**, for example `enp1s0` towards the LAN and `enp2s0` towards the router. Their own IP configuration stops being used once they are bridged.
- **A way to reach the box**: a third interface for management (recommended), or an IP address on the bridge `br0` (see [Managing the Box](#managing-the-box)).
- **nEdge Lite and its license installed** ([Installation](/install.md)).

::: warning
The setup script **flushes all the iptables tables** at every start (filter, nat, mangle), and resets the connection tracking table. Do not use bridge mode on a box whose own firewall rules must be kept.
:::

## Step 1: Configure

Create `/etc/nedgelite/nedgelite.conf` (the package installs only an annotated sample, `nedgelite.conf.example`, next to it):

```text
--lan=enp1s0
--wan=enp2s0
--queue-id=0
```

Add `--ipv6` to inspect IPv6 traffic too.

## Step 2: Start the Service

```shell
sudo systemctl enable --now nedgelite
```

At every start the service runs `bridge_setup.sh enp1s0 enp2s0`, which:

- creates the bridge `br0` with the two ports (an existing `br0` is reused);
- passes the bridged traffic through netfilter (`br_netfilter`);
- sends the first packets of every new connection to nEdge Lite (mangle FORWARD, `--queue-bypass`);
- drops the connections that nEdge Lite blocked, and lets the others through in the kernel without inspecting them again.

The rules are listed in [Custom Netfilter Setup](/netfilter_setup.md#bridge-mode).

## Step 3: Verify

1.  The service is running:

    ```shell
    sudo systemctl status nedgelite
    ```

2.  From a LAN device, browse a few sites. The LAN still reaches the internet, through the bridge.

3.  The connections are decided. Every decided connection has a non-zero mark, and the verdict is the mark modulo 256 (`1` pass, `2` drop):

    ```shell
    sudo conntrack -L | grep -o 'mark=[0-9]*' | sort | uniq -c
    ```

4.  The queue rules count packets:

    ```shell
    sudo iptables -t mangle -L FORWARD -v -n
    ```

The [Web UI](/web_ui.md) dashboard shows the mode, **Bridge**, once traffic has been inspected.

## Step 4: Your First Policy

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

New connections to Facebook from the LAN now fail, and `conntrack -L` shows them with a verdict of 2. See [Policy Rules](/policies.md) for everything a policy can match, or manage the policies from the [Web UI](/web_ui.md).

## Optional Features

| Feature | In `nedgelite.conf` | Guide |
|---------|---------------------|-------|
| Web UI and REST API | `--http-port=<management address>:8099` | [Web UI](/web_ui.md) |
| Per-user shaping | `--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh` | [Per-User Shaping](/shaping.md). Download is shaped on the LAN port, upload on the WAN port |
| Flows in ntopng | `--zmq-flow-endpoint=tcp://<ntopng>:5556` | [ntopng Integration](/ntopng_integration.md) |
| Several CPU cores | `--queue-id=0:4` | [Performance Tuning](/performance.md#multiple-queues) |

## Managing the Box

The bridged ports carry no address of their own. To manage the box:

- use a third interface with its own address (recommended), or
- give the bridge an address. Define `br0` with both ports and the address in your network configuration (for example netplan), so it exists at boot: the setup script reuses it. Policies then apply to the box's own traffic through `br0` too.

Do not expose the Web UI on an address reachable from the internet.

## Limits

- No multi-WAN routing: the routing decision is taken by the upstream router. See [Multi-WAN Routing](/multiwan.md).
- VLAN-tagged traffic: see [VLANs](/netfilter_setup.md#vlans).
- Traffic of the box itself through its management interface is not inspected.

## Leaving Bridge Mode

To switch to another mode, change `nedgelite.conf` and restart the service: the bridge rules are removed automatically. The bridge itself is kept, so the two ports stay connected. Delete it with:

```shell
sudo /usr/share/nedgelite/scripts/remove_setup.sh --bridge
```
