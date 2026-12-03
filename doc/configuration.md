---
title: "Configuration"
description: "This section covers all configuration options available in nEdge Lite, including command-line arguments, environment variables, and runtime behavior."
outline: [2, 3]
---
# Configuration

This section covers all configuration options available in nEdge Lite, including command-line arguments, environment variables, and runtime behavior.

## Command-Line Options

### Basic Options

**-q, --queue-id \<id\>\[:\<num\>\]**

Specifies the NFQUEUE ID(s) to listen on.

- Single queue: `-q 0`
- Multiple queues: `-q 0:4` (uses queues 0, 1, 2, 3)

The number of queues determines thread count. Each queue is handled by a separate thread.

**Examples**:

```shell
# Single queue
sudo nedgelite -q 0

# Four queues (0-3) for load balancing
sudo nedgelite -q 0:4

# Eight queues starting at queue 10
sudo nedgelite -q 10:8
```

**-v, --verbose**

Enable verbose logging output. Shows detailed information about packet processing, protocol detection, and flow management.

```shell
sudo nedgelite -q 0 -v
```

**-h, --help**

Display help message with all available options.

```shell
nedgelite --help
```

**-V, --version**

Display version information.

```shell
nedgelite --version
```

**-l, --log-file \<path\>**

Append a line for each detected flow (the same line logged with `-v` when the verdict is taken) to the given file.

```shell
sudo nedgelite -q 0 -l /var/log/nedgelite-flows.log
```

**-H**

