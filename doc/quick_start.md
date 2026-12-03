---
title: "Quick Start Guide"
description: "This guide will help you get nEdge Lite up and running quickly. We'll cover a basic deployment scenario with ntopng integration."
outline: [2, 3]
---
# Quick Start Guide

This guide will help you get nEdge Lite up and running quickly. We'll cover a basic deployment scenario with ntopng integration.

## Prerequisites

Before starting, ensure you have:

1.  **Installed nEdge Lite**: Follow the [Installation](/install.md) guide if you haven't already
2.  **Valid License**: Place your license file at `/etc/nedgelite.license`
3.  **Root Access**: All commands must be run as root or with sudo
4.  **Network Interfaces**: At least one network interface for traffic inspection

## Quick Setup (Single Interface)

This is the simplest deployment for testing or protecting traffic on a single interface.

### Step 1: Set Up Netfilter Rules

Run the setup script for single interface mode:

```shell
sudo /usr/share/nedgelite/scripts/default_setup.sh eth0
```

Replace `eth0` with your actual interface name. This script configures iptables to route packets to NFQUEUE.

**What this does:**

- Configures iptables mangle table for CONNMARK save/restore
- Routes undecided connections (verdict 0) to NFQUEUE 0
- Drops connections with verdict 2
- Lets connections with verdict 1 through without inspecting them again

