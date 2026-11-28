---
title: "License Management"
description: "nEdge Lite is commercial software that requires a valid license to operate. This section explains how to obtain, install, and manage your nEdge Lite license."
outline: [2, 3]
---
# License Management

nEdge Lite is commercial software that requires a valid license to operate. This section explains how to obtain, install, and manage your nEdge Lite license.

## License Overview

### Types of Licenses

nEdge Lite licenses are issued by ntop.org and come in different types:

1.  **Evaluation License**: Time-limited license for testing and evaluation
2.  **Commercial License**: Full license for production use
3.  **OEM License**: For integration into third-party products
4.  **Academic License**: For educational and research institutions

### License Features

Each license specifies:

- **Licensed System**: Hardware identifier (System ID)
- **Expiration Date**: License validity period
- **Maintenance Date**: Support and updates expiration
- **Features**: Enabled functionality (standard or advanced)

## Obtaining a License

### Step 1: Get System ID

Run nEdge Lite with the `--show-system-id` option:

```shell
nedgelite --show-system-id
```

**Important**: The System ID is derived from hardware identifiers and must match the system where nEdge Lite will run.

### Step 2: Request License

Contact ntop.org to purchase a license:

- **Website**: <https://www.ntop.org>
- **Email**: <sales@ntop.org>
- **Information Needed**:
  - System ID
  - License type (evaluation, commercial, etc.)
  - Company/organization details
  - Intended use case

### Step 3: Receive License File

ntop.org will provide a `nedgelite.license` file tied to your System ID.

## Installing a License

### License File Locations

nEdge Lite searches for the license file in the following locations (in order):

1.  `./nedgelite.license` (current directory)
2.  `/etc/nedgelite.license` (system-wide)

### Recommended Installation

Install the license system-wide:

```shell
# Copy license file
sudo cp nedgelite.license /etc/nedgelite.license

# Set appropriate permissions
sudo chmod 644 /etc/nedgelite.license
sudo chown root:root /etc/nedgelite.license
```

### Verifying Installation

Check that the license is valid:

```shell
nedgelite --check-license
```

Expected output:

```text
License is valid
Licensed to: Your Company Name
Expiration: 2026-12-31
Maintenance: 2026-12-31
```

If the license is invalid, you'll see an error message:

```text
Invalid license: License expired
Invalid license: System ID mismatch
Invalid license: License file not found
```

## License Validation

### Checking License Status

**Check License Validity**:

```shell
nedgelite --check-license
```

**Check Maintenance Status**:

```shell
nedgelite --check-maintenance
```

Output:

```text
Maintenance valid until: 2026-12-31
Updates and support available
```

**Display System ID**:

```shell
nedgelite --show-system-id
```

### Validation at Startup

When nEdge Lite starts, it automatically validates the license:

```shell
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234
```

If the license is invalid, nEdge Lite will not start:

```text
ERROR: Invalid license
ERROR: License expired on 2025-12-31
ERROR: Please contact ntop.org for license renewal
```

## License Expiration

### Grace Period

Some licenses may include a grace period after expiration, allowing nEdge Lite to continue running with warnings.

### Renewal

To renew an expired license:

1.  Contact ntop.org sales team
2.  Provide your current System ID
3.  Receive updated license file
4.  Replace `/etc/nedgelite.license` with the new file
5.  Restart nEdge Lite (if running)

```shell
sudo cp nedgelite-new.license /etc/nedgelite.license
sudo killall nedgelite
sudo nedgelite -q 0 -z tcp://127.0.0.1:1234
```

## Maintenance Expiration

### Maintenance Period

The maintenance period covers:

- Software updates and bug fixes
- nDPI protocol updates
- Technical support
- Security patches

### After Maintenance Expires

When maintenance expires:

- nEdge Lite continues to operate normally
- New updates and features are not available
- Technical support may be limited
- nDPI protocol database becomes outdated

**To restore maintenance**:

Contact ntop.org to renew your maintenance agreement.

## Troubleshooting License Issues

### License File Not Found

**Error**: `License file not found`

**Solutions**:

```shell
# Check if license file exists
ls -la nedgelite.license /etc/nedgelite.license

# If missing, copy license to correct location
sudo cp nedgelite.license /etc/nedgelite.license

# Verify permissions
sudo chmod 644 /etc/nedgelite.license
```

### Invalid License

**Error**: `Invalid license`

**Causes**:

1.  **Corrupted file**: Re-download or request a new license file
2.  **Wrong format**: Ensure binary format, not text
3.  **Tampered file**: License files are cryptographically signed

