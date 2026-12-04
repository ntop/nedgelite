---
title: "Connection Labels"
description: "Tag connections with conntrack labels describing what nDPI detected (protocols, categories, flow risks), to match them in your own iptables or nftables rules."
outline: [2, 3]
---
# Connection Labels

In addition to the pass/drop mark, nEdge Lite can tag each connection with conntrack labels (connlabels) describing what nDPI detected: protocols, categories and flow risks. Labels are stored in the conntrack entry, so any iptables rule can match on them with the `connlabel` match, for example to drop, log or mark traffic of a given application independently of the nEdge Lite policies.

The kernel provides 128 label bits per connection, while nDPI detects several hundred protocols. A label map file selects the protocols, categories and risks of interest and assigns each of them a label bit.

## Label Map File

The label map is a text file with one mapping per line; `#` starts a comment:

```text
<bit> protocol <name|id>                     [<label>]
<bit> category <name|id>                     [<label>]
<bit> risk     <NDPI_xxx code|short name|id> [<label>]
<bit> over                                   [<label>]
```

- `<bit>`: label bit, 0-127.
- `protocol`: nDPI protocol name or id (see `nedgelite -H`). Both the master and the application protocol are matched, so `TLS` matches TLS.Google too. `Unknown` matches flows nDPI could not detect.
- `category`: nDPI category name or id (e.g. `SocialNetwork`, `Streaming`; see `nedgelite -H`). Names containing spaces (`User custom category N`) must be given by id.
- `risk`: nDPI flow risk, as `NDPI_xxx` code (e.g. `NDPI_TLS_SELFSIGNED_CERTIFICATE`), short name (e.g. `non_standard_port`) or id (see `nedgelite -H`).
- `over`: set on every flow once detection is completed.
- `<label>`: optional name of the bit in `connlabel.conf`. By default it is generated from the first mapping of the bit: `NDPI-<PROTOCOL>`, `NDPI-CAT-<CATEGORY>`, `NDPI-RISK-<RISK>` or `NDPI-OVER` (uppercase, other characters replaced by `-`). Labels may only contain letters, digits and `-` (a `connlabel.conf` restriction).

Names are case-insensitive. Several mappings can share the same bit: the bit is set when any of them matches. Flows matching no mapping are not labelled (unless `over` is used). Any error in the file (unknown name, bit out of range, malformed line) is reported with its line number and nEdge Lite does not start.

Example (`/etc/nedgelite/labels.conf`):

```text
0   over

# Protocols
1   protocol  TLS
2   protocol  QUIC
3   protocol  BitTorrent
4   protocol  Facebook   FB
5   protocol  Instagram
6   protocol  TikTok

# Categories
10  category  SocialNetwork SOCIAL
11  category  Streaming

# Flow risks
20  risk      NDPI_TLS_SELFSIGNED_CERTIFICATE
21  risk      non_standard_port
```

## Enabling Labels

1.  Generate `connlabel.conf` from the map and install it as `/etc/xtables/connlabel.conf`, so that iptables and conntrack can refer to labels by name (the `/etc/xtables` directory usually does not exist and must be created). Repeat this step whenever the map changes.

    ```shell
    nedgelite -L /etc/nedgelite/labels.conf -o /tmp
    sudo mkdir -p /etc/xtables
    sudo cp /tmp/connlabel.conf /etc/xtables/connlabel.conf
    ```

    With the example map above the generated file is:

    ```text
    0 NDPI-OVER
    1 NDPI-TLS
    2 NDPI-QUIC
    3 NDPI-BITTORRENT
    4 FB
    5 NDPI-INSTAGRAM
    6 NDPI-TIKTOK
    10    SOCIAL
    11    NDPI-CAT-STREAMING
    20    NDPI-RISK-TLS-SELFSIGNED-CERT
    21    NDPI-RISK-NON-STANDARD-PORT
    ```

    :::: note
    ::: title
    Note
    :::

    nftables reads labels from `/etc/connlabel.conf` instead. When using `ct label` in nft rules, install the same file there too (e.g. as a symlink to `/etc/xtables/connlabel.conf`).
    ::::

