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

## Policy File Format

A policy file is a sequence of JSON objects. Each object can be written on a single line (newline-delimited JSON, the format used by ntopng) or span several lines. Lines starting with `#` are comments, and empty lines are ignored.

Each line contains a pool definition, a policy definition, or the GeoIP configuration (see [GeoIP Databases](#geoip-databases)).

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

A policy file can define up to 16 pools and 16 policies.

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
- `ip`: Array of IP addresses or ranges in CIDR notation (IPv4 or IPv6). An address without a prefix length matches that single host.
- `mac`: Array of MAC addresses (format: "AA:BB:CC:DD:EE:FF")
- `policy.id`: ID of the policy to apply to this pool. A pool whose policy is not defined is ignored.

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
    "default_marker": "<marker>"
  }
}
```

**Fields**:

- `id`: Unique policy identifier (integer). Policy `0` is the default policy, applied to traffic that matches no pool.
- `root`: Optional parent policy ID (see [Policy Inheritance](#policy-inheritance)). Omit it for a policy without a parent.
- `name`: Descriptive policy name (string)
- `markers`: Object containing filtering rules (required, can be empty: `{}`). Every key inside it is optional.
- `flow_risk`: Optional rule on nDPI flow risks (see [Flow Risks](#flow-risks))
- `default_marker`: Action for traffic that matches no marker (required).

**Marker Values**:

- `"pass"`: Allow traffic (CONNMARK = 1)
- `"drop"`: Block traffic (CONNMARK = 2)

Protocol, category and continent names are case-insensitive.

### Policy Inheritance

A policy with `root` inherits the markers of its parent policy:

- Inheritance works **per marker**: the child gets every protocol, category, hostname, country, continent and ASN marker of the parent, and its own markers override the parent's ones for the same name. For example, a parent with `"BitTorrent": "drop"` and a child with `"BitTorrent": "pass"` results in BitTorrent passed for the child, while all other parent markers still apply.
- `flow_risk` is inherited as a whole, only when the child does not define its own.
- `default_marker` is **not** inherited: each policy uses its own.
- Parents can have parents: markers are inherited along the whole chain, and the nearest definition wins.

A policy whose `root` is not defined, or that is part of a loop (for example, two policies that are each other's parent), is ignored, and so are the pools using it. nEdge Lite logs a warning such as:

```text
Skipping policy [id: 1][name: "Kids"]: unable to find root policy [id: 0]
```

A common setup uses the default policy `0` for the rules that apply to everybody, and makes every other policy a child of it with `"root": 0`. See [Inheritance Example](#inheritance-example).

### Evaluation Order

For each connection, the markers of the selected policy are checked in this order:

1.  Countries, continents and ASN: a `drop` match blocks the connection
2.  Flow risks: a `drop` match blocks the connection
3.  Hostnames: a `drop` match blocks the connection
4.  Protocols: the application protocol is checked first, then its master protocol (for example `YouTube`, then `TLS` for a `TLS.YouTube` connection). A match decides the verdict, whether `pass` or `drop`.
5.  Categories: a `drop` match blocks the connection
6.  Otherwise, the connection is passed if any of the checks above matched a `pass` marker, or else it gets the `default_marker`.

As a consequence, a protocol marker overrides a category marker (for example, `"categories": {"SocialNetwork": "drop"}` with `"protocols": {"Facebook": "pass"}` passes Facebook, while the other social networks are dropped). Protocol markers cannot override a `drop` from countries, flow risks or hostnames.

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
- `Asia`
- `Europe`
- `NorthAmerica`
- `SouthAmerica`

Oceania and Antarctica are not supported: use `countries` for them.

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

Country, continent and ASN markers need MaxMind-format (`.mmdb`) GeoIP databases, for example the free [DB-IP Lite](https://db-ip.com/db/lite.php) or MaxMind GeoLite2 databases. Declare them with a `geoip` line in the policy file:

```json
{
  "geoip": {
    "city": "/usr/share/nedgelite/dbip-country-lite.mmdb",
    "asn": "/usr/share/nedgelite/dbip-asn-lite.mmdb"
  }
}
```

- `city`: country/city database, used for countries and continents. A country database is enough.
- `asn`: ASN database, used for ASN markers.

Without the `geoip` line, country, continent and ASN markers never match. Check the nEdge Lite log at startup: `Succesfully loaded GeoIP` confirms that the databases are in use, while `nDPI compiled without GeoIP support` means that this build cannot use them.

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

Restricted access for guest users: block P2P, VPNs and remote access, and connections to some countries:

```json
{
  "geoip": {
    "city": "/usr/share/nedgelite/dbip-country-lite.mmdb",
    "asn": "/usr/share/nedgelite/dbip-asn-lite.mmdb"
  }
}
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

Block traffic to and from some countries for every host, using the default policy:

```json
{
  "geoip": {
    "city": "/usr/share/nedgelite/dbip-country-lite.mmdb",
    "asn": "/usr/share/nedgelite/dbip-asn-lite.mmdb"
  }
}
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

### Static Policies (File-Based)

Load policies from a file:

```shell
sudo nedgelite -q 0 -r /etc/nedgelite/policy.json
```

Reload policies without restarting:

```shell
sudo kill -HUP $(pidof nedgelite)
```

### Dynamic Policies (ntopng-Based)

Receive policies from ntopng:

```shell
sudo nedgelite -q 0 -p tcp://ntopng-server:5557
```

Policies are automatically updated when changed in ntopng's web interface.

### Existing Connections

The verdict is taken once per connection, when protocol detection completes, and is then enforced by the kernel. New or reloaded policies apply to **new connections** only: connections already passed or dropped keep their verdict. To apply the new policies to all connections, flush the connection tracking table (all connections are inspected again):

```shell
sudo conntrack -F
```

## Testing Policies

### Verify Policy Application

1.  **Start nEdge Lite with verbose logging**:

    ```shell
    sudo nedgelite -q 0 -r /etc/nedgelite/policy.json -v
    ```

    The log shows `Loaded rules from /etc/nedgelite/policy.json`. Any warning printed while loading (for example `Invalid parsing of line 3`, `Unknown protocol`, `Skipping policy` or `Skipping pool`) means that part of the file was ignored.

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

    ```shell
    sudo conntrack -L | grep -E "mark=[12]"
    ```

    - `mark=1`: Passed flows
    - `mark=2`: Dropped flows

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

1.  **Start Permissive**: Begin with `"default_marker": "pass"` and selectively block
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
- **Verdict per Connection**: Policy changes do not affect existing connections (see [Existing Connections](#existing-connections)).
- **DNS Lookups**: Protocol and category markers do not apply to DNS queries; hostname markers do.
- **CDN Impact**: Blocking countries/ASNs may break CDN-hosted content.
- **Dynamic IPs**: GeoIP data may be outdated for dynamic IP ranges.

## Next Steps

- Set up [ntopng Integration](/ntopng_integration.md) for dynamic policy management
- Learn about [Advanced Features](/advanced.md) features
- Review [Troubleshooting](/troubleshooting.md) if policies aren't working as expected
