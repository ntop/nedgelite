---
title: "Policy Rules"
description: "nEdge Lite uses JSON-based policy rules to define traffic filtering behavior. Policies can be loaded from files or dynamically updated via ntopng. This secti..."
outline: [2, 3]
---
# Policy Rules

nEdge Lite uses JSON-based policy rules to define traffic filtering behavior. Policies can be loaded from files or dynamically updated via ntopng. This section explains the policy format and provides examples for common use cases.

## Policy Architecture

nEdge Lite policies consist of two main components:

1.  **Pools**: Define groups of IP addresses and MAC addresses
2.  **Policies**: Define filtering rules applied to pools

Traffic that does not belong to any pool is handled by the **default policy**, the policy with id `0`.

### Traffic That Always Passes

Some traffic never reaches the policies, so no policy can drop it, even one with `"default_marker": "drop"`:

- **DHCP and DHCPv6** (UDP ports 67/68 and 546/547, on both ends of the connection): a client needs an address before a pool can match it. A DHCP request comes from `0.0.0.0`, so it would otherwise fall into the default policy, or into the policy of a MAC pool, and a policy that drops by default would leave the clients without an address.
- **Broadcast and multicast** in [bridge mode](/bridge_mode.md) (for example mDNS, SSDP, NetBIOS); in [router mode](/router_mode.md), the broadcast and multicast traffic to the router, along with all the other traffic addressed to the router itself.
- **Non-IP traffic** such as ARP, and IP traffic other than TCP and UDP (ICMP, IPv6 neighbor discovery): it is passed without being inspected.

