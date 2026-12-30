---
title: "Web UI"
description: "Manage groups, users, policies, per-user shaping and multi-WAN routing of nEdge Lite from the browser."
outline: [2, 3]
---
# Web UI

nEdge Lite has a web UI to manage its configuration from the browser, without editing the policy file:

- **groups** and their members, including users added at runtime (for example a device that just connected);
- **policies**: applications, hostnames, countries, flow risks, per-user shaping and routing, with inheritance;
- **blacklists**: lists of malicious addresses and hostnames, downloaded or local, and their exceptions;
- **local programs**: in host mode, block the programs of the host that belong to no installed package;
- **multi-WAN routing**: gateways, routing policies and load balancing;
- the **policy file** itself, for the changes the forms do not cover.

It also shows the state of nEdge Lite: mode, last change and its errors, gateway states, and which group, policy, routing and shaping apply to an address.

The web UI manages the configuration only: traffic, flows and charts are in [ntopng](/ntopng_integration.md).

## Enabling the Web UI

The web UI is served by nEdge Lite on the [REST API](/rest_api.md) port. The packages install its files in `/usr/share/nedgelite/httpdocs`. In `/etc/nedgelite/nedgelite.conf`:

```text
--http-port=192.168.1.1:3002
```

Use the address of a management or LAN interface: never expose the web UI on the WAN. A self-signed certificate is created in `/etc/nedgelite/rest.pem` at the first start; replace it with your own (`--http-cert`) to avoid the browser warning.

Then create the first user on the nEdge Lite host:

```shell
sudo nedgelite --add-user admin
```

and open `https://192.168.1.1:3002/` in the browser.

| Option | Meaning |
|--------|---------|
| `--http-docroot <path>` | Directory of the web UI files. Default `/usr/share/nedgelite/httpdocs` |
| `--http-ui on\|off` | Serve the web UI (default `on`). With `off`, only the REST API is served |
| `--http-users <path>` | Users file. Default `/etc/nedgelite/users` |

## Users

Users log in with a name and a password. They are managed **only from the command line** on the nEdge Lite host, so that an account with access to the web UI cannot create other accounts:

```shell
sudo nedgelite --add-user alice                    # asks the password twice, role admin
sudo nedgelite --add-user bob --role readonly
sudo nedgelite --passwd alice                      # add --role to change the role
sudo nedgelite --del-user bob
sudo nedgelite --list-users
```

| Role | Can |
|------|-----|
| `admin` | change everything |
| `readonly` | see every page; the edit controls are disabled |

Changes to the users take effect at once, without restarting nEdge Lite: deleting a user, or changing its password or role, ends its sessions. A session also ends after 30 minutes without activity (the web UI stops refreshing while its tab is hidden), after 12 hours, and when nEdge Lite restarts. After 5 wrong passwords in a row, logins for that user or from that address are refused for one minute.

