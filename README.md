[![Sideport: Your other Mac, one click away. Apple Screen Sharing from your menu bar or Terminal.](docs/preview.png)](https://texseractrum.github.io/sideport/)

<p align="center"><strong><a href="https://github.com/Texseractrum/sideport/releases/download/v1.2/Sideport-1.2-signed.zip">Download for Mac</a></strong> &nbsp; · &nbsp; <a href="https://texseractrum.github.io/sideport/">Try the menu</a> &nbsp; · &nbsp; <a href="#quick-start">Setup</a> &nbsp; · &nbsp; <a href="#command-line">CLI</a> &nbsp; · &nbsp; <a href="AGENTS-SETUP.md">Agent &amp; MCP guide</a></p>

# Sideport

**Sideport is a macOS menu bar shortcut for Apple Screen Sharing.** Save a Mac once, then Option-click the menu bar icon to open it. At home it can use a local hostname; away from home it can try a second address, such as a Tailscale hostname. Both routes can request High Performance with one virtual display.

Sideport uses Apple's built-in viewer. You don't need a Sideport account, a cloud relay, an agent, or another copy of Sideport on the remote Mac.

## Quick start

1. **On the Mac you want to reach**, open System Settings › General › Sharing. Turn on [Screen Sharing](https://support.apple.com/guide/mac-help/turn-screen-sharing-on-or-off-mh11848/mac) for your account. Keep both Macs on a trusted network or private VPN.
2. **On the Mac you're using** (Apple silicon, macOS 14 or later), [download Sideport 1.2](https://github.com/Texseractrum/sideport/releases/download/v1.2/Sideport-1.2-signed.zip). Unzip it, move `Sideport.app` to Applications, and open it. Allow Local Network access if prompted and needed.
3. **Click +** in the menu bar panel. Name your Mac `Studio`, for example, and enter its address, such as `studio.local`. Optionally add a Tailscale hostname or IPv4 address as the backup. Save the shortcut and click **Connect**. Apple handles sign-in and lock prompts.

> **First launch:** The app and CLI are Developer ID signed and timestamped, but **not notarized**. Gatekeeper may block the download. Check the [release and SHA-256 checksum](https://github.com/Texseractrum/sideport/releases/tag/v1.2) and [Apple's safety guidance](https://support.apple.com/en-us/102445). If in doubt, [build from source](#build-from-source) instead.

### Using the menu

- **Option-click** the menu bar icon to open your first Mac directly. To change the favorite, open another device's `…` menu and choose **Use for Option-click**.
- **Click** the icon to see saved Macs and their routes. Sideport checks the first address, then the backup if needed. A green dot means TCP port 5900 responded, not that you're authenticated. Use `…` to pick an address manually.
- **High Performance** requests one virtual display by default on both routes. On compatible Macs this can blank the remote physical display while you're connected. Turn it off under **Edit device** to let Screen Sharing ask instead. See [Apple's requirements](https://support.apple.com/guide/mac-help/screen-sharing-type-options-on-mac-mchl1883115d/mac).
- Use the **gear** for refresh, device management, launch at login and quit. Opening Sideport again in Finder also brings back the device manager.

## Command line

The CLI is inside the app. After moving the app to `/Applications` or `~/Applications`, create a shortcut in your home directory. This won't overwrite an existing command:

```sh
app=/Applications/Sideport.app
[ -d "$app" ] || app="$HOME/Applications/Sideport.app"
mkdir -p "$HOME/.local/bin"
test -x "$app/Contents/MacOS/sideport-cli" && ln -s "$app/Contents/MacOS/sideport-cli" "$HOME/.local/bin/sideport"
export PATH="$HOME/.local/bin:$PATH"
sideport help
```

If `~/.local/bin` isn't already in your PATH, add the `export` line to your shell profile. Use the ID from `sideport list` in place of `studio`:

```sh
sideport list             # Names, IDs, addresses and capabilities
sideport status studio    # Check which route responds
sideport connect studio   # Open Apple Screen Sharing
sideport file studio      # Print the path to the .vncloc connection file
```

Omit the ID on `status`, `connect` or `file` to use your first shortcut. A connection file contains a host and optional display settings, never a username or password.

### Optional automation

You can separately pair one trusted Mac running Aside for browser and native app tools over SSH, including persistent MCP sessions. **Adding a screen shortcut does not grant agent access.** These tools operate on real signed-in apps. Read the [setup and trust model](AGENTS-SETUP.md) before enabling them.

## Build from source

Use an Apple silicon Mac, a native arm64 shell and recent Xcode command line tools with a macOS 14 or newer SDK. No package manager or third-party Swift dependencies are needed.

```sh
git clone https://github.com/Texseractrum/sideport.git
cd sideport
./build.sh
./Tests/run.sh
open build/Sideport.app
```

The script builds the icon, menu app and CLI, then ad-hoc signs and verifies `build/Sideport.app` for local use. Move the app to Applications before setting up the CLI or login item. The tests use an isolated temporary directory, not your saved devices.

<details>
<summary>Signing a distribution build</summary>

Use your own Developer ID Application identity in Keychain:

```sh
SIDEPORT_SIGN_IDENTITY='Developer ID Application: Your Name (TEAMID)' ./build.sh
```

The script enables hardened runtime and checks the signatures and secure timestamps on the app and CLI. It does not export a key or submit the build for notarization. If timestamping fails, check access to Apple's timestamp service and rebuild. Don't distribute a failed build.

</details>

## Privacy and troubleshooting

- **What stays local?** Sideport stores shortcuts and generated `.vncloc` files under `~/Library/Application Support/Sideport/`. For compatibility it can use a pre-existing `ScreenHop` folder if the new one is absent. The app keeps the original bundle identifiers for upgrades. No Sideport listener, network-wide discovery or analytics service runs in the background.
- **Not responding?** Check power, Local Network permission, Screen Sharing access and any VPN. Enter just a hostname or IPv4 address, not a URL, username or port. Try the same address in Apple's Screen Sharing app. Don't forward Screen Sharing or SSH ports to the public internet.
- **High Performance unavailable?** Both Macs need compatible hardware and software, and the network must support the connection. Turn it off for this shortcut and try Standard in Apple's viewer.
- **Removing Sideport?** Disable launch at login, quit the app, and remove the app and any symlink you created. Delete the support directory only if you no longer need your saved devices. This does not disable sharing or remove SSH access on another Mac.

[Report a bug](https://github.com/Texseractrum/sideport/issues) with your macOS version, Sideport version and steps to reproduce. Redact hostnames, addresses, usernames and keys. Never attach your support folder or connection files.
