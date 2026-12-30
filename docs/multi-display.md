# Multi-display behavior

Where the island lives, and what happens when displays come and go.

## Choosing a display

**Menu Bar → Display** offers **Automatic** plus every connected display by
name. The choice is stored by the display's CoreGraphics UUID, which survives
reconnects and reboots, and takes effect on the next screen-parameters change.

- **Automatic** prefers the first screen with a hardware notch, then the main
  screen, then any screen.
- **A specific display** wins while it is connected. When it is unplugged the
  island quietly falls back to Automatic; the choice is kept and applies
  again when the display returns.

## Hot-plug, wake and clamshell

Screen changes are event-driven (`NSApplication.didChangeScreenParameters`),
never polled:

- **Hot-plug / unplug:** every such change re-resolves the island's screen and
  repositions the panel, the AI pill, the recorder panels and the FreeFlow
  settings panel. The fullscreen watcher re-checks the new screen.
- **Wake from sleep:** Mochi also repositions on `didWake`, and once more
  after a short settle delay, because the display set right after wake can
  still be the pre-sleep one while the real reconfiguration lands a beat
  behind it.
- **Clamshell:** closing the lid removes the built-in display. If it was the
  chosen (or Automatic) screen, the island moves to the external display; if
  it was chosen explicitly, the choice resumes when the lid opens.
- **Recorder:** a recording whose display disappears stops and keeps what it
  captured (`sourceLost`).

### Transient empty display sets

During these transitions macOS can briefly report no resolvable screen.
Resolution then yields `nil` rather than a stale screen — including ignoring
a stale "main" screen handed in alongside an empty screen list — and the
controller retries repositioning a couple of times, 300 ms apart. A real
screen-change notification always repositions too, so a missed transient
cannot strand the island permanently.

## Known limitations

- **Identical docks:** two displays reporting the same UUID (some identical
  USB-C docks) resolve to the first one the system lists.
- **Virtual displays** without a CoreGraphics UUID can only be reached via
  Automatic (notch-first, then main), never as an explicit choice.
- The island follows the *resolved* screen, not the screen of the cursor or
  the frontmost app.
