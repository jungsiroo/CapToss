<img src="docs/icon.png" width="96" alt="">

# CapToss

**English** | [한국어](README.ko.md)

Toss screenshots and files from your Mac's notch straight to an SSH host.

When you work in a remote shell (for example Claude Code over SSH), a screenshot taken on your laptop can't be pasted into the remote session. CapToss fixes that: hover the notch, paste or drop, and the file is uploaded and its **remote path is put on your clipboard**, ready to paste into the terminal.

![CapToss tray](docs/tray.png)

## How it works

1. Move the pointer onto the notch (or drag a file to it). The tray opens.
2. Press `⌘V` to send the clipboard (a `⌃⇧⌘4` screenshot, a copied file), or drop files/folders.
3. The file lands in a folder on the remote host (default `/tmp/captoss`) and the remote path is copied.
4. `⌘V` in your SSH session.

On displays without a notch, the hot zone is a thin strip at the top centre of the screen.

## Requirements

- macOS 13 or later
- A host you can reach with plain `ssh <host>` **without a password prompt** (key or agent auth)
- A POSIX shell on the remote (Linux, macOS, BSD)

CapToss shells out to the system `ssh`, so anything in `~/.ssh/config` applies: aliases, `ProxyJump`, `ProxyCommand`, Tailscale names, `IdentityAgent`, `ControlMaster`. No Tailscale or any particular network is required, and nothing needs to be installed on the server.

## Build

Only the Xcode Command Line Tools are needed.

```sh
scripts/build-app.sh --run       # builds build/CapToss.app (ad-hoc signed) and launches it
scripts/build-app.sh --install   # same, but installs to /Applications
```

### Release builds and Gatekeeper

`scripts/build-app.sh --zip` writes `build/CapToss.zip`. Without an Apple Developer ID the app is only ad-hoc signed, so a downloaded copy is blocked by Gatekeeper until its quarantine flag is cleared:

```sh
xattr -dr com.apple.quarantine /Applications/CapToss.app
```

To ship a build that opens normally, set `SIGN_IDENTITY` (a Developer ID Application certificate) and `NOTARY_PROFILE` (a `notarytool` keychain profile) when running the script; it then signs with the hardened runtime, notarizes and staples.

Building from source avoids all of this.

## Setup

Pick a host from the tray (it lists the `Host` entries in `~/.ssh/config`) or from the menu bar icon.

## Settings

Menu bar icon, or the gear in the tray:

| Setting | Default | Notes |
| --- | --- | --- |
| Host | none | Any `ssh` destination |
| Remote folder | `/tmp/captoss` | Created with mode 700; `~/…` is relative to the remote home |
| Auto-clean | 1 day | On each upload, removes CapToss uploads (`ct-*`) older than this from the remote folder |
| Launch at login | off | |

## Command line

```sh
CapToss.app/Contents/MacOS/CapToss --send shot.png [--host myhost]   # prints the remote path
CapToss.app/Contents/MacOS/CapToss --paste                           # uploads the clipboard
```

## Notes

- Uploaded names are made ASCII and shell-safe: `ct-MMdd-HHmmss-<name>`.
- Folders are sent with `tar`.
- If no connection sharing is configured for the host, CapToss keeps its own `ControlMaster` socket for 10 minutes so repeat uploads are instant.
- The app is not sandboxed (it needs to run `ssh` with your config and keys).

## License

MIT. See [LICENSE](LICENSE).
