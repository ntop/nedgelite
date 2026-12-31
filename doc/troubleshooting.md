---
title: "Troubleshooting"
description: "This section provides solutions to common issues encountered when deploying and operating nEdge Lite."
outline: [2, 3]
---
# Troubleshooting

This section provides solutions to common issues encountered when deploying and operating nEdge Lite.

## Startup Issues

### License Validation Failed

**Problem**: `Invalid license` or `License file not found`

**Solution**:

```shell
# Check license file location
ls -la nedgelite.license /etc/nedgelite.license

# Verify license validity
nedgelite --check-license

# Display system ID for license generation
nedgelite --show-system-id

# Contact ntop.org for valid license
```

### Unable to Bind to NFQUEUE

**Problem**: nEdge Lite exits at startup with:

```text
Unable to attach to NF_QUEUE 0: is it already in use?
Unable to poll queue 0 (is another nedgelite instance running?): leaving
```

nEdge Lite exits if any of the queues given with `-q` cannot be opened: running on a subset of the queues would let the traffic of the missing ones pass uninspected.

**Causes and Solutions**:

1.  **Queue already in use**:

    ```shell
    # Check for other nedgelite instances (for example one started by hand
    # while the service is running)
    ps aux | grep nedgelite

    # Check for other applications using the queue
    cat /proc/net/netfilter/nfnetlink_queue
    ```

2.  **Kernel module not loaded**:

    ```shell
    sudo modprobe nfnetlink_queue
    sudo modprobe nf_conntrack
    ```

3.  **Insufficient permissions**:

    ```shell
    # Must run as root
    sudo nedgelite -q 0 -z tcp://127.0.0.1:5556
    ```

### Permission Denied Errors

**Problem**: `Permission denied` when accessing netfilter

**Solution**:

```shell
# Run as root or with sudo
sudo nedgelite -q 0 -z tcp://127.0.0.1:5556

# Check capabilities (if using capabilities instead of root)
sudo setcap cap_net_admin=eip /usr/local/bin/nedgelite
```

## Service and Mode Issues

### The Service Does Not Start

Read the log of the last attempt:

```shell
sudo journalctl -u nedgelite -n 50
```

