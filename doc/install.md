---
title: "Installation"
description: "This section provides detailed instructions for installing nEdge Lite on your Linux system."
outline: [2, 3]
---
# Installation

This section provides detailed instructions for installing nEdge Lite on your Linux system.

## Installation from Packages

Pre-built packages for many Linux distributions are available in the repository.

1.  Install the repository by following instructions at <http://packages.ntop.org/>
2.  Install the **nedgelite** package.

## License Installation

nEdge Lite requires a valid license file to operate. The license file should be placed in one of these locations:

- `nedgelite.license` (current directory)
- `/etc/nedgelite.license` (system-wide)

### License Management Commands

```shell
# Verify installation
nedgelite --version

# Display system ID for license generation
nedgelite --show-system-id

# Check license validity
nedgelite --check-license

# Check maintenance status
nedgelite --check-maintenance
```

Contact ntop.org or visit <http://shop.ntop.org/> to obtain a commercial license.

## Post-Installation Steps

After installing nEdge Lite, perform these configuration steps:

1.  **Verify Installation**

    ```shell
    nedgelite --version
    nedgelite --help
    ```

2.  **Configure Netfilter**

    Set up iptables rules (see [Netfilter Setup](/netfilter_setup.md) for details):

    ```shell
    # For bridge mode
    sudo /usr/share/nedgelite/scripts/bridge_setup.sh lan0 wan0

    # For single interface mode
    sudo /usr/share/nedgelite/scripts/default_setup.sh eth0

    # For router mode (one LAN, one or more WANs)
    sudo /usr/share/nedgelite/scripts/bridge_setup_nft.sh lan0 wan0,wan1 --router
    ```

    With systemd, set `--lan`, `--wan` (and `--router`) in `/etc/nedgelite/nedgelite.conf` instead: the service runs the right script at every start.

3.  **Install License**

    Copy your license file:

    ```shell
    sudo cp nedgelite.license /etc/nedgelite.license
    nedgelite --check-license
    ```

4.  **Test Basic Operation**

    Run nEdge Lite with minimal configuration:

    ```shell
    sudo nedgelite -q 0 -v
    ```

    Press Ctrl+C to stop. You should see nEdge Lite start successfully. At the first start it creates the policy file `/etc/nedgelite/rules.conf` with a pass-all policy (see [Policy Rules](/policies.md)).

## Next Steps

- **Quick Start**: Follow the [Quick Start Guide](/quick_start.md) guide for your first deployment
- **Netfilter Setup**: Configure netfilter rules in [Netfilter Setup](/netfilter_setup.md)
- **ntopng Integration**: Set up ntopng integration in [ntopng Integration](/ntopng_integration.md)
- **Shaping, Multi-WAN, Web UI, REST API**: See [Per-User Shaping](/shaping.md), [Multi-WAN Routing](/multiwan.md), [Web UI](/web_ui.md) and [REST API](/rest_api.md)

## Uninstallation

**Ubuntu/Debian:**

```shell
sudo apt-get remove nedgelite
sudo apt-get purge nedgelite  # Also remove configuration files
```

**CentOS/Rocky:**

```shell
sudo yum remove nedgelite
```

### Remove Configuration

```shell
sudo rm -rf /etc/nedgelite
sudo rm -f /etc/nedgelite.license
```
