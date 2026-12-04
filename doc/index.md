---
title: "nEdge Lite Documentation"
description: "nEdge Lite is a netfilter-based Layer-7 firewall for Linux: nDPI application detection, per-user policies and shaping, multi-WAN routing, a web UI and ntopng integration."
outline: [2, 3]
---
# nEdge Lite Documentation

![nEdge Lite](img/nedgelite-logo.png){.align-left width="200px"}

nEdge Lite is a Layer-7 firewall for Linux. It receives the first packets of every connection from netfilter, detects the application with nDPI, applies your policies (block, allow, shape, route), and leaves the rest of the connection to the kernel. Flows are exported to ntopng for monitoring.

## Get Started

1.  [Install](/install.md) the package and the license.
2.  Try it in minutes with the [Quick Start Guide](/quick_start.md), or go straight to your deployment:
    - [Bridge Mode](/bridge_mode.md): a transparent box between the LAN and the router.
    - [Router Mode](/router_mode.md): nEdge Lite on the router of the LAN, with one internet link.
    - [Multi-WAN Routing](/multiwan.md): nEdge Lite on the router, with several internet links (failover, load balancing, a WAN per policy).
    - [Host Mode](/host_mode.md): protect a single machine.

    Not sure which one? See [Choosing a Mode](/modes.md).
3.  Write your [policies](/policies.md), or manage them from the [Web UI](/web_ui.md).

## User's Guide

**Getting Started**: [Introduction](/introduction.md) · [Installation](/install.md) · [Quick Start Guide](/quick_start.md)

**Configuration**: [Choosing a Mode](/modes.md) · [Bridge Mode](/bridge_mode.md) · [Router Mode](/router_mode.md) · [Multi-WAN Routing](/multiwan.md) · [Host Mode](/host_mode.md) · [Managing the Service](/service.md)

**Policies and Features**: [Policy Rules](/policies.md) · [Per-User Shaping](/shaping.md) · [Web UI](/web_ui.md) · [ntopng Integration](/ntopng_integration.md)

**Advanced Configuration**: [Custom Netfilter Setup](/netfilter_setup.md) · [Running Without systemd](/manual_start.md) · [Performance Tuning](/performance.md) · [Connection Labels](/labels.md)

**Reference**: [Command-Line Options](/configuration.md) · [REST API](/rest_api.md) · [Troubleshooting](/troubleshooting.md) · [License Management](/license.md)
