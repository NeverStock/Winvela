<p align="center">
  <img src="mac/Assets/Winvela.png" width="108" alt="">
</p>

<h1 align="center">Winvela</h1>

<p align="center">
  A native RDP, VNC, SSH and SFTP client for Apple silicon Macs.<br>
  Manage desktops, terminals and file transfers in one app.
</p>

<p align="center">
  <a href="https://github.com/NeverStock/Winvela/releases/latest">Download for Mac</a> &nbsp; | &nbsp;
  <a href="docs/build.md">Build from source</a> &nbsp; | &nbsp;
  <a href="#user-guides">User guides in 16 languages</a>
</p>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/connections-dark.png">
  <img src="docs/images/connections.png" width="992" alt="Winvela with saved PCs grouped by folder and per-PC account and audio settings">
</picture>

## Highlights

- **VPN per connection (0.28.0).** Import an OpenVPN `.ovpn` or a WireGuard / AmneziaWG `.conf` file in **Settings → VPN profiles** and select it on a PC. RDP (TCP and UDP), VNC, SSH and SFTP use an in-process tunnel without changing macOS routes. [Setup and supported options](docs/vpn.md).
- **Direct RDP.** Use TCP with negotiated UDP when available, or choose TCP only per PC. Check the active transport, round-trip time and resolution in the session toolbar.
- **VNC over SSH or TCP.** Control the shared desktop through a saved SSH profile on the same computer. Direct VNC needs a trusted network or VPN.
- **SSH terminal.** Work in an interactive terminal with Unicode, color, scrollback and automatic resizing. Move a live shell between windows.
- **SFTP browser.** Select multiple files and folders and transfer them in either direction, including nested and empty folders. Track speed and time remaining, cancel a transfer or continue working in another session.
- **A desktop that fits.** Resize Windows with the Mac window or keep a fixed resolution. Adjust Windows DPI independently. Detach a running session and restore its window position next time.
- **Native controls.** Move the floating toolbar button out of your way. Use the keyboard menu to switch between Mac and Windows layouts in RDP. Choose from 16 interface languages.
- **RDP clipboard.** Copy text, images, files and folders in both directions. Track file transfer speed and time remaining.
- **RDP audio.** Sound and microphone input start off. Opt into live controls if you want to switch them during a session.
- **Windows Remote Assistance (experimental).** Inspect encrypted `.msrcIncident` invitations locally. Request a screen view, then ask separately for keyboard and mouse control. Press Esc to return to viewing. Winvela 0.25.2 was tested with the built-in Remote Assistance wizard on one Windows 11 PC. See [compatibility and testing](docs/remote-assistance.md).
- **Optional MCP connector (0.26.0).** Share selected profiles with an [MCP client](docs/mcp.md). Choose **Allow** or **Always Allow** separately for listing, connecting and control. A verified client can control one shared session at a time. Click **MCP** in the macOS menu bar to end agent control and stay connected.
- **Saved connections.** Group PCs in folders, import direct connections from Windows App or `.rdp` files, and optionally save passwords in macOS Keychain.
- **Updates.** Winvela checks for stable releases on GitHub daily. Read the changes in the update window and approve a download to install it when you quit. You can disable automatic checks in Settings.

## Get started

Winvela requires an **Apple silicon Mac running macOS 14 or later**. Winvela runs entirely on the Mac and connects to an existing RDP, VNC or SSH service. VNC requires Winvela 0.23.0 or later. SSH and SFTP require 0.24.0 or later. Use 0.24.1 or later for private key login and batch transfers. VNC over SSH requires 0.24.4 or later.

