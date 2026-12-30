---
title: "Host Mode"
description: "Protect a single machine with nEdge Lite: only the traffic to and from the host is inspected. Configuration file, service, verification and first policy."
outline: [2, 3]
---
# Host Mode

In host mode nEdge Lite protects the machine it runs on, for example a server. It inspects the connections **to and from this host** on one interface: the clients connecting to its services and the connections it opens itself. The traffic of other devices on the network is **not** inspected, even when the host forwards it. To filter a network, use [bridge mode](/bridge_mode.md) or [router mode](/router_mode.md).

```text
clients / Internet ──── enp1s0 [ server: nEdge Lite + services ]
```

Host mode is also the quickest way to try nEdge Lite: it needs one interface and no change to the network.

## Before You Start

- **The interface to inspect**, for example `enp1s0`.
- **nEdge Lite and its license installed** ([Installation](/install.md)).

::: warning
At the first start after boot, the setup script **flushes the iptables filter and mangle tables**, so that its rules come first. Firewall rules loaded before nEdge Lite (for example by ufw or Docker) are lost: load them after nEdge Lite, or write your own rules instead (see [Custom Netfilter Setup](/netfilter_setup.md)). Later restarts of the service replace only the nEdge Lite rules.
:::

## Step 1: Configure

Create `/etc/nedgelite/nedgelite.conf` (the package installs only an annotated sample, `nedgelite.conf.example`, next to it). Set only `--wan`, to the interface to inspect, and no `--lan`:

```text
--wan=enp1s0
--queue-id=0
```

Add `--ipv6` to inspect IPv6 traffic too.

## Step 2: Start the Service

```shell
sudo systemctl enable --now nedgelite
```

At every start the service runs `default_setup.sh enp1s0`, which:

- sends the first packets of every new connection received (INPUT) or sent (OUTPUT) on `enp1s0` to nEdge Lite, with `--queue-bypass`;
- drops the connections that nEdge Lite blocked, incoming and outgoing;
- lets the others through in the kernel without inspecting them again.

The rules are listed in [Custom Netfilter Setup](/netfilter_setup.md#host-mode).

## Step 3: Verify

1.  The service is running:

    ```shell
    sudo systemctl status nedgelite
    ```

2.  Generate some traffic from the host:

    ```shell
    curl -s -o /dev/null https://www.wikipedia.org
    ```

3.  The connections are decided. Every decided connection has a non-zero mark, and the verdict is the mark modulo 256 (`1` pass, `2` drop):

    ```shell
    sudo conntrack -L | grep -o 'mark=[0-9]*' | sort | uniq -c
    ```

4.  The queue rules count packets:

    ```shell
    sudo iptables -L INPUT -v -n
    sudo iptables -L OUTPUT -v -n
    ```

The [Web UI](/web_ui.md) dashboard shows the mode, **Host** (local traffic only), once traffic has been inspected.

## Step 4: Your First Policy

The policy file `/etc/nedgelite/rules.conf` passes everything at the first start. Policy `0` applies to every host that is not in a pool, so the simplest policy for a single machine is a policy `0` with drop rules. To block social networks and BitTorrent, replace the content of the file with:

```text
{"policy": {"id": 0, "name": "Default", "default_marker": "pass", "markers": {"protocols": {"BitTorrent": "drop"}, "categories": {"SocialNetwork": "drop"}}}}
```

and reload it:

```shell
sudo systemctl reload nedgelite
```

Then `curl -m 5 https://www.facebook.com` fails, while Wikipedia still works. To treat some clients differently (for example to allow only the office network to reach the server), put them in a pool with their own policy: see [Policy Rules](/policies.md).

## Optional Features

| Feature | In `nedgelite.conf` | Guide |
|---------|---------------------|-------|
| Web UI and REST API | `--http-port=127.0.0.1:3002` (or a management address) | [Web UI](/web_ui.md) |
| Per-user shaping | `--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh` | [Per-User Shaping](/shaping.md). The users are the remote peers, for example the clients of a server |
| Block programs without a package | `"unpackaged": "drop"` in the policy file | [Programs without a Package](/policies.md#programs-without-a-package) |
| Flows in ntopng | `--zmq-flow-endpoint=tcp://<ntopng>:5556` | [ntopng Integration](/ntopng_integration.md) |

## Limits

- Only the host's own traffic on the configured interface is inspected. Traffic forwarded or routed by the host, including the traffic of containers and virtual machines that go out through NAT, is not.
- No multi-WAN routing.
- Loopback traffic (`lo`) is not inspected.

## Leaving Host Mode

To switch to another mode, change `nedgelite.conf` and restart the service: the rules of host mode are removed automatically. To stop using nEdge Lite on the host:

```shell
sudo systemctl disable --now nedgelite
sudo /usr/share/nedgelite/scripts/remove_setup.sh
```