The verdict is the lowest byte of the connection mark (see [Connection Marks](/netfilter_setup.md#connection-marks)).

### Step 2: Start ntopng

On the same host (or a different one), start ntopng with ZMQ collector:

```shell
sudo ntopng -i tcp://127.0.0.1:1234c
```

**Important**: Note the trailing `c` in the endpoint URL. This tells ntopng to act as a ZMQ collector.

ntopng will listen on port 1234 for flow data from nEdge Lite.

### Step 3: Start nEdge Lite

Start nEdge Lite and connect it to ntopng:

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -v
```

**Command breakdown:**

- `-q 0`: Use NFQUEUE ID 0
- `-z tcp://127.0.0.1:1234`: Send flows to ntopng at this ZMQ endpoint
- `-v`: Verbose logging

### Step 4: Verify Operation

1.  **Check nEdge Lite is running:**

    You should see output indicating nEdge Lite has started and is processing packets.

2.  **Generate some traffic:**

    ```shell
    ping 8.8.8.8
    curl http://www.example.com
    ```

3.  **View flows in ntopng:**

    Open your browser and navigate to <http://localhost:3000> (default ntopng web interface). You should see flows appearing in real-time.

4.  **Check connection tracking:**

    ```shell
    sudo conntrack -L | head -20
    ```

    You should see connection marks being applied.

## Quick Setup (Bridge Mode)

Bridge mode allows nEdge Lite to inspect traffic transparently between two network segments.

### Step 1: Set Up Bridge

Run the bridge setup script:

```shell
sudo /usr/share/nedgelite/scripts/bridge_setup.sh eth0 eth1
```

Replace `eth0` (LAN) and `eth1` (WAN) with your actual interface names.

**What this does:**

- Creates a bridge interface `br0`
- Adds both interfaces to the bridge
- Configures iptables for bridge packet filtering
- Routes packets to NFQUEUE for inspection

### Step 2: Start ntopng and nEdge Lite

```shell
# Terminal 1: Start ntopng
sudo ntopng -i tcp://127.0.0.1:1234c

# Terminal 2: Start nEdge Lite
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -v
```

### Step 3: Test Connectivity

From a device on the LAN side, test internet connectivity:

```shell
ping 8.8.8.8
curl http://www.google.com
```

Traffic should flow through the bridge and be inspected by nEdge Lite.

## Using Policy Files

Instead of relying on ntopng for policies, you can write the policy file yourself. nEdge Lite reads it from `/etc/nedgelite/rules.conf` by default (created with a pass-all policy at the first start), or from the path given with `-r`.

### Step 1: Create a Policy File

Create `/etc/nedgelite/rules.conf`:

```json
{
  "pool": {
    "id": 1,
    "name": "Default Pool",
    "ip": ["192.168.1.0/24"]
  },
  "policy": {
    "id": 1
  }
}
{
  "policy": {
    "id": 1,
    "name": "Default Policy",
    "markers": {
      "protocols": {
        "Facebook": "drop",
        "YouTube": "drop",
        "BitTorrent": "drop"
      },
      "categories": {
        "SocialNetwork": "drop",
        "Video": "drop"
      }
    },
    "default_marker": "pass"
  }
}
```

Replace `192.168.1.0/24` with your LAN subnet.

This policy blocks Facebook, YouTube, BitTorrent, and entire categories like Social Networks and Video streaming for the hosts of the pool. Traffic of other hosts is passed, as there is no default policy (id `0`). See [Policy Rules](/policies.md) for the complete format.

### Step 2: Start nEdge Lite with Policy File

```shell
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -z tcp://127.0.0.1:1234 -v
```

**Command breakdown:**

- `-r /etc/nedgelite/rules.conf`: Load policy rules from this file (the default path, shown for clarity)
- Other options remain the same

### Step 3: Test Policy Enforcement

1.  **Try accessing Facebook:**

    ```shell
    curl https://www.facebook.com
    ```

    The connection should be blocked (or hang).

2.  **Try accessing allowed sites:**

    ```shell
    curl https://www.wikipedia.org
    ```

    This should work normally.

3.  **View blocked flows in ntopng:**

    Open ntopng and check for dropped flows.

## Dynamic Policy Updates

For dynamic policy management, use ntopng to send policy updates to nEdge Lite.

### Step 1: Start ntopng with ZMQ Publisher

```shell
sudo ntopng -i tcp://127.0.0.1:5556c --zmq-publish-events tcp://127.0.0.1:5557
```

**Parameters:**

- `-i tcp://127.0.0.1:5556c`: ZMQ collector for flows (note the `c`)
- `--zmq-publish-events tcp://127.0.0.1:5557`: Publish policy events

### Step 2: Start nEdge Lite with Policy Collector

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -p tcp://127.0.0.1:5557 -v
```

**Parameters:**

- `-z tcp://127.0.0.1:5556`: Send flows to ntopng
- `-p tcp://127.0.0.1:5557`: Subscribe to policy updates from ntopng

### Step 3: Configure Policies in ntopng

1.  Open ntopng web interface: <http://localhost:3000>
2.  Navigate to the Policies section
3.  Create or modify policies
4.  nEdge Lite will automatically receive and apply the updates, and write them to its policy file (`/etc/nedgelite/rules.conf`), so they are still in force after a restart

## Reloading Policies

After editing the policy file, you can reload it without restarting:

```shell
# Find the PID
ps aux | grep nedgelite

# Send SIGHUP
sudo kill -HUP <PID>
```

nEdge Lite will reload the policy file and apply the new rules. If the file has errors, they are logged with their line numbers and the running policies are kept. Live connections affected by the change are deleted and inspected again (see [Existing Connections](/policies.md#existing-connections)).

If you are configuring policies via ntopng instead, they are automatically reloaded when changing the policy in ntopng.

## Common Use Cases

The following snippets show the `markers` object of a policy line (see [Policy Rules](/policies.md)).

### Block Social Media

```json
"markers": {
  "categories": {
    "SocialNetwork": "drop"
  }
}
```

### Block Gaming

```json
"markers": {
  "categories": {
    "Game": "drop"
  }
}
```

### Block Streaming Services

```json
"markers": {
  "protocols": {
    "Netflix": "drop",
    "YouTube": "drop",
    "Hulu": "drop",
    "DisneyPlus": "drop"
  }
}
```

### Block P2P File Sharing

```json
"markers": {
  "protocols": {
    "BitTorrent": "drop",
    "eDonkey": "drop"
  }
}
```

### Block Traffic from Specific Countries

Country and continent markers require the GeoIP databases to be configured in the policy file (see [GeoIP Databases](/policies.md#geoip-databases)).

```json
"markers": {
  "countries": {
    "CN": "drop",
    "RU": "drop",
    "KP": "drop"
  }
}
```

### Block Entire Continents

```json
"markers": {
  "continents": {
    "Asia": "drop",
    "Africa": "drop"
  }
}
```

## Next Steps

Now that you have nEdge Lite running, explore these topics:

- **Netfilter Setup**: Learn more about [Netfilter Setup](/netfilter_setup.md) for advanced configurations
- **Configuration**: Explore all [Configuration](/configuration.md) options
- **Policies**: Deep dive into [Policy Rules](/policies.md) for sophisticated filtering
- **ntopng Integration**: Set up advanced [ntopng Integration](/ntopng_integration.md)
- **Advanced Features**: Explore [Advanced Features](/advanced.md) features like multiple queues
- **Troubleshooting**: If you encounter issues, check [Troubleshooting](/troubleshooting.md)
