# Building Winvela

Run commands from the directory containing `Cargo.toml`. Use a native arm64 shell on an Apple silicon Mac to build a runnable app. The deployment target is macOS 14. Building uses a newer SDK for the native controls on recent macOS versions.

## Toolchain

For release builds, use Apple Command Line Tools or Xcode with the macOS 27 SDK and Swift 6.4. The macOS 26 SDK also works for testing. Builds using that SDK omit the interactive glass effect introduced in macOS 27. You also need Python 3.9 or later with `venv`, internet access, and several GiB of free disk space. Check the selected developer tools before starting.

```sh
uname -m
xcrun --sdk macosx --show-sdk-version
xcrun swiftc --version
python3 --version
```

The build installs its own tools into `.build/`. It uses Rust 1.100.1, CMake 3.31.6, Ninja 1.13.2, FreeRDP and WinPR 3.35.0, and OpenSSL 3.5.10. The [bootstrap scripts](../scripts/native/tools.sh) and [dependency downloads](../scripts/native/deps.sh) check SHA-256 digests. Python wheel hashes are in [requirements.txt](../scripts/native/requirements.txt). Cargo uses [Cargo.lock](../Cargo.lock) with `--locked`. The SSH and SFTP clients use the locked ssh2 crate with the bundled libssh2 sources and the same static OpenSSL build as RDP. The build verifies the SwiftTerm 1.99.6 source archive by SHA-256 and links it statically. No Homebrew packages or global Rust installation are required.

[The VPN build](../scripts/vpn.sh) downloads the pinned Go 1.26.12 archive into the build directory and verifies its SHA-256 digest. The Rust build links the tunnel as a static archive. The module versions and checksums are in [go.mod](../vpn/go.mod) and [go.sum](../vpn/go.sum). The [FreeRDP integration](../scripts/native/vpn.py) passes the dedicated datagram socket to RDPEUDP.

The standard checks include tunnel tests and the [VPN loopback suite](../scripts/test-vpn.sh). To exercise SSH, SFTP and VNC over SSH through AmneziaWG with the optional SSH fixture installed, run `bash scripts/test-ssh.sh bash scripts/test-vpn.sh --ssh`. These tests use generated keys and disposable profiles. The Rust test target substitutes an in-memory vault for VPN items.