See [Users and Sessions](/rest_api.md#users-and-sessions) for the details.

## Pages

| Page | Content |
|------|---------|
| Dashboard | the **Passive / Block** switch (see [Passive and Block Mode](/policies.md#passive-mode)): applied at once, without the draft and keeping its unsaved changes; only administrators can use it; mode (from the configuration until the first connection is inspected), gateways up; traffic (bit/s, packets/s), active connections (see [`GET /stats`](/rest_api.md#get-stats)); the network interfaces of the box as ports, with their state (link and activity lights), LAN/WAN role and the bits per second received and sent in the last second, refreshed every second (see [`GET /system/interfaces`](/rest_api.md#get-system-interfaces)); packets inspected by nEdge Lite and the statistics of each queue; a configuration summary with the number of queues, groups, policies and runtime members; the multi-WAN gateways (state, since when), enabled features, last change (source, time), errors of the last change and of the shaper and routing scripts |
| Groups | the groups with their policy, members, shaping and routing; a group's members from the policy file, and its runtime members |
| Policies | the policies as a tree (children under their parent) and the policy editor |
| Blacklists | the [blacklists](/policies.md#blacklists) with their state, entries, last and next update and connections dropped, download on demand; the exceptions; the policies that use them |
| Local Programs | in host mode, the [programs without a package](/policies.md#programs-without-a-package) that are allowed, and the policies that block the others |
| Multi-WAN | load balancing and health check options, gateways with their live state, routing policies |
| Lookup | the group, policy, routing and per-user shaping of an IP address, the blacklist it is in, and whether local programs without a package are blocked |
| Policy File | the policy file as text: validate, apply, download, upload |
| System | version, edition, kernel, mode, interfaces with their addresses and default gateways |
| REST API | the [REST API](/rest_api.md) reference and tester, from the API's OpenAPI document: the endpoints by category, with search and method filters; for an endpoint, its parameters, request body (with an example), documented responses, **Send** (runs it with your session; read-only users: `GET` only; changes are applied at once, without the draft) and **Copy curl** (the same request with the bearer token, for scripts) |

The top bar shows a **Passive: nothing is blocked** badge on every page in Passive mode, whether the last saved change is applied (hidden while there are unsaved changes), the unsaved changes (see below), the theme switch (light, dark or as the system) and the user menu.

![The Dashboard of a router with two WANs](img/web_ui_dashboard.png "The Dashboard: traffic, active connections and the packets handled by each queue")

## Changing the Configuration

Every change to the policy file reloads the rules, runs the [shaping](/shaping.md) and [routing](/multiwan.md) scripts and re-evaluates the live connections, which by default are deleted and inspected again (see [Existing Connections](/policies.md#existing-connections)). The Groups, Policies, Blacklists, Local Programs and Multi-WAN pages therefore collect the changes in a **draft**, applied all together:

1. Make the changes on the pages. The top bar shows **N unsaved changes · Review**, and the changed objects are marked **Not applied**.
2. **Review** lists the changes, field by field, and checks them with nEdge Lite: errors are shown under the object they refer to.
3. **Apply** writes the new policy file and waits until it is in force. **Discard changes** drops the draft.

If the policy file is changed meanwhile by someone else (another browser, a script using the REST API, a reload, or ntopng when it pushes policies), the draft is not applied over it: reload the page and redo the changes. Without unsaved changes the pages reload by themselves.

The web UI writes the policy file one object per line: **comments are lost** (the review warns when the file has some). The Policy File page edits the text and keeps them.

When nEdge Lite receives policies from ntopng (`-p`), the Groups and Policies pages show a warning: each ntopng push replaces the groups and the policies, while per-user shaping, routing, the blacklists, the local program settings and the runtime members are kept.

## Runtime Members

The **Runtime members** section of a group adds and removes members at once, without changing the policy file: for example the address of a device that just got a DHCP lease, with an expiry. Runtime members are kept in memory only and are lost when nEdge Lite restarts. An address that is a runtime member of another group is moved, and the web UI says so. A [DHCP server or another system](/rest_api.md#dhcp-integration-example) can manage them through the REST API.

## Policies

The Policies page lists the policies as a tree, with their default action, number of rules, per-user shaping, routing policy and groups:

![The Policies page](img/web_ui_policies.png "Policies: Staff, Kids and Guests inherit from the Default policy")

Click a policy to open the policy editor. It has a tab for each part of a policy:

- **General**: name, parent policy, default action, use of the [blacklists](#blacklists), [local programs without a package](#local-programs).
- **Applications**: protocol and category rules. The names are suggested from nDPI.
- **Hostnames**, **Geography** (countries, continents, autonomous systems) and **Flow risks**.
- **Shaping**: inherit the parent's per-user limit, set one, or remove it.
- **Routing**: the routing policy of the users of the policy, or the parent's.

Rules inherited from the parent policies are shown greyed, with the policy they come from. **Override** adds a rule of the policy itself with the opposite action. See [Policy Rules](/policies.md) for how the rules are evaluated.

![The policy editor, Applications tab](img/web_ui_policy.png "The Applications tab of the Kids policy: its own protocol and category rules, and the rules inherited from the Default policy")

## Blacklists

1. In the Blacklists page, add a list: a URL that nEdge Lite downloads periodically, or a file on its host, and its [format](/policies.md#blacklists).
2. In the **General** tab of a policy, set **Blacklists** to **Drop blacklisted hosts**. Its child policies inherit it; to cover every host, set it in the Default policy, unless a policy has no parent or its own setting.
3. **Review** and **Apply**. The first download starts at once: the list is **In use** when it ends.

The page warns when there are lists but no policy uses them. **Update failed, previous copy in use** means that the last download did not succeed, with the reason below it: nEdge Lite tries again by itself, or at once with **Download now**. **Dropped** counts the connections dropped because of a list since nEdge Lite started.

A listed host is dropped even when a rule passes it. For a wrong entry of a list, add the address or the hostname to the **Exceptions**. The Lookup page tells whether an address is listed, and in which list.

## Local Programs

In host mode, a policy can block the programs of the host that [belong to no installed package](/policies.md#programs-without-a-package):

1. In the Local Programs page, add the **Allowed programs**: software installed by hand that must keep working, as a full path or as a directory followed by `/*`.
2. In the **General** tab of a policy, set **Local programs without a package** to **Block their traffic**. Set it in the Default policy to cover all the traffic of the host.
3. **Review** and **Apply**.

The page warns when the setting has no effect: nEdge Lite not in host mode, or no supported package database.

## Troubleshooting

- **The browser shows `{"error":"web UI not installed"}`**: the files are not in `/usr/share/nedgelite/httpdocs` (or in `--http-docroot`). nEdge Lite logs `Web UI not installed (...)` at startup.
- **The login page says there are no users**: create one with `nedgelite --add-user` on the host, then reload the page.
- **"Too many failed logins"**: wait one minute. Failed logins are logged with the user and the address.
- **"The policy file was changed elsewhere"**: reload, then redo the unsaved changes.

## Next Steps

- [REST API](/rest_api.md): the same operations from scripts
- [Per-User Shaping](/shaping.md) and [Multi-WAN Routing](/multiwan.md)
