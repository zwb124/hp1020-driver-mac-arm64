# Changelog

## 0.4.2 - Side-by-side web-free IPP test build

- Uses a dedicated application directory, support directory, launchd label and local IPP port 8632 so the verified 0.3.8 installation on port 8631 remains untouched.
- Retains the web-free IPP Everywhere setup and configurable RAW TCP / direct USB modes introduced in 0.4.1.
- Requires physical CM428 and USB validation before merge or replacement of the stable installation.

## 0.4.1 - Web-free local IPP configuration (superseded)

- Disabled PAPPL's embedded web interface and removed the custom `/addprinter` page.
- Added a local-only IPP Everywhere endpoint for setup through macOS System Settings.
- Added a configurable RAW TCP/AppSocket target file and helper command.
- Added direct USB device discovery as a fallback when network configuration is removed.
- Added CI smoke checks for IPP printer attributes and confirmed the web setup route is not served.
- This development build used the same install location as 0.3.8 and was superseded by the side-by-side 0.4.2 packaging.

## 0.4.0 - Configurable network and USB transports (superseded)

- Added configurable network RAW TCP and local USB device support to the PAPPL Printer Application.
- Added ARM64 PAPPL 1.4.10 build and package workflow.
- Kept the local web setup interface for printer selection.
- Fixed the post-setup browser redirect to return to the status page.
- This build is superseded by the web-free 0.4.1 setup design.

## 0.3.8 - Hardware-validated Printer Application

- ARM64 PAPPL Printer Application physically tested on an Apple Silicon Mac with HP LaserJet 1020 Plus via UGREEN CM428.
- Retained as the known-working fallback until a later version passes hardware validation.