For OpenVPN interoperability on an Apple silicon Mac, run `bash scripts/test-openvpn.sh` after the standard build check. Add `--ssh` if the SSH fixture dependencies are installed. This optional test downloads the SHA-256-pinned [OpenVPN 2.6.24 source archive](https://build.openvpn.net/downloads/releases/openvpn-2.6.24.tar.gz) into the build directory. It builds the unmodified server using the existing OpenSSL libraries. The server binds only to loopback and opens an inherited socket pair at `/dev/fd/3` instead of creating a system tunnel. The tests generate disposable certificates, verify server identity and login rejection, check simultaneous use and exercise both TCP and UDP transports. The server is never included in the app. The app statically links the unmodified [go-openvpn module](https://github.com/n0madic/go-openvpn/tree/33374140ff87) under MPL-2.0.

## Verify a source checkout

```sh
bash build-macos.sh check
```

This checks repository contents, versions, documentation links and translations. It compiles the release client, native libraries and Winvela Access, verifies both arm64 executables and discards the temporary app bundle. It leaves the toolchain and build caches under `.build/`. It never invokes the local signing script.

The tests run a modified FreeRDP sample server on `127.0.0.1:33967` with a temporary certificate and a synthetic account. Leave this port free and run one test job at a time. The suite covers TCP with and without UDP, concurrent sessions, input, scale, resizing with and without Display Control, certificate decisions, and synthetic audio. Deliberate certificate rejection can produce TLS diagnostics during a successful test. Check the final exit status.

The Rust VNC tests use ephemeral loopback ports. They check RFB negotiation, authentication, framing, desktop size, keyboard and pointer input, cancellation and rejection of malformed replies. VNC uses macOS CommonCrypto for the standard challenge response.

The [GitHub Actions workflow](../.github/workflows/macos.yml) checks the source tree and shell syntax on Linux before running `bash build-macos.sh check` on a [GitHub-hosted Mac](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). It requires no signing secrets, saved profiles or remote Windows hosts. It does not publish a binary.

- Branches and pull requests start on `macos-15-intel` with Xcode 26.3. The check builds separate host and target libraries, cross-compiles the client and XPC service for arm64 and verifies both executables with `lipo`. The update, RDP and VNC tests run on Intel. Only `check` supports Intel.
- Tags and manual runs start on `xcode-27` for native Apple silicon testing with the release SDK. The second attempt switches between Intel and Apple silicon. Subsequent attempts use `macos-26-intel`. Check the toolchain step for the actual host architecture and SDK.

If GitHub reports that it could not assign a Mac before any step started, a [separate workflow](../.github/workflows/retry-macos.yml) can retry the latest push or manual run up to twice. It reads GitHub job metadata without checking out code. Compilation failures, test failures and user cancellations require investigation. For pull requests, use **Re-run failed jobs** in Actions to request another attempt.

## Build a runnable app

If you only want to use Winvela, download the [macOS disk image](https://github.com/NeverStock/Winvela/releases/latest). It includes the signed client and Winvela Access. You do not need to create a certificate to install it.

Run the signing path only on a checkout you trust. A local build uses your Mac's signing identity. It is intended for personal use and has no Apple Developer ID signature or notarization.

1. If you already have **Winvela Local Code Signing** in your login keychain, reuse it. Creating a second identity with that name will stop the build.
2. On a new developer Mac, use [Apple's Certificate Assistant](https://support.apple.com/guide/keychain-access/create-self-signed-certificates-kyca8916/mac) in Keychain Access. Choose **Create a Certificate**, set the name to **Winvela Local Code Signing**, identity type to **Self Signed Root** and certificate type to **Code Signing**. Save it in the **login** keychain. Keep the private key on your Mac. No system-wide trust change is needed.
3. Run the following commands. If prompted by macOS, confirm that you initiated the signing operation.

```sh
bash build-macos.sh
codesign --verify --deep --strict .build/dist/Winvela.app
open .build/dist/Winvela.app
```

The build leaves `/Applications/Winvela.app` in place. The signed build uses the same local settings and Keychain service as the installed application. Use a separate macOS account if you need to work with disposable data.

### Updating an existing installation

The in-app updater expects a stable GitHub release tagged `vMAJOR.MINOR.PATCH` with an uploaded `Winvela-MAJOR.MINOR.PATCH-macOS-arm64.dmg` and a GitHub-provided SHA-256 asset digest. The disk image must contain `Winvela.app` at its root. Sign both the client and its XPC service consistently. A change of signing identity requires a manual transition. The regular test suite checks version ordering and release metadata using offline fixtures.

Put the user-facing changes under `## New in MAJOR.MINOR.PATCH` or `## Fixed in MAJOR.MINOR.PATCH`. Place installation steps and the checksum under separate `## Install` and `## DMG SHA-256` headings so the update window can omit them. Keep the notes understandable without images or clickable links.

Use the same installation method for updates. A GitHub build and a build made with your own certificate have different signing identities. The local signing script will stop if it finds a copy in Applications signed with another certificate.

Keep the installed app in place during the build. The signing script checks the installed identity and reuses the signed XPC service when its source digest matches. This preserves the helper's identity across ordinary updates. If the identity differs, investigate before replacing the app. A new certificate with the same name has a different fingerprint.

A deliberate change to the XPC service requires review. After reviewing the change, use `WINVELA_REBUILD_ACCESS=1 bash build-macos.sh` to rebuild it. macOS may request permission to access saved items again. The `check` path always compiles the service from source.

## Additional local tests

| Command | What it adds |
| --- | --- |
| `bash build-macos.sh test` | A locally signed build followed by the loopback suite |
| `bash build-macos.sh preview` | A signed build, loopback suite and UI tests in a graphical Mac session |
| `WINVELA_LARGE_TEST=1 bash build-macos.sh preview` | An extra large-file transfer requiring over 4 GiB of additional disk space |
| `bash scripts/test-access.sh` | Optional Keychain integration tests after a signed build, using a disposable credential and explicitly testing rejected peers |

Preview mode uses sample computers, a separate profile directory and a private pasteboard. It checks simultaneous RDP and VNC windows, settings, localization and RDP clipboard transfers. It writes screenshots to `.build/test/`. Physical microphone quality and behavior on a specific Windows PC require separate testing.

### Local MCP checks

After a test build, run `bash scripts/swift.sh preview` and `bash scripts/test-assistance-peer.sh --mcp` in a graphical Mac session. The latter runs two stdio clients, disposable profiles, RDP, VNC and a synthetic Windows invitation. It checks approval, cancellation, process isolation, frame coordinates, permission expiry, clipboard isolation and control withdrawal. The preview build alone can simulate answers to test prompts. Stop other local MCP-enabled copies before running this suite.

With the optional SSH environment described below, run `bash scripts/test-ssh.sh bash scripts/test-assistance-peer.sh --mcp` to include terminal echo, SFTP navigation and the local chooser. The tests use ports 33967 and 33968. Run them separately from other loopback suites.

### Windows invitation tests

The standard check includes `bash scripts/test-assistance.sh`. This exercises encrypted files from the pinned FreeRDP source, the Swift inspector, and an isolated consent and key verification model. After preparing the sample server, the build runs `bash scripts/test-assistance-peer.sh` against 127.0.0.1 on port 33968. It tests the actual viewer, including key rejection and withdrawal of permission. The file `docs/remote-assistance.md` records test coverage and the remaining Windows checks. To run the invitation sheet and control checks in a graphical session after a test build, run `bash scripts/swift.sh preview` followed by `bash scripts/test-assistance-peer.sh --ui`. The preview uses a temporary profile directory and the local sample server.

### Optional SSH and SFTP tests

After `bash build-macos.sh check`, run these commands from the project root. The isolated test server uses AsyncSSH and bcrypt to generate temporary Ed25519, RSA and ECDSA keys, including an encrypted OpenSSH key. The app itself has no Python dependency.

```sh
python3 -m venv .build/tmp/ssh-test-env
.build/tmp/ssh-test-env/bin/python -m pip install asyncssh bcrypt
bash scripts/test-ssh.sh
```

The fixture starts an in-memory SSH host on a random IPv4 loopback port. It echoes terminal bytes and serves a temporary SFTP directory. It never starts a shell, changes system Remote Login settings or opens user credentials. Tests cover host identity, refusal before authentication, password and key login, incorrect passphrases, terminal input and resizing, file integrity, recursive transfers, cancellation, quarantine and overwrite protection. On Apple silicon, `bash scripts/test-ssh.sh bash scripts/ui-check.sh` also exercises SSH and SFTP in the preview windows. Run this separately from all other loopback tests.

On Apple silicon, run `bash scripts/test-ssh.sh --vnc` in a graphical session to test VNC through the SSH fixture. The preview verifies that a forwarded channel carries the desktop to Metal and returns keyboard input to the VNC server. It also checks that the session ends when the server closes the connection.

On Apple silicon, run `bash scripts/test-ssh.sh --timing` in a graphical session after building the app to measure typing latency. The preview sends 40 individual characters to the loopback server. The server waits 26 ms before echoing each character. Set `WINVELA_TEST_SSH_ECHO_MS=0` to remove this delay. The report separates the round trip to the fixture from the time to the next completed draw. Physical display latency is outside the measurement.

## Troubleshooting

- **No matching identity** — Use `check` for verification. For a runnable build, confirm that exactly one matching code signing certificate and its private key are present in the login keychain.
- **Build stops while downloading** — Check internet access and available disk space. Keep the checksum verification enabled. Retry from a new checkout if a download was interrupted.
- **Native dependency fails** — Inspect `.build/ssl.log`, `.build/rdp-config.log` and `.build/rdp-build.log`. Rebuild in a fresh directory after changing SDKs, native dependency versions or checkout paths.
- **No test server** — Check `.build/test/server.log` and make sure port 33967 is free. Keep logs local until you have removed machine-specific paths and identifiers.
