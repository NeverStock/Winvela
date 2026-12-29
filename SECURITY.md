# Security

## Report an issue privately

If the repository offers **Security → Report a vulnerability**, use it to contact the maintainers privately. If that option is unavailable, open an issue asking for a private contact method without including the details of the problem.

Include the affected Winvela version or commit, macOS version, expected behavior and a minimal reproduction with synthetic data. Keep credentials, connection profiles, hostnames, IP addresses, certificate fingerprints, clipboard contents and signing material out of public issues and pull requests.

## Local data and trust

- Profile and preference files can identify computers and users. Keep the entire Winvela application support directory private. Saved passwords use Keychain via Winvela Access.
- Classic VNC Authentication provides neither session encryption nor server authentication. Use a unique VNC password. For direct connections, use a trusted, isolated network or a secure VPN. Keep VNC ports off the public internet. See [RFC 6143, section 9](https://www.rfc-editor.org/rfc/rfc6143.html#section-9). VNC profiles have separate Keychain identifiers. VNC connections never share the Mac clipboard automatically.
- For VNC over SSH, allow only loopback clients on the VNC server. Winvela checks the remembered SSH host key before authenticating and opens a channel to `127.0.0.1` on that server. A missing or changed host key blocks the connection. No local port is opened on the Mac and a failed tunnel never triggers a direct connection. Tunnel profiles live in `vnc-ssh-v1.json`, separate from direct profiles.
- SSH and SFTP support password and private key authentication. Compare the SHA-256 host key fingerprint with the server administrator before accepting a new or changed key. A remembered key applies to both protocols at the same host and port. Winvela maintains its own trust store in `ssh-host-keys-v1.json`. To remove a trusted key, use the saved connection’s context menu.
- VPN profiles keep the full configuration and any OpenVPN credentials in dedicated Winvela Access items. Large inline bundles span multiple items. The importer rejects external key paths, scripts and unsupported profile directives. OpenVPN requires a trusted inline CA, server EKU and either a matching endpoint SAN or the configured exact common name. See [VPN requirements](docs/vpn.md). The VPN catalog contains only IDs, labels and protocol variants. VPN connections are stored separately from direct connections. Never attach configuration files, private keys or preshared keys to reports. Import only files from trusted administrators. A configuration controls the remote endpoint and the DNS servers used inside that tunnel.
- Private key login reads the selected key locally after host verification. Winvela stores the key path in `ssh-identities-v1.json` when you save the profile. It never stores the key contents or its passphrase. A previous Keychain password for the same account remains available if you explicitly switch back to password login. Key authentication never falls back to that password.
- SFTP transfers include hidden files in selected folders. Check the contents before uploading. Transfers reject symbolic links and special files. Downloads receive the macOS quarantine attribute. Winvela stages each top-level item separately and preserves existing destinations. Canceling keeps completed items. A broken network connection may leave a hidden `.winvela-*.part` file or directory on the server.
- Windows assistance invitations are sensitive. Verify the sender independently. The local inspector never connects. The separate experimental viewer uses legacy Standard RDP Security and requires an invitation-bound SHA-2 key match. Use it only with verified invitations on a trusted network or VPN. There is no fallback to the RDP certificate exception store or saved credentials. Viewing and control require separate consent. The viewer accepts input only during a current grant. Refusal, revocation and session termination invalidate queued input. An unanswered control request expires after 60 seconds and requires a new connection to retry. Compatibility testing covers one Windows 11 PC. Keep invitation files and passwords out of source control, logs and issue reports.
- Verify a remote RDP certificate fingerprint through a trusted channel before remembering or replacing it. A saved fingerprint applies to the host and port across profiles.
- RDP Shared Clipboard starts enabled. Turn it off in Settings before working with a session that should not share clipboard content. File transfers can leave temporary files on the Mac.
- Audio and microphone redirection are opt-in per PC. Enabling live audio controls negotiates both channels during connection.
- Automatic update checks use the public GitHub Releases API without an account, cookies or session data. GitHub receives standard network request information. You can disable these checks in Settings.
- Downloads require confirmation. Winvela checks the disk image size and SHA-256 digest against GitHub metadata. It also checks the app and Winvela Access against the signing requirements of the installed copies before replacing the app on quit. This does not grant administrator privileges or provide Apple notarization.

## MCP access

The [optional connector](docs/mcp.md) starts disabled. A per-user Unix socket connects the GUI to a matching local executable. Both ends check the peer identity. Permission is tied to the stdio process, which may serve multiple conversations. The name supplied by the client is unverified. Profile selection, metadata access, starting a connection and temporary control are separate decisions.

Control gives the client the remote account's ability to change files, run commands and transmit data. Review the client's data handling and share only authorized sessions. Click MCP in the macOS menu bar or choose Winvela → Stop MCP control to revoke control. Disabling MCP also revokes listing permission. Neither action can recall data or undo remote operations. When reporting an issue, reproduce it with a disposable profile and synthetic content.

## Building contributions

Use `bash build-macos.sh check` for verification on an isolated development machine. Review changes to build scripts and native code before running them. Keep signing keys off CI and never sign unreviewed changes with the identity used by an installed copy. The optional Keychain integration test is a separate local step.
