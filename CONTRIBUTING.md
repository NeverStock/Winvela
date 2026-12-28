# Contributing to Winvela

Start with the [build guide](docs/build.md). The project targets Apple silicon. Changes to session behavior should include a regression test using a synthetic host or the local FreeRDP peer.

Winvela is a self-contained macOS client. Implement features on the Mac using the RDP capabilities offered by the remote PC. Keep Windows free of companion programs, scripts and configuration changes. If the host or an application lacks a capability, explain the limitation to the user.

## Find the relevant code

| Area | Entry point |
| --- | --- |
| Window management, input and rendering | [mac/Workspace.swift](mac/Workspace.swift), [mac/Input.swift](mac/Input.swift), [mac/Canvas.swift](mac/Canvas.swift) |
| Profiles, imports and session state | [src/library.rs](src/library.rs), [src/profile.rs](src/profile.rs), [src/session.rs](src/session.rs) |
| RDP integration | [native/bridge.c](native/bridge.c), [native/clipboard.h](native/clipboard.h), [native/audio.h](native/audio.h) |
| Credential service | [native/vault.m](native/vault.m), [native/keychain/Access.m](native/keychain/Access.m) |
| Test server and UI fixtures | [scripts/native/instrument.py](scripts/native/instrument.py), [mac/Preview.swift](mac/Preview.swift) |

## Before a pull request

1. Keep the change focused. Describe user-visible behavior and include the affected macOS and Windows versions if relevant.
2. Add new UI messages to all 16 translations under `mac/Locales`. Keep placeholders aligned. Run `python3 scripts/check-locales.py`.
3. Stage new source files so the repository check sees them. Run `git diff --cached --check` and `bash build-macos.sh check`. Report anything you could not test.
4. For UI changes, use the optional preview tests on a Mac with a local signing identity. Review screenshots for private information. The connection list examples in the README come from `connections-en.png` and `connections-dark-en.png` in `.build/test/`.
5. Use reserved example domains and synthetic accounts. Exclude real profiles, session captures, generated files and signing material. See [security reporting](SECURITY.md) for sensitive issues.

The repository checker validates filenames, common credential markers, relative documentation links and package versions. Review the full diff as well. The checker cannot identify every kind of private data.
