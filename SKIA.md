# The skia GUI platform (`mred/private/wx/skia/`)

This branch (`skia`) adds a fourth platform to gui-lib, next to `cocoa/`, `gtk/`
and `win32/`. Everything inside a top-level window is drawn by Racket through
racket/draw's `dc<%>` (Cairo today; Skia once racket/draw's Skia backend,
`PLT_DRAW_BACKEND=skia`, is used), in the manner of Avalonia or Flutter. The OS
only provides top-level windows, input, the clipboard and the event loop,
through a small *host* interface. Unmodified `racket/gui` programs (the class
layer in `mred/private/*.rkt`, the wxme editor, framework, applications) run on
it.

## Selecting it

`mred/private/wx/platform.rkt` uses the skia platform when
`(system-type 'os*)` is `'ios`, or when the environment variable
`PLT_GUI_BACKEND=skia` is set when `racket/gui` is instantiated. Otherwise the
native platform is used, unchanged.

The host is chosen by `PLT_SKIA_HOST` (`cocoa`, `ios`, `headless`), else by OS:
macOS uses `cocoa`, iOS `ios`, anything else `headless`.

```sh
# a visible window on macOS
PLT_GUI_BACKEND=skia racket hello.rkt
# no window at all (frames render to bitmaps; for tests)
PLT_GUI_BACKEND=skia PLT_SKIA_HOST=headless racket hello.rkt
```

Other environment variables: `PLT_SKIA_TRACE=1` prints every host event as it is
dispatched; `PLT_SKIA_CONTROL_FONT` overrides the control font face;
`PLT_SKIA_HEADLESS_SIZE=WxH`, `PLT_SKIA_HEADLESS_SCALE` and `PLT_SKIA_DARK=1`
configure the headless screen.

## Design

```
racket/gui (mred/private/*.rkt, wxme)          unchanged
  wx/platform.rkt  --(ios or PLT_GUI_BACKEND)-->  wx/skia/platform.rkt
  wx/common/*  (queue, backing-dc, canvas-mixin, timer, clipboard, cursor, ...)  shared, unchanged
  wx/skia/
    window.rkt   wx window% (the protocol of cocoa/window.rkt), owning views
    view.rkt     a rectangle tree: the stand-in for NSView / GtkWidget
    surface.rkt  per top-level window: renders the view tree into one bitmap,
                 presents it through the host, dispatches input (hover, mouse
                 capture, popups; keyboard focus is in the frame)
    frame.rkt dialog.rkt panel.rkt group-panel.rkt tab-panel.rkt canvas.rkt
    dc.rkt (backing-dc% over a bitmap) item.rkt button.rkt check-box.rkt
    radio-box.rkt choice.rkt list-box.rkt message.rkt slider.rkt gauge.rkt
    menu.rkt (menu data + in-window menu bar and popup menus) popup.rkt
    scrollbar.rkt theme.rkt (Fluent light/dark) clipboard.rkt cursor.rkt
    printer-dc.rkt procs.rkt
    host.rkt           the host interface (host<%>, host-window<%>, hevent)
    the-host.rkt       picks the host
    host-cocoa.rkt     macOS: NSApplication/NSWindow via ffi/unsafe/objc
    host-ios.rkt       iOS: over the UIKit shim in racket-mobile/ios-app/RacketHost.m
    host-headless.rkt  no OS; input is injected (testing.rkt)
```

* **Views instead of native widgets.** Each wx object creates one or more
  `view%`s (outer frame, content/client view, scroll bars) exactly where the
  Cocoa backend creates NSViews, so `window%`, `panel-mixin`, `canvas%` etc.
  follow `cocoa/*.rkt` method for method. That file set is the reference for the
  protocol the mred layer expects (sizes, `get-client-size`, `set-size`, `show`,
  `enable`, focus, `on-event`/`on-char` dispatch through `pre-on-event` /
  `pre-on-char`, `refresh`, `get-dc`, ...).
* **One bitmap per top-level window.** A surface renders its whole view tree
  (each view clipped to its bounds, drawn with a `bitmap-dc%`) when something
  invalidated it, as a `'refresh` event in the window's eventspace, and hands
  the bitmap to the host. Canvases keep using `common/backing-dc.rkt` and
  `common/canvas-mixin.rkt`; their backing bitmap is composited into the frame
  bitmap. Only whole-window redraws are done at the moment.