Display the verbose help, followed by the lists of supported nDPI protocols, categories and flow risks (with their ids, codes and short names), as accepted by the label map (see [Connection Labels](/advanced.md#connection-labels)).

```shell
nedgelite -H
```

### Policy Options

**-r, --rules \<path\>**

The policy file: pools, policies and routing objects (see [Policy Rules](/policies.md)). Default: `/etc/nedgelite/rules.conf`. When the default file does not exist, it is created with a pass-all policy; a file given with `-r` must exist. An invalid file at startup makes nEdge Lite exit.

```shell
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf
```

Reload the file without restarting by sending SIGHUP to the nEdge Lite process (an invalid file is rejected and the running policies are kept):

```shell
sudo kill -HUP $(pidof nedgelite)
```

Policies pushed by ntopng (`-p`) and by the REST API are written to this file.

**-p, --zmq-policy-endpoint \<url\>**

Subscribe to policy updates from ntopng via ZeroMQ. This enables dynamic policy management through ntopng's web interface. Pushed policies are validated and written to the `-r` file.

```shell
sudo nedgelite -q 0 -p tcp://127.0.0.1:5557
```

Multiple endpoints are supported for redundancy:

```shell
sudo nedgelite -q 0 -p tcp://127.0.0.1:5557 -p tcp://10.0.0.1:5557
```

**--reeval flush|precise|off**

What happens to live connections affected by a policy change (see [Existing Connections](/policies.md#existing-connections)):

- `flush` (default): their connection tracking entries are deleted, so they are inspected again.
- `precise`: their verdict is recomputed in place from the application protocol stored in the connection mark, without interrupting them (best effort: hostname, flow risk and MAC pool rules are not re-evaluated).
- `off`: they keep their verdict.

```shell
sudo nedgelite -q 0 --reeval precise
```

**--max-pools \<num\>**, **--max-policies \<num\>**

Maximum number of pools and policies in the policy file, 1–65535. Default: 16 each. A file over the limits is rejected.

```shell
sudo nedgelite -q 0 --max-pools 256 --max-policies 64
```

### Shaping and Routing Options

**--lan \<interface\>**, **--wan \<interface\>\[,\<interface\>...\]**

The LAN and WAN interfaces. They are used by the systemd service to choose the setup script (see [Netfilter Setup](/netfilter_setup.md)) and passed to the shaping script, which finds the interfaces to shape from them. In router mode `--wan` can list several WANs.

**--router**

Router mode: the systemd service sets up netfilter with `bridge_setup_nft.sh <LAN> <WAN>[,<WAN>...] --router` (queue in PREROUTING). Required for [Multi-WAN Routing](/multiwan.md). Ignored by nEdge Lite itself.

**--shaper-hook \<path\>**

Enable [Per-User Shaping](/shaping.md) with the given script, usually `/usr/share/nedgelite/scripts/shaper/shaper-htb.sh` (tc HTB) or `/usr/share/nedgelite/scripts/shaper/shaper-meter-nft.sh` (nftables meters). Without it, the `shaping` keys of the policies are ignored.

**--shaper-idle-timeout \<seconds\>**

Users inside network (CIDR) members are removed from shaping after this many seconds without connections. Default: 600, minimum 10.

**--routing-hook \<path\>**

The multi-WAN routing script, run when the routing objects of the policy file change. Default: `/usr/share/nedgelite/scripts/routing/nedgelite-routing`.

### REST API Options

See [REST API](/rest_api.md).

**--http-port \[\<addr\>:\]\<port\>**

Enable the REST API on HTTPS. The address defaults to `127.0.0.1`.

```shell
sudo nedgelite -q 0 --http-port 127.0.0.1:8099 --http-token-file /etc/nedgelite/rest.token
```

**--http-token-file \<path\>**, **--http-token \<token\>**

The bearer token required by every request, at least 16 characters. Prefer the file: a token on the command line is visible in the process list.

**--http-cert \<path\>**

PEM file with the certificate and private key. Default: `/etc/nedgelite/rest.pem` (a self-signed certificate is created when missing).

**--http-users \<path\>**

Users and password hashes for logins (see [Users and Sessions](/rest_api.md#users-and-sessions)). Default: `/etc/nedgelite/users`.

**--add-user \<name\> \[--role admin|readonly\]**, **--passwd \<name\> \[--role ...\]**, **--del-user \<name\>**, **--list-users**

Manage the users file, then exit. The password is asked on the terminal.

```shell
sudo nedgelite --add-user alice
```

**--http-docroot \<path\>**, **--http-ui on|off**

Directory of the web UI files, served on the REST API port (default `/usr/share/nedgelite/httpdocs`), and whether to serve them (default `on`). See [Web UI](/web_ui.md).

### Flow Export Options

**-z, --zmq-flow-endpoint \<url\>**

Send flow data to ntopng via ZeroMQ. This is typically required for monitoring and visualization.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234
```

Multiple endpoints are supported to send flows to multiple ntopng instances:

```shell
sudo nedgelite -q 0 -z tcp://192.168.1.10:1234 -z tcp://192.168.1.20:1234
```

**-j, --json**

Export flows in JSON format instead of the default TLV (Type-Length-Value) format.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -j
```

**Note**: TLV format is more compact and efficient. Use JSON only if required for debugging or custom integrations.

**-f, --flush**

Flush flows immediately over ZMQ without batching. This reduces latency but may increase overhead.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -f
```

**-u, --flow-update \<seconds\>**

Set the interval (in seconds) for periodic flow updates. Default is 60 seconds.

```shell
# Update flows every 10 seconds
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -u 10
```

**Range**: 3-120 seconds

**-y, --zmq-encryption-key \<key\>**

Enable ZeroMQ CURVE encryption for secure flow export. Provide the server's public key.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -y "server-public-key"
```

### Connection Tracking Options

**-s, --skip-ct-reset**

Skip conntrack initialization at startup. By default, nEdge Lite:

- Enables conntrack accounting
- Enables conntrack timestamps
- Flushes nfacct counters

Use this option if these settings are already configured or managed externally.

```shell
sudo nedgelite -q 0 -s
```

### Connection Label Options

nEdge Lite can tag connections with conntrack labels (connlabels) describing what nDPI detected, so that iptables rules can match on them. See [Connection Labels](/advanced.md#connection-labels) for details and examples.

**-L, --labels \<path\>**

Enable connection labels, using the specified label map file. The map selects which nDPI protocols, categories and flow risks set which of the 128 available label bits.

```shell
sudo nedgelite -q 0 -L /etc/nedgelite/labels.conf
```

**-o, --connlabel \<dir\>**

Generate `<dir>/connlabel.conf` from the label map, then exit. The file assigns a name to each label bit used by the map and must be installed as `/etc/xtables/connlabel.conf` so that iptables and conntrack can refer to labels by name. Requires `-L`. Label names contain only letters, digits and `-`.

```shell
nedgelite -L /etc/nedgelite/labels.conf -o /tmp
sudo mkdir -p /etc/xtables
sudo cp /tmp/connlabel.conf /etc/xtables/connlabel.conf
```

### License Options

**--show-system-id**

Display the system ID used for license generation.

```shell
nedgelite --show-system-id
```

**--check-license**

Check the validity of the installed license.

```shell
nedgelite --check-license
```

**--check-maintenance**

Check the maintenance expiration date.

```shell
nedgelite --check-maintenance
```

## Configuration Files

### License File

**Locations** (checked in order):

1.  `nedgelite.license` (current directory)
2.  `/etc/nedgelite.license`

**Format**: Binary license file provided by ntop.org

### Policy File

**Location**: `/etc/nedgelite/rules.conf`, or the path given with `-r`

**Format**: JSON objects, one per line or spanning several lines, with `#` comment lines

**Example**: `/usr/share/nedgelite/rules/example.conf`

See [Policy Rules](/policies.md) for detailed policy file format.

### Configuration File

**Location**: `/etc/nedgelite/nedgelite.conf` (systemd service)

nEdge Lite can read its options from a file given as the only argument: one option per line (`--option=value`), `#` comments.

```text
--lan=eth1
--wan=eth2
--queue-id=0
--rules=/etc/nedgelite/rules.conf
--reeval=flush
--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh
--http-port=127.0.0.1:8099
--http-token-file=/etc/nedgelite/rest.token
--zmq-flow-endpoint=tcp://127.0.0.1:5556
--zmq-policy-endpoint=tcp://127.0.0.1:5557
```

```shell
sudo nedgelite /etc/nedgelite/nedgelite.conf
```

The systemd service (`systemctl start nedgelite`) reads `--lan`, `--wan` and `--router` from this file to set up netfilter, then starts nEdge Lite with it.

### Label Map File

**Location**: Specified with `-L` option

**Format**: Text, one `<bit> <type> <name> [<label>]` mapping per line

**Example**: `/etc/nedgelite/labels.conf`

See [Connection Labels](/advanced.md#connection-labels) for the file format.

## Runtime Configuration

### Signals

nEdge Lite responds to POSIX signals:

**SIGINT / SIGTERM**

Gracefully shutdown nEdge Lite:

```shell
sudo kill -TERM $(pidof nedgelite)
# or press Ctrl+C
```

**SIGHUP**

Reload the policy file (the running policies are kept if the new file is invalid):

```shell
sudo kill -HUP $(pidof nedgelite)
```

### System Settings

nEdge Lite requires specific kernel settings for optimal operation:

**Conntrack Accounting**:

```shell
echo 1 | sudo tee /proc/sys/net/netfilter/nf_conntrack_acct
```

**Conntrack Timestamps**:

```shell
echo 1 | sudo tee /proc/sys/net/netfilter/nf_conntrack_timestamp
```

**Conntrack Table Size** (for high connection counts):

```shell
# Increase conntrack table size
echo 262144 | sudo tee /proc/sys/net/netfilter/nf_conntrack_max
```

**Conntrack Timeouts** (adjust as needed):

```shell
# TCP established timeout (default: 5 days)
echo 3600 | sudo tee /proc/sys/net/netfilter/nf_conntrack_tcp_timeout_established
```

Make these settings persistent by adding them to `/etc/sysctl.conf`:

```shell
net.netfilter.nf_conntrack_acct=1
net.netfilter.nf_conntrack_timestamp=1
net.netfilter.nf_conntrack_max=262144
net.netfilter.nf_conntrack_tcp_timeout_established=3600
```

## Common Configuration Examples

### Standalone with Static Policy

```shell
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -v
```

### Integrated with ntopng

```shell
# On ntopng host
sudo ntopng -i tcp://0.0.0.0:5556c --zmq-publish-events tcp://0.0.0.0:5557

# On nEdge Lite host
sudo nedgelite -q 0 -z tcp://ntopng-server:5556 -p tcp://ntopng-server:5557
```

### Multi-Queue for Performance

```shell
# Configure 8 queues
sudo nedgelite -q 0:8 -z tcp://127.0.0.1:1234 -u 15
```

### Bridge Mode with Policy File

```shell
# Set up bridge
sudo /usr/share/nedgelite/scripts/bridge_setup.sh eth0 eth1

# Start nEdge Lite
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -z tcp://127.0.0.1:1234
```

### Connection Labels

```shell
# Generate and install connlabel.conf (once, and after changing the map)
nedgelite -L /etc/nedgelite/labels.conf -o /tmp
sudo cp /tmp/connlabel.conf /etc/xtables/connlabel.conf

# Start nEdge Lite with labels enabled
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -L /etc/nedgelite/labels.conf
```

### Router with Multi-WAN, Shaping and REST API

```shell
# /etc/nedgelite/nedgelite.conf
--lan=enp1s0
--wan=enp2s0,enp3s0
--router
--queue-id=0
--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh
--http-port=127.0.0.1:8099
--http-token-file=/etc/nedgelite/rest.token

# Start nEdge Lite and the gateway monitor
sudo systemctl enable --now nedgelite nedgelite-routing
```

The gateways, routing policies and shaping limits are in the policy file (see [Multi-WAN Routing](/multiwan.md) and [Per-User Shaping](/shaping.md)).

### Multiple ntopng Collectors

```shell
sudo nedgelite -q 0 \
  -z tcp://ntopng1.local:5556 \
  -z tcp://ntopng2.local:5556 \
  -p tcp://ntopng1.local:5557
```

### Encrypted Flow Export

```shell
sudo nedgelite -q 0 \
  -z tcp://remote-ntopng:5556 \
  -y "Yne@$w-vo<fVvi]a<NY6T1ed:M$fCG*[IaLV{hID" \
  -p tcp://remote-ntopng:5557
```

## Performance Tuning

For high-traffic environments:

**Multi-Queue Setup**:

```shell
# Use one queue per CPU core
sudo nedgelite -q 0:$(nproc) -z tcp://127.0.0.1:1234 -u 10
```

**Optimize Flow Updates**:

```shell
# Reduce update interval for real-time monitoring
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -u 5

# Increase update interval for high-volume environments
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234 -u 60
```

**CPU Affinity**:

```shell
# Pin to specific CPU cores
sudo taskset -c 0-3 nedgelite -q 0:4 -z tcp://127.0.0.1:1234
```

## Next Steps

- Learn how to write [Policy Rules](/policies.md) for traffic filtering
- Set up [Per-User Shaping](/shaping.md), [Multi-WAN Routing](/multiwan.md) and the [REST API](/rest_api.md)
- Set up [ntopng Integration](/ntopng_integration.md) for centralized management
- Explore [Advanced Features](/advanced.md) features and optimizations
