# Optional agent access

Sideport's menu and screen commands work without an agent. Only follow this guide for a Mac you own or administer and a client you trust with the remote account's data. This is a bridge to an **existing Aside installation**, not a standalone MCP server or a way around macOS permissions.

## Before you pair

- Start with a working [screen shortcut](README.md#quick-start) and [CLI](README.md#command-line). Use `sideport list` to check the shortcut ID and its primary address. This guide calls the device `laptop`.
- On the remote Mac, make sure your account already has key-based SSH access over a private network and that `~/.local/bin/aside` is installed and configured. Sideport uses noninteractive SSH on port 22, no SSH config, no agent forwarding and no password prompts.
- Verify the remote SSH host key through an independent trusted channel. For example, read the **public** host key and its fingerprint on that Mac's own console. Do not trust a key solely because it came from the address you are connecting to. Never copy the remote Mac's private host key.
- On that same Mac, `scutil --get LocalHostName`, `sysctl -n hw.model` and `id -un` give the three values used for the additional identity check.

## Configure one trusted Mac

Create two private files **on the Mac running Sideport**, inside `~/Library/Application Support/Sideport/`. Keep the directory at mode `0700` and both files at `0600`. Do not commit, share or sync them. Existing pre-rename installs that use the `ScreenHop` folder should use that same folder for these files.

**`agent.json`** is one object, not a list. Replace every example value with your own. Use the full path to an existing, authorized private key on this Mac, not its contents.

```json
{
  "id": "laptop",
  "primary": "laptop.example.ts.net",
  "backup": "laptop.local",
  "user": "youruser",
  "identity": "/Users/YOU/.ssh/your-key",
  "localName": "laptop",
  "model": "Mac14,7"
}
```

The shortcut ID and set of addresses must match the saved device. Use `"backup": ""` if there is only one address. For SSH, Sideport tries `primary` first. It uses the first reachable SSH port, not a second login attempt if verification or authentication fails.

**`known_hosts`** must pin the verified public SSH host key under the `primary` name. Use OpenSSH's known_hosts format, for example:

```text
laptop.example.ts.net ssh-ed25519 REPLACE_WITH_VERIFIED_PUBLIC_HOST_KEY
```

Both routes use that one pinned alias. Each physical machine should have a unique host key. If a key changes, stop and verify the replacement independently before editing the pin. Don't turn off host key checking.

## Check readiness

```sh
sideport check laptop
```

The command reports the login/lock state and the first Aside browser profile it can see. An open connected Aside profile is needed for browser calls. Native app automation requires an unlocked desktop and normal macOS and Aside permissions. A status check does not guarantee that the next action will be allowed.

## Choose your interface

For a trusted MCP client, copy the entries you need from [mcp.example.json](mcp.example.json). Set the absolute local CLI path and shortcut ID. Run one persistent stdio process per toolset for multi-step work:

```sh
sideport mcp-browser laptop
sideport mcp-computer laptop
```

For a single call, pipe JavaScript on standard input. Each command starts a new session:

```sh
printf '%s\n' 'console.log((await listBrowserTabs()).length)' | sideport browser laptop
printf '%s\n' 'var app = await computer.getApp({name:"Finder",access:"read",query:"FinderWindow"})' | sideport computer laptop
```

`sideport ask laptop` takes a plain-language task on standard input. It runs a guarded Aside task on the remote Mac and can incur normal model usage. Never put secrets in scripts or prompts.

## Trust and removal

These are real apps and signed-in sessions. Browser tools can include delegation and memory access. The native tools can access apps permitted by Aside, and the SSH account itself is not sandboxed by Sideport. Computer calls can write returned screenshots to private temporary files. Review clients and permissions before enabling any tool.

To unpair, stop active sessions, remove the client entries and remove Sideport's `agent.json` and `known_hosts` if no longer needed. Revoke SSH access on the remote Mac separately if intended. Removing a shortcut alone does not revoke an SSH key.