* **Input.** Hosts call a per-window handler with `hevent`s (possibly in atomic
  mode, e.g. from inside `sendEvent:`); the surface queues them into the
  window's eventspace, where it hit-tests the views, tracks hover and mouse
  capture, synthesizes `enter`/`leave`, and delivers `mouse-event%` /
  `key-event%` through the same `definitely-wants-event?` /
  `dispatch-on-event` / `dispatch-on-char` path as the Cocoa backend. The wheel
  becomes `wheel-up`/`wheel-down` key events, as elsewhere. Controls implement
  their own behaviour in `handle-mouse` / `handle-key`, after mred's
  pre-handlers had their chance. Focus traversal (Tab, arrows, default
  buttons, Escape in dialogs, menu shortcuts via keymaps) is mred's own.
* **Per-window state only.** Focus, hover, capture, popups and the frame bitmap
  belong to a frame/surface; the only process-wide objects are the host (like
  NSApp) and the read-only theme.
* **Menus** are data (`menu%`, `menu-item%`, `menu-bar%`) shown in-window: a
  frame's menu bar is drawn at the top of the frame (its height is part of the
  frame, not of the client area), and menus, popup menus and choice/combo lists
  are overlays that take the window's input while open. `on-demand` runs when a
  menu is opened.
* **Dialogs.** Message boxes, `get-text-from-user`, color and font dialogs are
  racket/gui's own implementations over `dialog%`; the file dialogs are
  racket/gui's own `path-dialog%` (the `'common` style).
* **Internal method names** are local member names (`local.rkt`) so they cannot
  collide with methods that the mred layer or applications define on subclasses.

### The host interface (host.rkt)

`host<%>`: `start!`, `make-window`, `screen-size`, `screen-origin`,
`screen-count`, `backing-scale`, clipboard text and bitmap, `bell`,
`has-hover?`, `mouse-position`, `dark-mode?`, `single-surface?` (all windows
share one screen, as on iOS), `show-keyboard`, `wake!`.

`host-window<%>`: `show`, `set-title`, `set-client-size` / `get-client-size`,
`set-position` / `get-position` (client top-left, screen points, y down),
`get-backing-scale`, `present` (a racket/draw bitmap at the backing scale),
`activate`, `set-min-size` / `set-max-size`, `set-cursor` (a symbol), minimize /
maximize / fullscreen, `destroy`. Input flows the other way as `hevent`s
(`mouse-down` `mouse-up` `mouse-move` `mouse-leave` `wheel` `key-down` `key-up`
`text` `resize` `move` `close` `activate` `deactivate` `expose` `scale`).

`present` reads the pixels of the bitmap: through the Cairo image surface when
there is one (no conversion, BGRA premultiplied), otherwise through
`get-argb-pixels`, so it works with both draw backends. A Linux host is one more
`host-*.rkt` implementing these two interfaces, plus a line in `the-host.rkt`.

### macOS host

`host-cocoa.rkt` integrates with the scheduler exactly like `cocoa/queue.rkt`
(pipe + CFSocket run-loop source, `unsafe-set-sleep-in-thread!`,
`nextEventMatchingMask:` from Racket's event loop; `sendEvent:` runs in atomic
mode and the view only queues work). Each window is an NSWindow whose content
view is a flipped, layer-backed NSView; `present` makes a CGImage from the frame
and sets it as the layer's contents. A small application menu (Hide, Quit)
is installed; the program's menus are in its windows.

## Tests

`gui-test/tests/racket/gui/skia/` (run with `raco test`): the tests require
`harness.rkt` first, which selects the skia platform, the headless host and
racket/draw's Skia backend (the primary configuration; set
`PLT_DRAW_BACKEND=native` to run them on Cairo), and moves preferences to a
private home directory. They drive windows with
`mred/private/wx/skia/testing.rkt` (`find-skia-window`, `skia-click`,
`skia-mouse`, `skia-key`, `skia-type`, `skia-wheel`, `skia-close`,
`skia-resize`, `skia-snapshot`, `skia-pixel`, `pump-events`); programs run in
their own eventspace (`run-program`) so modal dialogs and programs with their
own event loops can be driven.

| file | covers |
|---|---|
| hello-test | the M1 program: window, pixels of a canvas, button clicks, press-and-drag-off |
| input-test | canvas mouse events and coordinates, capture, enter/leave, focus on click, keys with modifiers, wheel, Tab, resize/on-size, close box |
| text-field-test | typing, key and drag selection, Cmd-A/C/X/V and the clipboard, Enter, Tab between fields |
| form-test | samples/form.rkt: text field, choice popup, radio box, group box, check boxes, list box, tab panel, slider, gauge, menu bar (click and shortcut), modal message box |
| controls-test | Tab/Shift-Tab/Space/arrows over controls, focus rings, disabled controls, list-box extended selection, double click, columns and headers, popup-menu on a canvas, scrolling panel, combo-field% |
| dialogs-test | message-box, get-text-from-user, color and font dialogs, get-file (path-dialog%) |
| games-test | games/mines, same, lights-out, blackjack (pasteboard cards with animation) |
| apps-test | the guide's hello, the canvas sample, a text% notepad, pict, 2htdp/universe big-bang, slideshow, plot-frame |
| drracket-test | DrRacket starts, runs a typed program (Cmd-R), evaluates in the REPL, opens a menu |
| present-cocoa-test | macOS: both ways of turning a frame into a CGImage give the same pixels |
| live-cocoa-test | macOS, `PLT_SKIA_LIVE=1` only: real NSEvents to a visible window (click, typing) |

## Metrics (`PLT_SKIA_METRICS=<file>`)

`wx/skia/metrics.rkt` records responsiveness and memory when the environment
variable `PLT_SKIA_METRICS` names a file (read once, when racket/gui loads; off
by default, when each hook is a test of one boolean). It works with every host
(cocoa, headless, ios): input is timed where a host hands an event to a window
(`surface%`'s `host-event`), frames where the surface renders and calls the
host's `present`. The file gets JSON lines, appended. Times are milliseconds on
one monotonic clock, `t` = ms since racket/gui loaded (`start` gives the offset
to process start where the OS reports it). Summarize with
`racket gui-test/tests/racket/gui/skia/metrics-report.rkt [--json] <file>...`
(p50/p95/p99 input-to-present latency overall and per event kind, frame-time and
interval percentiles, frames over 8.3/16.7 ms, hitches over 50/100 ms, time to
first frame and to interactive, peak RSS/footprint/Racket memory, GC ms).

| `ev` | fields |
|---|---|
| `start` | `t`=0, `pid`, `os`, `arch`, `vm`, `since_process_start_ms` (ms from process start to this record: iOS host `app_elapsed_ms` = since `main()`; macOS `proc_pid_rusage` start time; Linux `/proc/self/stat`; null if unknown), `wall_ms` (epoch ms), `host` (`PLT_SKIA_HOST` or `"default"`), `draw_backend` (`PLT_DRAW_BACKEND` or `"default"`) |
| `mem` | every second and at exit: `t`, `rss_kb` (resident size: `task_info(MACH_TASK_BASIC_INFO)` on macOS/iOS, `/proc/self/statm` on Linux), `footprint_kb` (macOS/iOS physical footprint, what iOS's memory limit counts; null elsewhere), `racket_kb` (`current-memory-use`), `gc_ms` (`current-gc-milliseconds`, cumulative), `cpu_ms` (`current-process-milliseconds`) |
| `frame` | one per presented frame: `t` (render start), `win` (window id), `title`, `w`, `h` (points), `render_ms` (drawing the view tree into the window bitmap), `present_ms` (the host's present: CGImage + layer contents on macOS; pixel copy or Metal draw + drawable present on iOS; nothing headless), `frame_ms` (= render + present), `since_prev_ms` (from this window's previous present to this one, null for its first), `late_16`/`late_8` (`frame_ms` over 16.7 / 8.3 ms) |
| `input` | one per input event (`kind`: `mouse-down` `mouse-up` `mouse-move` `wheel` `key-down` `key-up` `text`), written when it is resolved: `id`, `t` (reached the platform), `dispatch_ms` (until the program's handlers returned), `present_t` (when the host's present returned for the first frame whose rendering started after the dispatch finished), `latency_ms` (= `present_t` - `t`, "input to photon" as far as the process can see it). Events that led to no frame within 2 s have `present_t` and `latency_ms` null |
| `first-frame` | `t`, `since_process_start_ms`: the first frame presented |
| `interactive` | `t`, `since_process_start_ms`: the first moment after the first frame when every Racket thread was idle (`system-idle-evt`) |
| `note` | `t`, `what`, plus free-form fields (e.g. the iOS app runner's app launches) |

Caveats: "present returned" is not the moment the pixels reach the glass (the
compositor adds up to a frame); an input whose handler changes nothing still
resolves with the next frame of its window (drawn for another reason), so
per-kind numbers for `mouse-move` are an upper bound on what the user sees.

## Status

**M1** (`v0.1.0-wx-skia-m1`): `PLT_GUI_BACKEND=skia racket hello.rkt` shows a
live macOS window (message, button, canvas); headless host and tests.

**M2** (`v0.2.0-wx-skia-m2`): all controls of the task list (frame, dialog,
panel, group and tab panels, canvas and canvas panel, button, check box, radio
box, choice, list box with multiple/extended selection and columns, message,
slider, gauge, text fields and editor canvases, combo fields, in-window menu
bar and popup menus), keyboard focus and traversal, clipboard, the standard
dialogs; `samples/{hello,form,canvas}.rkt` (only the require changed; form.rkt
also had its harness-only `set-callback!` replaced by a tab-panel callback),
games (mines, same, lights-out, blackjack), a big-bang world, slideshow,
plot-frame, and DrRacket, all driven by headless scripted tests.

Test counts (2026-09-25): 180 headless checks pass with `PLT_DRAW_BACKEND=skia`
(racket/draw on Skia, Cairo not loaded) and the same 180 with the Cairo
backend; the live AppKit test (2 checks) passes with both. A live macOS
window was checked by eye with the Cairo backend (M1); Skia-backend frames
were checked by eye from headless snapshots only (the screen was locked
during the later live runs, which the AppKit tests do not need).

## Limits (current)

* Whole-window redraw on every change; no dirty rectangles, no GPU surface yet
  (the frame is a raster bitmap copied into a CGImage).
* IME: no marked text / composition yet (committed text arrives as `text`
  events); dead keys produce no key event.
* No drag-and-drop of files, no native file/print dialogs, no OpenGL
  (`make-gl-bitmap` and `'gl` canvases raise `exn:fail:unsupported`).
