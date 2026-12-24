<p align="center">
  <img src="mac/Assets/Winvela.png" width="108" alt="">
</p>

<h1 align="center">Winvela</h1>

<p align="center">
  A native Remote Desktop client for Apple silicon Macs.<br>
  Connect directly to Windows, keep several desktops open and move them between windows.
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

- **Direct RDP.** Use TCP with negotiated UDP when available, or choose TCP only per PC. Check the active transport, round-trip time and resolution in the session toolbar.
- **A desktop that fits.** Resize Windows with the Mac window or keep a fixed resolution. Adjust Windows DPI independently. Detach a running session and restore its window position next time.
- **Native controls.** Move the floating toolbar button out of your way. Switch between text input and physical keys. Choose from 16 interface languages.
- **Shared clipboard.** Copy text, images, files and folders in both directions. Track file transfer speed and time remaining.
- **Per-PC audio.** Sound and microphone input start off. Opt into live controls if you want to switch them during a session.
- **Saved connections.** Group PCs in folders, import direct connections from Windows App or `.rdp` files, and optionally save passwords in macOS Keychain.
- **Updates.** Winvela checks for stable releases on GitHub daily. Read the changes in the update window and approve a download to install it when you quit. You can disable automatic checks in Settings.

## Get started

Winvela requires an **Apple silicon Mac running macOS 14 or later**.

1. Download the **.dmg** from the [latest release](https://github.com/NeverStock/Winvela/releases/latest). Compare its SHA-256 checksum with the value on the release page.
2. Open the disk image, drag **Winvela** into **Applications** and eject the image.
3. Open Winvela from Applications. Press **⌘N**, enter the PC address and Windows account, then choose **Connect**. Verify any certificate prompt with the PC administrator.

**First launch.** The current build uses a self-signed certificate and has no Apple Developer ID signature or Apple notarization. macOS may block the first launch. Review [Apple's guidance on opening downloaded apps](https://support.apple.com/en-us/102445) before deciding whether to proceed.

## User guides

Choose your interface language for instructions on connections, keyboard shortcuts, display settings, clipboard transfers, audio, updates and local data.

[Deutsch](docs/guides/de.md) | [English](docs/guide.md) | [Español](docs/guides/es.md) | [Français](docs/guides/fr.md) | [Italiano](docs/guides/it.md) | [Polski](docs/guides/pl.md) | [Português](docs/guides/pt.md) | [Türkçe](docs/guides/tr.md)

[Русский](docs/guides/ru.md) | [Українська](docs/guides/uk.md) | [Հայերեն](docs/guides/hy.md) | [हिन्दी](docs/guides/hi.md) | [简体中文](docs/guides/zh-Hans.md) | [繁體中文](docs/guides/zh-Hant.md) | [日本語](docs/guides/ja.md) | [한국어](docs/guides/ko.md)

## Build from source

Release builds use Apple developer tools with the macOS 27 SDK and Swift 6.4. You can also run the checks with the macOS 26 SDK. Both require Python 3.9 or later and internet access.

To compile the app and its Keychain service and test against a local RDP server, run the following from the project root. No signing identity or Windows PC is required.

```sh
bash build-macos.sh check
```

To run your own build, [set up a local code signing identity](docs/build.md) first. Then build and open the app.

```sh
bash build-macos.sh
open .build/dist/Winvela.app
```

## Compatibility

Winvela supports direct desktop connections with TLS and password-based Network Level Authentication. Features such as UDP, live resizing and clipboard redirection depend on the server and network. RD Gateway, Azure Virtual Desktop, RemoteApp, interactive Entra ID, smart cards, printer and drive redirection are outside the current scope.

## Development

The [Swift interface](mac/App.swift) uses AppKit, SwiftUI and Metal. The [Rust core](src/lib.rs) manages profiles and sessions. A [native bridge](native/bridge.c) connects it to FreeRDP and WinPR, with VideoToolbox for H.264. [Winvela Access](native/keychain/Access.m) is a separate XPC service for saved credentials.

See [build and test instructions](docs/build.md), [contributing](CONTRIBUTING.md) and [security reporting](SECURITY.md).

## License

Winvela is licensed under [Apache 2.0](LICENSE). The build collects third-party notices in `Winvela.app/Contents/Resources/Notices.txt`.
