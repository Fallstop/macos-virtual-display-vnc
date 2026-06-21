# Virtual Display VNC (macOS)

> **Proof of concept.** A small macOS GUI tool that starts a **VNC server on an
> off-screen virtual display** - your real screen is never shared. It creates a
> headless display via Apple's *private* `CGVirtualDisplay` API and serves it
> with a patched [macVNC](https://github.com/LibVNC/macVNC). Built and tested on
> macOS 26 (Apple Silicon). The private API is undocumented and may change
> between macOS releases.

Defaults: **1620 × 2160** (portrait, e.g. reMarkable Paper Pro), port **5900**,
**no password** (leave the password field blank to serve without authentication;
type one in to require it). Resolution/port/password are editable in the window.

```
VirtualVNC.app
 ├─ SwiftUI window - Start/Stop, status, permission helpers
 ├─ in-process     - CGVirtualDisplay creates the off-screen display
 └─ child process  - patched macVNC serves that display on :5900
```

## Build

Requires the Xcode command-line tools, Homebrew, and `cmake`.

```bash
brew install libvncserver        # one-time dependency
./make-signing-identity.sh       # one-time: stable local signing identity (see below)
./build.sh                       # produces ./VirtualVNC.app
open VirtualVNC.app
```

`build.sh` builds the patched macVNC, compiles the SwiftUI + Objective-C app,
embeds macVNC inside the bundle, and code-signs it.

### Why the signing identity matters

macVNC runs as a child of VirtualVNC, so macOS attributes its Accessibility and
Screen Recording checks to **VirtualVNC** (the responsible process) - those are
the permissions you grant. TCC ties a grant to the app's code signature. With
**ad-hoc** signing the signature changes on every rebuild, silently invalidating
the grant (the toggle still shows "on" but no longer matches). `make-signing-identity.sh`
creates a stable local self-signed identity so the grant survives rebuilds. It's
local-only and reversible (`security delete-certificate -c "VirtualVNC Local Signing"`).

## Use

1. Open the app, adjust resolution / port / password if you like, click **Start**.
2. **First run only:** grant two permissions to **“VirtualVNC”** (not macVNC):
   - **Accessibility** - clicking Start shows the prompt; enable VirtualVNC.
   - **Screen Recording** - macVNC's first capture triggers this prompt; enable
     VirtualVNC. The app has buttons that jump straight to each pane.

   If you previously granted an **ad-hoc** build, first remove the stale
   `VirtualVNC` / `macVNC` rows from both panes (select, press **–**), since they
   no longer match. Then click **Start** again.
3. Connect any VNC client to `vnc://localhost:5900` (no password by default).

## Remote access (e.g. 10.11.99.1)

The server binds **all interfaces** (`0.0.0.0` + IPv6) on port 5900, so any host
that can route to this Mac - such as `10.11.99.1` over a USB/edge link - can
connect to `vnc://<this-mac-ip>:5900` with no extra config.

The one thing in the way is the macOS application firewall, which would
otherwise pop an "allow incoming connections?" prompt (nobody to click it on a
headless link). Pre-authorize macVNC once:

```bash
sudo ./allow-firewall.sh
```

## Notes

- **No auth by default:** an empty password field serves the display with VNC
  security type *None*. Set a password to require authentication. Classic VNC
  auth only uses the first **8 characters** of whatever you type.
- The virtual display exists only while the app runs; quitting removes it.
- Permissions are tied to macVNC's code signature/path inside the bundle.
  Rebuilding may require re-granting them.

## Layout

| Path | What |
|------|------|
| `app/App.swift` | SwiftUI UI + process/lifecycle controller |
| `app/VirtualDisplay.{h,m}` | In-process `CGVirtualDisplay` wrapper (private CoreGraphics API) |
| `third_party/macVNC/` | Upstream macVNC + patch adding `-displayid` / `-rfbport` / `-passwd` |
| `build.sh` | Builds macVNC, compiles the app, embeds + signs the bundle |

### macVNC patch

Upstream macVNC already uses ScreenCaptureKit and can pick a display by index.
The patch (`third_party/macVNC/src/mac.m`) adds three flags so the GUI can drive
it deterministically:

- `-displayid <id>` - bind to an exact `CGDirectDisplayID` (robust against index
  races when the virtual display appears), instead of a positional index.
- `-rfbport <port>` - set the listen port.
- `-passwd <password>` - require VNC password auth.
- a stride-correct frame copy (honours `CVPixelBufferGetBytesPerRow`).

See [`third_party/macVNC/MODIFICATIONS.md`](third_party/macVNC/MODIFICATIONS.md)
for details.

## License

GPL-2.0, to match the vendored [macVNC](https://github.com/LibVNC/macVNC) it
builds on. See [`LICENSE`](LICENSE).

- **macVNC** - © Christian Beier and contributors; itself derived from OSXvnc
  (© 2001 Dan McGuirk) and the original Xvnc / `libvncserver` lineage (© AT&T
  Laboratories Cambridge). GPL-2.0.
- The `CGVirtualDisplay` interface used in `app/VirtualDisplay.m` is a private,
  undocumented Apple API; this project only *declares* the bits it calls.

Provided as-is, with no warranty, as a proof of concept.
