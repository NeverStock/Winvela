# VPN profiles in Winvela 0.28.3

## Set up a connection

1. Open **Settings** (⌘,) and click **VPN…** next to **VPN profiles**. You can also use the ellipsis beside **VPN** in the connection editor.
2. Choose **Import…** and select a trusted OpenVPN `.ovpn` file or a WireGuard / AmneziaWG `.conf` file. Give the profile a distinct name. If it requests a VPN login, enter the VPN username and password. Saving the profile stores these credentials separately from the remote computer’s login.
3. Choose **Test VPN**. Winvela authenticates with an OpenVPN server or reuses the active tunnel. For WireGuard and AmneziaWG, success means at least one peer responded recently. It does not test a particular PC, account or port.
4. Select the VPN on a saved PC, set the internal IP address or host name and press **⌘S**. Connect as usual. Check the original PC certificate or SSH host key. The session toolbar shows **VPN** alongside the negotiated transport. Changes apply to the next connection.
5. To stop using a VPN, select **No VPN** and save. Before deleting a VPN profile, detach it from saved connections and close sessions still using it. To rotate keys, import a new profile, move the connections to it and delete the old one.

Winvela Access saves the entire configuration in macOS Keychain. Larger OpenVPN profiles span multiple entries. The app checks the selected file again at save time. If it changed, reselect it before entering credentials. The original file stays where it was. Keep it private. Changes to that file do not update the copy. The VPN list on disk contains only local identifiers, profile names and protocol variants. Profiles assigned to a VPN reside in a separate connection list, so older versions cannot start them as direct connections.

## Scope

Only connections assigned to the profile use the tunnel. Winvela does not install a system VPN, change the Mac’s routes or DNS settings, or control a separate VPN application. The public gateway address uses the Mac’s network and resolver. The remote PC uses the tunnel, including DNS queries for its internal name. Even a default route in the file applies only inside that tunnel.

RDP carries TCP and negotiated UDP through the tunnel. SSH, SFTP and direct VNC use its TCP transport. VNC over SSH inherits the selected SSH profile’s VPN if one is set. Two conflicting VPN choices are rejected. An SSH tunnel still forwards VNC to loopback on the SSH host. Windows Remote Assistance invitations are outside the saved-profile workflow.

Parallel sessions using the same configuration share a tunnel until the last one closes. Different profiles can reach overlapping private networks. If a tunnel or gateway fails, Winvela does not retry the PC on the Mac’s ordinary network. A stalled connection can take time to report the failure. A saved connection requested through MCP follows the same rules as a manual one.

## OpenVPN

Use a self-contained UTF-8 client profile up to 128 KiB. Winvela supports TUN sessions over UDP or TCP. OpenVPN transport and the RDP UDP preference are independent. For example, a TCP connection to the VPN gateway can carry both RDP streams and datagrams.

- Specify a `remote` host, port and optional protocol. The default is UDP on port 1194. The client can try up to 16 remote entries within its connection timeout.
- Include the trusted CA in `<ca>`. The server certificate must have server authentication usage and a SAN matching the endpoint host or IP. For a server identified by its common name, use the administrator-provided `verify-x509-name NAME name` directive. Winvela then verifies the chain and the exact common name. Never remove an identity check to fix a certificate error.
- Include one control key block, `<tls-crypt>`, `<tls-crypt-v2>` or `<tls-auth>`. For tls-auth, use the correct `key-direction` from your administrator. The data channel supports AES-256-GCM, AES-128-GCM and ChaCha20-Poly1305.
- Include a matching `<cert>` and unencrypted PEM `<key>` for client certificate authentication, use `auth-user-pass` without a file path for password login, or use both. Credentials are saved for reuse. Each field can contain up to 255 UTF-8 bytes without line breaks. To replace a password, import a new profile and reassign the connection.
- The server must assign a tunnel address. Internal names use numerical `dhcp-option DNS` entries from the file or DNS servers supplied by the gateway. For a profile without DNS use an internal IP address. All selected PC traffic stays within the tunnel. OS routing directives, including `redirect-gateway`, do not change other Mac connections.
- External files, scripts, TAP, CBC-only configurations, compression, interactive challenges, web sign-in and encrypted private keys are unsupported. Ask your administrator for a compatible profile if import fails. A working login alone does not guarantee that the server allows access to a PC.

## WireGuard and AmneziaWG

- Use a UTF-8 client file up to 8,188 bytes. Include one `[Interface]` with `PrivateKey` and `Address`, and at least one `[Peer]` with `PublicKey`, `Endpoint` and `AllowedIPs`. Peer options include `PresharedKey` and `PersistentKeepalive`.
- Optional interface settings include `DNS` (IP addresses), `MTU` and `ListenPort`. A fixed local port must be free. Use distinct keys for different active configurations. If a client file is already running in another app, its gateway can switch the active endpoint between clients.
- AmneziaWG supports `Jc`, `Jmin`, `Jmax`, `S1`–`S4`, `H1`–`H4` and supported `I1`–`I5` packet templates. Winvela validates the fields before starting the tunnel. Unsupported options, OS routing directives, scripts, search domains and file includes cause import to fail. Amnezia share links are not supported.
- The PC and any internal DNS servers must be reachable via the configured peers. If the name fails, try the PC’s internal address and check `DNS` and `AllowedIPs` with the administrator. Never remove a required VPN to work around an error.

The implementation uses [go-openvpn](https://github.com/n0madic/go-openvpn/tree/33374140ff87) for OpenVPN and [AmneziaWG’s Go library](https://github.com/amnezia-vpn/amneziawg-go/tree/v0.2.19) and its userspace network stack. No driver or additional software is needed on the PC. The automated tests use a private DNS responder and generated peers on one Mac. A successful local test cannot establish compatibility with every VPN server or configuration.
