---
title: "Managing the Service"
description: "Configure the nEdge Lite systemd service with /etc/nedgelite/nedgelite.conf, start, stop, reload it, read its logs and apply configuration changes."
outline: [2, 3]
---
# Managing the Service

The packages install nEdge Lite as a systemd service, `nedgelite`. The service sets up netfilter for the chosen [mode](/modes.md) and starts nEdge Lite with the options of its configuration file. This is the recommended way to run it. To start it by hand instead, see [Running Without systemd](/manual_start.md).

## The Configuration File

The service reads `/etc/nedgelite/nedgelite.conf`, which you create: the packages install only an annotated sample, `nedgelite.conf.example`, in the same directory. Without the file the service does not start.

```text
# Bridge mode: the LAN port and the WAN port
--lan=enp1s0
--wan=enp2s0

# Queue(s) used by nEdge Lite
--queue-id=0

# Per-user shaping
--shaper-hook=/usr/share/nedgelite/scripts/shaper/shaper-htb.sh

# Web UI and REST API on the management address
--http-port=192.168.100.10:8099

# Flow export to ntopng
--zmq-flow-endpoint=tcp://192.168.100.20:5556
```

The format:

- One option per line, with the long name of the [command-line option](/configuration.md): `--option=value`, or `--option` alone for options without a value.
- Lines starting with `#` are comments. Empty lines are ignored.
- At most 32 options.
- Write `--lan`, `--wan`, `--router`, `--ipv6` and `--queue-id` at the beginning of the line and with `=`, as above: the service reads them to set up netfilter.

The options that choose the mode and the netfilter setup:

| Option | Meaning |
|--------|---------|
| `--lan=<if>` | LAN interface (bridge and router mode) |
| `--wan=<if>[,<if>...]` | WAN interface. Several WANs, comma-separated, in router mode. Alone, without `--lan`: host mode |
| `--router` | Router mode instead of bridge mode |
| `--ipv6` | Also inspect IPv6 traffic (the setup script installs the IPv6 rules too) |
| `--queue-id=<first>[:<num>]` | Netfilter queue(s). `0:4` uses queues 0–3, one thread each (see [Performance Tuning](/performance.md#multiple-queues)) |

Everything else (policy file, shaping, Web UI, ntopng) is described on the page of each feature and in [Command-Line Options](/configuration.md).

## Other Files

| File | Content |
|------|---------|
| `/etc/nedgelite/nedgelite.conf` | Service configuration (this page) |
| `/etc/nedgelite/rules.conf` | [Policy file](/policies.md): pools, policies, shaping and routing. Created with a pass-all policy at the first start |
| `/etc/nedgelite.license` | [License](/license.md) |
| `/etc/nedgelite/users` | [Web UI](/web_ui.md) users |
| `/etc/nedgelite/rest.pem`, `rest.token` | HTTPS certificate (created at the first start) and REST API token |
| `/etc/nedgelite/pre` | Optional executable run before every start (see below) |
| `/usr/share/nedgelite/scripts/` | Setup, shaping and routing scripts |
| `/usr/share/nedgelite/rules/example.conf` | Example policy file |

## Everyday Commands

```shell
# Start now and at every boot
sudo systemctl enable --now nedgelite

# State, and the last lines of the log
sudo systemctl status nedgelite

# Follow the log
sudo journalctl -u nedgelite -f

# Reload the policy file after editing it (no restart, no traffic interruption)
sudo systemctl reload nedgelite

# Apply a change of nedgelite.conf
sudo systemctl restart nedgelite

# Stop, and do not start at boot any more
sudo systemctl disable --now nedgelite
```

The log is in the journal. Errors and warnings also go to syslog. A healthy start logs `Loaded rules from /etc/nedgelite/rules.conf`, one `Polling NF_QUEUE <n>` line per queue and `Running [UUID: ...]`.

## Applying Changes

| What changed | How to apply it |
|--------------|-----------------|
| `nedgelite.conf` (mode, interfaces, options) | `sudo systemctl restart nedgelite` |
| The policy file, edited by hand | `sudo systemctl reload nedgelite`. An invalid file is rejected: the errors are logged with their line numbers and the running policies are kept |
| Policies changed from the [Web UI](/web_ui.md), the [REST API](/rest_api.md) or [ntopng](/ntopng_integration.md) | Nothing: applied at once and written to the policy file |
| Web UI users (`nedgelite --add-user` ...) | Nothing: picked up at once |
| The license file | `sudo systemctl restart nedgelite` |

Policy changes also apply to the connections already open: see [Existing Connections](/policies.md#existing-connections).

## What the Service Does at Start

1.  Runs `/etc/nedgelite/pre` if it exists and is executable. Use it for anything that must be ready before netfilter is set up, for example bringing up an interface.
2.  Reads `--lan`, `--wan`, `--router`, `--ipv6` and `--queue-id` from `nedgelite.conf` and runs the setup script of the [mode](/modes.md#how-a-mode-is-set-up). The script first removes the rules installed by any setup script before, so switching mode leaves nothing behind.
3.  Starts `nedgelite` with a copy of the configuration file (`/run/nedgelite.conf`).

If nEdge Lite crashes, systemd restarts it after 5 seconds.

To add steps, use a drop-in instead of editing the unit file, which is replaced on upgrade:

```shell
sudo systemctl edit nedgelite
```

```ini
[Service]
# Run after the setup script, before nEdge Lite starts
ExecStartPre=/usr/local/sbin/my-extra-rules.sh
```

## The Scripts Around nEdge Lite

The `nedgelite` process does the inspection and decides the verdicts. It does not program the rest of the Linux datapath itself: shell scripts installed under `/usr/share/nedgelite/scripts` do that. Some are run by the `nedgelite` service before the process starts. Others are hooks that the process runs when the policies change.

| Script | Run by | When | What it does |
|--------|--------|------|--------------|
| `/etc/nedgelite/pre` (optional, yours) | `nedgelite` service | At every start, first | Anything that must be ready before netfilter is set up, such as bringing up an interface |
| Setup script: `bridge_setup.sh`, `bridge_setup_nft.sh --router` or `default_setup.sh` | `nedgelite` service | At every start, before the process | Installs the netfilter rules of the [mode](/modes.md#how-a-mode-is-set-up): queues new connections to nEdge Lite, saves and restores the connection mark, drops connections marked as dropped. Creates the bridge in bridge mode |
| `remove_setup.sh` | Every setup script, and you | Before installing the rules, or by hand | Removes the rules of any setup script, so that switching mode leaves nothing behind ([Stopping and Removing the Rules](#stopping-and-removing-the-rules)) |
| Shaper hook (`--shaper-hook`): `shaper/shaper-htb.sh` or `shaper/shaper-meter-nft.sh` | `nedgelite` process | At startup, and when users or limits change | Programs the per-user rate limits with tc or nftables ([Per-User Shaping](/shaping.md#how-it-works)) |
| Routing hook (`--routing-hook`): `routing/nedgelite-routing apply` / `stop` | `nedgelite` process | At startup, and when the routing objects change | Installs the routing tables, rules and NAT of the WANs ([Multi-WAN Routing](/multiwan.md#how-it-works)) |
| `routing/nedgelite-routing monitor` | `nedgelite-gw-monitor` service | Always, when enabled | Checks the gateways and switches to the backups when one goes down |

The process and the scripts share only the connection mark: nEdge Lite writes the verdict, the application and the routing id in it, and the netfilter rules of the setup script and of the routing script act on it. The shaper hook does not use the mark: it shapes by IP address.

Everything the scripts install stays in place when nEdge Lite stops. New connections then pass without inspection, while rate limits and routing keep working.

You can replace any of them: write your own netfilter rules ([Custom Netfilter Setup](/netfilter_setup.md)), your own shaper hook ([Writing Your Own Hook](/shaping.md#writing-your-own-hook)) or your own routing script (`--routing-hook`).

## Stopping and Removing the Rules

Stopping the service leaves the netfilter rules in place:

- New connections pass **without inspection** (the rules use `--queue-bypass`), so a stopped nEdge Lite does not cut the network.
- Connections already dropped stay dropped until they expire.

To remove the rules of the setup scripts too (any mode):

```shell
sudo systemctl stop nedgelite
sudo /usr/share/nedgelite/scripts/remove_setup.sh
```

Add `--bridge` to also delete the bridge created in bridge mode. This disconnects the two bridged ports from each other, so run it from a console or the management interface.

## Multi-WAN Gateway Monitor

In router mode with several WANs, a second service, `nedgelite-gw-monitor`, checks the gateways and switches to the backups. It is described in [Multi-WAN Routing](/multiwan.md):

```shell
sudo systemctl enable --now nedgelite-gw-monitor
sudo systemctl status nedgelite-gw-monitor
```