1. Download the **.dmg** from the [latest release](https://github.com/NeverStock/Winvela/releases/latest). Compare its SHA-256 checksum with the value on the release page.
2. Open the disk image, drag **Winvela** into **Applications** and eject the image.
3. Open Winvela from Applications. Press **⌘N** and choose a protocol. For **RDP**, enter the PC address and Windows account. Verify any certificate prompt with the PC administrator. For **VNC**, enter the server address, port (usually 5900) and a dedicated VNC password. For **SSH** or **SFTP**, enter the server address, port (usually 22), and user name. Enter your password or select **Authentication → Private key** and choose your key file. Enter the passphrase if your key is encrypted. Choose **Connect** and verify a new server’s fingerprint before accepting it.

**First launch.** The current build uses a self-signed certificate and has no Apple Developer ID signature or Apple notarization. macOS may block the first launch. Review [Apple's guidance on opening downloaded apps](https://support.apple.com/en-us/102445) before deciding whether to proceed.

## User guides

Each Winvela 0.28.4 guide covers VPN profiles, RDP, VNC, SSH, SFTP, Windows Remote Assistance, keyboard shortcuts and session settings. Follow **MCP + Codex** at the top of any guide for setup, permission prompts, two test requests and all 14 tools.

[Deutsch](docs/guides/de.md) | [English](docs/guide.md) | [Español](docs/guides/es.md) | [Français](docs/guides/fr.md) | [Italiano](docs/guides/it.md) | [Polski](docs/guides/pl.md) | [Português](docs/guides/pt.md) | [Türkçe](docs/guides/tr.md)

[Русский](docs/guides/ru.md) | [Українська](docs/guides/uk.md) | [Հայերեն](docs/guides/hy.md) | [हिन्दी](docs/guides/hi.md) | [简体中文](docs/guides/zh-Hans.md) | [繁體中文](docs/guides/zh-Hant.md) | [日本語](docs/guides/ja.md) | [한국어](docs/guides/ko.md)

## Build from source

Release builds use Apple developer tools with the macOS 27 SDK and Swift 6.4. You can also run the checks with the macOS 26 SDK. Both require Python 3.9 or later and internet access.

To compile the app and its Keychain service and test against local RDP and VNC servers, run the following from the project root. No signing identity or Windows PC is required.

```sh
bash build-macos.sh check
```

To run your own build, [set up a local code signing identity](docs/build.md) first. Then build and open the app.

```sh
bash build-macos.sh
open .build/dist/Winvela.app
```

## Compatibility

**RDP** supports direct desktop connections with TLS and password-based Network Level Authentication. Features such as UDP, live resizing and clipboard redirection depend on the server and network. RD Gateway, Azure Virtual Desktop, RemoteApp, interactive Entra ID, smart cards, printer and drive redirection are outside the current scope.

**VNC** supports RFB 3.3, 3.7 and 3.8 with classic VNC Authentication. Use a dedicated password of 1–8 printable ASCII characters. To tunnel VNC, verify and remember the SSH host key, then select a saved SSH profile for the same computer under **SSH tunnel**. Configure the server to accept only local VNC connections. The client accepts Raw, CopyRect and Hextile updates and resizes the image locally when you resize a window. The server sets the desktop resolution. Audio, shared clipboard, encrypted VNC extensions and anonymous login are unavailable. Use **Edit → Paste as Keystrokes** to type plain text explicitly.

**SSH and SFTP** support password and private key authentication. Winvela checks the server’s SHA-256 host key fingerprint before authentication. SSH and SFTP share trusted server keys for the same host and port. Each profile has its own login method. When you save a profile with a private key, Winvela remembers the file path and asks you to enter any passphrase again next time. SSH agent forwarding and jump hosts are unavailable.

**SFTP transfers** preserve the folder hierarchy and include hidden files. Use **⌘** or **Shift** to select multiple items. Choose a destination without conflicting names. Winvela checks for existing items before copying and rejects symbolic links and special files. Canceling a batch keeps any top-level files and folders that have already finished transferring.

## Development

The [Swift interface](mac/App.swift) uses AppKit, SwiftUI and Metal. The [Rust core](src/lib.rs) manages profiles and sessions, including a built-in RFB client for VNC. An embedded SwiftTerm terminal and a native AppKit file browser use libssh2 via the Rust core. A [native bridge](native/bridge.c) connects it to FreeRDP and WinPR, with VideoToolbox for H.264. [Winvela Access](native/keychain/Access.m) is a separate XPC service for saved credentials.

See [build and test instructions](docs/build.md), [contributing](CONTRIBUTING.md) and [security reporting](SECURITY.md).

## License

Winvela is licensed under [Apache 2.0](LICENSE). The build collects third-party notices in `Winvela.app/Contents/Resources/Notices.txt`.
