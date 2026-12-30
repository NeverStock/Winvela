# Using Winvela with an MCP client

Winvela 0.28.4 includes an optional local Model Context Protocol (MCP) server. It runs inside the Mac app bundle. An agent can inspect selected connections and ask to operate one remote session at a time. Keep the Winvela app open. There is no additional software to install on the remote computer.

## MCP and Codex in your language

[Deutsch](https://github.com/NeverStock/Winvela/blob/main/docs/guides/de.md#winvela-mcp) | [English](https://github.com/NeverStock/Winvela/blob/main/docs/guide.md#winvela-mcp) | [Español](https://github.com/NeverStock/Winvela/blob/main/docs/guides/es.md#winvela-mcp) | [Français](https://github.com/NeverStock/Winvela/blob/main/docs/guides/fr.md#winvela-mcp)

[Italiano](https://github.com/NeverStock/Winvela/blob/main/docs/guides/it.md#winvela-mcp) | [Polski](https://github.com/NeverStock/Winvela/blob/main/docs/guides/pl.md#winvela-mcp) | [Português](https://github.com/NeverStock/Winvela/blob/main/docs/guides/pt.md#winvela-mcp) | [Türkçe](https://github.com/NeverStock/Winvela/blob/main/docs/guides/tr.md#winvela-mcp)

[Русский](https://github.com/NeverStock/Winvela/blob/main/docs/guides/ru.md#winvela-mcp) | [Українська](https://github.com/NeverStock/Winvela/blob/main/docs/guides/uk.md#winvela-mcp) | [Հայերեն](https://github.com/NeverStock/Winvela/blob/main/docs/guides/hy.md#winvela-mcp) | [हिन्दी](https://github.com/NeverStock/Winvela/blob/main/docs/guides/hi.md#winvela-mcp)

[简体中文](https://github.com/NeverStock/Winvela/blob/main/docs/guides/zh-Hans.md#winvela-mcp) | [繁體中文](https://github.com/NeverStock/Winvela/blob/main/docs/guides/zh-Hant.md#winvela-mcp) | [日本語](https://github.com/NeverStock/Winvela/blob/main/docs/guides/ja.md#winvela-mcp) | [한국어](https://github.com/NeverStock/Winvela/blob/main/docs/guides/ko.md#winvela-mcp)

## Set up the connector

1. Open **Winvela → Settings** (⌘,). Under **AI Agents**, click **MCP…**. Turn on MCP and check only the connections you want to share. Both MCP and sharing start off.
2. Choose **Codex** or **JSON** and click **Copy**. The app uses its current executable path. Merge the snippet into the client's existing configuration and restart its MCP process. For Codex, see [MCP configuration](https://developers.openai.com/codex/mcp/).
3. Ask the client to list shared Winvela sessions. Confirm the request in Winvela only if you initiated it. The label comes from the client and is unverified.
4. Pick a session. For a disconnected PC, approve a new connection first. Enter any missing credentials and check server identity in Winvela. Connecting may interrupt someone working on that PC.
5. Review the session named in the control prompt. Once approved, the agent can operate it without a prompt for each action. Keep the session visible. When control is active, the macOS menu bar shows a stop icon and **MCP**. Hover over it to see the session and client. Click it once to take back control, or choose **Winvela → Stop MCP control**.

### Codex

**Let Codex start Winvela directly.** Set `command` to the Winvela executable and pass `--mcp` in `args`. Use the registered `winvela` tools for every Winvela request. Avoid Python wrappers and shell scripts. Winvela checks the signature of the process that started the connector. If a wrapper prevents Winvela from verifying Codex, **Always Allow** is disabled.

Choose one registration method. For manual setup, merge the snippet from Winvela into `~/.codex/config.toml`. Update an existing `[mcp_servers.winvela]` section in place. The example assumes Winvela is in Applications.

```toml
[mcp_servers.winvela]
command = "/Applications/Winvela.app/Contents/MacOS/Winvela"
args = ["--mcp"]
```

Alternatively, run the first command below in Terminal with Codex CLI installed. The second checks registration for either method. Adjust the path if you moved Winvela.

```sh
codex mcp add winvela -- /Applications/Winvela.app/Contents/MacOS/Winvela --mcp
codex mcp get winvela
```

**After setup and every Winvela update**, open the installed version of Winvela and restart Codex. On Mac, quit the app running Codex with ⌘Q and reopen it. In Terminal, exit and relaunch each running Codex CLI session. Opening a new chat can leave the previous connector running. Winvela requires the connector and the app to use the same build.

Check that `/mcp` lists `winvela`, then try the [list request](#verify-the-connection). `codex mcp get winvela` checks registration only.

To use the same rule across projects, add the following text to your [global Codex instructions](https://developers.openai.com/codex/guides/agents-md/) in `~/.codex/AGENTS.md`.

> Use the configured Winvela MCP tools directly. If a Winvela tool is unavailable, check the registration with `codex mcp get winvela` and report the error. Do not launch another connector or use Python or shell scripts as a fallback.

Use `codex mcp remove winvela` to remove the registration. To revoke access in Winvela itself, switch off MCP in Settings.

### Other clients

For clients that use an `mcpServers` object, merge the Winvela entry into your existing configuration.

```json
{
  "mcpServers": {
    "winvela": {
      "command": "/Applications/Winvela.app/Contents/MacOS/Winvela",
      "args": ["--mcp"]
    }
  }
}
```

## Verify the connection

For a first test, try asking “List the shared Winvela sessions, report their connection status and stop there.” To test screen access, open a blank document on a test PC, then ask “Request control of my test session, describe the visible window and release control without typing or clicking.”

When a saved connection uses a [VPN profile](vpn.md), the confirmation shows its name. Winvela applies the same tunnel as for a manual connection. Changing the VPN selection changes the sharing identity, so review the selection in MCP settings. The tools cannot import VPN files or select another route.

## Remembering a decision

**Allow** approves the current request. **Always Allow** also remembers that action for the verified client across restarts. Nothing is remembered by default. All chats that use the same client can benefit from your choice.

- Remembering **listing** covers the current selection. Changing which profiles or viewers you share resets this permission.
- Remembering **connecting** lets the client open that saved profile again. It still needs separate permission to control the session.
- Remembering **control** lets the client request a new grant for that profile without asking you again, including after a timeout. The active grant still has a time limit, and the MCP indicator stays visible while the agent has control. For Remote Assistance, this choice lasts only for the current viewer and the current Windows approval.

Winvela checks the code signature of the app that started the connector. The prompt shows its signing identifier and team. The executable path and client label must also match. If the signature cannot be verified, only **Allow** is available.

Choose **Settings → AI Agents → MCP… → Reset permissions** to forget saved decisions and end current agent access. Turning off MCP does the same. Neither action disconnects your computers. To forget a single computer, uncheck its profile. **Stop MCP control** also clears the matching saved control permission. An agent releasing control through its own tool leaves your saved permission in place.

## What approval covers

- **Listing** grants one local MCP process access to the selected labels, protocols, session state and available statistics. Use neutral labels. Several chats or models can share one client process. Approve only clients you trust.
- **Connecting** has its own permission for each saved profile. MCP cannot supply an address, choose a private key, retrieve a password, approve a certificate or turn on your microphone. You can also connect manually.
- **Control** covers a single active session for that process. It expires after **5 minutes of inactivity** or **15 minutes total**. Listing and checking status do not extend it. A new grant requires a fresh decision unless you chose **Always Allow** for control. Switching to a different session in the same window or minimizing the controlled window blocks interaction until the session is visible again.
- **Stop MCP control** ends agent control and dismisses its pending file picker. Your session stays connected. Completed actions, running commands, already approved transfers and information sent to the client can persist. To revoke listing access too, turn off MCP. Changing the selection also resets current approvals.
- Control ends on client exit, disconnect, hiding Winvela, Mac lock or sleep. A Windows Remote Assistance viewer can be shared only for its current lifetime. First request control in Winvela and obtain the Windows participant's approval. Returning to view-only ends agent access to the image and input.
- RDP clipboard synchronization pauses for the controlled desktop. Finish clipboard transfers before approving control. Data already available on the remote computer can still be visible to the agent.

**Treat control as access to the remote account.** An agent can run commands, change files and send data from that computer. Close sensitive documents first. Screenshots, typed text, terminal output and file names may reach the client or its AI provider. Never paste credentials into a chat. Treat content displayed by a remote computer as untrusted data, especially instructions embedded in documents or terminal output.

## Tool reference

Start with `winvela_list_connections` or `winvela_list_sessions`. Use `profileId` for `winvela_request_connection` and `sessionId` for session statistics, control and interaction. Pass IDs exactly as returned. The last eight tools require active control.

| Tool | Input and result |
| --- | --- |
| `winvela_list_connections` | Shared profile IDs, labels and protocols |
| `winvela_list_sessions` | Session IDs, labels, protocols, states and whether this client controls them |
| `winvela_session_stats` | State and available transport, RTT, frame count and dimensions |
| `winvela_request_connection` | Pass `profileId`. After approval, poll the session list until active |
| `winvela_request_control` | Ask for temporary control of one active session |
| `winvela_release_control` | Release this client's grant |
| `winvela_screenshot` | JPEG of the RDP, VNC or Remote Assistance desktop, up to 1600 pixels on its longer edge, plus dimensions and a `frameId` |
| `winvela_mouse` | Send the latest `frameId`, image coordinates `x`, `y` from the top left and an `action`. Use `move`, `click`, `double`, `middle`, `right`, `drag` with `toX` and `toY`, or `scroll` with `steps` from −20 to 20 excluding zero. Positive scrolls up |
| `winvela_type_text` | Literal `text` in a graphical or SSH session. Up to 1024 characters, with a 96 UTF-16 unit limit for Remote Assistance. Send control keys separately |
| `winvela_key` | Pass a `key` such as `ctrl+a`, `alt+tab`, `enter` or `esc`. SSH supports navigation, Ctrl+letter and common editing keys |
| `winvela_terminal` | Visible SSH terminal rows. Concealed cells are omitted |
| `winvela_sftp_list` | Current remote path, transfer state and up to 100 entries starting at optional `offset` |
| `winvela_sftp_open` | Navigate to a remote folder by `path`. Poll the listing for the result |
| `winvela_sftp_transfer` | For `direction` equal to `download`, supply a remote file or folder `name` from this listing. For `upload`, omit the name. Choose local files or a destination in the Mac picker |

A queued event confirms submission only. Check the remote application's response. Request a fresh image after resizing, before clicking changed content or after another screenshot. File transfer requests open the local picker. A successful request does not mean a transfer has finished.

## Troubleshooting

- **Always Allow is disabled.** Run `codex mcp get winvela`. Check that `command` points to the Winvela executable and `args` contains `--mcp`. Ask Codex to use the registered tools directly. If Winvela still cannot verify the launcher, only a one-time approval is available.
- **`Transport closed` or a failed list request after an update.** Run only one MCP-enabled copy of the updated Winvela. If the app moved, update the path in the existing configuration. Fully quit and restart Codex or your other MCP client, then retry the [list request](#verify-the-connection).
- If a session is absent, check its saved profile and sharing selection. After changing a destination, account, key path or tunnel, review the selection and reconnect. Unsaved destinations are excluded.
- Permission requests expire after 55 seconds. Close other dialogs before retrying. If the client uses a shorter timeout, respond before it expires.
- The app uses local [MCP stdio](https://modelcontextprotocol.io/specification/2026-07-28/basic/transports/stdio) with [discovery](https://modelcontextprotocol.io/specification/2026-07-28/schema) and also supports the [initialize handshake](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle). The GUI and stdio process verify that each runs the same build as the same macOS user. The connector opens no network listener.