**Solution**: Re-download the original license file from ntop.org

### System ID Mismatch

**Error**: `System ID mismatch` or `License not valid for this system`

**Causes**:

1.  **License installed on wrong system**: License is tied to specific hardware
2.  **Hardware changed**: Motherboard, network cards, or other hardware changed
3.  **Virtual machine cloned**: VM cloning changes hardware identifiers

**Solutions**:

1.  **Verify System ID**:

    ```shell
    nedgelite --show-system-id
    ```

2.  **Contact ntop.org**: Request license transfer or update for new hardware

3.  **For VMs**: Use stable hardware identifiers or request VM-friendly license

### License Expired

**Error**: `License expired on YYYY-MM-DD`

**Solution**: Contact ntop.org to renew your license

```shell
# Check expiration date
nedgelite --check-license
```

### Maintenance Expired

**Error**: `Maintenance expired on YYYY-MM-DD`

**Impact**: nEdge Lite continues to run, but updates and support are unavailable

**Solution**: Renew maintenance with ntop.org

```shell
# Check maintenance status
nedgelite --check-maintenance
```

## License for Virtual Machines

### VM Considerations

Virtual machines present special challenges for hardware-based licensing:

- **VM Cloning**: Cloned VMs may have different hardware IDs
- **VM Migration**: Moving VMs between hosts can change hardware
- **Snapshots**: Restoring snapshots may affect licensing

### Best Practices for VMs

1.  **Use Static Hardware IDs**: Configure VM with stable MAC addresses and disk UUIDs
2.  **Request VM-Specific License**: Some licenses can be tied to software identifiers instead of hardware
3.  **Document VM Configuration**: Keep records of VM settings for license requests
4.  **Test Before Deployment**: Verify license works after VM cloning/migration

## License Backup

It's recommended to keep backup copies of your license:

```shell
# Backup license file
sudo cp /etc/nedgelite.license ~/nedgelite.license.backup

# Store in version control or secure location
# IMPORTANT: Do not share license files publicly
```

**Note**: License files are tied to specific systems and should be kept secure.

## Moving License to New Hardware

If you need to move nEdge Lite to new hardware:

### Step 1: Get New System ID

On the new system:

```shell
nedgelite --show-system-id
```

### Step 2: Contact ntop.org

Request a license transfer or new license:

- Provide old System ID
- Provide new System ID
- Explain reason for transfer (hardware upgrade, replacement, etc.)

### Step 3: Install New License

Once received:

```shell
sudo cp nedgelite-new.license /etc/nedgelite.license
nedgelite --check-license
```

## License Compliance

### Terms of Use

nEdge Lite licenses typically include:

- **Single System**: License is valid for one system only
- **No Redistribution**: License files cannot be shared or redistributed
- **No Modification**: License files must not be altered
- **Commercial Use**: Requires commercial license (evaluation licenses are for testing only)

### Compliance Verification

ntop.org may periodically verify license compliance. Ensure:

- License file is authentic and unmodified
- System ID matches licensed system
- License is not expired
- Usage complies with license terms

## Frequently Asked Questions

### Can I use one license on multiple systems?

No. Each license is tied to a specific System ID and can only be used on one system.

### What happens if my hardware fails?

Contact ntop.org to transfer your license to replacement hardware. Provide both old and new System IDs.

### Can I run nEdge Lite without a license for testing?

nEdge Lite requires a valid license. Contact ntop.org for an evaluation license for testing purposes.

### How long is the license valid?

License validity periods vary. Check with `nedgelite --check-license` or review your license agreement.

### What's the difference between license and maintenance expiration?

- **License Expiration**: nEdge Lite stops working
- **Maintenance Expiration**: nEdge Lite continues working, but no updates or support

### Do I need a new license for nEdge Lite updates?

No. Your license remains valid for all nEdge Lite versions during your maintenance period.

### Can I transfer my license to a virtual machine?

Yes, if the VM has a stable System ID. Contact ntop.org if you encounter issues.

## Support and Contact

For license-related questions or issues:

- **Sales**: <sales@ntop.org>
- **Support**: <support@ntop.org>
- **Website**: <https://www.ntop.org>
- **Phone**: Check website for regional contact numbers

When contacting support, please provide:

- System ID
- License file name
- Error messages
- Output of `nedgelite --check-license`

## Next Steps

- Complete the [Installation](/install.md) process
- Follow the [Quick Start Guide](/quick_start.md) guide
- Review [Configuration](/configuration.md) options
