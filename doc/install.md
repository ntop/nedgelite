---
title: "Installation"
description: "Install the nEdge Lite package and its license, then choose a deployment mode."
outline: [2, 3]
---
# Installation

This section provides detailed instructions for installing nEdge Lite on your Linux system.

## Installation from Packages

Pre-built packages for many Linux distributions are available in the repository.

1.  Install the repository by following the instructions at <http://packages.ntop.org/>
2.  Install the **nedgelite** package, for example on Ubuntu/Debian:

    ```shell
    sudo apt-get install nedgelite
    ```

3.  Check the installation:

    ```shell
    nedgelite --version
    ```

The package installs the `nedgelite` program, the `nedgelite` and `nedgelite-gw-monitor` systemd services (not started), the setup, shaping and routing scripts in `/usr/share/nedgelite/scripts`, and a sample configuration in `/etc/nedgelite/nedgelite.conf.example`.

## License Installation

nEdge Lite requires a valid license file to operate.

1.  Get the system ID of the box, and request a license for it from ntop.org (<http://shop.ntop.org/>):

    ```shell
    nedgelite --show-system-id
    ```

2.  Copy the license file to `/etc/nedgelite.license` and check it:

    ```shell
    sudo cp nedgelite.license /etc/nedgelite.license
    nedgelite --check-license
    nedgelite --check-maintenance
    ```

See [License Management](/license.md) for details.

## Next Step: Choose a Mode

nEdge Lite is now installed but not running. Choose how it fits into your network and follow the guide of that mode: it covers the configuration file, starting the service and checking that traffic is inspected.

- [Bridge Mode](/bridge_mode.md): an inline, transparent box between the LAN and the router.
- [Router Mode](/router_mode.md): nEdge Lite on the router of the LAN, with one WAN.
- [Multi-WAN Routing](/multiwan.md): nEdge Lite on the router of the LAN, with several WANs.
- [Host Mode](/host_mode.md): protect the machine nEdge Lite runs on.

Not sure? See [Choosing a Mode](/modes.md). For a first test on any Linux box, follow the [Quick Start Guide](/quick_start.md).

## Uninstallation

Stop the services and remove the netfilter rules of nEdge Lite first (add `--bridge` in bridge mode to delete the bridge too):

```shell
sudo systemctl disable --now nedgelite nedgelite-gw-monitor
sudo /usr/share/nedgelite/scripts/remove_setup.sh
```

Then remove the package.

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
