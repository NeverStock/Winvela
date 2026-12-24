# Security

## Report an issue privately

If the repository offers **Security → Report a vulnerability**, use it to contact the maintainers privately. If that option is unavailable, open an issue asking for a private contact method without including the details of the problem.

Include the affected Winvela version or commit, macOS version, expected behavior and a minimal reproduction with synthetic data. Keep credentials, connection profiles, hostnames, IP addresses, certificate fingerprints, clipboard contents and signing material out of public issues and pull requests.

## Local data and trust

- Profile and preference files can identify computers and users. Keep the entire Winvela application support directory private. Saved passwords use Keychain via Winvela Access.
- Verify a remote certificate fingerprint through a trusted channel before remembering or replacing it. A saved fingerprint applies to the host and port across profiles.
- Shared Clipboard starts enabled. Turn it off in Settings before working with a session that should not share clipboard content. File transfers can leave temporary files on the Mac.
- Audio and microphone redirection are opt-in per PC. Enabling live audio controls negotiates both channels during connection.
- Automatic update checks use the public GitHub Releases API without an account, cookies or RDP data. GitHub receives standard network request information. You can disable these checks in Settings.
- Downloads require confirmation. Winvela checks the disk image size and SHA-256 digest against GitHub metadata. It also checks the app and Winvela Access against the signing requirements of the installed copies before replacing the app on quit. This does not grant administrator privileges or provide Apple notarization.

## Building contributions

Use `bash build-macos.sh check` for verification on an isolated development machine. Review changes to build scripts and native code before running them. Keep signing keys off CI and never sign unreviewed changes with the identity used by an installed copy. The optional Keychain integration test is a separate local step.
