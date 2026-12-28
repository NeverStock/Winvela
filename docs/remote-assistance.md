# Windows Remote Assistance in Winvela

## What works

Choose **File → Check Windows Invitation** or drop one `.msrcIncident` file on the connection editor. The inspector reads the sender label and expiration time. Enter the separate invitation password to see TCP addresses and the expected server key fingerprint. The sender label comes from the file and may be inaccurate. Treat the file and password as sensitive and confirm who sent them through a trusted channel.

The inspector works locally. It never opens a socket, launches an RDP session, saves a profile, or stores the invitation password in Keychain. Opening a file cannot give anyone access to your Mac. There is no background listener.

**Request View** starts a separate experimental viewer for supported SHA-2 invitations. Choose one TCP address on a trusted network or VPN. Winvela checks the invitation time and attempts that endpoint once. It works with the built-in Windows Remote Assistance wizard. The remote PC needs no Winvela component.

Wait for the Windows user to accept the viewing request. If the expected permission signals do not arrive, the viewer stays blank and times out. Close the viewer to end the attempt. Clipboard, audio, file transfer and elevation requests are unavailable.

## Controlling the desktop

After the first approved frame, choose **Request Control**. Windows asks for separate permission. While waiting, the viewer sends no keyboard or mouse events. If the user declines, viewing continues. After 60 seconds without a decision the request expires. Reconnect to request control again after a timeout.

Once Windows grants control, click inside the image or type in the focused viewer. Command shortcuts stay on the Mac. Press **Esc** or select **Stop Control** to return to viewing. The Windows user can take control back at any time. A new request requires another approval. Closing the viewer ends assistance.

In 0.26.0, a viewer can be shared temporarily with an [MCP client](mcp.md). Approval in Windows and a separate grant in Winvela are both required before the agent can receive images or send input. Returning to view-only invalidates that grant. This integration was tested with the loopback peer.

## Windows 11 test

We tested a signed 0.25.1 build with one Windows 11 PC on a local network. The test build preselected the invitation file. The Windows wizard produced the original, unmodified invitation, accepted the password exchange and asked the user to allow Winvela to view the screen. The viewer stayed blank until approval. Opening a menu on the Windows PC produced visible updates in Winvela. Ending assistance on Windows cleared the image on the Mac. That test covered viewing.

On the same Windows 11 system, a signed 0.25.2 test build handled a declined control request and a separate approval. Typing three digits into a new blank Notepad tab worked. When Windows withdrew control, a fourth digit did not arrive. A fresh approval restored input, and Esc on the Mac returned both sides to viewing. Closing Windows Remote Assistance cleared the Mac viewer. This test used a file picker shortcut and recorded participant state changes. Mouse input and abrupt transport loss were tested on the loopback server only.

## Compatibility details