- **`/etc/nedgelite/nedgelite.conf` missing**: the package installs only `nedgelite.conf.example`. Create the file for your [mode](/modes.md).
- **License errors**: see [License Validation Failed](#license-validation-failed).
- **Invalid policy file**: at startup an invalid policy file makes nEdge Lite exit. The errors are logged with their line numbers.
- **Queue in use**: see [Unable to Bind to NFQUEUE](#unable-to-bind-to-nfqueue).

### Bridge Mode: No Connectivity Through the Bridge

- Check that both ports are in the bridge and up: `ip -br link show master br0`.
- Check the cables: `enp1s0` (`--lan`) towards the LAN, `enp2s0` (`--wan`) towards the router.
- The box itself is unreachable once its ports are bridged: manage it through a third interface, or an address on `br0` (see [Managing the Box](/bridge_mode.md#managing-the-box)).

### Clients Do Not Get an Address (DHCP)

nEdge Lite never filters DHCP (see [Traffic That Always Passes](/policies.md#traffic-that-always-passes)), as long as the rules of the setup scripts are installed:

- Check that the DHCP rule is there, before the drop rule: `sudo nft list table ip nedgelite` (router mode) or `sudo iptables -t mangle -S | grep nedgelite`. Rules installed by an older version of the scripts do not have it: upgrade nEdge Lite and restart the service.
- With your own rules, add it yourself (see [Writing Your Own Rules](/netfilter_setup.md#writing-your-own-rules)).
- Check that the requests reach the DHCP server: `journalctl -u dnsmasq -f` must show `DHCPDISCOVER` lines. If `sudo tcpdump -ni <lan> port 67 or port 68` shows the requests but dnsmasq does not, look at the other firewall rules of the box.

### Router Mode: The Setup Script Refuses to Run

`ERROR: flow offload is active` or `flow offload is enabled in the firewall configuration`: offloaded connections skip netfilter, so they would never be inspected or dropped. Disable flow offloading as the message explains, then restart the service.

### Host Mode: Firewall Rules Lost

At its first start after boot, host mode flushes the iptables filter and mangle tables, including the rules of ufw, Docker or a firewall script loaded before. Load them after nEdge Lite, for example with a drop-in that orders your firewall after `nedgelite.service`, or write your own rules instead of using the setup script (see [Custom Netfilter Setup](/netfilter_setup.md#writing-your-own-rules)).

### Rules of an Old Mode Still Present

The setup scripts remove the rules of any previous mode before installing their own. Rules installed by older versions of nEdge Lite, or by hand, are not tagged and stay: check with `sudo iptables -t mangle -S` and `sudo nft list ruleset`, then remove them, or reboot. To remove all the rules of the setup scripts:

```shell
sudo /usr/share/nedgelite/scripts/remove_setup.sh
```

## Packet Processing Issues

### No Packets Reaching nEdge Lite

**Problem**: nEdge Lite starts but shows no activity

**Diagnosis**:

```shell
# Check iptables rules
sudo iptables -t mangle -L -n -v

# Verify packets are being queued
# Look for non-zero packet counts on NFQUEUE rules

# Check queue statistics
cat /proc/net/netfilter/nfnetlink_queue
```

**Solutions**:

1.  **Rules not configured**: the service sets up netfilter only when `--lan` and/or `--wan` are in `/etc/nedgelite/nedgelite.conf`, written as `--lan=<if>` at the beginning of the line. Check them, and the output of the setup script in the log:

    ```shell
    sudo journalctl -u nedgelite -b | head -50
    ```

2.  **Wrong queue number**:

    ```shell
    # Ensure iptables queue-num matches nedgelite -q option
    sudo iptables -t mangle -L -n -v | grep NFQUEUE
    # Should show: --queue-num 0
    # Must match: nedgelite -q 0
    ```

3.  **Packets already marked**:

    ```shell
    # Flush conntrack table to reset marks
    sudo conntrack -F
    ```

4.  **Traffic not matching rules**:

    ```shell
    # Add catch-all rule for testing
    sudo iptables -t mangle -A PREROUTING -j NFQUEUE --queue-num 0 --queue-bypass
    ```

### Packets Dropped Unexpectedly

**Problem**: Legitimate traffic is being blocked

**Diagnosis**:

```shell
# Run with verbose logging
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -v

# Check conntrack marks: the verdict is the mark modulo 256 (2 = drop)
sudo conntrack -L | awk '{ for(i = 1; i <= NF; i++) if($i ~ /^mark=/ && substr($i, 6) % 256 == 2) print }'

# View blocked flows in ntopng
```

**Solutions**:

1.  **Overly broad policy rules**:

    Review policy file and adjust category/protocol filters:

    ```json
    {
      "policy": {
        "markers": {
          "categories": {
            "SocialNetwork": "drop"  # May block too much
          }
        },
        "default_marker": "pass"  # Change from "drop"
      }
    }
    ```

2.  **Protocol misdetection**:

    Check nEdge Lite logs to see what protocol was detected. nDPI may occasionally misidentify protocols.

3.  **Default marker is "drop"**:

    ```json
    "default_marker": "pass"  # More permissive
    ```

4.  **Testing policies**:

    ```shell
    # Temporarily use pass-all policy
    sudo nedgelite -q 0 -v  # No -r option
    ```

### High Packet Loss

**Problem**: Packets are being dropped due to queue overflow

**Diagnosis**:

```shell
# Check queue statistics
cat /proc/net/netfilter/nfnetlink_queue
# Look for queue_dropped counter

# Check system logs
dmesg | grep nf_queue
```

**Solutions**:

1.  **Increase queue size**:

    ```shell
    sudo iptables -t mangle -A PREROUTING -m mark --mark 0 \
      -j NFQUEUE --queue-num 0 --queue-size 4096
    ```

2.  **Use multiple queues**:

    ```shell
    sudo iptables -t mangle -A PREROUTING -m mark --mark 0 \
      -j NFQUEUE --queue-balance 0:3 --queue-cpu-fanout

    sudo nedgelite -q 0:4 -z tcp://127.0.0.1:5556
    ```

3.  **Add queue-bypass**:

    ```shell
    sudo iptables -t mangle -A PREROUTING -m mark --mark 0 \
      -j NFQUEUE --queue-num 0 --queue-bypass
    ```

    This allows packets to pass if nEdge Lite is overloaded or crashes.

4.  **Optimize nEdge Lite performance**:

    - Reduce flow update interval: `-u 60`
    - Increase conntrack table size
    - Pin nEdge Lite to dedicated CPU cores

## Protocol Detection Issues

### Protocols Not Being Detected

**Problem**: nDPI marks flows as "Unknown"

**Causes**:

- Encrypted traffic (HTTPS, VPN)
- Not enough packets inspected
- New/unsupported protocol
- Fragmented packets

**Solutions**:

1.  **Update nDPI library**:

    ```shell
    cd ~/nDPI
    git pull
    make
    sudo make install
    ```

2.  **Check nDPI protocol list**:

    ```shell
    nedgelite -H | grep -i <protocol>
    ```

3.  **Allow more packets for detection**:

    nDPI may need 10-20 packets for some protocols. Ensure initial packets aren't being dropped.

4.  **Custom protocol configuration**:

    Consult nDPI documentation for custom protocol definitions.

### Encrypted Traffic

**Problem**: HTTPS/TLS traffic not classified correctly

**Explanation**: nDPI can detect many protocols over HTTPS using:

- TLS SNI (Server Name Indication)
- Certificate analysis
- Behavioral patterns

**Limitations**: Some encrypted protocols cannot be identified without TLS interception (MITM).

### Wrong Protocol Detected

**Problem**: nDPI misidentifies the protocol

**Solutions**:

1.  **Update nDPI**: Newer versions have improved accuracy
2.  **Report to nDPI project**: Submit PCAP files for analysis
3.  **Use category-based policies**: Categories are more reliable than individual protocols
4.  **Manual override**: Use IP-based rules for specific services

## Policy Issues

### Policy Not Applied

**Problem**: Policy rules are not being enforced

**Diagnosis**:

```shell
# Check the log when the policy file is loaded (startup or SIGHUP)
sudo journalctl -u nedgelite | grep -i -E "rules|policy"
# Look for "Loaded rules from /etc/nedgelite/rules.conf" or "Policy applied",
# and for the errors and warnings printed while validating the file
```

If the log shows `Passive mode` or `[passive: not dropped]`, nEdge Lite is in [Passive mode](/policies.md#passive-mode): nothing is blocked until it is switched to Block.

With the [REST API](/rest_api.md) enabled, `POST /api/v1/config/validate` checks a file without applying it, and `GET /api/v1/lookup/<ip>` shows the group and policy of an address.

**Solutions**:

1.  **The file was rejected**:

    Errors (JSON syntax, undefined references, invalid values) reject the whole file. At startup nEdge Lite exits; on SIGHUP or an ntopng push the running policies are kept. Every error is logged with its line number:

    ```text
    ERROR: /etc/nedgelite/rules.conf: line 5: JSON error (...)
    ERROR: /etc/nedgelite/rules.conf: line 7: policy 1: root policy 0 is not defined
    ERROR: Invalid policy file /etc/nedgelite/rules.conf: running policy kept
    ```

    Fix the file and reload it. See [Validation](/policies.md#validation). Every policy needs `default_marker`; a `root` or a pool's `policy.id` must refer to a policy defined in the file.

2.  **Too many pools or policies**:

    The default limits are 4096 pools and 4096 policies. Raise them with `--max-pools` and `--max-policies`.

3.  **Unknown protocol or category names**:

    Markers with names unknown to nDPI are ignored, with a warning (`line 9: policy 2: unknown protocol name 'Facebok': rule ignored`). Check the exact names with `nedgelite -H`, and the category of each protocol: for example YouTube is in `Media` and Netflix in `Video`, not in `Streaming`.

4.  **Country, continent or ASN markers never match**:

    They require the GeoIP databases, given with the `--geoip-city` and `--geoip-asn` options (see [GeoIP Databases](/policies.md#geoip-databases)). A `geoip` object in the policy file is ignored since these options exist: look for the warning `'geoip' ignored` in the log.

5.  **Pool not matching traffic**:

    Verify IP ranges in pool definition:

    ```json
    {
      "pool": {
        "ip": ["192.168.1.0/24"],  # Must match actual traffic
        ...
      }
    }
    ```

6.  **Reload policy**:

    ```shell
    sudo systemctl reload nedgelite
    ```

### Policy Changes Not Taking Effect

**Problem**: Modifications to policy file have no effect

**Solutions**:

1.  **Reload policy**:

    ```shell
    sudo systemctl reload nedgelite
    ```

    Check the log: `Policy applied [source: sighup]` means the new file is in force; an `Invalid policy file` error means it was rejected and the previous policies are still running.

2.  **ntopng overwrote the file**:

    When nEdge Lite runs with `-p` (`--zmq-policy-endpoint`), policies pushed by ntopng are written to the policy file and replace its pools and policies. In that case, make the changes in ntopng. Without `-p`, ntopng never changes the file.

3.  **Live connections**:

    With `--reeval flush` (default) the affected live connections are deleted and inspected again; the log shows how many (`Re-evaluation (flush): ...`). With `--reeval precise`, connections whose verdict came from a hostname, flow risk or MAC pool rule keep it until they reconnect. With `--reeval off` they all keep their verdict. To inspect all connections again:

    ```shell
    sudo conntrack -F
    ```

4.  **MAC pools**:

    Live connections are matched to pools by IP address only, so a policy change for a MAC pool may reach only new connections.

## ntopng Integration Issues

### No Flows Appearing in ntopng

**Problem**: nEdge Lite is running but ntopng shows no flows

**Diagnosis**:

```shell
# Check ZMQ connection
sudo netstat -tn | grep 5556

# Verify ntopng endpoint
ps aux | grep ntopng | grep tcp://
```

**Solutions**:

1.  **Endpoint mismatch**:

    ```shell
    # ntopng must have trailing 'c'
    sudo ntopng -i tcp://127.0.0.1:5556c

    # nEdge Lite must NOT have trailing 'c'
    sudo nedgelite -q 0 -z tcp://127.0.0.1:5556
    ```

2.  **Firewall blocking ZMQ**:

    ```shell
    # Allow TCP port 5556 on the ntopng host
    sudo iptables -A INPUT -p tcp --dport 5556 -j ACCEPT
    ```

3.  **ntopng not running**:

    ```shell
    ps aux | grep ntopng
    # Start ntopng if not running
    ```

### ZMQ Connection Refused

**Problem**: `Connection refused` when nEdge Lite tries to connect to ntopng

**Solutions**:

1.  **Start ntopng first**:

    ```shell
    sudo ntopng -i tcp://0.0.0.0:5556c
    ```

2.  **Check ntopng is listening**:

    ```shell
    sudo netstat -tnlp | grep 5556
    ```

3.  **Verify endpoint address**:

    - Use `0.0.0.0` on ntopng to listen on all interfaces
    - Use correct IP address in nEdge Lite `-z` option

### Policy Updates from ntopng Not Working

**Problem**: Changes in ntopng GUI don't affect nEdge Lite

**Solutions**:

1.  **Verify policy endpoint**:

    ```shell
    # ntopng must publish events
    sudo ntopng -i tcp://0.0.0.0:5556c --zmq-publish-events tcp://0.0.0.0:5557

    # nEdge Lite must subscribe
    sudo nedgelite -q 0 -z tcp://ntopng:5556 -p tcp://ntopng:5557
    ```

2.  **Check ZMQ policy connection**:

    ```shell
    sudo netstat -tn | grep 5557
    ```

3.  **Check the log**:

    A pushed policy is validated like the policy file. If it has errors it is rejected (`Invalid policy push: rejected, /etc/nedgelite/rules.conf unchanged`) and the errors are logged with their line numbers. Otherwise the log shows `Policy push written to /etc/nedgelite/rules.conf`.

4.  **Restart both services**:

    ```shell
    sudo systemctl restart ntopng
    sudo systemctl restart nedgelite
    ```

## Shaping, Routing and REST API Issues

### Users Not Shaped

1.  Check that `--shaper-hook` is set and that the log shows `Shaper synced [...][users: N]` with the expected number of users. Users inside network (CIDR) members appear only after their first connection.
2.  Check the classes: `tc -s class show dev <LAN>` (download) and `tc -s class show dev nl-ifb0` (upload, router and host mode).
3.  MAC members are not shaped (a validation warning is logged): add the IP addresses of the devices.
4.  `--lan` and `--wan` must name the real interfaces: the script uses them to find where to shape. Errors of the script are logged, and nEdge Lite retries every 10 seconds.

See [Per-User Shaping](/shaping.md).

### Multi-WAN Routing Not Applied

1.  `Routing ids are set but packets are queued in FORWARD (bridge mode), not in PREROUTING` in the log: netfilter was not set up in router mode. Use `bridge_setup_nft.sh <LAN> <WAN>[,<WAN>...] --router` (or `--router` in `nedgelite.conf`).
2.  `Routing script ... failed: retrying in 30 s`: check the script output in the log, and run `sudo /usr/share/nedgelite/scripts/routing/nedgelite-routing status`.
3.  Failover does not happen: the gateway monitor must run (`systemctl status nedgelite-gw-monitor`), and the `monitor` addresses of each gateway must answer pings through its interface.

See [Multi-WAN Routing](/multiwan.md).

### REST API Not Answering

1.  The API is HTTPS only (`https://`, with `-k` for the self-signed certificate) and listens on `127.0.0.1` unless an address is given in `--http-port`.
2.  `401`: the `Authorization: Bearer <token>` header is missing or the token is wrong.
3.  nEdge Lite exits at startup when the API is enabled without a token of at least 16 characters.

See [REST API](/rest_api.md).

## Performance Issues

### High CPU Usage

**Problem**: nEdge Lite consuming excessive CPU

**Causes**:

- High packet rate
- Complex policies
- Too frequent flow updates

**Solutions**:

1.  **Use multiple queues**:

    ```shell
    sudo nedgelite -q 0:$(nproc) -z tcp://127.0.0.1:5556
    ```

2.  **Reduce flow update frequency**:

    ```shell
    sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -u 60
    ```

3.  **Optimize policies**:

    - Use category filters instead of many protocol filters
    - Simplify policy logic

4.  **System tuning**:

    ```shell
    # Increase conntrack table
    sudo sysctl -w net.netfilter.nf_conntrack_max=1048576
    ```

### High Memory Usage

**Problem**: nEdge Lite memory usage growing over time

**Diagnosis**:

```shell
# Monitor memory
ps aux | grep nedgelite
pmap $(pidof nedgelite)
```

**Causes**:

- Large number of concurrent flows
- Flow leaks (not being purged)

**Solutions**:

1.  **Normal behavior**: \~2-3KB per active flow is expected

2.  **Adjust idle timeout**: If flows aren't being purged, check conntrack timeouts:

    ```shell
    sudo sysctl -w net.netfilter.nf_conntrack_tcp_timeout_established=3600
    ```

3.  **Monitor flow count**:

    ```shell
    sudo conntrack -C  # Show connection count
    ```

### Network Latency

**Problem**: Increased latency when nEdge Lite is running

**Solutions**:

1.  **Optimize queue processing**:

    - Use `--queue-cpu-fanout` in iptables
    - Pin nEdge Lite to dedicated cores

2.  **Disable flow batching**:

    ```shell
    sudo nedgelite -q 0 -z tcp://127.0.0.1:5556 -f
    ```

3.  **Check queue depth**:

    ```shell
    cat /proc/net/netfilter/nfnetlink_queue
    ```

## System Issues

### Kernel Module Not Loading

**Problem**: `modprobe: FATAL: Module nfnetlink_queue not found`

**Solutions**:

```shell
# Install kernel modules
# Ubuntu/Debian
sudo apt-get install linux-headers-$(uname -r)

# CentOS/Rocky
sudo yum install kernel-devel-$(uname -r)

# Rebuild modules
sudo depmod -a
sudo modprobe nfnetlink_queue
```

### Conntrack Table Full

**Problem**: `nf_conntrack: table full, dropping packet`

**Solutions**:

```shell
# Increase conntrack table size
sudo sysctl -w net.netfilter.nf_conntrack_max=1048576

# Make persistent
echo "net.netfilter.nf_conntrack_max=1048576" | \
  sudo tee -a /etc/sysctl.conf

# Verify
sudo sysctl -p
```

### Out of Memory

**Problem**: Kernel OOM killer terminates nEdge Lite

**Solutions**:

1.  **Add more RAM**

2.  **Reduce flow count**: Implement aggressive timeout policies

3.  **Limit nEdge Lite memory**:

    ```shell
    # Use systemd to limit memory
    sudo systemctl set-property nedgelite.service MemoryMax=1G
    ```

## Debugging Techniques

### Verbose Logging

```shell
sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -z tcp://127.0.0.1:5556 -v
```

### Packet Capture

```shell
# Capture packets going to NFQUEUE
sudo tcpdump -i any -w /tmp/capture.pcap

# Analyze with Wireshark
wireshark /tmp/capture.pcap
```

### Core Dumps

Enable core dumps for debugging crashes:

```shell
sudo sysctl -w kernel.core_pattern=/tmp/core-%e-%p-%t
# In a root shell (the limit applies to the shell and the programs it starts)
ulimit -c unlimited
nedgelite -q 0 -v
```

With systemd, set `LimitCORE=infinity` in a drop-in of `nedgelite.service` instead (or use `coredumpctl`, if `systemd-coredump` is installed).

### Running Under Debugger

```shell
sudo gdb --args nedgelite -q 0 -z tcp://127.0.0.1:5556 -v
```

### Conntrack Monitoring

```shell
# Watch connections in real-time
watch -n 1 'sudo conntrack -L | head -20'

# Show statistics
sudo conntrack -S

# Show connections with marks
sudo conntrack -L -m
```

### iptables Rule Verification

```shell
# List mangle table with counters
sudo iptables -t mangle -L -n -v

# Trace packet path (requires iptables-extensions)
sudo iptables -t raw -A PREROUTING -p tcp --dport 80 -j TRACE
sudo xtables-monitor -t
```

### System Logs

```shell
# Check kernel messages
sudo dmesg | grep -i "nf_queue\|conntrack\|nedgelite"

# Check system logs
sudo journalctl -u nedgelite -f  # If running as systemd service
```

## Getting Help

If you cannot resolve an issue:

1.  **Check Documentation**: Review relevant sections of this guide

2.  **Search Issues**: Look for similar issues on GitHub

3.  **Collect Diagnostics**:

    ```shell
    # System info
    uname -a
    nedgelite --version
    ntopng --version

    # Configuration
    iptables -t mangle -L -n -v
    cat /etc/nedgelite/rules.conf
    ps aux | grep nedgelite

    # Statistics
    conntrack -S
    cat /proc/net/netfilter/nfnetlink_queue
    ```

4.  **Report Bug**: <https://github.com/ntop/nEdge> Lite/issues

Include:

- nEdge Lite version
- Operating system and kernel version
- Configuration files
- Log output with `-v` flag
- Steps to reproduce

5.  **Commercial Support**: Contact ntop.org for professional support

## Next Steps

- Review [Configuration](/configuration.md) for optimization options
- Tune busy deployments with [Performance Tuning](/performance.md)
- Consult architecture for technical details
