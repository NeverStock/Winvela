# Using Winvela

## Connect to a PC

1. Press **⌘N**. Enter a computer name or IP address, port (usually 3389) and Windows user name. Use `DOMAIN\user` if required.
2. Enter your Windows password. Turn on **Save credentials in Keychain** if you want Winvela to remember it on this Mac. Press **⌘S** to save the profile.
3. Choose **Connect**. macOS may request local network access. If you see **Verify certificate**, check the SHA-256 fingerprint with the PC owner or administrator over a trusted channel. Cancel if you cannot confirm it.
4. **Connect once** leaves the stored fingerprint unchanged. **Remember and connect** saves the verified fingerprint for every profile using that host and port. If it changes, verify the replacement before accepting it. To remove a saved fingerprint, right-click the PC and select **Forget certificate**.

Use **Import** to select connections from Windows App or `.rdp` files. You can also drag files onto the form. Review addresses and accounts before saving. Imported passwords are discarded. RemoteApp and RD Gateway profiles are skipped. If Windows App export is unavailable, use `.rdp` files instead.

## Remote Assistance

**File → Check Windows Invitation…**

Choose a single encrypted version 2 `.msrcIncident` file and enter the invitation password. The local check shows the addresses and expected fingerprint without making a connection or saving your password.

For SHA-2 invitations, choose one address on a trusted network or VPN and click **Request View**. The screen stays blank until the Windows user approves viewing. Viewing alone does not give you control.

To use the mouse and keyboard, click **Request Control** and wait for the Windows user to approve the second prompt. If the user declines or takes control back, you can keep watching. Click **Stop Control** or press **Esc** to return to viewing. If the request times out after 60 seconds, reconnect before trying again. Close the window to end the session.

This experimental feature has been tested on one Windows 11 PC. It does not share the clipboard, files, audio or microphone.

## VNC

**⌘N** → **Protocol** → **VNC**

Enter the server address, port (usually 5900) and a dedicated VNC password of 1–8 printable ASCII characters. No user name is required.

The server sets the resolution. Winvela scales the desktop to fit the window. Audio and shared clipboard are available only with RDP. To send plain text from your Mac, choose **Edit → Paste as Keystrokes**.

Direct VNC does not encrypt the session. Use a trusted network or VPN.

For **SSH tunnel**, first connect to SSH on the same computer and verify and remember its host key. Select that saved SSH profile in the VNC editor. Use a saved SSH password or a private key that does not require a passphrase. Enter the separate VNC password and the VNC port. Winvela opens a channel to 127.0.0.1 on the SSH server, closes it with the desktop and never falls back to direct VNC. Configure the VNC server for loopback access only.

## SSH and SFTP

Press **⌘N** and choose **SSH** for the built-in terminal or **SFTP** to browse files. Create a separate profile for each protocol. Enter the server address, port (usually 22) and user name. Choose how to sign in under **Authentication**.

- **Password** is the default. Enter the server password and optionally turn on **Save credentials in Keychain**. SSH and SFTP store passwords separately.
- For **Private key**, click **Choose key…** and select your private key file, often in the hidden `~/.ssh` folder. A `.pub` file contains the public key. For an encrypted key, enter its passphrase each time you connect. Saving a profile records only the key’s path. Winvela never saves the passphrase.

Click **Connect**. Verify the server key’s SHA-256 fingerprint with the administrator over a trusted channel. Choose **Remember and connect** to trust this key for both SSH and SFTP at the same address and port. If the key changes, verify the new fingerprint before accepting it. Cancel if you cannot confirm it.

In the **SSH** terminal, Winvela waits for the server to echo the first character on each line, then previews subsequent keystrokes immediately. Remote programs can hide input without warning. Use the keyboard button in the session toolbar to turn off the preview before typing secrets. The setting lasts for the current session.

In **SFTP**, double-click a folder to open it or press **⌘↑** to go up one level. Click **Upload** to pick files and folders on your Mac for the current server folder. To download, select items on the server, click **Download** and choose a folder on your Mac. Hold **⌘** to select individual items or **Shift** to select a range.

Transfers in both directions include all subfolders, even empty ones. Exclude symbolic links and special files. Choose a destination with no matching names. Winvela does not overwrite existing items. You can check the transfer speed and remaining time or cancel the transfer.

## Use an AI agent

Open **Settings** (⌘,) → **AI Agents** → **MCP…**. Turn on MCP, select the connections to share and copy the Codex or JSON configuration into your client. Keep Winvela open. Ask the agent to list sessions and approve only requests you started. New connections require a separate decision.

