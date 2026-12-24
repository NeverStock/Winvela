# Using Winvela

## Connect to a PC

1. Press **⌘N**. Enter a computer name or IP address, port (usually 3389) and Windows user name. Use `DOMAIN\user` if required.
2. Enter your Windows password. Turn on **Save credentials in Keychain** if you want Winvela to remember it on this Mac. Press **⌘S** to save the profile.
3. Choose **Connect**. macOS may request local network access. If you see **Verify certificate**, check the SHA-256 fingerprint with the PC owner or administrator over a trusted channel. Cancel if you cannot confirm it.
4. **Connect once** leaves the stored fingerprint unchanged. **Remember and connect** saves the verified fingerprint for every profile using that host and port. If it changes, verify the replacement before accepting it. To remove a saved fingerprint, right-click the PC and select **Forget certificate**.

Use **Import** to select connections from Windows App or `.rdp` files. You can also drag files onto the form. Review addresses and accounts before saving. Imported passwords are discarded. RemoteApp and RD Gateway profiles are skipped. If Windows App export is unavailable, use `.rdp` files instead.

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

Profiles, account names, settings and certificate fingerprints live in `~/Library/Application Support/Winvela/`. Window placement uses the `local.winvela.rdp` preferences domain. Saved passwords use macOS Keychain through the embedded Winvela Access service. A Keychain access prompt concerns local credentials. A remote certificate prompt concerns the identity of a Windows PC.
