# Touch control scheme (RTS on a touchscreen)

The hard part of this port is **not** the build — it's mapping a mouse+keyboard RTS onto
touch. Stratagus/Wargus assumes left-click (select/command), right-click (move/attack in
some configs), drag box-select, screen-edge map scroll, and many keyboard hotkeys.

## Reference behaviors to study
- Vita port (`Northfear/stratagus-vita`): gamepad -> cursor + buttons mapped to L/R click,
  team-select via L1+Dpad, etc.
- drodin Android port: 'Menu' button overlay + long-press for on-screen keyboard.

## Proposed mapping (v1)

| Gesture / control            | Engine action                                      |
|------------------------------|----------------------------------------------------|
| Single tap                   | Left-click at point (move cursor + click)          |
| Tap-drag (one finger)        | Box select (left-button drag)                      |
| Two-finger tap               | Right-click at point                               |
| Long-press                   | Right-click at point (alt; configurable)           |
| Two-finger drag              | Scroll map (no click)                              |
| Pinch                        | (reserved; engine has no zoom — map to scroll)     |
| On-screen D-pad / nub        | Continuous map scroll (reuse JoyStickView.swift)   |
| Command button bar (bottom)  | Synthesize the relevant hotkey (Move/Attack/Stop/  |
|                              | Patrol/Build/etc.) into SDL key events             |
| Group buttons (1-4)          | Ctrl+N to set, N to recall (named groups)          |
| Menu button                  | Esc / open menu                                     |
| Keyboard toggle              | Show iOS keyboard for text (save names, cheats)    |

## Implemented (v1) — engine-side, cross-platform

Decision: implemented **in the engine** (`engine/src/video/sdl.cpp`, `[stratagus-ios patch]`,
guarded by `STRATAGUS_TOUCH_INPUT` = iOS now, `__ANDROID__`-ready) rather than via a UIKit
overlay. Rationale: one coordinate space, direct access to the engine's `InputMouse*` and
viewport scrolling, and it serves a future Android build too. (Research finding: the
upstream engine has **no** native touch/gesture code — mobile relies entirely on SDL's
automatic touch->mouse synthesis for left-click; there was no Android gesture layer to copy,
so we borrow the general RTS-touch convention below.)

How it works: SDL's built-in touch->mouse synthesis is disabled
(`SDL_HINT_TOUCH_MOUSE_EVENTS=0`); we handle raw `SDL_FINGER*` events in `HandleFingerEvent`
and push synthetic SDL mouse/key events (so guichan widgets see them too) / drive
`CViewport::Set` for scroll.

**Coordinate mapping (the subtle part — see PATCHES.md).** SDL's renderer installs an event
watch (`SDL_render.c`) that, *before our handler runs*, rewrites `tfinger.x/y` to be
normalized **within the letterboxed viewport** (the game area, not the whole window). The
same watch re-converts any mouse event we push (window->logical). So the correct path is:
treat `tfinger` as viewport-normalized -> logical (`* Video.Width`,
`* Video.Height*VerticalPixelSize`) -> `SDL_RenderLogicalToWindow` -> push in window points
-> the watch's single window->logical conversion lands exactly right. The earlier bug was
double-conversion + treating the viewport-normalized finger as whole-window-normalized,
which gave a position-dependent error (worse the further from a pivot, because the black-bar
width got counted twice). Gesture state machine: drag threshold 2.5% of window, long-press
500 ms.

| Gesture                | Implemented action                                   |
|------------------------|------------------------------------------------------|
| One-finger tap         | Left click (select / press button)                   |
| One-finger double-tap  | Double-click = select all units of that type on screen (free: engine detects two fast clicks via `DoubleClickDelay`) |
| One-finger tap-drag    | Left-button drag (box-select)                        |
| One-finger long-press  | Right click (move / attack) — 500 ms hold; polled per-frame in `WaitEventsOneFrame` since a still finger emits no events |
| Two-finger tap         | Right click (move / attack command)                  |
| Two-finger drag        | Pan the map (viewport follows the fingers)           |
| Three-finger tap       | Escape key (open/close menu, cancel)                 |