2.  Load at least one `connlabel` rule. The kernel reserves label space only for connections created while a `connlabel` rule is loaded: without one, labels set by nEdge Lite are silently discarded. The rules must be added **after** the netfilter setup script (`bridge_setup.sh` flushes the iptables tables at every run, `default_setup.sh` the filter and mangle tables at its first run).

    Any rule using the `connlabel` match is enough, including a match-only rule without a target (the packet continues unchanged):

    ```shell
    sudo modprobe xt_connlabel
    sudo iptables -t mangle -I PREROUTING -m connlabel --label NDPI-OVER
    ```

    Rules that act on labels can be added as needed, for example:

    ```shell
    # Drop BitTorrent and social network traffic
    sudo iptables -A FORWARD -m connlabel --label NDPI-BITTORRENT -j DROP
    sudo iptables -A FORWARD -m connlabel --label SOCIAL -j DROP

    # Log connections with a self-signed TLS certificate
    sudo iptables -A FORWARD -m connlabel --label NDPI-RISK-TLS-SELFSIGNED-CERT \
      -j LOG --log-prefix "self-signed: "
    ```

    Connections that already existed when the first `connlabel` rule was loaded cannot be labelled. Flush the conntrack table to have them recreated (this also resets their pass/drop mark, so they are inspected again):

    ```shell
    sudo conntrack -F
    ```

3.  Start nEdge Lite with `-L` (or `--labels=/etc/nedgelite/labels.conf` in the configuration file):

    ```shell
    sudo nedgelite -q 0 -L /etc/nedgelite/labels.conf
    ```

    When nEdge Lite runs as a systemd service, the setup script is executed at every service start and can flush the label rules. Add them back from a drop-in, whose `ExecStartPre` commands run after the ones of the service (i.e. after the setup script) and before nEdge Lite starts:

    ```shell
    sudo systemctl edit nedgelite
    ```

    ```ini
    [Service]
    ExecStartPre=/usr/sbin/iptables -t mangle -I PREROUTING -m connlabel --label NDPI-OVER
    ExecStartPre=/usr/sbin/iptables -A FORWARD -m connlabel --label SOCIAL -j DROP
    ```

4.  Check the labels assigned to connections:

    ```shell
    sudo conntrack -L -o labels
    ```

    Labels are reported by name at the end of each entry, after the mark:

    ```text
    tcp      6 431996 ESTABLISHED src=192.168.1.20 dst=157.240.231.35 sport=52814 dport=443 packets=42 bytes=6120 src=157.240.231.35 dst=192.168.1.20 sport=443 dport=52814 packets=55 bytes=48211 [ASSURED] mark=1 use=1 labels=NDPI-OVER,NDPI-TLS,FB,SOCIAL
    tcp      6 431990 ESTABLISHED src=192.168.1.31 dst=203.0.113.7 sport=40122 dport=8443 packets=12 bytes=1830 src=203.0.113.7 dst=192.168.1.31 sport=8443 dport=40122 packets=10 bytes=4420 [ASSURED] mark=1 use=1 labels=NDPI-OVER,NDPI-TLS,NDPI-RISK-TLS-SELFSIGNED-CERT,NDPI-RISK-NON-STANDARD-PORT
    ```

    Only bits named in `/etc/xtables/connlabel.conf` are shown. Connections with a given label can be listed with `-l`:

    ```shell
    sudo conntrack -L -o labels -l SOCIAL
    ```

## Notes

- Labels are set once per connection, when nDPI detection completes, together with the pass/drop mark. The packets exchanged before that point are not affected by label rules.
- Labels are independent of the nEdge Lite policies: a connection dropped by a policy is labelled as well, and label rules apply on top of the policy verdict.
- To enforce traffic with label rules only, simply do not configure drop policies: the default policy file created at the first start (`/etc/nedgelite/rules.conf`) passes everything. Connections are still marked as passed once detection completes, which is required to stop sending them to nEdge Lite, so keep the mark rules installed by the setup scripts.
- Only TCP and UDP connections are labelled; broadcast and multicast traffic is skipped.
- Labels are written to the conntrack entry via netlink, which requires the entry to be already confirmed by the kernel. Flows detected on their very first packet (e.g. short UDP exchanges such as DNS) may therefore remain unlabelled; with `-v` nEdge Lite logs `Unable to set flow label` for them.
