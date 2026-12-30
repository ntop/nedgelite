---
title: "REST API"
description: "Read and replace the policy file, add users to groups at runtime (for example from a DHCP server), and query status and lookups over HTTPS."
outline: [2, 3]
---
# REST API

nEdge Lite has an optional REST API, served over HTTPS. Scripts authenticate with a bearer token; people log in with a user name and password (see [Users and Sessions](#users-and-sessions)). It can:

- read and replace the policy file, with validation;
- add and remove **group members at runtime**, for example from a DHCP server or a RADIUS accounting hook, without touching the file;
- report status, the policy that applies to an address, the system interfaces, the multi-WAN gateway states and the nDPI protocol, category and risk names.

The API calls pools **groups**: a group is a `pool` object of the policy file, and the group id is the pool id.

## Enabling the API

Create a token (one line of at least 16 characters) and enable the API in `/etc/nedgelite/nedgelite.conf`:

```shell
sudo sh -c 'openssl rand -hex 24 > /etc/nedgelite/rest.token'
sudo chmod 600 /etc/nedgelite/rest.token
```

```text
--http-port=127.0.0.1:3002
--http-token-file=/etc/nedgelite/rest.token
```

| Option | Meaning |
|--------|---------|
| `--http-port [<addr>:]<port>` | Enable the API. The address defaults to `127.0.0.1`: listen on a management address only, never on the WAN |
| `--http-token-file <path>` | File with the bearer token (first line) |
| `--http-token <token>` | The token itself. Visible in the process list: prefer `--http-token-file` |
| `--http-cert <path>` | PEM file with certificate and private key. Default `/etc/nedgelite/rest.pem`, a self-signed one is created when missing |

nEdge Lite exits if the token is shorter than 16 characters. Without a token, only logged-in users can use the API. At startup it logs `REST API listening on https://127.0.0.1:3002/api/v1/`.

Scripts send the token with every request (it has full rights):

```shell
TOKEN=$(sudo cat /etc/nedgelite/rest.token)
curl -sk -H "Authorization: Bearer $TOKEN" https://127.0.0.1:3002/api/v1/status
```

(`-k` accepts the self-signed certificate; use `--cacert` with your own certificate instead.) A request without valid credentials gets `401`.

The API is described by an **OpenAPI 3.1** document: download [openapi.json](/openapi.json), or get it from a running nEdge Lite (no credentials needed):

```shell
curl -sk https://127.0.0.1:3002/api/v1/openapi > openapi.json
```

Load it in Swagger UI, Redoc, Postman or Insomnia to browse and try the API, or generate a client library with OpenAPI Generator. The document served by nEdge Lite always matches its version.

The examples below use these two variables:

```shell
API=https://127.0.0.1:3002/api/v1
AUTH="Authorization: Bearer $(sudo cat /etc/nedgelite/rest.token)"
```

## Users and Sessions

Besides the token, nEdge Lite has users with a password, for the [Web UI](/web_ui.md) and for people using the API. Users are stored in `/etc/nedgelite/users` (`--http-users`), with scrypt password hashes, and are managed **only from the command line** on the nEdge Lite host:

```shell
sudo nedgelite --add-user alice                    # asks the password twice, role admin
sudo nedgelite --add-user bob --role readonly
sudo nedgelite --passwd alice                      # new password (add --role to change the role)
sudo nedgelite --del-user bob
sudo nedgelite --list-users
```

Add `--http-users <path>` if the file is not in the default place. The commands edit the file and exit; a running nEdge Lite picks up the changes within a second. Passwords need at least 8 characters. When stdin is not a terminal, the password is read from its first line (for provisioning scripts).

| Role | Rights |
|------|--------|
| `admin` | everything |
| `readonly` | every `GET`; any change gets `403` |

A user gets a session with [`POST /auth/login`](#post-auth-login), a cookie sent back with the following requests:

- Every change made with the session cookie (`POST`, `PUT`, `DELETE`, also login and logout) must carry the header `X-Requested-With: nedgelite`, otherwise it gets `403`. This protects against requests forged by other web sites; the token needs no such header.
- A session ends after 30 minutes without requests, after 12 hours in any case, at logout, when nEdge Lite restarts, and when the user is deleted or its password or role changes.
- A wrong password is answered after one second. After 5 failed logins in a row for a user, or from an address, logins from it are refused for 60 seconds (`429`, with `Retry-After`). Failed logins are logged with the user and the address.

## Conventions

- All endpoints are under `/api/v1/`. Bodies are JSON, except the policy file (`text/plain`).
- **Changes are applied asynchronously**: a write returns once validated, with the `generation` of the change, and is applied within about one second. Add `?wait=1` to wait (up to 10 seconds) until it is applied: the reply then includes `"applied": true` (or `false` on timeout). [`GET /status`](#get-status) shows the stored and applied generations.
- Errors return `{"error": "..."}`. Policy file errors return `{"errors": [{"line": N, "message": "..."}], "warnings": [...]}`.
- Request bodies are limited to 1 MB (16 MB for the policy file). `POST` and `PUT` need a `Content-Length` (`411` otherwise).

| Status | Meaning |
|--------|---------|
| `400` | invalid request or invalid policy file |
| `401` | no valid credentials |
| `403` | read-only user, or missing `X-Requested-With` header with a session cookie |
| `404` | unknown group, member or endpoint |
| `405` | wrong method for the endpoint |
| `409` | conflict with the policy file (for example a member that is in the file, or a file edited on disk and not loaded) |
| `412` | the policy file changed since it was read (`If-Match`) |
| `413` | request body too large |
| `429` | too many failed logins |
| `503` | nEdge Lite is shutting down, or did not answer within 30 seconds |

### Endpoints

| Method and path | Purpose |
|-----------------|---------|
| [`POST /auth/login`](#post-auth-login) | log in, get a session cookie |
| [`POST /auth/logout`](#post-auth-logout) | end the session |
| [`GET /auth/whoami`](#get-auth-whoami) | user and role of the credentials |
| [`GET /config`](#get-config) | read the policy file |
| [`PUT /config`](#put-config) | replace the policy file |
| [`POST /config/validate`](#post-config-validate) | validate a policy file |
| [`GET /config/objects`](#get-config-objects) | read the policy file as objects |
| [`PUT /config/objects`](#put-config-objects) | replace the policy file with a list of objects |
| [`POST /config/objects/validate`](#post-config-objects-validate) | validate a list of objects |
| [`GET /enforcement`](#get-enforcement) | Passive or Block mode |
| [`PUT /enforcement`](#put-enforcement) | switch between Passive and Block |
| [`GET /groups/{id}/members`](#get-groups-id-members) | members of a group |
| [`POST /groups/{id}/members`](#post-groups-id-members) | add runtime members to a group |
| [`PUT /groups/{id}/members`](#put-groups-id-members) | replace the runtime members of a group |
| [`DELETE /groups/{id}/members/{member}`](#delete-groups-id-members-member) | remove a runtime member of a group |
| [`DELETE /members/{member}`](#delete-members-member) | remove a runtime member from any group |
| [`GET /status`](#get-status) | generations, last change, errors |
| [`GET /stats`](#get-stats) | traffic, active connections, packets and verdicts of the queues |
| [`GET /lookup/{ip}`](#get-lookup-ip) | group, policy, routing and shaping of an address |
| [`GET /blacklists`](#get-blacklists) | blacklists: entries, downloads, connections dropped |
| [`POST /blacklists/{name}/refresh`](#post-blacklists-name-refresh) | download a blacklist now |
| [`GET /system/info`](#get-system-info) | version, mode, features |
| [`GET /system/interfaces`](#get-system-interfaces) | network interfaces |
| [`GET /routing/status`](#get-routing-status) | multi-WAN gateways and routing policies |
| [`GET /ndpi/protocols`](#get-ndpi-protocols) | protocol names |
| [`GET /ndpi/categories`](#get-ndpi-categories) | category names |
| [`GET /ndpi/risks`](#get-ndpi-risks) | flow risk ids and names |
| [`GET /openapi`](#get-openapi) | the OpenAPI document of the API |

## Authentication

### POST /auth/login {#post-auth-login}

Logs a user in. Body: `{"user": "<name>", "password": "<password>"}`. The reply sets the session cookie `nedgelite_session` (`HttpOnly`, `Secure`, `SameSite=Strict`) and returns the user, its role and the idle timeout in seconds. Needs the `X-Requested-With: nedgelite` header.

```shell
curl -sk -c cookies.txt -H 'X-Requested-With: nedgelite' \
  -d '{"user": "alice", "password": "secret-password"}' $API/auth/login
```

```json
{"user": "alice", "role": "admin", "idle_timeout": 1800}
```

A wrong user or password gets `401` (`{"error": "invalid user or password"}`) after one second; too many failures get `429` with `Retry-After`; when no user exists the reply is `403` with `"users_configured": false`. The following requests send the cookie:

```shell
curl -sk -b cookies.txt $API/status
curl -sk -b cookies.txt -H 'X-Requested-With: nedgelite' -X DELETE $API/members/10.0.2.7
```

### POST /auth/logout {#post-auth-logout}

Ends the session of the cookie and clears the cookie. Always returns `200`, also without a session.

```shell
curl -sk -b cookies.txt -c cookies.txt -H 'X-Requested-With: nedgelite' -X POST $API/auth/logout
```

```json
{}
```

### GET /auth/whoami {#get-auth-whoami}

The user and role of the credentials: the session cookie, or the token (user `(token)`, role `admin`).

```shell
curl -sk -b cookies.txt $API/auth/whoami
```

```json
{"user": "alice", "role": "admin", "idle_timeout": 1800}
```

Without valid credentials the reply is `401`, with `users_configured` telling whether any user exists (the web UI uses it to say that a user must be created first):

```json
{"error": "not logged in", "users_configured": true}
```

## Policy File

The policy file can be handled as text ([`/config`](#get-config)), byte for byte with its comments, or as a list of parsed JSON objects ([`/config/objects`](#get-config-objects)), which is simpler for programs. Both are validated with the same checks as at startup (see [Validation](/policies.md#validation)): if any check fails, nothing is written and the reply is `400` with the errors and their line numbers. Unknown protocol, category or country names are only warnings (the rule is ignored).

Every version of the file has an **ETag** (SHA-256 of the file). To avoid overwriting a change made meanwhile by someone else (ntopng, SIGHUP, another client), send the ETag you read back in `If-Match` when writing: if the file changed, the reply is `412` and nothing is written. Without `If-Match` the file is replaced anyway.

### GET /config {#get-config}

Returns the policy file as it is on disk (`text/plain`), with its ETag in the `ETag` header.

```shell
curl -sk -H "$AUTH" -D headers.txt $API/config > rules.conf
ETAG=$(sed -n 's/^ETag: //p' headers.txt | tr -d '\r')
head -3 rules.conf
```

```text
# Kids: social networks and games blocked
{"pool": {"id": 1, "name": "Kids", "ip": ["10.0.1.0/24"]}, "policy": {"id": 1}}
{"pool": {"id": 2, "name": "Staff", "ip": ["10.0.2.0/24"]}, "policy": {"id": 2}}
```

Runtime members are not part of the file and are not returned.

### PUT /config {#put-config}

Replaces the policy file with the body (the whole file, `text/plain`), validated first. The file is written to the `-r` path as sent, comments included, and applied. Optional: `If-Match: <etag>`, `?wait=1`.

```shell
curl -sk -H "$AUTH" -H "If-Match: $ETAG" -X PUT --data-binary @rules.conf "$API/config?wait=1"
```

```json
{"etag": "4f0c...", "generation": 7, "warnings": [], "applied": true}
```

The reply also carries the new ETag in the `ETag` header. An invalid file gets `400`:

```json
{"errors": [{"line": 1, "message": "pool 1: policy 7 is not defined"}],
 "warnings": [{"line": 2, "message": "policy 0: unknown protocols name 'Foo': rule ignored"}]}
```

and a file changed meanwhile gets `412`:

```json
{"errors": [{"line": null, "message": "the policy file changed (ETag mismatch): read it again"}], "warnings": []}
```

### POST /config/validate {#post-config-validate}

Validates a policy file (body as for [`PUT /config`](#put-config)) without writing or applying it.

```shell
curl -sk -H "$AUTH" --data-binary @rules.conf $API/config/validate
```

```json
{"valid": true, "warnings": [{"line": 12, "message": "policy 2: unknown categories name 'Gamez': rule ignored"}]}
```

An invalid file gets `400` with `errors` and `warnings`, as for `PUT /config`.

### GET /config/objects {#get-config-objects}

Returns the policy file as parsed JSON objects, each with the line where it starts and its kind (`pool`, `policy`, `routing`, `gateway`, `routing_policy`, `blacklist`, `blacklist_exceptions`, `unpackaged_exceptions`, `enforcement`, or `geoip`, `category_file`, `custom_protocols`, `blacklists` for the ignored [objects of earlier versions](/policies.md#files-moved-to-options)), plus the ETag, the generation and whether the file has comments.

```shell
curl -sk -H "$AUTH" $API/config/objects
```

```json
{"etag": "0afa8ba6...", "generation": 2, "comments": true,
 "objects": [
   {"line": 5, "kind": "pool", "object": {"pool": {"id": 1, "name": "Kids", "ip": ["10.0.1.0/24"]}, "policy": {"id": 1}}},
   {"line": 10, "kind": "policy", "object": {"policy": {"id": 0, "name": "Root", "default_marker": "pass",
     "markers": {"protocols": {"BitTorrent": "drop"}}}}},
   {"line": 13, "kind": "policy", "object": {"policy": {"id": 1, "root": 0, "name": "Kids", "default_marker": "pass",
     "markers": {"categories": {"SocialNetwork": "drop", "Game": "drop"}}}}}]}
```

### PUT /config/objects {#put-config-objects}

Replaces the policy file with a list of objects: body `{"objects": [ ... ]}`, the `object` values of [`GET /config/objects`](#get-config-objects) in the order they must appear. nEdge Lite writes one object per line, after a header comment line with the user and the date, then validates and applies it as [`PUT /config`](#put-config). The comments of the previous file are lost. Optional: `If-Match: <etag>`, `?wait=1`.

```shell
curl -sk -H "$AUTH" -H "If-Match: $ETAG" -X PUT "$API/config/objects?wait=1" -d '{"objects": [
  {"pool": {"id": 1, "name": "Kids", "ip": ["10.0.1.0/24"]}, "policy": {"id": 1}},
  {"policy": {"id": 0, "name": "Root", "default_marker": "pass", "markers": {}}},
  {"policy": {"id": 1, "root": 0, "name": "Kids", "default_marker": "pass",
              "markers": {"categories": {"SocialNetwork": "drop"}}}}]}'
```

```json
{"etag": "9b2e...", "generation": 8, "warnings": [], "applied": true}
```

Errors carry, besides the line, the index of the object in the list (`object`, from 0):

```json
{"errors": [{"line": 3, "object": 1, "message": "pool 1: invalid IP member 'bad'"}], "warnings": []}
```

### POST /config/objects/validate {#post-config-objects-validate}

Validates a list of objects (body as for [`PUT /config/objects`](#put-config-objects)) without writing or applying it.

```shell
curl -sk -H "$AUTH" $API/config/objects/validate -d '{"objects": [
  {"policy": {"id": 0}},
  {"pool": {"id": 1, "ip": ["bad"]}, "policy": {"id": 0}}]}'
```

```json
{"errors": [{"line": 2, "object": 0, "message": "policy 0: missing default_marker"},
            {"line": 3, "object": 1, "message": "pool 1: invalid IP member 'bad'"}], "warnings": []}
```

A valid list gets `{"valid": true, "warnings": [...]}`.

### GET /enforcement {#get-enforcement}

The [mode](/policies.md#passive-mode) in force: `block`, or `passive` when nothing is blocked.

```shell
curl -sk -H "$AUTH" $API/enforcement
```

```json
{"mode": "block"}
```

### PUT /enforcement {#put-enforcement}

Switches the mode. It is written to the policy file, whose other content and comments are kept, and applied to new and live connections. Nothing changes when the mode is already the requested one.

```shell
curl -sk -H "$AUTH" -X PUT "$API/enforcement?wait=1" -d '{"mode": "passive"}'
```

```json
{"mode": "passive", "etag": "0afa8ba6...", "generation": 3, "applied": true}
```

`409` if the policy file was edited on disk and not loaded yet: reload the service first.

## Group Members

Runtime members are added to a group of the policy file without changing the file: typically the address of a device that just got a DHCP lease, or of a user that just logged in.

- A member is an IPv4 or IPv6 address, a network in CIDR notation (not `/0`), or a MAC address.
- `ttl` (seconds, optional, up to one year) removes the member automatically when it expires, for example after the DHCP lease time, so a missed release does not leave it behind.
- An address is in one group at a time: adding a runtime member that is already a runtime member of another group **moves** it.
- A member that is in the **file** of another group cannot be added (`409`), and file members cannot be removed here (`409`): change them in the policy file. An address inside a network of another group's file member is allowed: the most specific member wins.
- In URLs, write the `/` of a network as `_` (`10.0.3.0_24`) or URL-encode it.

**Runtime members are not persistent**: they are kept in memory, never written to the policy file and not returned by [`GET /config`](#get-config). They are lost when nEdge Lite restarts. On a policy file change (SIGHUP, `PUT /config`, ntopng push) they are kept for the groups that still exist, and dropped (with a warning) for the groups that were removed.

A member change is applied like a policy file change: the rules are rebuilt (several changes within 200 ms are applied together), the per-user shaping is updated, and the live connections of the address are re-evaluated (see [Existing Connections](/policies.md#existing-connections)). The `--max-pools` limit counts groups, not members. All the write calls accept `?wait=1`.

### GET /groups/{id}/members {#get-groups-id-members}

The members of a group: those of the policy file, and the runtime ones with the time they were added and their expiry (Unix time, `null` without a TTL).

```shell
curl -sk -H "$AUTH" $API/groups/1/members
```

```json
{"group": 1, "file": ["10.0.1.0/24", "fd00:0:0:1::/64"],
 "runtime": [{"member": "192.168.1.13", "added": 1796294829, "expires": 1796309229}]}
```

An unknown group gets `404` (`{"error": "group not found"}`).

### POST /groups/{id}/members {#post-groups-id-members}

Adds runtime members to a group. Body: one member, `{"member": "<member>", "ttl": <seconds>}`, or several, `{"members": [ ... ]}` where each entry is a string or a `{"member", "ttl"}` object. The reply lists in `moved` the members that were runtime members of another group (`from`).

```shell
curl -sk -H "$AUTH" -d '{"member": "10.0.2.7", "ttl": 3600}' $API/groups/11/members
```

```json
{"moved": [{"member": "10.0.2.7", "from": 12}], "generation": 8}
```

Several at once:

```shell
curl -sk -H "$AUTH" $API/groups/11/members \
  -d '{"members": ["10.0.3.0/24", {"member": "aa:bb:cc:dd:ee:ff", "ttl": 600}]}'
```

```json
{"moved": [], "generation": 9}
```

Adding a runtime member again replaces it: `added` is reset and the new `ttl` applies (none if omitted). An invalid member gets `400`, a member of the policy file (of any group) `409`:

```json
{"error": "10.0.2.0/24 is a policy file member of group 2: change it with PUT /config"}
```

### PUT /groups/{id}/members {#put-groups-id-members}

Replaces all the runtime members of a group with the list in the body, `{"members": [ ... ]}` (entries as for [`POST`](#post-groups-id-members)). Useful to resynchronize after the controller that manages them restarts. `{"members": []}` clears them.

```shell
curl -sk -H "$AUTH" -X PUT $API/groups/11/members \
  -d '{"members": [{"member": "10.0.4.7", "ttl": 86400}, {"member": "10.0.4.8", "ttl": 86400}]}'
```

```json
{"generation": 10}
```

### DELETE /groups/{id}/members/{member} {#delete-groups-id-members-member}

Removes a runtime member of the group.

```shell
curl -sk -H "$AUTH" -X DELETE $API/groups/11/members/10.0.3.0_24
```

```json
{"generation": 11}
```

A member that is not a runtime member of the group gets `404`; a member of the policy file gets `409`.

### DELETE /members/{member} {#delete-members-member}

Removes a runtime member from whichever group has it: the caller does not need to know the group (for example on a DHCP release).

```shell
curl -sk -H "$AUTH" -X DELETE $API/members/10.0.2.7
```

```json
{"generation": 12}
```

A member that is not a runtime member of any group gets `404` (`{"error": "10.0.2.7 is not a member"}`).

### DHCP Integration Example

A `dnsmasq --dhcp-script` that puts every device with a lease in group 11:

```shell
#!/bin/sh
# /etc/nedgelite/dhcp-hook.sh <add|old|del> <mac> <ip> [hostname]
API=https://127.0.0.1:3002/api/v1
AUTH="Authorization: Bearer $(cat /etc/nedgelite/rest.token)"
case "$1" in
  add|old) curl -sk -H "$AUTH" -d "{\"member\": \"$3\", \"ttl\": ${DNSMASQ_TIME_REMAINING:-86400}}" $API/groups/11/members ;;
  del)     curl -sk -H "$AUTH" -X DELETE $API/members/$3 ;;
esac
```

## Status and Lookups

### GET /status {#get-status}

The state of the policy: file path and ETag, the generations stored (last accepted change) and applied (in force in the packet path), the last change, the errors of the last rejected change and of the last run of the routing and shaper scripts, the [mode](/policies.md#passive-mode) in force (`enforcement`), and the number of runtime members.

```shell
curl -sk -H "$AUTH" $API/status
```

```json
{"uptime": 12781, "policy_file": "/etc/nedgelite/rules.conf",
 "etag": "0afa8ba6a2ead0d7462320a83557c7decea67b3e02febbf353512ddc7a37f2d3",
 "generation": {"stored": 2, "applied": 2},
 "last_change": {"channel": "rest", "time": 1796294829},
 "errors": {"policy": null, "routing_hook": null, "shaper_hook": null},
 "enforcement": "block", "runtime_members": 1, "version": "1.0.261202"}
```

`last_change.channel` is `startup`, `sighup`, `zmq` (ntopng push) or `rest`.

### GET /stats {#get-stats}

Traffic and queue statistics, sampled every 5 seconds (`interval`). The [Web UI](/web_ui.md) Dashboard shows them.

```shell
curl -sk -H "$AUTH" $API/stats
```

```json
{"time": 1764864000, "interval": 5,
 "traffic": {"bps": 48211000, "pps": 5120, "bytes": 9123456789, "packets": 10234567,
             "active_connections": 1834, "updated": 1764863998},
 "queues": {"packets": 412345, "bytes": 98765432, "pps": 310, "passed": 20311, "dropped": 874,
            "would_drop": 0, "inspecting": 42, "kernel_dropped": 0, "user_dropped": 0},
 "per_queue": [{"id": 0, "packets": 412345, "bytes": 98765432, "pps": 310, "passed": 20311, "dropped": 874,
                "would_drop": 0, "inspecting": 42, "kernel_dropped": 0, "user_dropped": 0}],
 "history": [{"time": 1764863995, "bps": 48211000, "pps": 5120, "queue_pps": 310, "active_connections": 1834}]}
```

- `traffic`: **all the traffic crossing the box**, from the connection tracking table, including the connections that nEdge Lite already decided and that the kernel handles alone. `bps` and `pps` are averages between the last two reads of the table (every 5 seconds); `bytes` and `packets` are totals since nEdge Lite started; `active_connections` is the number of connections in the table. Connections that start and end between two reads are not counted. Needs connection tracking accounting, enabled by nEdge Lite at startup (unless `-s`).
- `queues` (and `per_queue`, one entry per queue): what **nEdge Lite itself** handled since it started: `packets` and `bytes` received from the queues (the first packets of each connection), `pps` over the last interval, connections decided (`passed`, `dropped`, and `would_drop`: passed because of the [Passive mode](/policies.md#passive-mode)), connections being inspected now (`inspecting`), and the packets the kernel dropped because a queue was full (`kernel_dropped`) or could not deliver (`user_dropped`). Growing `kernel_dropped` means more queues are needed (see [Performance Tuning](/performance.md#queue-length-and-drops)).
- `history`: the samples of the last 10 minutes, oldest first.

Rates are `null` until two samples are available, and `traffic.bps`/`pps` also when the table has not been read for a while.

### GET /lookup/{ip} {#get-lookup-ip}

What applies to an IP address: the group and the member that match (`member_source` is `file` or `runtime`), the policy and its parents (`root_chain`), the [routing id](/multiwan.md) and the [per-user shaping](/shaping.md) limits (`user` is `address`, or `/64 prefix` for IPv6: the user being shaped). `group_name`, `policy_name`, `root_chain_names` (same order as `root_chain`) and `routing_name` are their names, `null` when unnamed, when there is no group, or for the main table (`routing_id` 0). The lookup is by IP address only: MAC members are not considered.

```shell
curl -sk -H "$AUTH" $API/lookup/10.0.1.10
```

```json
{"ip": "10.0.1.10", "group": 1, "group_name": "Kids", "member": "10.0.1.0/24", "member_source": "file",
 "policy": 1, "policy_name": "Kids", "root_chain": [0], "root_chain_names": ["Default"],
 "routing_id": 0, "routing_name": null,
 "shaping": {"down_kbps": 5000, "up_kbps": 1000, "user": "address"},
 "blacklist": null, "blacklist_policy": "off", "unpackaged_policy": "off"}
```

`blacklist` is the [blacklist](/policies.md#blacklists) with the address, or `null` when it is in none, is an exception or is a local address. `blacklist_policy` tells whether the policy uses the blacklists (`drop` or `off`), `unpackaged_policy` whether it blocks the [local programs without a package](/policies.md#programs-without-a-package).

An address in no group gets the default policy 0:

```json
{"ip": "10.9.9.9", "group": null, "group_name": null, "policy": 0, "policy_name": "Default",
 "root_chain": [], "root_chain_names": [], "routing_id": 0, "routing_name": null, "shaping": null,
 "blacklist": null, "blacklist_policy": "off", "unpackaged_policy": "off"}
```

An invalid address gets `400`.

## Blacklists

### GET /blacklists {#get-blacklists}

The [blacklists](/policies.md#blacklists) of the running policy, disabled ones included.

```shell
curl -sk -H "$AUTH" $API/blacklists
```

```json
{"blacklists": [
  {"name": "Malware sites", "enabled": true, "format": "domain",
   "url": "https://lists.example.com/malware.txt", "path": null, "interval": 86400,
   "loaded": true, "entries": 48210, "skipped": 0, "invalid": 2, "truncated": false,
   "updating": false, "last_update": 1796294829, "next_update": 1796381229,
   "last_error": null, "last_error_time": null, "hits": 37}],
 "policies": [0, 1], "networks": 0, "hostnames": 48195, "exceptions": 2}
```

- `loaded`: the list is in force. `entries` is the number of its valid entries, `skipped` those not used (local addresses, networks too large), `invalid` the lines not understood; `truncated` means that the lists have too many entries and this one was loaded in part.
- `last_update`, `next_update`: last good download and next one, `updating` while it is in progress or about to start. For a local file, `last_update` is when it was read.
- `last_error`: why the last download failed. If `loaded` is still `true`, the previous copy is in use.
- `hits`: connections dropped because of the list since nEdge Lite started. A client that retries is counted each time. If a host is in several lists, only one of them is counted.
- `policies`: the policies that drop the connections with blacklisted hosts. If empty, the lists have no effect.
- `networks`, `hostnames`: entries in force, all lists together, without duplicates.

### POST /blacklists/{name}/refresh {#post-blacklists-name-refresh}

Download a list with a `url` now, without waiting for its interval. The name must be URL encoded.

```shell
curl -sk -H "$AUTH" -X POST -d '' $API/blacklists/Malware%20sites/refresh
```

```json
{"name": "Malware sites", "updating": true}
```

The reply is `202`: the download runs in the background, and `GET /blacklists` has its result. The new entries are in force shortly after `last_update` changes. An unknown list gets `404`, a disabled one or a local file `409`.

## System Information

### GET /system/info {#get-system-info}

Version, edition, kernel, host name, mode (`bridge`, `router` or `host`, detected from the netfilter hook of the queued packets; until a packet has been queued, from the configuration: `--router`, `--lan` and `--wan`, or `--wan` only; `null` without them), where the mode comes from (`mode_source`: `traffic` or `configuration`), LAN and WAN interfaces (`--lan`, `--wan`), number of queues and the features in use:

| Feature | Meaning |
|---------|---------|
| `shaping` | `--shaper-hook` configured |
| `routing_hook` | multi-WAN routing script available |
| `reeval` | re-evaluation mode (`flush`, `precise`, `off`) |
| `ntopng_flows` | flows exported to ntopng (`-z`) |
| `ntopng_policies` | policies pushed by ntopng (`-p`) |
| `geoip` | GeoIP databases loaded (`--geoip-city`): country, continent and ASN markers can match |
| `packages` | installed packages known (dpkg or rpm): [programs without a package](/policies.md#programs-without-a-package) can be blocked |
| `ui`, `users` | web UI installed, users configured |
| `balance_user` | multi-WAN load balancing per user supported (kernel 5.12 or later) |

```shell
curl -sk -H "$AUTH" $API/system/info
```

```json
{"version": "1.0.261202", "revision": "855", "edition": "Pro", "kernel": "6.8.0-151-generic",
 "hostname": "gw1", "mode": "bridge", "mode_source": "traffic", "lan": "lan0", "wan": "wan0", "queues": 1,
 "features": {"balance_user": true, "shaping": true, "routing_hook": false, "reeval": "flush",
              "ntopng_flows": false, "ntopng_policies": false, "geoip": true, "packages": true, "ui": true, "users": true}}
```

### GET /system/interfaces {#get-system-interfaces}

The network interfaces: index, name, type, state, MAC, MTU, addresses, bridge or bond master (`master_ifindex`), the next hop of the interface's default route in the main table (`default_gw`), the role (`lan` or `wan` from `--lan` / `--wan`), and the traffic: byte counters (`rx_bytes`, `tx_bytes`) and the bits per second of the last second (`rx_bps`, `tx_bps`, sampled every second, `null` for a second after nEdge Lite starts or an interface appears). It helps write the `gateway` objects of [Multi-WAN Routing](/multiwan.md).

```shell
curl -sk -H "$AUTH" $API/system/interfaces
```

```json
[{"ifindex": 2, "mtu": 1500, "mac": "52:54:00:12:34:56", "name": "eth0", "type": "ether",
  "oper_state": "up", "ipv4": ["192.168.1.1/24"], "ipv6": ["fe80::5054:ff:fe12:3456/64"],
  "default_gw": null, "dhcp": null, "role": "lan",
  "rx_bytes": 123456789, "tx_bytes": 918273645, "rx_bps": 1250000, "tx_bps": 24800000},
 {"ifindex": 3, "mtu": 1500, "mac": "52:54:00:12:34:57", "name": "eth1", "type": "ether",
  "oper_state": "up", "ipv4": ["203.0.113.2/30"], "ipv6": [],
  "default_gw": "203.0.113.1", "dhcp": null, "role": "wan",
  "rx_bytes": 918273645, "tx_bytes": 123456789, "rx_bps": 24800000, "tx_bps": 1250000}]
```

`dhcp` is always `null` for now (not known reliably).

### GET /routing/status {#get-routing-status}

The state of [Multi-WAN Routing](/multiwan.md): whether a routing configuration is applied, whether the gateway monitor (`nedgelite-gw-monitor.service`) runs, the gateways with their state (`up`, `down`, or `unmonitored` without the monitor) and since when, and the routing policies with their routing table and the gateways in use.

```shell
curl -sk -H "$AUTH" $API/routing/status
```

```json
{"configured": true, "monitor_running": true,
 "gateways": [{"name": "dsl", "dev": "eth1", "via": "203.0.113.1", "monitor": "1.1.1.1", "state": "up", "since": 1796290000},
              {"name": "lte", "dev": "eth2", "via": "198.51.100.1", "monitor": "8.8.8.8", "state": "down", "since": 1796294100}],
 "routing_policies": [{"id": 1, "table": 1001, "on_all_down": "blackhole", "gateways_in_use": ["dsl"]}]}
```

Without routing objects in the policy file:

```json
{"configured": false, "monitor_running": false, "gateways": [], "routing_policies": []}
```

## nDPI Names

The names accepted by the policy markers, from the nDPI library of nEdge Lite (including custom protocols).

### GET /ndpi/protocols {#get-ndpi-protocols}

Protocol ids, names and default categories, for the `protocols` markers.

```shell
curl -sk -H "$AUTH" $API/ndpi/protocols
```

```json
[{"id": 1, "name": "FTP_CONTROL", "category": "Download"},
 {"id": 5, "name": "DNS", "category": "Network"},
 {"id": 7, "name": "HTTP", "category": "Web"}, ...]
```

### GET /ndpi/categories {#get-ndpi-categories}

Category ids and names, for the `categories` markers.

```shell
curl -sk -H "$AUTH" $API/ndpi/categories
```

```json
[{"id": 0, "name": "Unspecified"}, {"id": 1, "name": "Media"}, {"id": 2, "name": "VPN"}, ...]
```

### GET /ndpi/risks {#get-ndpi-risks}

Flow risk ids and names, for the `flow_risk` bitmap of a policy (bit = risk id).

```shell
curl -sk -H "$AUTH" $API/ndpi/risks
```

```json
[{"id": 1, "name": "XSS Attack"}, {"id": 2, "name": "SQL Injection"}, {"id": 3, "name": "RCE Injection"}, ...]
```

## OpenAPI Document

### GET /openapi {#get-openapi}

The [OpenAPI 3.1](https://spec.openapis.org/oas/v3.1.0) document of this API, built into nEdge Lite (also as `/api/v1/openapi.json`). It needs no credentials: it describes the API, it gives no access to it.

```shell
curl -sk https://127.0.0.1:3002/api/v1/openapi | python3 -m json.tool | head -5
```

```json
{
  "openapi": "3.1.0",
  "info": {
    "title": "nEdge Lite REST API",
```

## Next Steps

- [Policy Rules](/policies.md): the policy file format
- [Web UI](/web_ui.md): the same operations from the browser
- [Per-User Shaping](/shaping.md) and [Multi-WAN Routing](/multiwan.md)