The first two are rules of the [setup scripts](/netfilter_setup.md#the-setup-scripts), placed before the queue and drop rules. With [your own rules](/netfilter_setup.md#writing-your-own-rules), add them yourself.

## Policy File Format

A policy file is a sequence of JSON objects. Each object can be written on a single line (newline-delimited JSON, the format used by ntopng) or span several lines. Lines starting with `#` are comments, and empty lines are ignored.

Each object is a pool definition, a policy definition, or one of the routing objects `routing`, `gateway` and `routing_policy` (see [Multi-WAN Routing](/multiwan.md)). The files used by nDPI (custom protocols, custom categories and GeoIP databases) are not part of the policy file: they are given with [command-line options](/configuration.md#policy-options) (see [Files Moved to Options](#files-moved-to-options)).

### Basic Structure

```text
# Pools
{"pool": {"id": 1, "name": "...", "ip": [...], "mac": [...]}, "policy": {"id": 1}}

# Policies
{"policy": {"id": 0, "name": "...", "markers": {...}, "default_marker": "pass"}}
{"policy": {"id": 1, "root": 0, "name": "...", "markers": {...}, "default_marker": "pass"}}
```

Older versions of nEdge Lite only accept one object per line. To convert a file written on several lines for them, use `jq` (the file must not contain `#` comments):

```shell
jq -c . policy-readable.json > /etc/nedgelite/policy.json
```

By default a policy file can define up to 4096 pools and 4096 policies, as many as ntopng. Change the limits with `--max-pools` and `--max-policies` (up to 65535 each).

## Pool Definitions

Pools group IP addresses and/or MAC addresses for policy application.

### Pool Format

```json
{
  "pool": {
    "id": <pool_id>,
    "name": "<pool_name>",
    "ip": ["<cidr1>", "<cidr2>", ...],
    "mac": ["<mac1>", "<mac2>", ...]
  },
  "policy": {
    "id": <policy_id>
  }
}
```

**Fields**:

- `id`: Unique pool identifier (integer)
- `name`: Descriptive pool name (string)
- `ip`: Array of IP addresses or ranges in CIDR notation (IPv4 or IPv6). An address without a prefix length matches that single host. `/0` is not accepted: the hosts in no pool have policy 0.
- `mac`: Array of MAC addresses (format: "AA:BB:CC:DD:EE:FF")
- `policy.id`: ID of the policy to apply to this pool. The policy must be defined in the same file.

`ip` and `mac` are both optional. A pool can use either or both.

### Pool Matching

For every connection, nEdge Lite looks for the pool of either end, in this order:

1.  Source MAC address
2.  Destination MAC address
3.  Source IP address (longest matching prefix)
4.  Destination IP address (longest matching prefix)

The first match selects the pool, and therefore the policy. MAC pools take precedence over IP pools: a device listed in a MAC pool gets that pool's policy even if its IP address belongs to an IP pool.

If no pool matches, the default policy (id `0`) is used. If there is no policy `0` either, the connection is passed.

MAC addresses are only visible for devices on the same layer-2 segment as nEdge Lite (for example, the LAN side of a bridge). Hosts behind a router are seen with the router's MAC address.

### Examples

**Internal Network Pool**:

```json
{
  "pool": {
    "id": 1,
    "name": "Internal Network",
    "ip": ["192.168.1.0/24", "10.0.0.0/8"]
  },
  "policy": {
    "id": 1
  }
}
```

**Guest Network Pool**:

```json
{
  "pool": {
    "id": 2,
    "name": "Guest WiFi",
    "ip": ["192.168.100.0/24"]
  },
  "policy": {
    "id": 2
  }
}
```

**Single Hosts**:

```json
{
  "pool": {
    "id": 3,
    "name": "Kids Devices",
    "ip": ["192.168.1.100", "192.168.1.101"]
  },
  "policy": {
    "id": 3
  }
}
```

**MAC-Based Pool**:

```json
{
  "pool": {
    "id": 4,
    "name": "Executive Devices",
    "mac": ["AA:BB:CC:DD:EE:FF", "11:22:33:44:55:66"]
  },
  "policy": {
    "id": 4
  }
}
```

## Policy Definitions

Policies define filtering rules based on protocols, categories, hostnames, countries, flow risks and other criteria.

### Policy Format

```json
{
  "policy": {
    "id": <policy_id>,
    "root": <parent_policy_id>,
    "name": "<policy_name>",
    "markers": {
      "protocols":  { "<protocol_name>": "<marker>", ... },
      "categories": { "<category_name>": "<marker>", ... },
      "hostnames":  { "<hostname>": "<marker>", ... },
      "countries":  { "<country_code>": "<marker>", ... },
      "continents": { "<continent_name>": "<marker>", ... },
      "asn":        { "<asn_number>": "<marker>", ... }
    },
    "flow_risk": { "risks": [<risk_id>, ...], "marker": "<marker>" },
    "blacklist": "<drop or off>",
    "unpackaged": "<drop or off>",
    "default_marker": "<marker>",
    "shaping": { "per_user": { "down_kbps": <rate>, "up_kbps": <rate> } },
    "routing_policy": { "id": <routing_policy_id> }
  }
}
```

**Fields**:

- `id`: Unique policy identifier (integer). Policy `0` is the default policy, applied to traffic that matches no pool.
- `root`: Optional parent policy ID (see [Policy Inheritance](#policy-inheritance)). Omit it for a policy without a parent.
- `name`: Descriptive policy name (string)
- `markers`: Object containing filtering rules (required, can be empty: `{}`). Every key inside it is optional.
- `flow_risk`: Optional rule on nDPI flow risks (see [Flow Risks](#flow-risks))
- `blacklist`: Optional, `"drop"` or `"off"`: drop the connections matching the [blacklists](#blacklists). Inherited from the parent policy when missing; off when no policy of the chain has it.
- `unpackaged`: Optional, `"drop"` or `"off"`: in host mode, drop the connections of the [local programs without a package](#programs-without-a-package). Inherited from the parent policy when missing; off when no policy of the chain has it.
- `default_marker`: Action for traffic that matches no marker (required).
- `shaping`: Optional download/upload limit of each user of the policy (see [Per-User Shaping](/shaping.md)). Inherited from the parent policy when missing.
- `routing_policy`: Optional WAN selection for the users of the policy, in router mode (see [Multi-WAN Routing](/multiwan.md)). Inherited from the parent policy when missing.

**Marker Values**:

- `"pass"`: Allow traffic (verdict 1 in the connection mark)
- `"drop"`: Block traffic (verdict 2 in the connection mark)

Protocol, category and continent names are case-insensitive.

### Policy Inheritance

A policy with `root` inherits the markers of its parent policy:

- Inheritance works **per marker**: the child gets every protocol, category, hostname, country, continent and ASN marker of the parent, and its own markers override the parent's ones for the same name. For example, a parent with `"BitTorrent": "drop"` and a child with `"BitTorrent": "pass"` results in BitTorrent passed for the child, while all other parent markers still apply.
- `flow_risk` is inherited as a whole, only when the child does not define its own.
- `default_marker` is **not** inherited: each policy uses its own.
- Parents can have parents: markers are inherited along the whole chain, and the nearest definition wins.

A policy whose `root` is not defined, or that is part of a loop (for example, two policies that are each other's parent), is an error: the policy file is rejected (see [Validation](#validation)), for example:

```text
/etc/nedgelite/rules.conf: line 4: policy 1: root policy 7 is not defined
```

A common setup uses the default policy `0` for the rules that apply to everybody, and makes every other policy a child of it with `"root": 0`. See [Inheritance Example](#inheritance-example).

### Evaluation Order

For each connection, the markers of the selected policy are checked in this order:

1.  [Blacklists](#blacklists), when the policy has `"blacklist": "drop"`: a match blocks the connection
2.  [Programs without a package](#programs-without-a-package), when the policy has `"unpackaged": "drop"`: the connection is blocked
3.  Countries, continents and ASN: a `drop` match blocks the connection
4.  Flow risks: a `drop` match blocks the connection
5.  Hostnames: a `drop` match blocks the connection
6.  Protocols: the application protocol is checked first, then its master protocol (for example `YouTube`, then `TLS` for a `TLS.YouTube` connection). A match decides the verdict, whether `pass` or `drop`.
7.  Categories: a `drop` match blocks the connection
8.  Otherwise, the connection is passed if any of the checks above matched a `pass` marker, or else it gets the `default_marker`.

As a consequence, a protocol marker overrides a category marker (for example, `"categories": {"SocialNetwork": "drop"}` with `"protocols": {"Facebook": "pass"}` passes Facebook, while the other social networks are dropped). Protocol markers cannot override a `drop` from countries, flow risks or hostnames. No marker overrides a blacklist match: use the [exceptions](#blacklist-exceptions). The same goes for programs without a package, that have [their own exceptions](#allowed-programs).

## Filtering Criteria

### Protocols

Filter by detected application protocol (nDPI protocol names).

**Example**:

```json
"protocols": {
  "Facebook": "drop",
  "YouTube": "drop",
  "BitTorrent": "drop",
  "SSH": "pass",
  "DNS": "pass"
}
```

**Common Protocols**:

- `Facebook`, `Instagram`, `WhatsApp`, `TikTok`, `Twitter` (Social and messaging)
- `YouTube`, `GMail`, `GoogleDrive` (Google services)
- `NetFlix`, `Hulu`, `DisneyPlus`, `Spotify` (Streaming)
- `BitTorrent`, `eDonkey` (P2P)
- `SSH`, `RDP`, `VNC`, `TeamViewer`, `AnyDesk` (Remote access)
- `OpenVPN`, `WireGuard`, `IPSec`, `Tor` (VPN and anonymizers)
- `HTTP`, `TLS`, `QUIC`, `DNS`, `DHCP` (Core protocols; encrypted web traffic is `TLS` or `QUIC`)

Most encrypted traffic is detected as an application on top of a master protocol, for example `TLS.Facebook` or `QUIC.YouTube`. A marker on `TLS` therefore applies to every TLS connection whose application has no marker of its own.

To see all supported protocols with their categories:

```shell
nedgelite -H
```

### Categories

Filter by application category (nDPI categories). Each protocol belongs to exactly one category, shown in the `nedgelite -H` protocol list.

**Example**:

```json
"categories": {
  "SocialNetwork": "drop",
  "Video": "drop",
  "Game": "drop",
  "VPN": "drop"
}
```

**Common Categories**:

- `SocialNetwork` (Facebook, Instagram, TikTok, Twitter, ...)
- `Chat` (WhatsApp, Telegram, Signal, Facebook Messenger, ...)
- `Media` (YouTube, RTP, RTSP, HLS, ...)
- `Video` (Netflix, Zoom, Twitch, ...)
- `Streaming` (Disney+, Hulu, HBO, Vimeo, ...)
- `Music` (Spotify, Deezer, SoundCloud, ...)
- `Game` (Steam, Xbox, PlayStation, ...)
- `Download` (BitTorrent, eDonkey, Gnutella, FTP, ...)
- `VPN` (OpenVPN, WireGuard, IPsec, Tor, ...)
- `RemoteAccess` (SSH, RDP, VNC, TeamViewer, AnyDesk, ...)
- `Email` (SMTP, POP3, IMAP, Gmail, ...)
- `Cloud` (Dropbox, Google Drive, ...)
- `Collaborative` (Slack, Teams, Discord, GitHub, ...)
- `AdultContent`, `Gambling`, `Advertisement`, `Malware`, `Mining`

Check which category a protocol belongs to with `nedgelite -H` before relying on a category: for example, streaming services are split across `Media`, `Video`, `Streaming` and `Music`.

### Custom Categories

Hostnames and IP addresses can be assigned to a category with a custom categories file, so that the `categories` markers apply to them: for example to block a list of gaming or malware domains with `"Game": "drop"` or `"Malware": "drop"`. The file uses the nDPI format: one entry per line, a hostname, an IP address or a network, a **tab**, and the category id (listed by `nedgelite -H`, for example `8` for `Game`); `#` comments.

```text
# <hostname or IP>	<category id>
games.example.com	8
203.0.113.0/24	100
```

Load it with the `--category-file` [option](/configuration.md#policy-options), which can be repeated for several files (with the service, add `--category-file=/etc/nedgelite/categories.txt` to the configuration file). A hostname also matches its subdomains. The files are read at startup: restart nEdge Lite after changing them. The log shows `Loaded category file ... (N entries)`.

Custom categories take precedence over the category of the detected protocol, for the hostnames (HTTP `Host`, TLS/QUIC SNI) and the addresses that they list.

### Custom Protocols

Protocols that nDPI does not know, such as an internal application, can be defined in a custom protocols file and then used by name in the `protocols` markers, like the built-in ones. The file uses the nDPI format, the same as ntopng's `--ndpi-protocols` option: one protocol per line, `#` comments.

```text
# Hostname (HTTP Host, TLS/QUIC SNI, DNS name); subdomains match too
host:"intranet.example.com",host:"wiki.example.com"@Intranet

# IP address or network, with an optional port
ip:192.0.2.10/32:443@Billing
ipv6:[2001:db8::10]@Billing

# TCP/UDP port
tcp:8081,tcp:8181@BackupAgent

# Optional fixed protocol id (up to 65535, away from the nDPI ids) and category (cat=<id>)
tcp:9200@Elasticsearch=59000,cat=5
```

Load the file with the `--ndpi-protocols` [option](/configuration.md#policy-options) (with the service, add `--ndpi-protocols=/etc/nedgelite/protos.txt` to the configuration file), then use the names in the policies:

```json
"protocols": {
  "Intranet": "pass",
  "BackupAgent": "drop"
}
```

- A hostname protocol is detected on top of its master protocol, for example `TLS.Intranet`: a marker on `Intranet` applies to it.
- The file is read once at startup: restart nEdge Lite after changing it. Check that the protocols are loaded with `nedgelite -H --ndpi-protocols <file>` (they are listed with the others) or with the log line `Loaded nDPI protocols file ... (N custom protocols)`. Invalid lines are skipped.
- When the policies are pushed by ntopng, give nEdge Lite the same file as ntopng's `--ndpi-protocols`, so that the protocol names match.
- The custom protocols are also listed by `GET /api/v1/ndpi/protocols` of the [REST API](/rest_api.md) and by the web UI.


### Hostnames

Filter by the server name seen by nDPI: the HTTP `Host` header, the TLS/QUIC SNI, or the name queried in a DNS request.

**Example**:

```json
"hostnames": {
  "example.com": "drop",
  "ads.example.net": "drop"
}
```

A hostname marker also matches its subdomains: `example.com` matches `example.com`, `www.example.com` and `api.example.com`, but not `notexample.com`.

DNS queries are matched too, so a `drop` marker on a name also blocks the DNS lookups of that name. Note that protocol and category markers do not apply to DNS lookups: the DNS query for `www.facebook.com` is a `DNS` connection, not a `Facebook` one.

### Countries

Filter by country (ISO 3166-1 alpha-2 codes). Requires the [GeoIP databases](#geoip-databases).

**Example**:

```json
"countries": {
  "CN": "drop",
  "RU": "drop",
  "KP": "drop",
  "IR": "drop"
}
```

Which end of the connection is checked depends on how the policy was selected:

- **Pool policies**: the country of the **remote peer**, that is, the end of the connection that did not match the pool. A pool member is never blocked because of its own location.
- **Default policy** (no pool matched): **both ends** are checked, as nEdge Lite cannot know which one is local. The connection is dropped if either end matches a `drop` marker.

The same applies to continents and ASNs.

**Common Country Codes**:

- `US` (United States)
- `GB` (United Kingdom)
- `DE` (Germany)
- `FR` (France)
- `CN` (China)
- `RU` (Russia)
- `JP` (Japan)
- `KR` (South Korea)
- `IN` (India)
- `BR` (Brazil)

### Continents

Filter by continent. Requires the [GeoIP databases](#geoip-databases).

**Example**:

```json
"continents": {
  "Asia": "drop",
  "Africa": "drop"
}
```

**Valid Continents**:

- `Africa`
- `Antarctica`
- `Asia`
- `Europe`
- `NorthAmerica`
- `Oceania`
- `SouthAmerica`

The two-letter codes sent by ntopng (`AF`, `AN`, `AS`, `EU`, `NA`, `OC`, `SA`) are accepted too.

### ASN (Autonomous System Number)

Filter by Autonomous System Number. Requires the [GeoIP databases](#geoip-databases) (ASN database).

**Example**:

```json
"asn": {
  "15169": "drop"
}
```

`15169` is Google's ASN. This would block all traffic to/from Google's network.

### Flow Risks

Filter by the flow risks detected by nDPI (for example a self-signed TLS certificate, a known protocol on a non-standard port, or a possible SQL injection in an HTTP URL). The rule is defined at policy level, next to `markers`:

```json
"flow_risk": {
  "risks": [2, 5, 6],
  "marker": "drop"
}
```

- `risks`: array of nDPI risk ids. The rule matches when the connection has any of them.
- `marker`: action for matching connections.

The risk ids, codes and descriptions are listed at the end of `nedgelite -H`. For example: `2` SQL injection in an HTTP URL (`NDPI_URL_POSSIBLE_SQL_INJECTION`), `5` known protocol on a non-standard port (`NDPI_KNOWN_PROTOCOL_ON_NON_STANDARD_PORT`), `6` self-signed TLS certificate (`NDPI_TLS_SELFSIGNED_CERTIFICATE`). A policy that lists an invalid risk id is ignored.

Instead of `risks`, the risks can be given as a bitmap of the ids (`"bitmap": 100` is the same as `"risks": [2, 5, 6]`, since 2^2 + 2^5 + 2^6 = 100).

Risks are evaluated on the packets seen until the verdict, which is usually taken within the first few packets of a connection. Risks that nDPI can only detect later in the connection are not available. Some risks can also be set on connections decided on their very first packet: for example `NDPI_UNIDIRECTIONAL_TRAFFIC` is set on DNS queries, so a `drop` rule on it would block DNS.

### GeoIP Databases

Country, continent and ASN markers need MaxMind-format (`.mmdb`) GeoIP databases, for example the free [DB-IP Lite](https://db-ip.com/db/lite.php) or MaxMind GeoLite2 databases. Give them with the `--geoip-city` and `--geoip-asn` [options](/configuration.md#policy-options):

```shell
sudo nedgelite -q 0 --geoip-city /usr/share/nedgelite/dbip-country-lite.mmdb \
                    --geoip-asn /usr/share/nedgelite/dbip-asn-lite.mmdb
```

With the service, add them to the configuration file:

```text
--geoip-city=/usr/share/nedgelite/dbip-country-lite.mmdb
--geoip-asn=/usr/share/nedgelite/dbip-asn-lite.mmdb
```

- `--geoip-city`: country or city database, used for countries and continents. A country database is enough.
- `--geoip-asn`: ASN database, used for ASN markers (needs `--geoip-city`).

Without them, country, continent and ASN markers never match. The databases are read at startup: restart nEdge Lite after updating them. The log shows `Loaded GeoIP databases [city: ...][ASN: ...]`. nEdge Lite exits if a database cannot be loaded, or if its nDPI library was built without GeoIP support.

## Blacklists

Lists of IP addresses, networks and hostnames whose connections are dropped, whatever their protocol. One `blacklists` object of the policy file declares them all, together with their [exceptions](#blacklist-exceptions). Each list is either a local file or downloaded from a URL:

```json
{"blacklists": {
  "lists": [
    {"name": "Attackers", "path": "/etc/nedgelite/attackers.txt", "format": "ip"},
    {"name": "Malware sites", "url": "https://lists.example.com/malware.txt", "format": "domain", "interval": 86400}
  ],
  "exceptions": ["198.51.100.7", "good.example.com"]
}}
```

Both `lists` and `exceptions` are optional. The policy file can have only one `blacklists` object: a second one is an error. Each entry of `lists` has:

- `name`: unique name, reported in the log (string, up to 64 characters)
- `url`: `http://` or `https://` address of the list, see [Downloaded Lists](#downloaded-lists)
- `interval`: with `url`, seconds between two downloads (3600 to 2592000, default 86400: every day at midnight)
- `path`: a local file, instead of `url`. If it cannot be read, a warning is logged and the list is not loaded.
- `format`: one entry per line, `#` and `;` start a comment:
    - `ip`: an address or a network (IPv4 or IPv6)
    - `ip_csv`: comma-separated fields, the first address of the line is used
    - `domain`: a hostname
    - `hosts`: hosts file, an address (ignored) followed by hostnames
- `enabled`: optional, `false` to keep the list in the file without loading it

The lists apply to the policies with `"blacklist": "drop"` and to their children, unless these have `"blacklist": "off"`:

```json
{"policy": {"id": 0, "name": "Default", "blacklist": "drop", "markers": {}, "default_marker": "pass"}}
```

- **Addresses** match on either end of the connection, which is dropped on its first packet. Private, loopback, link-local and multicast addresses never match, and networks larger than `/8` (IPv4) or `/19` (IPv6) are skipped.
- **Hostnames** match with their subdomains, on the HTTP `Host`, the TLS/QUIC SNI and DNS queries. The first packets of the connection pass, until the name is seen. A connection that does not show its hostname matches by address only.
- Only TCP and UDP are inspected: for example, a ping to a listed address passes.

The log shows the number of entries of each list at startup, and the list that blocked a connection with `-v` (`[blacklist: Attackers]`).

After changing a local file, reload the policy with `systemctl reload nedgelite`. New lists, loaded or [downloaded](#downloaded-lists), apply to new connections: the ones already open keep their verdict, so that an update adds no load however many they are. To apply the lists to all of them, flush the connection tracking table with `sudo conntrack -F` (all connections are inspected again).

### Downloaded Lists

Lists with a `url` are downloaded in the background, and again after each `interval`, without interrupting the traffic. With the default interval of one day, they are updated every day at midnight (local time), or at the next start if nEdge Lite was not running. The last copy is saved in `/var/lib/nedgelite/lists` ([`--blacklist-dir`](/configuration.md#policy-options)) and used at the next start, so the network is not needed to start with the lists in force. A new list is enforced when its first download ends.

A download replaces the saved copy only if it is complete and valid. If the server cannot be reached, or returns an error, a web page, a file without valid entries or one larger than 64 MB, the previous copy stays in use and a warning is logged:

```text
Blacklist 'Malware sites': download failed: HTTP status 503 (previous copy kept, next try in 60 minutes)
```

`systemctl reload nedgelite` retries the failed downloads at once. With the [REST API](/rest_api.md#get-blacklists), the state of each list, the connections it dropped and a download on demand are available too.

Prefer `https`: over `http`, the content of the list can be changed on the way. Check the terms of use of the lists too, as some do not allow commercial use.

### Blacklist Exceptions

The `exceptions` array of the `blacklists` object has the addresses, networks and hostnames (with their subdomains) that are never treated as listed, for the wrong entries of a list. They apply to all the lists:

```json
{"blacklists": {
  "lists": [{"name": "Attackers", "path": "/etc/nedgelite/attackers.txt", "format": "ip"}],
  "exceptions": ["198.51.100.7", "2001:db8::/32", "good.example.com"]
}}
```

A hostname exception does not cover the addresses of the host: if they are listed too, add them.

## Programs without a Package

In [host mode](/host_mode.md), nEdge Lite knows which local program owns each connection, and whether an installed package contains it. A policy with `"unpackaged": "drop"` blocks every connection, in both directions, of the programs that belong to no package: for example a file downloaded to a home directory or to `/tmp`.

```json
{"policy": {"id": 0, "name": "Default", "unpackaged": "drop", "markers": {}, "default_marker": "pass"}}
```

The connection is blocked on its first packet, whatever the markers of the policy say. As for any other setting, the policy is the one of the pool with the local or the remote address, or else policy `0`.

- Packages are those of dpkg (Debian, Ubuntu), rpm (RHEL, Rocky Linux, Fedora, openSUSE) and snap. On systems without dpkg and rpm nothing is blocked, and the validation reports it.
- A program is identified by its file, not only by its path: another file mounted on the path of a packaged program is not accepted.
- When the package cannot be determined, the connection is **not** blocked: for example a program replaced by an update while it runs, or a connection whose program already ended.
- Flatpak applications are not recognized: they count as programs without a package.
- Scripts are run by an interpreter (`python3`, `bash`), that is usually packaged: they are not blocked. The content of the packaged files is not verified.
- In bridge and router mode the setting has no effect: the traffic of the clients has no local program.

Before enabling it, run nEdge Lite with `-v` for some time and look for `[pkg: none]` in the log: these are the programs that would be blocked. Blocked connections are logged with `[unpackaged]`:

```text
[proc: tool (/home/user/tool)][pkg: none][marker: Drop][mark: 0x005B0002][unpackaged]
```

### Allowed Programs

One `programs` object of the policy file has the settings of the local programs. Its `unpackaged_exceptions` lists the programs that are never blocked, each with its full path or as a directory followed by `/*`, that covers everything below it:

```json
{"programs": {"unpackaged_exceptions": {"paths": ["/usr/local/bin/tool", "/opt/app/*"]}}}
```

Use only files and directories that just `root` can modify: any program placed there is allowed. nEdge Lite warns when other users can write to them.

Changes to this list apply to new connections.

## Files Moved to Options

Earlier versions read some nDPI files from objects of the policy file. These objects are still accepted, so that older files and ntopng pushes remain valid, but they are **ignored**, with a validation warning such as `line 1: 'geoip' ignored: use the --geoip-city / --geoip-asn option`. Move them to the options:

| Policy file object (ignored) | Option |
|------------------------------|--------|
| `{"geoip": {"city": "<path>", "asn": "<path>"}}` | `--geoip-city <path>`, `--geoip-asn <path>` |
| `{"category_file": "<path>"}` | `--category-file <path>` |
| `{"custom_protocols": "<path>"}` | `--ndpi-protocols <path>` |

The objects can then be removed from the policy file.

The `{"blacklists": ["<url>", ...]}` object of earlier versions, which had no effect on the traffic, is ignored too: use the [`lists`](#blacklists) of the `blacklists` object.

## Quick Recipes

The `markers` object of a policy for common needs (see [Filtering Criteria](#filtering-criteria) for all the names):

| Goal | `markers` |
|------|-----------|
| Block social networks | `{"categories": {"SocialNetwork": "drop"}}` |
| Block games | `{"categories": {"Game": "drop"}}` |
| Block streaming services | `{"protocols": {"Netflix": "drop", "YouTube": "drop", "Hulu": "drop", "DisneyPlus": "drop"}}` |
| Block peer-to-peer file sharing | `{"protocols": {"BitTorrent": "drop", "eDonkey": "drop"}}` |
| Block countries (needs [GeoIP](#geoip-databases)) | `{"countries": {"CN": "drop", "RU": "drop", "KP": "drop"}}` |
| Block continents (needs [GeoIP](#geoip-databases)) | `{"continents": {"Asia": "drop", "Africa": "drop"}}` |

## Complete Policy Examples

Each example is a complete policy file.

### Corporate Network Policy

Block social media, video streaming, gaming and P2P; allow business applications:

```json
{
  "pool": {
    "id": 1,
    "name": "Corporate Network",
    "ip": ["10.0.0.0/8"]
  },
  "policy": {
    "id": 1
  }
}
{
  "policy": {
    "id": 1,
    "name": "Corporate Policy",
    "markers": {
      "protocols": {
        "BitTorrent": "drop"
      },
      "categories": {
        "SocialNetwork": "drop",
        "Video": "drop",
        "Media": "drop",
        "Streaming": "drop",
        "Game": "drop",
        "Download": "drop"
      }
    },
    "default_marker": "pass"
  }
}
```

### Guest WiFi Policy

Restricted access for guest users: block P2P, VPNs and remote access, and connections to some countries (needs the [GeoIP databases](#geoip-databases)):

```json
{
  "pool": {
    "id": 2,
    "name": "Guest WiFi",
    "ip": ["192.168.100.0/24"]
  },
  "policy": {
    "id": 2
  }
}
{
  "policy": {
    "id": 2,
    "name": "Guest Policy",
    "markers": {
      "categories": {
        "Download": "drop",
        "VPN": "drop",
        "RemoteAccess": "drop"
      },
      "countries": {
        "CN": "drop",
        "RU": "drop",
        "KP": "drop"
      }
    },
    "default_marker": "pass"
  }
}
```

### Parental Control Policy

Protect children from inappropriate content:

```json
{
  "pool": {
    "id": 3,
    "name": "Kids Devices",
    "ip": ["192.168.1.100", "192.168.1.101"]
  },
  "policy": {
    "id": 3
  }
}
{
  "policy": {
    "id": 3,
    "name": "Parental Control",
    "markers": {
      "protocols": {
        "YouTube": "drop",
        "BitTorrent": "drop"
      },
      "categories": {
        "SocialNetwork": "drop",
        "Game": "drop",
        "AdultContent": "drop",
        "Gambling": "drop",
        "Download": "drop"
      },
      "hostnames": {
        "example-games.com": "drop"
      }
    },
    "default_marker": "pass"
  }
}
```

### Allow-List Policy

Only allow web browsing, DNS and email for a pool; everything else is dropped:

```json
{
  "pool": {
    "id": 5,
    "name": "Kiosk",
    "ip": ["192.168.50.0/24"]
  },
  "policy": {
    "id": 5
  }
}
{
  "policy": {
    "id": 5,
    "name": "Kiosk",
    "markers": {
      "protocols": {
        "DNS": "pass",
        "HTTP": "pass",
        "TLS": "pass",
        "QUIC": "pass"
      },
      "categories": {
        "Email": "pass"
      }
    },
    "default_marker": "drop"
  }
}
```

As the application protocol is checked before its master protocol, add `drop` markers for the applications to exclude from TLS/QUIC (for example `"NetFlix": "drop"`).

### Geographic Restrictions

Block traffic to and from some countries for every host, using the default policy (needs the [GeoIP databases](#geoip-databases)):

```json
{
  "policy": {
    "id": 0,
    "name": "Geographic Filter",
    "markers": {
      "countries": {
        "CN": "drop",
        "RU": "drop",
        "KP": "drop",
        "IR": "drop",
        "SY": "drop"
      }
    },
    "default_marker": "pass"
  }
}
```

No pool is needed: the default policy applies to all traffic, and checks both ends of each connection.

### Security Policy

Drop connections with risky behavior detected by nDPI:

```json
{
  "policy": {
    "id": 0,
    "name": "Security",
    "markers": {},
    "flow_risk": {
      "risks": [2, 6, 28, 29, 40],
      "marker": "drop"
    },
    "default_marker": "pass"
  }
}
```

This drops SQL injection attempts in HTTP URLs (2), self-signed TLS certificates (6), malicious fingerprints and certificates (28, 29) and possible exploits (40).

### Multi-Pool Configuration

Different policies for different network segments:

```json
{
  "pool": {
    "id": 1,
    "name": "Employees",
    "ip": ["192.168.1.0/24"]
  },
  "policy": {
    "id": 1
  }
}
{
  "pool": {
    "id": 2,
    "name": "Executives",
    "ip": ["192.168.2.0/24"]
  },
  "policy": {
    "id": 2
  }
}
{
  "pool": {
    "id": 3,
    "name": "IoT Devices",
    "ip": ["192.168.3.0/24"]
  },
  "policy": {
    "id": 3
  }
}
{
  "policy": {
    "id": 1,
    "name": "Employee Policy",
    "markers": {
      "categories": {
        "Game": "drop",
        "Download": "drop"
      }
    },
    "default_marker": "pass"
  }
}
{
  "policy": {
    "id": 2,
    "name": "Executive Policy",
    "markers": {},
    "default_marker": "pass"
  }
}
{
  "policy": {
    "id": 3,
    "name": "IoT Policy",
    "markers": {
      "categories": {
        "RemoteAccess": "drop",
        "VPN": "drop"
      }
    },
    "default_marker": "pass"
  }
}
```

### Inheritance Example

The default policy `0` holds the rules for everybody; the pool policies inherit them and add or override markers:

```json
{
  "pool": {
    "id": 1,
    "name": "Kids",
    "ip": ["192.168.1.0/24"]
  },
  "policy": {
    "id": 1
  }
}
{
  "pool": {
    "id": 2,
    "name": "Staff",
    "ip": ["192.168.2.0/24"]
  },
  "policy": {
    "id": 2
  }
}
{
  "policy": {
    "id": 0,
    "name": "Everybody",
    "markers": {
      "protocols": {
        "BitTorrent": "drop"
      },
      "hostnames": {
        "blocked.example.com": "drop"
      }
    },
    "default_marker": "pass"
  }
}
{
  "policy": {
    "id": 1,
    "root": 0,
    "name": "Kids",
    "markers": {
      "categories": {
        "SocialNetwork": "drop",
        "Game": "drop"
      },
      "protocols": {
        "YouTube": "drop"
      }
    },
    "default_marker": "pass"
  }
}
{
  "policy": {
    "id": 2,
    "root": 0,
    "name": "Staff",
    "markers": {
      "protocols": {
        "BitTorrent": "pass"
      }
    },
    "default_marker": "pass"
  }
}
```

Result:

| Traffic | Kids | Staff | Other hosts (default policy) |
|---------|------|-------|------------------------------|
| BitTorrent | drop (inherited) | pass (overridden) | drop |
| `blocked.example.com` | drop (inherited) | drop (inherited) | drop |
| Facebook (SocialNetwork) | drop | pass | pass |
| YouTube | drop | pass | pass |

## Policy Management

### The Policy File

nEdge Lite keeps its policies in one file, set with `-r` (default `/etc/nedgelite/rules.conf`). If the default file does not exist, nEdge Lite creates it with a pass-all default policy. A file given explicitly with `-r` must exist.

The file can be changed in three ways:

- **Edit it** and reload: `sudo systemctl reload nedgelite` (or `sudo kill -HUP $(pidof nedgelite)` without the service).
- **ntopng**: policies pushed by ntopng (`-p`) are **written to the file**, replacing its pools and policies. What ntopng does not manage is kept from the current file: the `shaping` and `routing_policy` keys of the policies with the same id, and the routing objects and the [enforcement mode](#passive-mode) (each only when the push has none). Everything else, including comments, is replaced by the push. See [ntopng Integration](/ntopng_integration.md).
- **REST API**: `PUT /api/v1/config` replaces the file (see [REST API](/rest_api.md)). Group members can also be added at runtime, without changing the file.

When ntopng pushes are enabled (`-p`) or the REST API is used, the file is rewritten: do not point `-r` to a file that is part of a package (such as the examples in `/usr/share/nedgelite/rules`).

Changes are applied within about one second. Several changes in a short time are applied together. nEdge Lite logs:

```text
Policy applied [source: sighup][generation: 3]
```

### Validation

Every new version of the file is checked as a whole before it is applied: JSON syntax, ids, references (pool to policy, policy `root` chain, policy to routing policy, routing policy to gateway), marker values, value ranges, members (an address or network can belong to one pool only) and the `--max-pools` / `--max-policies` limits.

- **Errors** reject the whole file. At startup nEdge Lite exits; on SIGHUP or an ntopng push it keeps the running policies (and an ntopng push is not written to the file); the REST API returns the errors with their line numbers.

  ```text
  /etc/nedgelite/rules.conf: line 2: pool 1: policy 5 is not defined
  Invalid policy file /etc/nedgelite/rules.conf: running policy kept
  ```

- **Warnings** do not reject the file: the part concerned is ignored or limited. For example, an unknown protocol, category, country or continent name (the rule is ignored), an object [moved to an option](#files-moved-to-options), or a pool with MAC members whose policy has [per-user shaping](/shaping.md) (MAC members are not shaped).

  ```text
  /etc/nedgelite/rules.conf: line 9: policy 2: unknown protocol name 'Facebok': rule ignored
  ```

To check a file before installing it, use `POST /api/v1/config/validate` of the [REST API](/rest_api.md).

### Passive and Block Mode {#passive-mode}

By default nEdge Lite is in **Block** mode: the connections that the policies drop are blocked. In **Passive** mode it blocks nothing: the policies, the [blacklists](#blacklists) and the [programs without a package](#programs-without-a-package) are still evaluated, but the connections that they would drop pass. Use it to see what a policy would block before enforcing it, or to rule out nEdge Lite while troubleshooting.

Change it with the switch in the Dashboard of the [Web UI](/web_ui.md#pages), with [`PUT /enforcement`](/rest_api.md#put-enforcement), or in the policy file, with one `enforcement` object (`"passive"` or `"block"`; without the object the mode is Block):

```json
{"enforcement": {"mode": "passive"}}
```

The mode is part of the policy file, so it is kept after a restart and when ntopng pushes policies. In Passive mode:

- The log (`-v`) shows the verdict of the policy followed by `[passive: not dropped]`. [`GET /stats`](/rest_api.md#get-stats) counts these connections in `would_drop`, and ntopng receives the verdict of the policy: **a connection reported as dropped was not blocked**.
- [Per-user shaping](/shaping.md) is off. [Multi-WAN routing](/multiwan.md) stays active, as the traffic needs it.

The switch applies to the live connections too, with any `--reeval` mode and without interrupting the others: in Passive mode the blocked connections are released, and back in Block mode those that the policies would have dropped are blocked.

```text
Enforcement mode: passive (the policies are evaluated but nothing is blocked)
Enforcement mode: 12 live connections released
```

### Existing Connections

The verdict is taken once per connection, when protocol detection completes, and then enforced by the kernel. When the policies change, nEdge Lite finds the live connections that may be affected: those whose pool changed (for example an address moved to another pool) and those whose policy was edited, including changes inherited from a parent policy. Changes to the [blacklists](#blacklists) alone apply to new connections only. What happens to the affected connections is selected with `--reeval`:

- **`flush`** (default): their connection tracking entries are deleted. Their next packet is inspected again and gets a verdict from the new policies. Detection on a connection already in progress is less accurate (it often relies on guessing), and in router mode the NAT mapping is lost, so most applications reconnect. Applications that reconnect get a correct verdict.

  ```text
  Re-evaluation (flush): 1 policies changed, 12 of 340 decided connections deleted
  ```

- **`precise`**: the verdict of each affected connection is recomputed in place, from the application protocol stored in its connection mark and from its addresses. The connection is not interrupted: a newly blocked application stops at once, a newly allowed one starts working again. This is best effort: hostname markers, flow risk rules, MAC pools and markers on the master protocol of a detected application (for example `TLS` for `TLS.Facebook`) cannot be evaluated from the mark. Connections blocked because of their [program](#programs-without-a-package) cannot be told apart either: they stay blocked while the policy has this setting. Connections whose verdict came from one of them are left unchanged; they follow the new policies when they reconnect.

  ```text
  Re-evaluation (precise): 1 policies changed, 14 of 340 decided connections selected: 9 updated, 3 unchanged, 2 kept (verdict not reproducible from the mark), 0 kept (MAC pools)
  ```

- **`off`**: live connections keep their verdict; the new policies apply to new connections only. To apply them to all connections, flush the connection tracking table (all connections are inspected again):

  ```shell
  sudo conntrack -F
  ```

Connections are matched by IP address: with `flush`, live connections of MAC pool members cannot be matched to their pool (a warning is logged). Changes to [per-user shaping](/shaping.md) apply to live connections at once with any `--reeval` mode. The WAN of a live connection never changes (see [Multi-WAN](/multiwan.md#changes-and-live-connections)).

## Testing Policies

### Verify Policy Application

1.  **Start nEdge Lite with verbose logging**:

    ```shell
    sudo nedgelite -q 0 -r /etc/nedgelite/rules.conf -v
    ```

    The log shows `Loaded rules from /etc/nedgelite/rules.conf`. Any warning printed while loading (for example `unknown protocol name`) means that part of the file was ignored, see [Validation](#validation).

2.  **Generate test traffic**:

    ```shell
    curl https://www.facebook.com
    ```

3.  **Check logs for policy application**:

    With `-v`, a line is logged for each connection when the verdict is taken, with the detected protocol and the marker (`1` = pass, `2` = drop):

    ```text
    [NDPI OVER][nf:0][IPv4][TCP][...][192.168.1.10:41000 <-> 157.240.231.35:443][TLS.Facebook/119][processed-pkts: 4][ifIdx: 4 <-> 4][info: www.facebook.com][marker: 2]
    ```

4.  **Check conntrack marks**:

    The verdict is the lowest byte of the mark (see [Connection Marks](/netfilter_setup.md#connection-marks)); `conntrack` prints the mark in decimal:

    ```shell
    sudo conntrack -L | awk '{ for(i = 1; i <= NF; i++) if($i ~ /^mark=/) { m = substr($i, 6); print (m % 256 == 2 ? "drop" : (m % 256 == 1 ? "pass" : "undecided")), $0 } }'
    ```

    - verdict `1`: Passed flows
    - verdict `2`: Dropped flows
    - verdict `255`: Flows that the policies drop, passed because of the [Passive mode](#passive-mode)

### Debug Policy Matching

If a policy isn't working as expected:

1.  **Verify protocol detection**:

    Check the nEdge Lite log (`-v`) to see which protocol was detected, and its category in `nedgelite -H`.

2.  **Check pool membership**:

    Ensure the source or destination IP (or MAC) is in the expected pool, and remember that MAC pools are checked first.

3.  **Verify marker precedence**:

    See [Evaluation Order](#evaluation-order): protocol markers override category markers, while country, flow risk and hostname `drop` markers always win. With inheritance, check the markers of the parent policies too.

4.  **Test with default marker**:

    Temporarily set `"default_marker": "drop"` and allow specific protocols.

## Best Practices

1.  **Start Permissive**: Begin with `"default_marker": "pass"` and selectively block, or try the policies in [Passive mode](#passive-mode) first
2.  **Test Incrementally**: Add rules one at a time and verify behavior
3.  **Use Categories**: Categories are easier to maintain than individual protocols, but check with `nedgelite -H` which protocols they contain
4.  **Use Inheritance**: Put common rules in the default policy and inherit them with `"root": 0`
5.  **Document Policies**: Use descriptive names and `#` comment lines
6.  **Monitor Impact**: Use ntopng to monitor dropped flows and adjust policies
7.  **Avoid Over-Blocking**: Be careful with country/continent blocks—may break CDNs
8.  **Regular Updates**: Keep nDPI updated for latest protocol detection

## Limitations

- **Protocol Detection Delay**: nDPI may require a few packets to detect protocols. Initial packets may pass before detection completes.
- **Encrypted Traffic**: Some protocols cannot be detected in encrypted traffic.
- **Verdict per Connection**: Policy changes reach existing connections by deleting them (`--reeval flush`) or, best effort, by recomputing their verdict (`--reeval precise`), see [Existing Connections](#existing-connections).
- **DNS Lookups**: Protocol and category markers do not apply to DNS queries; hostname markers do.
- **DHCP, Broadcast, Multicast**: Never filtered, see [Traffic That Always Passes](#traffic-that-always-passes).
- **CDN Impact**: Blocking countries/ASNs may break CDN-hosted content.
- **Dynamic IPs**: GeoIP data may be outdated for dynamic IP ranges.

## Next Steps

- Set up [ntopng Integration](/ntopng_integration.md) for dynamic policy management
- Limit users' bandwidth with [Per-User Shaping](/shaping.md) and route them with [Multi-WAN Routing](/multiwan.md)
- Change policies and group members from other systems with the [REST API](/rest_api.md)
- Match detected applications in your own firewall rules with [Connection Labels](/labels.md)
- Review [Troubleshooting](/troubleshooting.md) if policies aren't working as expected