Approving control lets the agent see and interact with one visible remote desktop, SSH terminal or SFTP browser. Remote Assistance also requires the Windows participant's approval. The agent can run commands. Its provider may receive screen content, terminal output and file names. Choose local files and folders yourself in the Mac picker.

Use the floating **Stop** button to take back control without disconnecting. Control expires after 5 minutes idle or 15 minutes total. Disable MCP to revoke list access too. See the [MCP guide](mcp.md) for setup examples and all 14 tools.

## Work with several desktops

Click the floating window button to reveal the toolbar. Drag the button to move it. The sidebar icon lists running sessions and connections. Use **Hide** to collapse the toolbar or pin it to reserve space above the desktop.

Turn on **Open in a separate window** to restore a PC's window size and position on subsequent connections. You can also move a running session between windows without reconnecting. Closing a separate window leaves the connection in the session list. Use **Disconnect** to end the connection. Quitting Winvela ends all connections.

| Shortcut | Action |
| --- | --- |
| ⌘1 | Return to Connections |
| ⌘F | Send Ctrl+F to the focused Windows session, or search saved PCs in Connections |
| ⌘, | Change the language or shared clipboard setting for all windows |
| ⌘⇧B | Pin or unpin the session toolbar |
| ⌃⌘F | Toggle full screen |

Use the toolbar's **Win** or **Ctrl Alt Del** controls to send Windows shortcuts. **Text** sends characters using the Mac keyboard layout. Switch to **Keys** for applications that expect physical key presses and the Windows keyboard layout.

## Adjust the display and transport

**Fit to window** requests the available pixel dimensions, including Retina scaling. Winvela scales the image while you resize, then requests the new resolution if the server supports Display Control. With a fixed resolution or a server without live resizing, the image keeps its aspect ratio and may have borders.

Set **Windows scale** independently to resize Windows text and controls. For example, 150% requests 144 DPI. Save changes to the profile and reconnect.

**Automatic (TCP + UDP)** requests UDP alongside TCP. The toolbar reports the negotiated transport. A TCP-only connection can indicate server policy or network conditions. To compare, choose **TCP only**, reconnect and repeat the same task at the same resolution. RTT measures network round-trip time. It does not include all the time between a key press and the next rendered frame.

## Copy text, images and files

**Shared Clipboard** is enabled by default. Use **⌘,** to turn it off or check the channel status for the active session. Remote policies can permit text while blocking files.

- **Mac to Windows** — Copy in a Mac application, select the remote destination and press **⌘V** or **Ctrl+V**. For files, copy in Finder and paste into a folder in File Explorer.
- **Windows to Mac** — Copy in the active Windows session and paste on the Mac with **⌘V**. For files or folders, use **Copy** in File Explorer or **Ctrl+C**. Wait for **Files ready** before pasting into Finder. Until then, the previous clipboard item may still be active. If a context menu copy did not start the transfer, retry with **Ctrl+C**.

The transfer indicator shows speed and estimated time remaining. Switching sessions, opening Settings, disabling clipboard sharing or copying something else can cancel an in-progress download. Keep enough free space for both temporary files and the Finder destination. An individual file of 4 GiB or more requires server support. Relative paths are limited to 259 UTF-16 code units. Symbolic links, special files and duplicate paths are unsupported.

## Enable sound or the microphone

All three audio switches start off. Enable playback or microphone input in the PC profile and reconnect. Microphone input also requires macOS permission.

To switch either direction without reconnecting, enable **Control audio during the session** before connecting. This negotiates both channels up front. Windows can still send playback data while muted. Leave live controls and playback off to avoid requesting that traffic.

## Update Winvela

Winvela checks GitHub for a new stable release once a day while the app is running. Turn off **Automatic update checks** in **Settings** (⌘,) to disable background checks. **Winvela → Check for Updates…** works at any time.

Automatic prompts wait until you return to Connections with no open sessions or unsaved profile edits. If the release includes notes, you can read and scroll through them in the update window. The text appears in the language used by the release author.

Choose **Later** to dismiss the offer or **Install on Quit** to download and verify the new version. Wait for the ready message. To cancel a prepared update, open its entry in the Winvela menu and select **Cancel Update**.

Finish your sessions and quit Winvela normally. The new version takes effect the next time you open the app. If an update fails, check that Winvela is in Applications and that you can write to it. A build signed with your own certificate requires an update signed with that same identity.

## Local data

Profiles, account names, settings and fingerprints for RDP certificates and SSH server keys live in `~/Library/Application Support/Winvela/`. Window placement uses the `local.winvela.rdp` preferences domain. Saved passwords use macOS Keychain through the embedded Winvela Access service. A Keychain access prompt concerns local credentials. A remote certificate prompt concerns the identity of a Windows PC.
