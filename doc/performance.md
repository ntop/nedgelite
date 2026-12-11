---
title: "Performance Tuning"
description: "Scale nEdge Lite over several CPU cores with multiple queues, size the connection tracking table, watch queue drops and tune flow export."
outline: [2, 3]
---
# Performance Tuning

nEdge Lite inspects only the first packets of every connection: once the verdict is taken, the kernel handles the rest of the connection without it. Its load therefore depends on the rate of **new connections**, not on the bandwidth. The defaults suit most networks; this page is for busy ones.

## Multiple Queues

Each queue is handled by its own thread, with its own nDPI instance. With several queues the connections are spread over several CPU cores; all the packets of a connection go to the same queue.

With the service, set the queues in `/etc/nedgelite/nedgelite.conf` and restart it:

```text
--queue-id=0:4
```

`0:4` means four queues starting at 0 (queues 0–3). The service passes the same queues to the setup script, which balances the connections over them. Without the service, run the setup script with `-q 0:4` and nEdge Lite with `-q 0:4` (see [Custom Netfilter Setup](/netfilter_setup.md#multiple-queues)).

How many queues:

- Start with one queue per physical core, minus one or two for the rest of the system: `--queue-id=0:$(nproc)` is the upper bound.
- More queues than cores do not help.
- nEdge Lite exits at startup if one of the queues cannot be opened, so that no traffic passes uninspected.

To keep nEdge Lite on given cores, use a drop-in (`sudo systemctl edit nedgelite`):

```ini
[Service]
CPUAffinity=0-3
```

or, without the service, `taskset -c 0-3 nedgelite -q 0:4 ...`.

## Connection Tracking

Every connection crossing the box has an entry in the kernel's connection tracking table, where nEdge Lite stores its verdict. When the table is full, new connections are dropped by the kernel (`nf_conntrack: table full, dropping packet` in `dmesg`). Size it for the peak number of connections, and shorten the timeouts of idle connections:

```shell
# Table size
sudo sysctl -w net.netfilter.nf_conntrack_max=1048576

# Established TCP connections without traffic expire after 1 hour (default 5 days)
sudo sysctl -w net.netfilter.nf_conntrack_tcp_timeout_established=3600
sudo sysctl -w net.netfilter.nf_conntrack_tcp_timeout_close_wait=30

# Current usage
sudo conntrack -C
```

Make the conntrack settings persistent in `/etc/sysctl.d/`, for example `/etc/sysctl.d/90-nedgelite.conf`:

```text
net.netfilter.nf_conntrack_max=1048576
net.netfilter.nf_conntrack_tcp_timeout_established=3600
```

nEdge Lite itself enables conntrack accounting and timestamps at every start (unless `-s`).

## Queue Length and Drops

The queue length is set by nEdge Lite, not by the iptables rule: each queue holds up to 4096 packets waiting for a verdict, with a 512 MB netlink receive buffer. When a queue is full, the kernel drops the new packets. Check the drop counters (`queue_dropped` and `user_dropped`, the 6th and 7th columns) in:

```shell
cat /proc/net/netfilter/nfnetlink_queue
```

The same counters are on the [Web UI](/web_ui.md) Dashboard (column **Queue full** of the Queues card) and in [`GET /stats`](/rest_api.md#get-stats) (`kernel_dropped`, `user_dropped`), next to the packet rate of each queue. If they grow, add queues (see [Multiple Queues](#multiple-queues)). `--queue-bypass` in the iptables rule only lets packets through when no program is listening on the queue (for example while nEdge Lite is stopped); it does not help when the queue is full.

## Memory

**Monitor Memory Usage:**

```shell
# Check nEdge Lite memory usage
ps aux | grep nedgelite
pmap $(pidof nedgelite)
```

**Flow Table Size**: Each queue tracks up to 262144 connections while their protocol is being detected (a connection leaves the table as soon as its verdict is taken, or after 30 seconds without packets). The size is fixed at compile time; with more connections in detection at the same time, use more queues.

## Flow Export

With ntopng, the cost of flow export depends on the update interval of the live connections (`-u`, default 60 seconds, 3–120):

```text
# More real-time traffic in ntopng
--flow-update=10

# Less overhead on busy networks
--flow-update=120
```

Avoid `--flush` (`-f`, no batching) on busy networks. See [ntopng Integration](/ntopng_integration.md#optimizing-flow-export).

## Production Checklist

1.  **Use Multiple Queues**: Distribute load across CPU cores (`--queue-id=0:<cores>`)
2.  **Monitor Performance**: Watch CPU, memory, and queue depth
3.  **Tune Update Interval**: Balance real-time visibility with performance
4.  **Keep Queue Bypass**: The setup scripts use `--queue-bypass`, so traffic passes uninspected instead of being blocked while nEdge Lite is not running
5.  **Regular Maintenance**: Update nDPI for new protocols
6.  **Backup Policies**: Keep a copy of the policy file under version control (it is rewritten by `PUT /api/v1/config` and, with `-p`, by ntopng pushes)
7.  **Test Changes**: Verify policy changes in a test environment first
8.  **Monitor Dropped Flows**: Ensure legitimate traffic isn't blocked
9.  **Plan Capacity**: Size hardware for peak traffic loads