- **Invitation format.** The [MS-RAI invitation format](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-rai/ac87f4ab-859e-4eb9-a05e-7bbf7f1bc868) stores the creation time as UTC seconds and the lifetime in minutes. Winvela accepts UTF-8 and UTF-16 XML, limits files to 256 KiB, rejects DTDs and validates the time again on submission. Only encrypted version 2 tickets are supported. Legacy files, Easy Connect and Quick Assist codes have no import path.
- **Addresses.** FreeRDP 3.35.0 parsed three of its own example files on the Mac. They produced two, four and four candidates. The Swift inspector tests exercise both encrypted examples. The outer `RCTICKET` can point elsewhere. Winvela passes only the encrypted `LHTICKET` and the required metadata to the library. With that input, FreeRDP places the decrypted [Connection String 2](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-rai/1f30867a-99ce-48b5-a72c-660e00d92722) in its ticket setting. Winvela extracts the expected hash and TCP listener records from the same XML. Opening and inspecting the file never resolves or contacts an address. The viewer receives only the selected host, port and the fields needed for the session.
- **Server identity.** The library parses KH and KH2 in `libfreerdp/common/assistance.c`. Its standard settings conversion does not expose a separate verified key or enforce a match. For standard RDP security, the [MS-RA connection sequence](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-ra/d352dbfa-997e-4ffd-b670-4c14a1e671df) requires comparing the invitation hash against the server's PublicKeyBlob when encryption is selected. The ordinary Winvela RDP certificate prompt checks a different object. The inspector marks all fingerprints unverified. KH2 has priority when present. The viewer requires a SHA-2 fingerprint and a version 1 proprietary certificate under Standard RDP Security. It rejects unencrypted and low encryption levels. It does not offer TLS, NLA or automatic reconnection. This legacy transport should only be used on a trusted network or VPN. Ordinary RDP connections retain their TLS and NLA settings. A legacy SHA-1 fingerprint can be displayed but cannot grant access.
- **Windows 11 invitations.** The wizard can omit both `RCTICKET` and `RCTICKETENCRYPTED` when it supplies an encrypted `LHTICKET`. Winvela accepts that form and still rejects mixed tickets without an encryption flag, unsupported flag values and malformed ciphertext.
- **Session selection.** Winvela keeps the TCP transport SID separate from the invitation authentication ID. A direct listener with a zero or absent SID starts with X.224. For a nonzero SID, Winvela first sends the 16-byte version 1 [MS-RDPEPS preconnection message](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-rdpeps/b0c89d63-473a-445b-9945-4004c02ae3c6).
- **Password verification.** We compared the built-in Windows helper with a test peer using a synthetic invitation. The first response to the version 2 announcement was a single `VERIFY_PASSWORD` message. The length of `RC_CTL` excludes a trailing null. The UTF-16 payload includes `NAME`, `PASS` and a terminating null. Winvela uses that format. The viewer distinguishes password errors, an expired invitation and a refusal.
- **Consent.** The viewer requires a verified server key, a sent password verification message and permission to view for the local participant. A positive password result alone leaves the viewer blank. On the tested PC, Windows first registered the local participant without access. After approval, it sent a [participant update](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-rdpemc/7d0839b4-05c4-4fe6-bccc-6957f0541a2c) granting only `MAY_VIEW` to that same ID, with no separate success message. Winvela accepts that transition unless verification is pending or has failed. The viewer closes the stream on participant removal, loss of viewing permission, pause or channel disconnection.
- **Control.** A request uses the local participant ID and requires a current viewing grant. Winvela accepts an explicit `ACCEPTRC` [control command](https://learn.microsoft.com/en-us/openspecs/windows_protocols/ms-ra/c54b0ee5-cf3e-4358-9173-0866a82c24fd) only while a request is pending. The tested Windows 11 system instead changed the permissions for the same participant from `MAY_VIEW` to `MAY_INTERACT` alone. Winvela recognizes that update only during a pending request. An unsolicited update or an update for another ID cannot enable input. The worker checks the grant again before sending each event. On voluntary hand-back it releases held keys and buttons and sends `REMOTECTRLEND`.

## Implementation and verification

The pinned FreeRDP build applies `scripts/native/assistance.py`. The patch adds a per-instance notification before the RDP security exchange and Client Info PDU, notifies the viewer about version 2 password verification and the result, rejects version 1 for this path and prevents implicit retries. The client only loads the built-in REMDESK and ENCOMSP channels. No ordinary session is created or added to the saved library.

Run `bash build-macos.sh check` on a development Mac. After that, use the following checks independently.

- `bash scripts/test-assistance.sh` reads public upstream fixtures, rejects invalid input and checks an isolated control-permission model.
- `bash scripts/test-assistance-peer.sh` uses a loopback-only sample server with a freshly generated certificate. The expected fingerprint comes from that local certificate. The peer checks session selection and the bytes of the version 2 response against a public FreeRDP fixture. It simulates password and permission results. The wrong key, premature grants, refusal, silence, a grant for another participant and authentication without permission must yield zero frames. A valid grant must deliver a frame. Withdrawal of viewing permission or removal must end the stream. The control scenarios check refusal, malformed replies, stale and unrelated approvals, timeout, revocation, key and pointer delivery, release of held inputs and loss of transport before and after approval.
- The [preview checks](build.md#windows-invitation-tests) exercise the sheet, the approved image, input bounds after resizing, click delivery and return to viewing without using the installed application's profiles.

## Remaining interoperability checks

Further Windows testing should cover other versions and network configurations, nonzero transport SIDs, mouse and wheel input on a physical PC, viewing refusal, timeouts and interrupted connections. Windows Quick Assist and NAT traversal are outside this preview.
