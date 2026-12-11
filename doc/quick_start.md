---
title: "Quick Start Guide"
description: "Try nEdge Lite in a few minutes on any Linux box: host mode, the systemd service, a first blocking policy, the Web UI and ntopng."
outline: [2, 3]
---
# Quick Start Guide

This guide gets nEdge Lite running in a few minutes on any Linux box, in [host mode](/host_mode.md): nEdge Lite inspects the traffic of the machine it runs on, so you need no change to your network. To protect a whole network, follow [Bridge Mode](/bridge_mode.md) or [Router Mode](/router_mode.md) instead.

## Prerequisites

1.  nEdge Lite installed, with its license in `/etc/nedgelite.license` ([Installation](/install.md)).
2.  Root access.
3.  The name of the network interface of the box, for example `enp1s0` (`ip -br link` lists them).

::: warning
At its first start, host mode flushes the iptables filter and mangle tables of the box. Use a test machine, or one without firewall rules of its own.
:::

## Step 1: Configure

Create `/etc/nedgelite/nedgelite.conf`:

```text
# Host mode: inspect the traffic of this host on enp1s0
--wan=enp1s0
--queue-id=0

# Web UI
--http-port=127.0.0.1:3002
```

## Step 2: Start

```shell
sudo systemctl enable --now nedgelite
sudo systemctl status nedgelite
```

The service sets up netfilter for host mode and starts nEdge Lite. At the first start nEdge Lite creates the policy file `/etc/nedgelite/rules.conf`, which passes everything.

## Step 3: Check That Traffic Is Inspected

Generate some traffic, then look at the connection marks:

```shell
curl -s -o /dev/null https://www.wikipedia.org
sudo conntrack -L | grep -o 'mark=[0-9]*' | sort | uniq -c
```

Every connection decided by nEdge Lite has a non-zero mark. Its lowest byte is the verdict: `1` pass, `2` drop (see [Connection Marks](/netfilter_setup.md#connection-marks)).

## Step 4: Block Something

Replace the content of `/etc/nedgelite/rules.conf` with a default policy that drops social networks:

```text
{"policy": {"id": 0, "name": "Default", "default_marker": "pass", "markers": {"categories": {"SocialNetwork": "drop"}}}}
```

Reload it and test:

```shell
sudo systemctl reload nedgelite

curl -m 5 https://www.facebook.com     # fails
curl -s -o /dev/null -w '%{http_code}\n' https://www.wikipedia.org   # works
```

## Step 5: Open the Web UI

Create a user, then open <https://127.0.0.1:3002/> in a browser on the box (accept the self-signed certificate):

```shell
sudo nedgelite --add-user admin
```

The Web UI shows the mode and the state of nEdge Lite, and lets you manage groups and policies without editing the policy file. See [Web UI](/web_ui.md).

## Optional: See the Flows in ntopng

nEdge Lite exports the flows it inspects to [ntopng](https://www.ntop.org/products/traffic-analysis/ntop/). Start ntopng as a ZMQ collector (note the trailing `c`):

```shell
sudo ntopng -i tcp://127.0.0.1:5556c
```

add the endpoint to `/etc/nedgelite/nedgelite.conf` and restart nEdge Lite:

```text
--zmq-flow-endpoint=tcp://127.0.0.1:5556
```

```shell
sudo systemctl restart nedgelite
```

The flows appear in ntopng (<http://localhost:3000>), with the application detected by nEdge Lite. See [ntopng Integration](/ntopng_integration.md), also to manage the policies from ntopng.

## Next Steps

- Deploy nEdge Lite on your network: [Choosing a Mode](/modes.md).
- Write your policies: [Policy Rules](/policies.md).
- Learn the service commands: [Managing the Service](/service.md).
- If something does not work: [Troubleshooting](/troubleshooting.md).