**On-screen keyboard (automatic show + Done-button dismiss).** The engine uses the desktop
"text input always on" model (one `SDL_StartTextInput()` at startup). On iOS that early call
runs before the view is first-responder-ready, so the soft keyboard never appears and menu
text fields can't be typed into. Fix (`TouchUpdateScreenKeyboard()`, polled each frame in
`WaitEventsOneFrame`): show the keyboard (`SDL_StartTextInput`) only while a
`gcn::TextField`/`gcn::TextBox` is focused (save name, server address, player name, ...) or
the in-game line editor is active (`KeyState == EKeyState::Input`, i.e. chat); otherwise
`SDL_StopTextInput`. Reads the live focused widget via
`Gui->getTop()->_getFocusHandler()->getFocused()`, so no per-widget hooks. **Showing is gated
on our own intent flag, not on `SDL_IsTextInputActive()`** — SDL's live text-input state flips
transiently while the keyboard animates, and reading it directly suppressed the very first
show (a regression we hit and fixed). Fully automatic — no gesture is spent on it; three-finger
stays Esc.

*Dismissal (the keyboard covers the Save button etc.).* The hidden SDL `UITextField` gets an
`inputAccessoryView` toolbar with a right-aligned **Done** button (the iPad-style dismiss) —
patched into `engine/third-party/SDL/.../SDL_uikitviewcontroller.m`. Tapping **Done**, or
pressing **Return**, calls the weak `Stratagus_RequestKeyboardDismiss()` hook in the engine;
the poll consumes that flag, hides the keyboard, and **latches** the dismissal against the
focused field so it doesn't immediately pop back up. Moving focus to another widget clears
the latch, so the next field still gets a keyboard. (Known minor limitation: re-tapping the
*same* field after dismissing it won't re-show the keyboard until focus changes.)

*Field auto-lift (the field rises above the keyboard).* A field low on the screen (the Save
row, the save-game name) would sit behind the keyboard. Before showing it, the poll feeds the
focused widget's screen rect to `SDL_SetTextInputRect()`, so SDL slides the whole game view up
just enough to keep that field visible and drops it back on dismiss. Works even for the lowest
fields — no app-side scrolling, just the standard SDL hook the engine had never fed (PATCHES.md
item 15).

**Simulator vs device (important).** The iOS Simulator delivers a Mac mouse click as a
`UITouchTypeIndirectPointer` = a **real SDL mouse event** (`which=0`), *not* an `SDL_FINGER*`
event — so single mouse clicks never reach our finger handler. Only the Option-key multitouch
produces **direct** touches our handler sees. Consequences:
- Single-tap accuracy / clicking works in the sim via the real-mouse path (through the
  renderer watch -> accurate).
- **Double-tap** works in the sim (engine-level double-click from two real-mouse clicks).
- **Two-finger** tap/drag work via Option.
- **Long-press** and **three-finger** can NOT be exercised with the Mac mouse (no single/
  triple direct touch) — they need a **real device**. Coded and waiting for M5.

### Still to do (v1.x / later M4)
- On-screen command/hotkey bar (Move/Attack/Stop/Patrol/Build) -> synthesize SDL keycodes.
- Group buttons (1-9).
- Selection precision on small units at phone DPI (magnifier loupe?).
- Tune thresholds on-device; haptic feedback on select/command (app-side UIFeedbackGenerator).
- Verify three-finger Esc opens the in-game menu (vs F10) on device.
- Optional manual keyboard-*show* gesture (e.g. four-finger tap) as a backup if the automatic
  focus detection ever misses a custom text widget. (Dismiss is already covered by the Done
  button / Return.)

---

## Original design notes (superseded by the above for v1)

- A transparent `UIView` overlay above the SDL view holds `UIGestureRecognizer`s and the
  button bar. Recognizers compute a point in the SDL view's coordinate space and inject
  events:
  - Left click:  `SDL_WarpMouseInWindow` + push `SDL_MOUSEBUTTONDOWN/UP` (button left).
  - Right click: same with right button.
  - Box select:  warp to start, button-down; on move warp to current; on end button-up.
  - Map scroll:  feed arrow-key down/up or directly nudge the viewport via the scroll path
    the engine already uses for edge-scroll.
- Hotkey buttons push synthetic `SDL_KEYDOWN/KEYUP` with the right `SDL_Keycode`.
- Coordinate scaling must account for HIGHDPI: SDL window is in pixels, UIKit in points;
  multiply by `nativeScale`.

## Open design questions
- Right-click discoverability: two-finger-tap vs long-press vs a dedicated mode toggle.
- Whether to add a real **zoom** (engine lacks it; would be an engine feature, not just UI).
- Selection precision on small units at phone DPI -> consider a magnifier loupe on press.

These are deferred until M3 (engine running in the simulator); v1 mapping above is the start.
