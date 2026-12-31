---
title: "Command-Line Options"
description: "Reference of all nEdge Lite options, usable on the command line and in the configuration file /etc/nedgelite/nedgelite.conf."
outline: [2, 3]
---
# Command-Line Options

Every option can be given on the command line or, with its long name, in the configuration file read by the service (`--option=value`, one per line, see [The Configuration File](/service.md#the-configuration-file)). For example, `-q 0:4 -z tcp://127.0.0.1:5556` on the command line is:

```text
--queue-id=0:4
--zmq-flow-endpoint=tcp://127.0.0.1:5556
```

in `/etc/nedgelite/nedgelite.conf`.

## Basic Options

**-q, --queue-id \<id\>\[:\<num\>\]**

Specifies the NFQUEUE ID(s) to listen on.

- Single queue: `-q 0`
- Multiple queues: `-q 0:4` (uses queues 0, 1, 2, 3)

The number of queues determines thread count. Each queue is handled by a separate thread. With the systemd service, the setup script balances the connections over the same queues (see [Performance Tuning](/performance.md#multiple-queues)).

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

Display the verbose help, followed by the lists of supported nDPI protocols, categories and flow risks (with their ids, codes and short names), as accepted by the label map (see [Connection Labels](/labels.md)).

```shell
nedgelite -H
```

## Deployment Options

These options choose the [mode](/modes.md). They are read by the systemd service, which sets up netfilter from them (see [Managing the Service](/service.md)); in the configuration file write them as `--option=value` at the beginning of the line.

**--lan \<interface\>**, **--wan \<interface\>\[,\<interface\>...\]**

The LAN and WAN interfaces: `--lan` and `--wan` for [bridge mode](/bridge_mode.md) (or [router mode](/router_mode.md) with `--router`), `--wan` alone for [host mode](/host_mode.md). In router mode `--wan` can list several WANs. They are also passed to the shaping script, which finds the interfaces to shape from them.

**--router**

Router mode: the service sets up netfilter with `bridge_setup_nft.sh <LAN> <WAN>[,<WAN>...] --router` (queue in PREROUTING). Required for multi-WAN routing. Ignored by nEdge Lite itself.

**--ipv6**

The service also installs the IPv6 rules (setup script option `-6`). Ignored by nEdge Lite itself, which always handles both IPv4 and IPv6.

**--netns \<name|path\>**

Run in the given network namespace (a name from `ip netns`, or a path), joined right after the options are parsed.

## Policy Options

**-r, --rules \<path\>**

The policy file: pools, policies and routing objects (see [Policy Rules](/policies.md)). Default: `/etc/nedgelite/rules.conf`. When the default file does not exist, it is created with a pass-all policy; a file given with `-r` must exist. An invalid file at startup makes nEdge Lite exit.

```shell
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf
```

Reload the file without restarting with `sudo systemctl reload nedgelite`, or by sending SIGHUP to the nEdge Lite process (an invalid file is rejected and the running policies are kept).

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

Maximum number of pools and policies in the policy file, 1–65535. Default: 4096 each. A file over the limits is rejected.

```shell
sudo nedgelite -q 0 --max-pools 8192 --max-policies 8192
```

**--ndpi-protocols \<path\>**

nDPI custom protocols file, in the format of ntopng's `--ndpi-protocols`: new protocols defined by hostname, IP address or port, usable by name in the `protocols` markers (see [Custom Protocols](/policies.md#custom-protocols)). The file is read once at startup: restart nEdge Lite after changing it. A file that cannot be read makes nEdge Lite exit.

```shell
sudo nedgelite -q 0 --ndpi-protocols /etc/nedgelite/protos.txt
```

**--category-file \<path\>**

nDPI custom categories file: hostnames and IP addresses assigned to a category, for the `categories` markers (see [Custom Categories](/policies.md#custom-categories)). Can be repeated. Read at startup; a file that cannot be read makes nEdge Lite exit.

```shell
sudo nedgelite -q 0 --category-file /etc/nedgelite/categories.txt
```

**--blacklist-dir \<path\>**

Directory where the [blacklists](/policies.md#blacklists) with a `url` are saved, created if missing. Default: `/var/lib/nedgelite/lists`.

**--geoip-city \<path\>**, **--geoip-asn \<path\>**

GeoIP databases (`.mmdb`) for the `countries` and `continents` markers (`--geoip-city`, a country database is enough) and the `asn` markers (`--geoip-asn`, needs `--geoip-city`). See [GeoIP Databases](/policies.md#geoip-databases). Read at startup; a database that cannot be loaded makes nEdge Lite exit.

```shell
sudo nedgelite -q 0 --geoip-city /usr/share/nedgelite/dbip-country-lite.mmdb --geoip-asn /usr/share/nedgelite/dbip-asn-lite.mmdb
```

## Shaping and Routing Options

**--shaper-hook \<path\>**

Enable [Per-User Shaping](/shaping.md) with the given script, usually `/usr/share/nedgelite/scripts/shaper/shaper-htb.sh` (tc HTB) or `/usr/share/nedgelite/scripts/shaper/shaper-meter-nft.sh` (nftables meters). Without it, the `shaping` keys of the policies are ignored.

**--shaper-idle-timeout \<seconds\>**

Users inside network (CIDR) members are removed from shaping after this many seconds without connections. Default: 600, minimum 10.

**--routing-hook \<path\>**

The multi-WAN routing script, run when the routing objects of the policy file change. Default: `/usr/share/nedgelite/scripts/routing/nedgelite-routing`.

## REST API Options

See [REST API](/rest_api.md).

**--http-port \[\<addr\>:\]\<port\>**

Enable the REST API on HTTPS. The address defaults to `127.0.0.1`.

```shell
sudo nedgelite -q 0 --http-port 127.0.0.1:3002 --http-token-file /etc/nedgelite/rest.token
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

## Flow Export Options

**-z, --zmq-flow-endpoint \<url\>**

Send flow data to ntopng via ZeroMQ. This is typically required for monitoring and visualization.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556
```

Multiple endpoints are supported to send flows to multiple ntopng instances:

```shell
sudo nedgelite -q 0 -z tcp://192.168.1.10:5556 -z tcp://192.168.1.20:5556
```

**-j, --json**

Export flows in JSON format instead of the default TLV (Type-Length-Value) format.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -j
```

**Note**: TLV format is more compact and efficient. Use JSON only if required for debugging or custom integrations.

**-f, --flush**

Flush flows immediately over ZMQ without batching. This reduces latency but may increase overhead.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -f
```

**-u, --flow-update \<seconds\>**

Set the interval (in seconds) for periodic flow updates. Default is 60 seconds.

```shell
# Update flows every 10 seconds
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -u 10
```

**Range**: 3-120 seconds

**-y, --zmq-encryption-key \<key\>**

Enable ZeroMQ CURVE encryption for secure flow export. Provide the server's public key.

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -y "server-public-key"
```

## Connection Tracking Options

**-s, --skip-ct-reset**

Skip conntrack initialization at startup. By default, nEdge Lite:

- Enables conntrack accounting
- Enables conntrack timestamps
- Flushes nfacct counters

Use this option if these settings are already configured or managed externally.

```shell
sudo nedgelite -q 0 -s
```

## Connection Label Options

nEdge Lite can tag connections with conntrack labels (connlabels) describing what nDPI detected, so that iptables rules can match on them. See [Connection Labels](/labels.md) for details and examples.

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

## License Options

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

## Signals

| Signal | Effect |
|--------|--------|
| SIGHUP | Reload the policy file (`systemctl reload nedgelite`). An invalid file is rejected and the running policies are kept |
| SIGINT, SIGTERM | Stop (`systemctl stop nedgelite`, or Ctrl+C) |