* Printing writes a PDF to the temporary directory (logged on `racket/gui`).
* Image cursors show the arrow; only the standard cursor shapes are mapped.
* Live window resizing on macOS shows the last frame until the resize ends.
* Clipboard: text only across processes; other types (e.g. editor snips)
  stay in-process. No clipboard bitmaps on macOS yet.
* Frames render in a Racket thread of their own (so that programs animating
  inside a callback are seen); a render waits up to 100 ms for a canvas that
  is drawing into its backing store.
* The iOS host is written against the UIKit shim's protocol but not yet run
  on a simulator or device; it polls the shim's event queue every 8 ms.
* No native menu bar on macOS: menus are in the window; the application menu
  only has Hide and Quit.
* No tooltips, no accessibility tree yet (PLAN.md Track A).
* View-tree changes are not locked against the render thread: a rapid
  `set-size`/`show` may be seen half-applied for one frame (the next render
  corrects it).
* The render thread waits for canvases only between the backing dc's
  `suspend-flush` and `resume-flush`; a program drawing directly on a canvas's
  dc outside `on-paint` may be presented mid-drawing.

## Upstream files touched

* `gui-lib/mred/private/wx/platform.rkt`: platform selection (a second runtime
  module path for `wx/skia/platform.rkt` and `use-skia-platform?`).

The other `(system-type)` cases in `mred/private/*.rkt` and `wxme/` were
checked: they select OS conventions (shortcut prefixes, margins, key bindings,
the Mac list-box wheel), not a backend, so they are unchanged and the skia
platform follows the conventions of the OS it runs on. `graphical-system-type`
returns `'skia`.

Everything else is new: `gui-lib/mred/private/wx/skia/`,
`gui-test/tests/racket/gui/skia/`, this file.

## Rebasing on upstream

`upstream` is racket/gui (push disabled). To move to a new upstream commit or tag:

```sh
git fetch upstream
git rebase upstream/master        # or a release tag
```

Conflicts can only arise in the files listed above. After rebasing, check that
the platform protocol did not change: compare the methods defined in
`wx/cocoa/*.rkt` (and the names in `wx/platform.rkt`'s `define-values`) with
the skia implementation, then run `raco setup -D -l racket/gui mred` and
`raco test gui-test/tests/racket/gui/skia`.
