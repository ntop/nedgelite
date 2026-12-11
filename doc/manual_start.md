---
title: "Running Without systemd"
description: "Set up netfilter and start nEdge Lite by hand, for testing, debugging or on systems without systemd."
outline: [2, 3]
---
# Running Without systemd

The [service](/service.md) is the recommended way to run nEdge Lite. To test an option, debug, or run on a system without systemd, you can do its steps by hand. Stop the service first (`sudo systemctl stop nedgelite`): two instances cannot use the same queue.

## Step 1: Set Up Netfilter

Run the setup script of your [mode](/modes.md), with the same queues you will give to nEdge Lite:

```shell
# Bridge mode
sudo /usr/share/nedgelite/scripts/bridge_setup.sh enp1s0 enp2s0

# Router mode, two WANs, four queues, IPv6 too
sudo /usr/share/nedgelite/scripts/bridge_setup_nft.sh enp1s0 enp2s0,enp3s0 --router -q 0:4 -6

# Host mode
sudo /usr/share/nedgelite/scripts/default_setup.sh enp1s0
```

or load your own rules (see [Custom Netfilter Setup](/netfilter_setup.md)). The rules stay in place until reboot, or until you remove them with `remove_setup.sh`.

## Step 2: Start nEdge Lite

In the foreground, with the options on the command line (see [Command-Line Options](/configuration.md)):

```shell
sudo nedgelite -q 0 -v
```

or with a configuration file, given as the only argument:

```shell
sudo nedgelite /etc/nedgelite/nedgelite.conf
```

`-v` logs every verdict, which is useful while testing. Stop with Ctrl+C.

At startup, unless `-s` is given, nEdge Lite enables conntrack accounting and timestamps (`nf_conntrack_acct`, `nf_conntrack_timestamp`) and resets the `nfacct` counters. It must run as root.

## Reloading and Stopping

```shell
# Reload the policy file
sudo kill -HUP $(pidof nedgelite)

# Stop
sudo kill -TERM $(pidof nedgelite)
```

## Multi-WAN Gateway Monitor

With multi-WAN routing, also run the gateway monitor, which the `nedgelite-gw-monitor` service runs otherwise:

```shell
sudo /usr/share/nedgelite/scripts/routing/nedgelite-routing monitor
```

## Other Init Systems

To start nEdge Lite at boot without systemd, run the same two steps from your init system: the setup script once, then `nedgelite <configuration file>` as a long-running process, restarted if it exits. On OpenWrt, see `packages/openwrt/README.md` in the nEdge Lite sources.
