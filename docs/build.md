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

The build installs its own tools into `.build/`. It uses Rust 1.100.1, CMake 3.31.6, Ninja 1.13.2, FreeRDP and WinPR 3.35.0, and OpenSSL 3.5.10. The [bootstrap scripts](../scripts/native/tools.sh) and [dependency downloads](../scripts/native/deps.sh) check SHA-256 digests. Python wheel hashes are in [requirements.txt](../scripts/native/requirements.txt). Cargo uses [Cargo.lock](../Cargo.lock) with `--locked`. No Homebrew packages or global Rust installation are required.

## Verify a source checkout

```sh
bash build-macos.sh check
```

This checks repository contents, versions, documentation links and translations. It compiles the release client, native libraries and Winvela Access, verifies both arm64 executables and discards the temporary app bundle. It leaves the toolchain and build caches under `.build/`. It never invokes the local signing script.

The tests run a modified FreeRDP sample server on `127.0.0.1:33967` with a temporary certificate and a synthetic account. Leave this port free and run one test job at a time. The suite covers TCP with and without UDP, concurrent sessions, input, scale, resizing with and without Display Control, certificate decisions, and synthetic audio. Deliberate certificate rejection can produce TLS diagnostics during a successful test. Check the final exit status.

The [GitHub Actions workflow](../.github/workflows/macos.yml) checks the source tree and shell syntax on Linux before running `bash build-macos.sh check` on a [GitHub-hosted Mac](https://docs.github.com/en/actions/reference/runners/github-hosted-runners). It requires no signing secrets, saved profiles or remote Windows hosts. It does not publish a binary.

- Branches and pull requests start on `macos-26-intel`. The check builds separate host and target libraries, cross-compiles the client and XPC service for arm64 and verifies both executables with `lipo`. The update and RDP tests run on Intel. Only `check` supports Intel.
- Tags and manual runs start on `xcode-27` for native Apple silicon testing with the release SDK. The second attempt switches between Intel and Apple silicon. Subsequent attempts use the `macos-26` Apple silicon image. Check the toolchain step for the actual host architecture and SDK.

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

Preview mode uses sample computers, a separate profile directory and a private pasteboard. It checks window management, settings, localization and clipboard transfers. It writes screenshots to `.build/test/`. Physical microphone quality and behavior on a specific Windows PC require separate testing.

## Troubleshooting

- **No matching identity** — Use `check` for verification. For a runnable build, confirm that exactly one matching code signing certificate and its private key are present in the login keychain.
- **Build stops while downloading** — Check internet access and available disk space. Keep the checksum verification enabled. Retry from a new checkout if a download was interrupted.
- **Native dependency fails** — Inspect `.build/ssl.log`, `.build/rdp-config.log` and `.build/rdp-build.log`. Rebuild in a fresh directory after changing SDKs, native dependency versions or checkout paths.
- **No test server** — Check `.build/test/server.log` and make sure port 33967 is free. Keep logs local until you have removed machine-specific paths and identifiers.
