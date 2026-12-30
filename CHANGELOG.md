# Changelog

## 0.4.2 - Side-by-side web-free IPP test build

- Uses a dedicated application directory, support directory, launchd label and local IPP port 8632 so the verified 0.3.8 installation on port 8631 remains untouched.
- Retains the web-free IPP Everywhere setup and configurable RAW TCP / direct USB modes from 0.4.1 (superseded by side-by-side 0.4.2).
- Requires physical CM428 and USB validation before merge or replacement of the stable installation.


## 0.4.1 (superseded by side-by-side 0.4.2) - Web-free local IPP configuration (development)

- Disabled PAPPL's embedded web interface and removed the custom `/addprinter` page.
- Added local-only IPP Everywhere endpoint for direct setup through macOS System Settings.
- Added a configurable RAW TCP/AppSocket target file and helper command to change host/port without reinstalling.
- Added direct USB device discovery as a fallback when network configuration is removed.
- Added CI smoke checks for IPP printer attributes and confirmed the web setup route is not served.
- Preserved the existing 0.3.8/legacy CUPS installation and queues for rollback.
- This development build still requires real-world printing verification on the user's Mac.

## 0.4.0 - Configurable network and USB transports (superseded)

- Added configurable network RAW TCP and local USB device support to the PAPPL Printer Application.
- Added ARM64 PAPPL 1.4.10 build and package workflow.
- Kept the local web setup interface for printer selection.
- Fixed the post-setup browser redirect to return to the status page.
- This build is superseded by the web-free 0.4.1 (superseded by side-by-side 0.4.2) setup design.

## 0.3.8 - Hardware-validated Printer Application

- ARM64 PAPPL Printer Application physically tested on an Apple Silicon Mac with HP LaserJet 1020 Plus via UGREEN CM428.
- Retained as the known-working fallback until 0.4.1 (superseded by side-by-side 0.4.2) passes hardware validation.
