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

The host is chosen by `PLT_SKIA_HOST` (`cocoa`, `ios`, `gtk`, `headless`), else by OS:
macOS uses `cocoa`, iOS `ios`, Linux (Unix) `gtk` when there is a display
(`WAYLAND_DISPLAY` or `DISPLAY`), anything else `headless`.

```sh
# a visible window on macOS
PLT_GUI_BACKEND=skia racket hello.rkt
# no window at all (frames render to bitmaps; for tests)
PLT_GUI_BACKEND=skia PLT_SKIA_HOST=headless racket hello.rkt
```

Other environment variables: `PLT_SKIA_ANIMATIONS=0/1` (menu fade in/out, dialog
appear/disappear, 100-150 ms; on by default unless the system's Reduce Motion is on,
read with `NSWorkspace accessibilityDisplayShouldReduceMotion` / `UIAccessibilityIsReduceMotionEnabled`;
the headless host counts as reduce-motion; the tests set 0), `PLT_SKIA_NO_ACTIVATE=1` (macOS host: never take the
focus: an accessory application without Dock icon or menu bar, windows ordered in
without becoming key; set by the live tests and the performance harness), `PLT_SKIA_TRACE=1` prints every host event as it is
dispatched; `PLT_SKIA_CONTROL_FONT` overrides the control font face;
`PLT_SKIA_HEADLESS_SIZE=WxH`, `PLT_SKIA_HEADLESS_SCALE` and `PLT_SKIA_DARK=1`
configure the headless screen; `PLT_SKIA_THEME=system|light|dark|classic|high-contrast`
selects the look (see Look and feel; `classic` restores the look before the design tokens). GPU window surfaces (see below) are on by default
on iOS and off by default on macOS (measured: on macOS they cost ~0.5-1 ms per keystroke
and ~190 MB footprint for no gain except scrolling): `PLT_SKIA_GPU=1` turns them on,
`PLT_SKIA_GPU=0` off (CPU frames); `PLT_SKIA_GPU=1` also gives the headless host offscreen Metal frames on
macOS (so tests run the GPU path); `PLT_SKIA_GPU_SYNC=1` waits for the GPU at each
present (so `present_ms` includes GPU time); `PLT_SKIA_METAL_TRACE=1` prints each
Metal present's timing; `PLT_SKIA_METAL_VSYNC=1` turns the Metal layer's display
sync back on; `PLT_SKIA_IOS_FPS` overrides the iOS refresh rate used for pacing.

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
    gpu.rkt      GPU window surfaces: when to use them; racket/draw's GPU API
    metal-cocoa.rkt  macOS: the Metal device/context; per window, GPU presentation
    frame.rkt dialog.rkt panel.rkt group-panel.rkt tab-panel.rkt canvas.rkt
    dc.rkt (backing-dc% over a bitmap) item.rkt button.rkt check-box.rkt
    radio-box.rkt choice.rkt list-box.rkt message.rkt slider.rkt gauge.rkt
    menu.rkt (menu data + in-window menu bar and popup menus) popup.rkt
    scrollbar.rkt tokens.rkt theme.rkt (design tokens, light/dark/high contrast) clipboard.rkt cursor.rkt
    printer-dc.rkt procs.rkt
    host.rkt           the host interface (host<%>, host-window<%>, hevent)
    the-host.rkt       picks the host
    host-cocoa.rkt     macOS: NSApplication/NSWindow via ffi/unsafe/objc
    host-ios.rkt       iOS: over the UIKit shim in racket-mobile/ios-app/RacketHost.m
    host-gtk.rkt       Linux: GTK 3 windows (Wayland or X11) as the window provider only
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
  bitmap.
* **Incremental redraw.** A view reports the area it covers when it changes
  (`set-needs-display`, moves, show/hide, adding/removing subviews, a canvas's
  backing store being flushed); the surface keeps a short list of dirty
  rectangles (merged when they touch; their bounding box beyond six) and
  repaints only those, each clipped, over the bitmap kept from the previous
  frame. Resizes, activation, theme and focus changes repaint everything.
  A canvas reports only the part of its backing store drawn since its last
  flush (`dc.rkt`: the union of the clipping bounds at each drawing operation,
  everything when an operation had no clip or the backing bitmap is new), so an
  editor redrawing one line or its caret repaints that, not the whole canvas
  (`PLT_SKIA_CANVAS_DAMAGE=0` turns this off).
  `PLT_SKIA_FULL_REDRAW=1` turns it off (for comparisons). The host's
  `present` gets the dirty rectangles too: the macOS host shows the frame
  through two alternating IOSurfaces as the layer's contents and copies only
  the dirty rows into the one not on screen (plus what the other received
  since it was last written); Core Animation composites an IOSurface without
  copying it, where a new CGImage per frame cost a ~5 ms commit for a
  1600x1200-pixel window. `PLT_SKIA_PRESENT=cgimage` selects the old CGImage
  path.
* **GPU window surfaces** (macOS and iOS, racket/draw on Skia). The frame
  bitmap is a Skia GPU surface on Metal (racket/draw's `unsafe/skia-gpu.rkt`
  `gpu-bitmap%`), made by the host (`make-frame-bitmap`); the surface renders
  into it exactly as into a CPU bitmap (same dirty rectangles, same
  `bitmap-dc%`), and the host copies it to the screen on the GPU: on macOS the
  dirty rectangles into two alternating IOSurface-backed Metal textures shown as
  the layer's contents (as the CPU path does with IOSurfaces), on iOS the whole
  frame into the `CAMetalLayer`'s next drawable. The frame stays a retained
  offscreen surface (rather than drawing into a drawable) because drawables
  rotate (each would need the dirty regions of the frames it missed) and are not
  readable. Controls, text and editors are rasterized by the GPU;
  canvases keep CPU backing bitmaps (programs read and write them), and only
  the part of a canvas inside the dirty rectangle is uploaded. Everything that
  reads a frame's pixels (tests, snapshots, `get-argb-pixels`) is an explicit
  readback in racket/draw. A partial repaint of a GPU frame goes through
  `call-with-gpu-bitmap-clip`, which keeps the 2-pixel ring around the
  rectangle unchanged (Ganesh skips ordinary clips around rounded-rectangle
  fills whose anti-aliasing reaches a pixel outside them; repeated repaints of
  a control would otherwise darken the pixels at its corners). **Frame pacing**
  (iOS, and macOS with `PLT_SKIA_METAL_PRESENT=drawable`):
  Core Animation takes at most one drawable per display refresh, and a blocked
  `nextDrawable` blocks the OS thread, i.e. every Racket thread; so the host
  reports `present-delay` and the render thread sleeps (a Racket sleep) until
  one refresh after the previous present began, minus its last render time,
  before rendering — frames carry the latest changes and nothing blocks.
  Threading: all Racket threads of a place run on one OS thread, the only user
  of the process's `GrDirectContext` (on iOS, RacketHost.m's helper thread
  hands it over after shader warm-up). Falls back to CPU frames with
  `PLT_SKIA_GPU=0`, the Cairo backend, no Metal device, or when a GPU frame
  cannot be allocated; the headless host is CPU unless `PLT_SKIA_GPU=1`.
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
* **Text input methods.** A key press that is not a shortcut or a special key
  goes through the OS's input system: on macOS the host's view is an
  `NSTextInputClient` (`interpretKeyEvents:`), on iOS RacketHost.m's view
  implements `UITextInput`. Committed text arrives as `text` events (a plain
  character as a key-down with that character, so keymaps see it); the
  composition in progress (an input method's conversion, a dead key's accent)
  arrives as `marked` events and is drawn by the platform at the caret of the
  focused editor (`marked.rkt`: an overlay, underlined, the current clause
  thicker) without touching the editor; the caret's rectangle goes back to the
  host for the candidate window.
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
maximize / fullscreen, `destroy`. Optional (the surface checks for them):
`make-frame-bitmap` (w h scale → a GPU frame bitmap, or `#f` for a CPU one),
`can-render?` (iOS: not while the app may not use the GPU; the surface keeps
what is dirty and retries), `present-delay` (ms until the next frame, for frame
pacing). Input flows the other way as `hevent`s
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
mode and the view only queues work). A left press on one of its windows is
sent from that window's eventspace thread at a retry point (as cocoa/queue.rkt
does), because AppKit may run its live-resize loop inside it; on each
`windowDidResize:` of a live resize the surface runs the eventspace's queued
work (resize, layout, repaints) with `constrained-reply` and presents, so the
content follows the resize. Each window is an NSWindow whose content
view is a flipped, layer-backed NSView whose layer shows one of two IOSurfaces.
With GPU window surfaces (`metal-cocoa.rkt`, default presentation
`PLT_SKIA_METAL_PRESENT=iosurface`) the IOSurfaces are also Metal textures
(Skia render targets): `present` copies the dirty rectangles of the GPU frame
(plus what the other surface missed) into the one not on screen, waits for the
GPU (Core Animation reads the IOSurface when it composites; ~0.5-1.2 ms), and
makes it the layer's contents. `PLT_SKIA_METAL_PRESENT=drawable` instead hosts
a `CAMetalLayer` (BGRA8, opaque, 3 drawables, display sync off) and copies the
whole frame into its next drawable, with frame pacing and, during a live
resize, `presentsWithTransaction`; measured worse for fast input (keys that
come faster than the display wait for a refresh: typing input→present p50 16
ms vs 2-4 ms). Without GPU surfaces the CPU frame's dirty rows are copied into
the IOSurfaces as described above. A small application menu (Hide, Quit)
is installed; the program's menus are in its windows.

### iOS host (GPU)

`host-ios.rkt` runs over racket-mobile's `RacketHost.m`, which owns the
MTLDevice, command queue, `CAMetalLayer` and `GrDirectContext` (made on a
helper thread that also warms up Skia's Metal shaders). With GPU window
surfaces (the default; `PLT_SKIA_GPU=0` or `PLT_SKIA_IOS_PRESENT=cpu` turn
them off) the host takes that context with `app_gpu_context` (which waits for
the warm-up, so Racket's thread is then its only user), makes every window's
frame a GPU surface on it, and composites the shown frames, back to front, on
the GPU into the drawable (`app_gpu_begin_frame` / `app_gpu_end_frame`; a
dialog dims what is below it). Frames are paced to the display
(`app_max_fps`: 60, or 120 on ProMotion). While the app is inactive
(`app_gpu_paused`) the surfaces do not render (`can-render?`) and retry every
100 ms, since iOS forbids GPU work in the background. Screen dumps
(`save-screen`) read the frames back into a CPU image. If no drawable can be
had repeatedly, presentation falls back to the CPU (frames read back).
`RacketHost.m` now commits its layer changes in explicit Core Animation
transactions: the layer used to be configured on the helper thread in an
implicit transaction that was never committed, and on a first launch after
install (when the ~2.5 s shader warm-up keeps that thread alive until the
layer is in the view tree) nothing from the layer reached the screen.

### Linux host (GTK)

`host-gtk.rkt` uses GTK 3 as the window provider only (Wayland or X11; on sway,
GNOME, KDE, and X11 window managers alike): each top-level window is a plain
decorated `GtkWindow` (the compositor's or GTK's decorations; dialogs get the
dialog type hint, `'no-caption` windows are undecorated) holding one
`GtkDrawingArea`. GTK draws nothing of the content. The event loop is
`wx/gtk/queue.rkt`'s, reused unchanged (GLib's poll descriptors become
Racket scheduler wake-ups; a pump thread runs `gtk_main_iteration` in atomic
mode); since the skia windows are not wx/gtk widgets, its dispatcher hands every
GdkEvent to `gtk_main_do_event`, and the host's signal handlers (atomic) only
translate and call the surface's handler, which queues work into the
eventspace. Key translation reuses the gtk platform's `map-key-code` and
`get-alts` (keyvals, other-shift codes, Alt = `meta`). `wake!` is
`g_main_context_wakeup`.

* **Presentation (CPU raster, dirty rectangles).** `present` copies the dirty
  rows of the frame bitmap (BGRA premultiplied, from Cairo or racket/draw's
  Skia shim alike) into a libcairo image surface owned by the window and
  queues a redraw of just those rectangles; the drawing area's `draw`
  handler paints that surface with the `cairo_t` GTK gives it, which GTK has
  clipped to the invalid region (libcairo is bound directly: under
  `PLT_DRAW_BACKEND=skia` racket/draw's Cairo module is the Skia shim). GTK
  then hands the window buffer to the compositor at its next frame-clock tick
  (a Wayland `wl_shm` buffer, or the X server). The copy keeps the render
  thread and GTK's paint apart: the surface keeps drawing into its bitmap
  while GTK paints the previous frame later. A direct Wayland shm path would
  avoid GTK's own buffer copy; not done (the measured present cost is below).
* **Scale.** GTK 3's window scale is an integer (`notify::scale-factor` gives a
  `'scale` event); the frame has that many pixels per logical pixel, so it is
  painted 1:1. A compositor's fractional scale (sway `output * scale 1.5`)
  gives GTK 3 scale 2 and the compositor downsamples, as for every GTK 3
  application. `PLT_DISPLAY_BACKING_SCALE` (or GNOME's text-scaling-factor), as
  read by the gtk platform, makes a Racket point that many logical pixels
  (e.g. 1.25): the frame is then rendered at 1.25 x the window scale and still
  painted without resampling.
* **Input.** Button, motion (GDK's motion compression, then the surface's),
  crossing (leave), scroll (discrete and smooth deltas), keys; keys first go
  through a `GtkIMContext` (IBus, the Wayland text-input protocol, or GTK's
  own compose / dead keys / Ctrl-Shift-U): a commit of one character for the
  key being filtered is a key-down with that character, longer commits are
  `'text` events, and the preedit string is `'marked` text (drawn by the
  platform at the caret; the caret goes back with
  `gtk_im_context_set_cursor_location` for the candidate window).
* **Everything else.** Focus in/out (`'activate` / `'deactivate`), show/hide,
  resize (the size is reported at once, as racket/gui lays out right away,
  and corrected by the allocation GTK makes), move (only honoured on X11;
  Wayland clients do not place windows), min/max size (geometry hints),
  title, close box (`delete-event`), minimize/maximize/fullscreen and their
  state (`window-state-event`), window opacity for dialog fades (X11 with a
  compositing manager; not on Wayland), clipboard text and images
  (asynchronous `gtk_clipboard_request_*`, images as PNG through a pixbuf),
  standard cursors by CSS name and image cursors from pixbufs, files dropped
  on a window (`text/uri-list`), monitor size and work area, bell, reduce
  motion from `gtk-enable-animations`, `PLT_SKIA_METRICS`.
  `PLT_SKIA_NO_ACTIVATE=1` makes windows not take the focus
  (`accept-focus`/`focus-on-map` off).
* **Tests on real windows.** `PLT_SKIA_TEST_HOST=gtk` runs the whole suite on
  this host (the harness otherwise selects the headless one): the testing
  hooks turn injected input into GdkEvents given to `gtk_main_do_event`, so
  it takes GTK's own path (signals, input method, translation); a window
  found by `find-skia-window` gets the focus, as a headless window has when
  shown (a keyboard-less compositor never gives it). `PLT_SKIA_TEST_SHOTS=dir`
  saves a screenshot (grim) before each window the tests close.

### OpenGL canvases (gl.rkt)

A window is one Skia frame composed by Racket, so a `'gl` canvas has no native
surface of its own. Instead it owns an **offscreen OpenGL context**, and
`swap-gl-buffers` copies its frame into a bitmap that the canvas shows like its
backing store (the view is marked dirty, so the next frame composites it with
incremental redraw). racket/gui's class layer (`with-gl-context`,
`swap-gl-buffers`, `get-gl-client-size`, `gl-config%`, `make-gl-bitmap`) and
programs such as sgl and the GL board games (checkers, gobblet, jewel, the
games/doors library) are unchanged.

The context comes from a **provider**, `PLT_GL_PROVIDER`:

| provider | contexts | frame | swap | default on |
|---|---|---|---|---|
| `system` | CGL (macOS), EGL + Mesa/glvnd (Linux) | framebuffer object | blit + `glReadPixels` into the bitmap | macOS, Linux |
| `tinygl` | marctjones/tinygl-racket (TinyGL, software GL 1.x) | memory Z-buffer | copy into the bitmap (`tglr_read`) | iOS, Android (once packaged) |
| `gles` | EGL + ptitSeb/gl4es (translates to OpenGL ES 2) | framebuffer object | blit + `glReadPixels` into the bitmap | none (opt-in, Android only) |

**system provider**

* **Contexts.** macOS: CGL (OpenGL.framework, deprecated but present), legacy
  2.1 profile unless `(send conf set-legacy? #f)` (3.2 core). Linux: EGL on
  Mesa's surfaceless platform (`EGL_MESA_platform_surfaceless`, else the default
  display), desktop OpenGL API (`eglBindAPI(EGL_OPENGL_API)`, compatibility
  profile, or 3.2 core), made current with no surface
  (`EGL_KHR_surfaceless_context`, else a shared 1x1 pbuffer); sgl's `libGL.so.1`
  (glvnd) dispatches to whichever EGL context is current. The same code serves
  the GTK host (under sway there is no GL window anyway) and the headless host.
  A `gl-config` share context is honoured when it is another skia GL context.
* **Framebuffer.** An RGBA8 color renderbuffer, multisampled when the config
  asks (clamped to `GL_MAX_SAMPLES`, dropped if the FBO is then incomplete), a
  `DEPTH24_STENCIL8` (or depth-only) renderbuffer, sized to
  `get-gl-client-size` (pixels in hires mode, points otherwise, as on Cocoa) and
  reallocated whenever the canvas size changed when the context is next made
  current. The FBO is bound every time the context is made current.
* **Swap.** Blit (resolving multisampling) into a single-sample RGB8 FBO, so the
  frame is opaque like a native GL view whatever alpha the program clears to;
  `glReadPixels` as `GL_BGRA`/`GL_UNSIGNED_INT_8_8_8_8_REV`, which is the byte
  order of racket/draw's ARGB32 pixels on both draw backends, straight into the
  bitmap's memory (`cairo_image_surface_get_data*`); rows flipped with `memcpy`.
  Scissor, pack alignment/row length, pack buffer and framebuffer bindings are
  saved and restored around it.
* **Current context.** `call-as-current` makes the context current on the OS
  thread (all Racket threads of a place share it) and restores whatever was
  current before (sgl's dummy AGL context on macOS, or the same context when
  nested); racket/draw's `gl-context%` lock serializes Racket threads, exactly
  as on the native platforms (so, as there, one thread cannot nest two
  different contexts).
* **`make-gl-bitmap`** makes the same offscreen context at the bitmap's size;
  the pixels are read back when racket/draw next uses the bitmap after the
  context was made current (drawing it, `get-argb-pixels`, `save-file`).
* **Loading.** gl.rkt (and OpenGL.framework / libEGL) is loaded only when a
  program asks a `'gl` canvas for its context or calls `make-gl-bitmap`.
* **Without a provider** (`system` on iOS or Android, which have only OpenGL ES
  that sgl's fixed-function GL 1.x does not target; Linux without Mesa's
  EGL/GL; `tinygl` when sgl's libGL is not TinyGL): `get-gl-context` is `#f`
  (the games then show their "requires OpenGL" message box, as before),
  `with-gl-context` raises racket/gui's "no gl context available",
  `make-gl-bitmap` raises `exn:fail:unsupported`, and the precise reason is
  logged on the `racket/gui` topic (e.g. "iOS has no desktop OpenGL (only
  OpenGL ES); PLT_GL_PROVIDER=tinygl uses TinyGL").
* **Linux Mesa version.** Debian 12's Mesa 22.3 crashes in `GL_SELECT` mode when
  a display list with merged primitives is called (`st_feedback_draw_vbo`); the
  games/doors walls hit it on every click (checkers, gobblet, jewel do not).
  Mesa 25 (bookworm-backports) is fine; the test image
  (`racket-skia/gtkhost-linux/Containerfile.gl`) uses it.

**tinygl provider** (racket-gui #22/#23; plan: racket-skia `plans/opengl-and-webgpu.md`)

* sgl binds GL by library name, so TinyGL must be the libGL that sgl loads:
  `libGL.so.1` (and Mesa GLU built against it, `libGLU.so.1`: Debian's libGLU
  calls glvnd's libOpenGL, not whatever libGL is loaded) in a Racket library
  search directory (`(get-lib-search-dirs)`, e.g. the user lib dir
  `~/.local/share/racket/9.3/lib`) on Linux and Android; on macOS and iOS sgl
  uses an absolute Apple path, so it needs the ffi-lib redirect (racket-mobile
  #37). gl.rkt checks that sgl's libGL has TinyGL's `tglr_*` functions and
  otherwise reports the mismatch as the unavailable reason.
* The fork (`tinygl-racket`, branch `racket`: `build-racket.sh`,
  `build-glu.sh`) adds switchable contexts (`tglr_create`, `tglr_make_current`,
  `tglr_resize`, `tglr_read`), the GL 1.x entry points sgl and the games call
  that TinyGL lacked, RGBA textures, and fixes (a cyclic light list that hung
  jewel, list name 0, exit on a 0x0 viewport).
* Renders at 1 pixel per point and Skia upscales (owner decision, revisit after
  the performance gate); `PLT_GL_SOFTWARE_HIRES=1` renders at the backing scale
  when the gl-config asks for hires mode.
* Fidelity (racket-gui #24, tinygl-racket v0.2.0-racket): blending (all factors and
  equations; destination alpha is 1), an 8-bit stencil buffer, alpha test, every depth
  function, color mask, scissor, texture environments with RGBA textures (checkers'
  DECAL pieces, doors' translucent walls, gl-board's stencil shadows), bilinear
  magnification, `glLineWidth`. Picking (`GL_SELECT`) works. Still missing: multisampling,
  mipmaps (level 0 only), fog, line stipple, user clip planes, evaluators, more than one
  texture unit, 16-bit depth, textures resampled to 256x256 for the tuned path.

**gles provider** (opt-in, Android only; racket-mobile #39, racket-gui #27 A6)

* `PLT_GL_PROVIDER=gles` uses the `system` provider's EGL/FBO code (context creation,
  framebuffer, blit + `glReadPixels` swap: same code path as Linux's `egl` case, gated by a new
  `gles-on-android?` predicate alongside `platform 'egl` everywhere that code branches), but binds
  to OpenGL ES 2 (`eglBindAPI(EGL_OPENGL_ES_API)`, `EGL_OPENGL_ES2_BIT`,
  `EGL_CONTEXT_CLIENT_VERSION 2`) against the device's real EGL/GLES2 driver instead of desktop
  OpenGL, and its GL entry points are resolved from **gl4es's own library**
  (`ptitSeb/gl4es`, MIT), not `eglGetProcAddress`: `eglGetProcAddress` would hand back the
  underlying GLES2 driver's raw entry points, bypassing gl4es's state tracking (its FBO/matrix/
  texture emulation), which is exactly the code (`glGenFramebuffers`, `glBlitFramebuffer`, …) this
  file calls to manage the offscreen surface -- so gl.rkt and gl4es would desync.
* **Packaging.** sgl binds GL by library name, and TinyGL stays Android's default at that name
  (`libGL.so`), so gl4es ships under a different name, `libGL4ES.so` (and `libGLU4ES.so`, GLU
  relinked against it), alongside TinyGL in `lib/arm64-v8a` (`android/build-gl4es.sh`,
  `android/build-apk.sh`), and `PLT_FFI_LIB_REDIRECT="libGL=…/libGL4ES.so;libGLU=…/libGLU4ES.so"`
  is set by `racket_host.c` only when `PLT_GL_PROVIDER=gles` was requested (the `gl_provider`
  intent extra, before the runner's first `racket/gui` require -- this file's `provider` is read at
  module instantiation, so the redirect has to be in the environment before that).
* **Why not just replace TinyGL.** TinyGL works everywhere (any device, the emulator with no GPU
  passthrough) at the cost of software-rendering speed; gl4es needs a real GLES2 driver reachable
  through EGL, which is not guaranteed on every device and is *not* guaranteed on an emulator AVD
  unless GPU passthrough is on (`hw.gpu.enabled=yes`, `-gpu host`/`-gpu swiftshader_indirect`) --
  with it off, EGL still succeeds against the emulator's own guest-side software GLES translator,
  which is not the hardware path this provider exists for. `gles` is therefore opt-in, not a
  replacement default.
* **Unverified on real hardware as of this writing:** the pieces build and link (gl.rkt compiles;
  gl4es's `libGL.so.1` for arm64-v8a exports every GL entry point this file's FBO/readback path
  calls -- `glGenFramebuffers`, `glBindFramebuffer`, `glRenderbufferStorage`,
  `glFramebufferRenderbuffer`, `glCheckFramebufferStatus`, `glBlitFramebuffer`, `glReadPixels`,
  `glGetIntegerv`, `glBindBuffer`, `glPixelStorei`, `glIsEnabled`, no link-time `NEEDED` on
  `libEGL`/`libGLESv2`, so gl4es resolves those itself at first use), but this repo's Pixel 7a and
  Pixel 10 AVDs both have `hw.gpu.enabled=no` in their `config.ini`, so a device/frame-time
  comparison against TinyGL (SKIA.md's Performance table) needs a GPU-passthrough-enabled AVD run,
  which was not done here (see racket-mobile RESULTS.md and the #39/#27 comments for the current
  status).

## Look and feel (design tokens, `PLT_SKIA_THEME`)

`tokens.rkt` is the only place that defines colours, type scale, spacing, corner radii,
elevation, focus-ring geometry and motion durations (racket-skia #16, F1; the spec is section 8
of racket-skia/plans/modern-ide.md); `theme.rkt` picks the token set for the environment and
provides the drawing helpers (`T` colour role, `M` metric, `draw-ctrl-surface`, `draw-shadow`,
`focus-ring`, `focus-ring-inside`, `type-font`, `motion-ms`). Every drawn control (button, check box,
radio box, choice, list box, text field and combo field frames, slider, gauge, tab panel, group box,
scroll bar, menu bar, menus and popups) draws from them, so they share radii (6 pt controls / 10 pt cards
on macOS, 4 / 8 elsewhere), the depth cue (a darker bottom edge and a 1 px inner highlight; soft
shadows under menus and slider thumbs), the 2 pt focus ring (drawn inside view-filling controls, outside
boxes and thumbs), the hover/pressed/disabled fills and the accent colour.

A token set is chosen by variant x scheme x contrast x OS:

| `PLT_SKIA_THEME` | look |
|---|---|
| unset / `system` | modern, light or dark as the host reports (`dark-mode?`; the headless host: `PLT_SKIA_DARK=1`) |
| `light`, `dark` | modern, scheme forced |
| `high-contrast` | modern high-contrast palettes (black on white / white on black, accent blue / yellow, 3 pt focus ring, no soft shadows); also chosen when the host reports Increase Contrast (macOS: `accessibilityDisplayShouldIncreaseContrast`) or `PLT_SKIA_HIGH_CONTRAST=1` |
| `classic` | the look before the tokens (Fluent, radius 4, no depth cue or shadows, 1.5 pt black focus ring), following the host's light/dark |

The theme follows the system while windows are up: a watcher thread polls the host about once
a second and repaints every window when light/dark or contrast changed (not on the headless host).
Motion durations (menu and dialog fades) are tokens; Reduce Motion (or `PLT_SKIA_ANIMATIONS=0`) makes
them zero. Metrics stay compatible with racket/gui's layout: control minimum sizes and text extents are
unchanged (check boxes and radio buttons are 2 px wider and sliders 4 px longer, for their focus rings), so DrRacket and the sample
apps lay out as before. Text fields in a dark theme use the `field` colour instead of black.

`tokens.rkt` is pure and checked by `tokens-test.rkt` (every set has the same roles; text pairs meet
WCAG 2.1 AA 4.5:1, UI pairs 3:1). `widget-gallery.rkt` draws every control in its states (normal, hover,
pressed, focused, disabled, default, checked; a menu, a dialog): `racket widget-gallery.rkt <dir>`
(with `PLT_SKIA_HEADLESS_SCALE=2` for retina shots) and `app-shots.rkt <dir> <name> <app>...|all` screenshot
the 26 sample apps of racket-skia/bench-apps headlessly and report labels clipped by their boxes.

## Widget geometry tiers (`PLT_SKIA_WIDGET_TIER`)

`PLT_SKIA_WIDGET_TIER` is a **second axis, independent of `PLT_SKIA_THEME`**. Where the theme picks
*colours* (and, for `classic`/high-contrast, a handful of look-driven metrics such as focus-ring
width and shadow spread), the tier picks *geometry* -- padding, control heights, radii, gaps, and,
at the top tier, the actual shape a few controls draw. Any theme combines with any tier: e.g.
`PLT_SKIA_THEME=dark PLT_SKIA_WIDGET_TIER=refined` is valid and does what it says.

| `PLT_SKIA_WIDGET_TIER` | compatibility | what it is |
|---|---|---|
| unset / `compatible` (default) | **Guaranteed pixel-identical** to the metrics tokens.rkt already shipped before this axis existed. A pure rename/formalization: `tokens-test.rkt` asserts the overlay changes nothing, for every variant x scheme x contrast x os, and `widget-gallery.rkt`'s output is byte-identical to the pre-axis baseline (checked by MD5 across all 8 theme variants; see "Verification of the tiers"). Safe as an unconditional, silent default -- nothing has to opt in and nothing regresses. |
| `refined` | **Checked on DrRacket and the sample apps (see "Verification of the tiers"); not guaranteed for hand-sized layouts.** Modest, uniform loosening on top of `compatible`'s numbers: taller controls (`ctrl-height` +6), more padding (`button-pad-x/y`, `field-pad`, `box-gap`, `row-gap`, `list-row-pad` all up a few points), slightly larger radii. Same shapes as `compatible` -- `checkbox-style`, `button-shape` and `field-style` are unchanged. Because widget minimum sizes grow, anything that depends on today's exact pixel sizes (fixed-size windows, hand-tuned layouts) can clip or misalign; in the DrRacket/sample-app run nothing clipped a label, but fixed-size lists and canvases lose visible content (see "Verification of the tiers"). |
| `redesigned` | **Explicitly not compatibility-tested; nothing existing depends on it.** Full geometric freedom on top of `refined`'s looser numbers, plus shape changes: check boxes draw as a toggle switch (`checkbox-style 'toggle`; still a check-box%, same value/events/a11y role, only the paint routine differs), a default (bordered) button is pill-shaped (`button-shape 'pill`, radius = height/2), and text/combo fields draw with an underline accent instead of a full border, thickening on focus (`field-style 'floating-label` -- see the caveat below: text-field% is shared, cross-backend mred code with no skia `text-field.rkt`, so this is a Material-style underline treatment of the frame skia *does* own, not a real floating label that moves the field's own label text). Meant to show what real geometric freedom buys over `compatible`, not to be dropped into an existing layout unmodified. |

Implementation: `tokens.rkt`'s `tokset` struct gained a `tier` field (appended, so the existing
4-positional `(tokens variant scheme contrast os)` call sites are unaffected); `(tokens ... #:tier t)`
defaults to `#:tier 'compatible` and applies an additive overlay (`apply-tier-overlay`) to whichever
metrics the variant/contrast already selected, after they're chosen -- the overlay never touches
`focus-width`, `stroke`, `elev-*`, `motion-*`, `edge?` or `shadows?`, so a high-contrast theme's
stronger focus ring and no-shadow rule hold at every tier. `theme.rkt` reads `PLT_SKIA_WIDGET_TIER`
(unknown/unset -> `'compatible'`) in `compute-tokset` and exposes `(widget-tier)`,
`(refined-tier?)`, `(redesigned-tier?)`. Two metrics that were bare literals before this axis existed
were named so they could vary by tier without changing at `compatible`: `field-pad` (a text/combo
field's inner margin, canvas.rkt, was `3`) and `list-row-pad` (a list row's padding beyond its text
height, list-box.rkt, was `8`); most controls (button, check box, radio box, slider, gauge, choice,
tab panel, menu, popup, group box, scroll bar) already read every geometry number through `M`, so
`refined` reaches them with no further code change -- only the `redesigned` shape changes
(check-box.rkt, button.rkt, canvas.rkt's `draw-field-frame`) needed new code, gated on the tier's
`checkbox-style`/`button-shape`/`field-style` metrics.

Panel/group *spacing* (the gap between a widget-gallery `group-box-panel%`'s children, or between
top-level columns) is **not** a tier-controlled token: it's an ordinary `racket/gui` layout argument
(`[spacing N]`, `[border N]`) that the application passes to `panel%`/`vertical-panel%` at
construction, the same on every backend. Only what skia itself draws -- a control's own padding,
height, radii and (for check boxes/radio buttons) the gap between the box and its label -- is a
token. "More breathing room between grouped controls" in `refined`/`redesigned` therefore comes from
the controls themselves getting taller/wider (so rows push apart), not from panels getting new
spacing tokens; an app that wants literally more inter-panel spacing still sets `spacing`/`border`
itself.

### Composition with themes and decor tokens

The tier axis is orthogonal to both theme mechanisms and adds **no per-theme branches**:

- `tokens` builds the variant's metrics (modern, classic, hc, steampunk, medieval, space) exactly as before,
  then applies `apply-tier-overlay` to whichever it built -- so a tier is only ever a delta on a theme's own
  numbers (steampunk stays chunkier than modern at every tier). Colours and the `decor` token (surface
  painter, accent glow) are never touched by a tier; `tokens-test.rkt` asserts colours, decor and the metric
  key set are identical across tiers for all five variants.
- A metric key added for the tier axis must exist in every variant (the metric-key test enforces it):
  medieval/space carry `field-pad 3`, `list-row-pad 8`, `checkbox-style 'box`, `button-shape 'rect`,
  `field-style 'plain` (the literals that predate the axis, so `compatible` is unchanged); steampunk inherits
  them from modern-metrics.
- Live theme switching (`set-current-skia-theme!`) keeps working: `compute-tokset` passes the live variant
  and the env tier together, and the tier is fixed per process (`PLT_SKIA_WIDGET_TIER` is read each time
  the token set is recomputed, so it is not a live axis).
- Redesigned shapes go through the same drawing helpers as the decor painters: a toggle switch or pill
  button in steampunk still gets its plated/rivet surface and accent glow, in medieval its groove, etc.
  (see `gui/widget-shots/gallery-<theme>-tier-<tier>.png`).

### Verification of the tiers (2026-09-28, merged with skia 5575fe79)

All headless (`PLT_SKIA_HOST=headless`), `PLTCOLLECTS=<worktree>/gui-lib:`, at low machine load.

- **`compatible` is a no-op.** widget-gallery PNGs (main, pressed, menu, dialog) for all 8 variants
  (modern, light, dark, high-contrast, classic, steampunk, medieval, space) with the tier unset were
  compared by MD5 across 3 runs against 3 runs from a clean checkout of skia HEAD: 0 mismatches. The
  known default-button hover/default race shows up as two distinct baseline renders in the main,
  pressed and menu PNGs; every tier-branch render matched one of them. `tokens-test.rkt` also asserts
  the empty overlay for all 5 variants x scheme x contrast x os.
- **All 5 themes x 3 tiers render** (widget-gallery.rkt, plus the 8 variants at refined and
  redesigned) without error; `tokens-test` and `widget-gallery-test` pass under refined and redesigned.
- **Full suite, tier unset**: `raco test -j 2 gui-test/tests/racket/gui/skia`: one run had a single
  failure, `halfdraw-test` "no frame is presented in the middle of a callback" (a timing check);
  it passed 3/3 alone on both this branch and clean skia HEAD, and a second full run on this branch
  passed completely (5754 tests). Treated as flaky under parallel load, not shown to be pre-existing
  on skia HEAD directly (skia HEAD's own full run was also clean).
- **Refined on DrRacket and the 26 bench-apps** (`app-shots.rkt all`, which now also has a geometry
  check that reports children sticking out of their container or overlapping a sibling): no `CLIP`,
  `OUTSIDE` or `OVERLAP` reports and no errors at refined or redesigned; all 26 apps produce
  windows (bigbang shows none at any tier, so it is unchanged). That check is weak, since sizers
  prevent overlaps by construction, so the screenshots were compared side by side too
  (`gui/widget-shots/apps-tier-*.png`, each is compat | refined | redesigned):
  - DrRacket: the window is a fixed size and its toolbar/menus are not tier-driven, so it is
    visually identical to compatible apart from cursor and memory readout. Nothing clipped.
  - Auto-sizing frames (form, hello, games) grow by 2 to 14 px in height at refined (buttons
    +6 tall, +8 min width). A frame whose size is fixed by the app while its children grow loses
    room instead: form.rkt's Products list box shows 3 of 4 rows at refined (Doohickey scrolls
    out of view) because the list rows are taller (list-row-pad 8 to 14) in a same-sized list.
    Not clipped labels, but less content visible.
  - paint-by-numbers: at refined and redesigned the frame widens by 8/28 px but the nonogram
    board's right border is cut off at the window edge; the last row is intact.
  - Apps with no tier-sensitive widgets (canvas, plot, pict, notepad, gcalc, slideshow, memory)
    are pixel-identical to compatible.
  - widget-gallery: 940x720 frame; at refined the third column's list box shows 4 of its 6
    rows and the tab panel's "About" tab is truncated in medieval (the frame width is fixed by the
    fixture); nothing overlaps.
- **Redesigned** (not expected to be layout-compatible): frames grow 8-50 px; toggle check
  boxes and pill default buttons render in every theme (inspected in steampunk in detail); text fields lose their full border for
  an underline, which reads as unfinished next to boxed list boxes in form.rkt; form's list box
  loses more rows (3 of 4, last partial). Nothing crashes.

**Net finding**: refined is safe for stretchable layouts and did not clip a single label in DrRacket
or the 26 sample apps, but it is not a drop-in for anything with hand-fixed sizes (visible rows,
canvas widths). Treat it as opt-in.

### `redesigned` tier

Not compatibility-tested by design. `tokens-test.rkt` and `widget-gallery-test.rkt` pass under it
and `gui/widget-shots/gallery-*-tier-*.png` show every theme at every tier
(`gallery-tier-{compatible,refined,redesigned}.png` are the original modern-theme trio).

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
| games-test | games/mines, same, lights-out, blackjack (pasteboard cards with animation); where OpenGL is available: checkers, gobblet (a piece dragged and moved), jewel (a game started, two jewels swapped), a games/doors scene (samples/doors-demo.rkt: the player dragged to another room); `PLT_SKIA_GL_SHOTS=dir` saves the windows |
| gl-test | 'gl canvases and `make-gl-bitmap` with sgl: colors, row order, depth and stencil tests, resize, animation, a second canvas, nested and other-thread `with-gl-context`, swap time of a 600x600 canvas; without a provider, that `get-gl-context` is #f with a reason |
| apps-test | the guide's hello, the canvas sample, a text% notepad, pict, 2htdp/universe big-bang, slideshow, plot-frame |
| drracket-test | DrRacket starts, runs a typed program (Cmd-R), evaluates in the REPL, opens a menu |
| present-cocoa-test | macOS: both ways of turning a frame into a CGImage give the same pixels; IOSurface presentation after partial updates shows exactly the frame; a Metal window's GPU frame (with a partial repaint) equals the same drawing on a CPU bitmap |
| redraw-test | incremental redraw: changes repaint only their views' areas, and the frame equals a full redraw after label, check box, canvas, typing, relayout, list scrolling, popup and resize changes; a pasteboard% moved right after its frame is shown leaves no unpainted canvas (a discarded backing store is painted whole again) |
| widget-bugs-test | the widget bugs racket-skia's old gallery toolkit had (tests/BUGS.md), on the real widgets: keys on empty list boxes, choices and combo fields, PageUp/PageDown, disabled controls (keys, focus, clicks, tab strip, Tab traversal), Tab into hidden panels and other tabs' pages, a button pressed while a popup opens; no handler raises |
| tokens-test | the design tokens: same roles in every set, WCAG contrast of the colour pairs, radii per OS, Reduce Motion zeroes durations; widget tiers: `compatible` empty overlay for all 5 variants, tier composition (same colours/decor/keys), refined/redesigned deltas |
| accessibility-test | racket-gui#41 (basic scope): the a11y tree over the widget gallery -- every button/check-box/radio-button/text-field/list-item node has a role, real bounds, and (for buttons/check boxes) a matching label/value |
| widget-gallery-test | the widget gallery renders in light, dark, high-contrast and classic themes (also passes under `PLT_SKIA_WIDGET_TIER=refined` and `redesigned`) (window and accent pixels), and its shots (states, menu, dialog) are written |
| metrics-test | `PLT_SKIA_METRICS`: input, frame, memory, first-frame records and the summarizer |
| clipboard-cocoa-test | macOS: clipboard images through the host on a private pasteboard (PNG round trip, TIFF-only images from other applications, text) |
| anim-test | `PLT_SKIA_ANIMATIONS=1`: menu and dialog fades, input during and right after them, time to visible/closed/next input |
| halfdraw-test | no frame in the middle of a callback (view-tree changes, direct canvas drawing), but frames for callbacks that sleep to animate or compute for long |
| live-cocoa-test | macOS, `PLT_SKIA_LIVE=1` only: real NSEvents to a visible window (click, typing) |
| ime-test | composition: marked text drawn at the caret of an editor or text field without changing it, commit inserts, dead keys, cancel; frames consistent |
| live-ime-test | macOS, `PLT_SKIA_LIVE=1` only: the view's NSTextInputClient (marked text, commit, candidate-window rectangle) and a dead key (Option-e, e -> é) with real key events |
| live-dnd-test | macOS, `PLT_SKIA_LIVE=1` only: a file dropped on the view (dragging info on a private pasteboard) reaches the canvas's `on-drop-file` |
| live-resize-test | macOS, `PLT_SKIA_LIVE=1` only: a resize in atomic mode at a retry point (as in AppKit's live-resize loop) lays out, repaints and presents before returning |
| gtk-host-test | Linux with a display (else skipped): the GTK host's real windows: GTK paints the presented buffer, which equals the frame, partial updates, the frame on screen (grim under sway); input as GdkEvents; typing through GtkIMContextSimple (dead key, Ctrl-Shift-U shown as marked text); real keyboard input through the compositor (wtype); clipboard text and images, with other processes (wl-clipboard); resize; cursors; file-drop URI lists; close box |
| metrics-harness / metrics-scenarios / guibench | not tests: the performance comparison (see Performance; input as NSEvents on macOS, GdkEvents on Linux: metrics-input-*.rkt); backends `skia` (GPU surfaces), `skia-cpu`, `skia-before`, `native` |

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
| `frame` | one per presented frame: `t` (render start), `win` (window id), `title`, `w`, `h` (points), `render_ms` (drawing the view tree into the window bitmap), `present_ms` (the host's present: with GPU surfaces on macOS and iOS, taking the next drawable + the GPU copy of the frame(s) + flush + drawable present, without waiting for the GPU unless `PLT_SKIA_GPU_SYNC=1`, and without the frame-pacing wait, which comes before rendering; with CPU frames, IOSurface copy or CGImage + layer contents on macOS, pixel upload or CGImage on iOS; nothing headless), `frame_ms` (= render + present), `area` (fraction of the window repainted), `since_prev_ms` (from this window's previous present to this one, null for its first), `late_16`/`late_8` (`frame_ms` over 16.7 / 8.3 ms) |
| `input` | one per input event (`kind`: `mouse-down` `mouse-up` `mouse-move` `wheel` `key-down` `key-up` `text`), written when it is resolved: `id`, `t` (reached the platform), `dispatch_ms` (until the program's handlers returned), `present_t` (when the host's present returned for the first frame whose rendering started after the dispatch finished), `latency_ms` (= `present_t` - `t`, "input to photon" as far as the process can see it). Events that led to no frame within 2 s have `present_t` and `latency_ms` null |
| `first-frame` | `t`, `since_process_start_ms`: the first frame presented |
| `interactive` | `t`, `since_process_start_ms`: the first moment after the first frame when every Racket thread was idle (`system-idle-evt`) |
| `note` | `t`, `what`, plus free-form fields (e.g. the iOS app runner's app launches) |

Caveats: "present returned" is not the moment the pixels reach the glass (the
compositor adds up to a frame); an input whose handler changes nothing still
resolves with the next frame of its window (drawn for another reason), so
per-kind numbers for `mouse-move` are an upper bound on what the user sees.

## Performance (macOS, Apple M5)

Measured 2026-09-25 with `gui-test/tests/racket/gui/skia/metrics-harness.rkt
--runs 3 --backends native,skia-before,skia --drracket --screen` (live
windows; every run a fresh process; backends interleaved run by run; values
are medians over the 3 runs of each run's percentile). **native** = racket/gui
on Cocoa with racket/draw on Cairo; **skia-before** = the skia platform as of
`v0.2.0-wx-skia-m2`/`11b8cb2c` (whole-window redraw, a new CGImage per frame;
`PLT_SKIA_FULL_REDRAW=1 PLT_SKIA_PRESENT=cgimage`); **skia** = incremental
redraw and IOSurface presentation. The harness observes only public
racket/gui hooks, the same way on both backends: an event *arrives* when the
frame's `on-subwindow-event`/`on-subwindow-char` sees it, it is *painted* when
the next canvas `on-paint` or editor `on-paint` (after) ends, and *idle* is
the next moment every Racket thread is blocked. Input is injected as real
NSEvents given to the NSWindow. Caveat: for skia, "idle" includes rendering
the window and handing it to Core Animation; for native, AppKit draws after
Racket is idle, so native's input-to-idle excludes its drawing.

| metric (ms unless noted) | native | skia-before | skia |
|---|---|---|---|
| typing into a `text%`: input→paint p50 / p95 / p99 | 0.2 / 0.5 / 2.0 | 0.3 / 0.5 / 1.7 | 0.2 / 0.3 / 1.4 |
| typing: input→idle p50 / p95 / p99 | 0.3 / 1.7 / 21.8 | 9.4 / 10.0 / 10.8 | **2.0 / 2.3 / 2.8** |
| typing: 60 keys at once, until idle | 31.7 | 56.9 | **18.7** |
| scrolling a 400-line editor (Page Down): input→paint p50 / p95 | 1.3 / 7.1 | 1.6 / 1.9 | 1.2 / 1.5 |
| scrolling: input→idle p50 / p95 | 1.4 / 7.3 | 10.7 / 12.0 | **1.3 / 3.6** |
| canvas animation (timer 16 ms, 800 rects + 60 texts): frame interval p50 / p95 / p99 | 16.8 / 18.2 / 39.1 | 17.3 / 18.9 / 40.8 | 16.5 / 17.9 / 38.2 |
| animation: frames in 3 s | 174 | 168 | 177 |
| popup menu: right-click → `demand-callback` | 0.0 | 0.0 | 0.0 |
| popup menu: right-click → closed by a queued Escape | 248 (AppKit's menu, see below) | 4.6 | 0.4 |
| modal dialog: Return → dialog's canvas painted | 273 (see below) | 6.6 | 5.7 |
| modal dialog: Escape → `show` returns | 264 | 2.0 | 1.2 |
| window `resize` → canvas painted p50 / p95 | 5.9 / 11.8 | 16.5 / 21.1 | 14.6 / 15.3 |
| DrRacket: process start → main window | 19417 | 20004 | 20093 |
| DrRacket: keystroke handled p50 / p95 | 1.5 / 4.6 | 1.5 / 3.4 | 1.7 / 2.3 |
| DrRacket: keystroke → idle p50 / p95 / p99 | 1.6 / 4.7 / 12.4 | 9.3 / 10.2 / 21.8 | **2.0 / 2.7 / 5.6** |
| hitches (> 50 ms / > 100 ms) in all input and frame series above | 0 / 0 except resize-to-idle's first sample (2000 ms timeout, all backends) | same | same |
| small program: process start → first paint / → interactive | 619 / 657 | 568 / 622 | 488 / 554 |
| small program: peak RSS / physical footprint (MB) | 573 / 385 | 582 / 296 | 564 / 395 |
| DrRacket process: peak RSS / footprint (MB) | 790 / 744 | 731 / 575 | 695 / 613 |
| DrRacket process: Racket heap (MB) / GC ms | 427 / 4793 | 435 / 4692 | 425 / 4931 |
| input→screen (CGEvent → pixels via CGWindowListCreateImage) | skipped: captures are blank (this process has no screen-recording permission) | skipped | skipped |

The ~250-270 ms of the native menu and dialog rows are AppKit's: its popup
menu is tracked in AppKit's own loop and dismissed with a fade, and a native
dialog window is ordered in with the standard window animation; the skia
platform draws both in the window. The input-to-paint numbers are what the
program itself does and are close on all three; the difference is in getting
the frame to the screen, which the skia platform does itself: before, every
change repainted the whole window and made a new CGImage, which Core
Animation copied at commit (~5 ms for 1600x1200 pixels, measured directly with
`CATransaction flush`); now a keystroke repaints the dirty rectangles and
copies those rows into an IOSurface (~0.1 ms commit).

Optional animations (`anim.rkt`, `PLT_SKIA_ANIMATIONS=1`; measured by
`anim-test.rkt` on the headless host). They only change what is drawn: a menu gives up
the input when it starts fading out, a dialog takes its input when it starts fading in,
and a dialog's `show #f` returns at once while its window fades out ignoring input.

| | animations off | animations on |
|---|---|---|
| popup menu: fully visible | first frame | 122 ms (fade-in 120) |
| popup menu: gone after Escape | first frame | 94 ms (fade-out 100) |
| next click after closing a menu: handled after | 0 ms | 0 ms |
| dialog: fully visible | first frame | 156 ms (fade-in 150) |
| dialog: `show` returns after Escape | 0 ms | 0 ms |
| dialog: gone from the screen | at once | 124 ms (fade-out 120) |

On macOS the dialog fade is the NSWindow's `alphaValue` (checked live: 0.13 ... 1.0 in
~150 ms, then 0.63 ... 0 in ~120 ms with `ignoresMouseEvents` set, then hidden); on iOS
the host composites the dialog (and its dimming) with that opacity.

`guibench.rkt` (the coordinator's script: a 900x700 frame with 12 buttons, 6
check boxes, a choice, a 50-item list box, a canvas painting 1500 rectangles +
150 texts, and an editor; 3 runs):

| metric (ms) | native | skia-before | skia |
|---|---|---|---|
| startup to first canvas paint | 156-177 | 95-121 | 103-109 |
| canvas `refresh-now`, per frame | 25.9-31.5 | 24.1-28.6 | **15.7-17.1** |
| `text%` insert 2000 chars (yield every 50) | 232-291 | 693-856 | **216-247** |
| 30 `resize`s with relayout | 4.8-6.0 | 3.8-3.9 | 3.9-4.6 |

### GPU window surfaces vs CPU frames (issue #4)

Measured 2026-09-25 on the M5 (macOS 26, one 60 Hz display; `metrics-harness.rkt
--runs 3 --backends skia,skia-cpu --drracket --skia-metrics DIR`, skia runs
with `PLT_SKIA_NO_ACTIVATE=1`; **skia** = GPU frames presented through IOSurface
textures, **skia-cpu** = `PLT_SKIA_GPU=0`, the CPU path above). Harness medians
of per-run percentiles; the `PLT_SKIA_METRICS` rows are p50 / p95 / p99 of the
3 runs pooled per run and given as the range over runs.

| metric (ms unless noted) | GPU | CPU |
|---|---|---|
| typing (fast, 100 keys): input→paint p50 / p95 | 0.2 / 0.4 | 0.1 / 0.2 |
| typing: input→idle p50 / p95 / p99 | 2.8 / 3.9 / 5.8 | 1.7 / 2.1 / 2.9 |
| typing: 60 keys at once, until idle | 15.4 | 12.6 |
| typing paced (a key per 80 ms): input→idle p50 / p95 | 5.4 / 8.7 | 2.2 / 8.1 |
| scrolling (Page Down): input→idle p50 / p95 | 3.8 / 5.4 | 1.3 / 1.6 |
| canvas animation (16 ms timer): frame interval p50 / p95 / p99; frames in 3 s | 17.1 / 17.9 / 19.9; 176 | 16.5 / 17.9 / 19.0; 180 |
| animation (`PLT_SKIA_METRICS`): render+present p50 / p95; present p50 | 2.3-2.6 / 2.9-3.1; 1.2-1.4 | 2.0-2.1 / 2.4-2.5; 0.7 |
| animation: process CPU per frame | 8.1-8.3 | 8.6 |
| modal dialog: Return → dialog painted p50; Escape → closed p50 | 5.3; 1.4 | 13.8; 3.6 |
| window resize → canvas painted p50 / p95 / p99 | 11.4 / 14.5 / 15.9 | 10.9 / 15.2 / 22.7 |
| DrRacket: process start → main window | 16626 | 15676 |
| DrRacket keystroke: input→present (`PLT_SKIA_METRICS`) p50 / p95 / p99 | 2.4-3.0 / 3.6-4.3 / 9.9-21.7 | 1.4-1.5 / 2.5-3.7 / 19.5-39.4 |
| DrRacket keystroke → idle p50 / p95 / p99 | 2.6 / 3.9 / 21.3 | 1.6 / 3.5 / 39.6 |
| DrRacket: process CPU per frame | 35.8-37.5 | 34.9-35.2 |
| small program: peak RSS / physical footprint (MB) | 471 / 634 | 573 / 435 |
| DrRacket: peak RSS / footprint (MB) | 715 / 770 | 694 / 642 |
| guibench (3 runs): canvas `refresh-now` per frame; `text%` 2000 chars | 18.1-19.8; 228-266 | 18.6-24.1; 230-246 |

Reading: on the Mac the GPU path is at parity, not a win. Rendering the
widgets is dominated by the Racket-side work per drawing call (the shim's FFI
calls cost the same whichever device rasterizes: 1500 rectangles 11.1 ms GPU vs
11.3 ms CPU), and the frames are small partial repaints that the CPU
rasterizes in well under a millisecond; the GPU path then adds a synchronous
wait for the GPU at each present (~0.5-1.2 ms), which is the extra
millisecond at p50 in typing and scrolling. The GPU path is faster where a
lot of pixels change (dialog appearing: 5.3 vs 13.8 ms; resize and keystroke
tails: DrRacket p99 10-22 vs 20-39 ms) and costs ~130-200 MB more physical
footprint (GPU textures: frame, two IOSurfaces, Skia's resource cache, ~36 MB
after typing). Presenting through a `CAMetalLayer` instead
(`PLT_SKIA_METAL_PRESENT=drawable`) was measured first: without pacing,
`nextDrawable` blocked ~14 ms per frame while typing (every Racket thread
waited: input→idle 16.4 vs 3.3 ms CPU); with pacing nothing blocks but each
key's frame waits for the next refresh (input→present p50 ~16 ms). Cold
Metal start: the first frame compiles Skia's shaders (~250 ms on the first
launch of a process, then from the OS's shader cache).

**iOS** (the `racket-ipad` simulator, 834x1077 pt at 2x, on the same Mac, `RacketApps` from
racket-mobile's app runner, 2 runs each, `PLT_SKIA_METRICS`; notepad = typing
65 keys a key per 80 ms into a `text%`, bigbang = a 2htdp/universe animation):

| metric (ms) | GPU frames | CPU frames (uploaded into the drawable) |
|---|---|---|
| notepad: input→present p50 / p95 | 8.7-9.4 / 23.6-24.5 | 11.8-15.6 / 25.9-27.2 |
| notepad: render p50; present p50 / p95 | 4.7-4.9; 0.5 / 1.7-2.3 | 4.7-5.0; 2.1-2.4 / 3.6-4.1 |
| notepad: slowest frame (render+present; the first frames) | 94-141 | 4991-5623 |
| notepad: process CPU per frame | 53-63 | 97-103 |
| notepad: main() → first frame | 3115-3824 | 4523-4554 |
| bigbang: render+present p50; present p50 | 2.3-2.6; 0.4-0.6 | 2.6-2.7; 1.2 |
| bigbang: frame interval p50 (a 50 ms tick); process CPU per frame | 53; 48-54 | 53-54; 102-121 |
| bigbang: main() → first frame | 3051-3218 | 4276-4656 |
| peak physical footprint (MB): notepad; bigbang | 1572-1583; 416-432 | 1704-1737; 403-404 |

On iOS the GPU path is a clear win: the CPU path uploads the whole 1668x2154
screen image into the drawable each frame (and makes a CGImage on the first),
while GPU frames are composited texture to texture; CPU per frame halves, the
first frame comes ~1.2 s sooner, and the multi-second first frames of the CPU
path are gone.

`--headed` runs the skia windows activated and key, exactly as the native
backend's (which always activates itself); without it the skia runs set
`PLT_SKIA_NO_ACTIVATE=1` and never take the focus (their windows are not key,
which does not change what the harness measures: input is given to the
NSWindow directly). The numbers above are headed runs (before the switch existed).

Reproduce: `racket gui-test/tests/racket/gui/skia/metrics-harness.rkt --runs 3
--backends native,skia-before,skia --drracket --screen` (about 6 minutes; opens
windows), and `racket gui-test/tests/racket/gui/skia/guibench.rkt` with and
without `PLT_GUI_BACKEND=skia PLT_DRAW_BACKEND=skia`.

## Performance (Linux, GTK host)

Measured 2026-09-25 in a Linux VM on the same Apple M5: Podman machine
`skia-krun` (libkrun, arm64, 6 vCPU, 8 GB), container `racket-skia-gtkhost`
(racket-skia/gtkhost-linux: Debian bookworm, Racket 9.3 CS, GTK 3.24.38, Cairo
1.16, libSkiaSharp 3.119.4), a headless sway 1.7 session (pixman renderer, one
1280x800 output, windows floating) with an idle virtual keyboard (wtype) in the
seat, so the compositor gives windows the keyboard focus as on a desktop.
**native** = racket/gui's gtk platform with racket/draw on Cairo; **skia** =
the skia platform on the GTK host with racket/draw on Skia (CPU frames). Both
are real Wayland windows. Every run a fresh process, backends interleaved,
3 runs. The harness injects the same GdkEvents into both (metrics-input-gtk.rkt,
dispatched by GTK), and "idle" includes, for skia, rendering the window and
presenting it (copy into the window's buffer and queuing GTK's redraw), while
native's GTK paint happens after Racket is idle, as on macOS.

`guibench.rkt` (3 runs, min-max):

| metric (ms) | native GTK | skia on the GTK host |
|---|---|---|
| startup to first canvas paint | 32.7-35.5 | 28.5-35.7 |
| canvas `refresh-now`, per frame | 7.6-15.0 | 12.9-17.6 |
| `text%` insert 2000 chars (yield every 50) | 163-225 | 195-235 |
| 30 `resize`s with relayout | 0.1-0.2 | 0.2 |

`metrics-harness.rkt --runs 3 --backends native,skia --drracket --headed
--scenarios typing,scroll,animation,resize` (medians over the runs of each
run's percentile):

| metric (ms unless noted) | native GTK | skia on the GTK host |
|---|---|---|
| typing into a `text%`: input→paint p50 / p95 / p99 | 0.1 / 0.4 / 1.6 | 0.2 / 0.6 / 1.0 |
| typing: input→idle p50 / p95 / p99 | 0.2 / 0.7 / 5.2 | 0.6 / 2.2 / 5.0 |
| typing: 60 keys at once, until idle | 13.5 | 12.5 |
| scrolling a 400-line editor (Page Down): input→paint p50 / p95 | 0.7 / 0.8 | 0.9 / 1.7 |
| scrolling: input→idle p50 / p95 | 0.8 / 1.9 | 1.7 / 4.9 |
| canvas animation (timer 16 ms): frame interval p50 / p95 / p99 | 16.7 / 19.9 / 35.7 | 16.6 / 22.8 / 40.3 |
| animation: frames in 3 s | 177 | 173 |
| window `resize` → canvas painted p50 / p95 | 3.0 / 3.5 | 3.7 / 4.7 |
| window `resize` → idle p50 / p95 | 4.6 / 9.8 | 4.4 / 11.2 |
| DrRacket: process start → main window | 1850 | 1950 |
| DrRacket: keystroke handled p50 / p95 | 1.0 / 2.9 | 1.1 / 2.2 |
| DrRacket: keystroke → idle p50 / p95 / p99 | 1.0 / 3.4 / 9.2 | 1.2 / 2.8 / 4.7 |
| small program: process start → first paint / → interactive | 580 / 590 | 390 / 400 |
| small program: peak RSS / Racket heap (MB) | 290 / 150 | 309 / 167 |
| DrRacket process: peak RSS / Racket heap (MB) | 554 / 391 | 553 / 398 |
| hitches (> 50 ms) in the series above | only resize-to-idle's first sample (2000 ms timeout, both, as on macOS) | same |
| popup menu: right-click → `demand-callback` / → closed by a queued Escape | not measurable (below) | 0.0 / 2.7 (p95 5.1) |
| modal dialog: Return → dialog's canvas painted / Escape → closed | not measurable (below) | 2.3 / 0.5 |

Presentation cost (`PLT_SKIA_METRICS`, one guibench run on skia): `present`
(dirty rows copied into the window's Cairo surface, GTK redraw queued) p50
0.1 ms, p95 0.2 ms, max 3.7 ms (a whole 900x700 frame); render + present p50
0.5 ms, p95 3.7 ms. GTK's own paint of the clipped region and its buffer
handoff to the compositor come after that, from GTK's frame clock, outside
these numbers (the earlier `bench-linux` measurement of a 900x700 blit in a GTK
canvas: 0.24 ms, 0.5 ms with the Wayland commit), so a direct Wayland shm path
was not worth adding. The native menu and dialog scenarios cannot be driven
with injected GdkEvents on Wayland (a native GTK popup menu needs the serial of
a real input event for its grab; the native dialog does not receive the
injected Escape), so they were run for skia only. The two backends are close
on Linux: skia's view-tree drawing on Skia's CPU raster is slower for the heavy
canvas (the shim's per-call overhead, see racket-skia bench-linux) and costs a
little more to idle for scrolling, while start-up to first paint is faster and
DrRacket's typing tail is shorter.

## Optimization round 2: keystroke path, idle, heap (2026-09-25)

Issues #11, #16, #17, #18, #19, #20 (milestones "Opt2 · macOS", "Opt2 · All
platforms"; racket-skia#14). Only this platform's code changed (DrRacket, the
samples, the class layer and wxme are untouched).

**Profile of a DrRacket keystroke** (headless, in-process `on-char`, 300
keys, before the changes): ~1.3-1.5 ms of process CPU per key. Of the
eventspace handler's active time (a sampling profile of all threads; blocked
threads are sampled too, so these are shares, not CPU), DrRacket, the
framework and wxme take nearly all: `on-char` → `insert` 22%, the colorer's
`match-parens` 14%, the status line's `line-numbers` 10%, the editor's
`refresh` 19%, `on-paint` mixins of DrRacket tools ~7% each. The platform's
part is the frame (`PLT_SKIA_METRICS`): 0.34-0.46 ms of rendering per key
headless at 1x, because a keystroke flushed the definitions canvas's backing
store, which marked the whole canvas dirty, so each key recomposited 82% of
the window (on the Mac at 2x: render 0.75-0.98 ms + IOSurface copy 0.15-0.22
ms per key). Frames per key: 1.0-1.4. The key's own work (wxme, class
dispatch) is the same on every backend and is not changed here.

**Changes** (each with an environment switch for A/B runs):

* *Canvas damage* (`dc.rkt`, `canvas.rkt`, `PLT_SKIA_CANVAS_DAMAGE=0`): the
  backing dc records the area drawn since the last flush from the clip of
  each drawing operation (wxme's `refresh` clips to the lines it redraws; a
  drawing operation without a clip, a new backing bitmap or an erase makes
  it the whole canvas). A DrRacket keystroke frame goes from 82% of the
  window to 0.3% (two rectangles: the line and the status line), the typing
  app's from 95% to 0.6%. redraw-test checks that such frames equal a full
  redraw, and that clipped, scaled and unclipped direct drawing is repainted.
* *Render at the end of the callback* (`surface.rkt`,
  `PLT_SKIA_INLINE_RENDER=0`): the low-priority event that marks the end of
  a callback renders and presents right there instead of waking the render
  thread (no thread hop, no wait for the system to go idle); the render
  thread waits on a semaphore instead of 2 ms polls. Measured neutral for
  latency and CPU (within noise); it removes the render thread's polling
  during long callbacks. Throughput cost: a loop that yields after every
  small change now gets a frame at each yield (guibench's 30 unsettled
  resizes on Linux 0.26 → 1.2 ms in total).
* *IOSurface pending rects* (`host-cocoa.rkt`): the surface not written by a
  present keeps the other one's rectangles as a list, not their bounding box
  (a line at the top and the status line at the bottom are two small copies).
* *Minimized windows* (cocoa, gtk, headless hosts): not rendered or presented
  while minimized (macOS: also while the application is hidden); exposed and
  repainted when shown again.

**Before / after, macOS** (M5, Cocoa host, CPU frames, windows not activated;
3 interleaved runs per configuration, every run a fresh process; before =
the switches above off; median / p95; load 3-7). In-process input is
bench-final's `scenarios.rktl`; NSEvents are `metrics-harness.rkt --backends
skia-cpu-v07,skia-cpu` (medians of per-run percentiles).

| metric (ms) | before | after | native (bench-final) |
|---|---|---|---|
| typing, in-process: input→idle | 1.48 / 2.56 | **0.36 / 1.18** | 0.26 |
| typing, NSEvents: input→idle | 1.5 / 2.6 | **0.5 / 1.4** | 0.28 |
| typing paced (80 ms/key), NSEvents: input→idle | 4.0 / 7.9 | **1.6 / 3.6** | – |
| DrRacket keystroke→idle, in-process | 3.44 / 5.14 | **2.30 / 5.5** | 1.81 |
| DrRacket keystroke→idle, NSEvents | 1.5 / 2.9 | 1.4 / 2.6 | 1.72 |
| typing frame: render / present p50 | 0.98 / 0.22 | **0.084 / 0.013** | – |
| DrRacket keystroke frame: render / present p50 | 0.75 / 0.15 | **0.15 / 0.03** | – |
| scroll (Page Down), in-process: input→idle | 2.56 | 2.57 | 1.58 |
| guibench: canvas frame / text insert 2000 / 30 settled resizes | 14.7 / 202 / 1260 | 14.5 / 208 / 1130 | 22.2 / 221 / 962 |

**Linux** (GTK host, sway in the skia-krun VM, same method, 3 runs; the Mac
was loaded, so VM numbers are noisy): typing input→idle 0.53 → **0.34** ms
(GTK 0.25), DrRacket keystroke→idle 2.24 → **2.01** ms (GTK 1.28), scrolling
1.10 → 1.00, guibench canvas frame 14.1 → 12.2 (GTK 7.0; see racket-draw's
SKIA.md: the gap is the Skia CPU raster path and the shim on Linux, not the
platform), settled resizes 652 → 560 ms (GTK 709).

**Scrolling (#19): not changed.** A plain `text%` in an `editor-canvas%`
redraws its whole visible area on Page Down, so nothing unchanged is left for
the platform to blit; DrRacket's canvases scroll with wxme's own
`scroll-via-copy` (a `copy` of the backing store plus a strip redraw), which
is an unclipped operation and repaints the canvas. A retained-frame blit
would need wxme to report the scroll (upstream code); the composite of a
full canvas is 1.0-1.2 ms at 2x, the rest of the 2.6 ms is wxme's redraw.

**Idle (#18)**, 30 s after settling (`idle-probe.rkt`, process CPU and `top`'s
idle wake-ups, no `PLT_SKIA_METRICS`):

| window | skia (Cocoa host, not key) | native Cocoa | skia headless, focused |
|---|---|---|---|
| editor | 10 ms CPU, 31 Racket thread switches, 0 wake-ups | 59 ms, 688 switches | 19 ms, 262 switches, 0 frames |
| controls (button, field, gauge) | 9 ms, 0 wake-ups | 123 ms | 12 ms |
| DrRacket | 36 ms, 0 wake-ups | 219 ms, 1 wake-up/s | 127 ms, 72 frames (caret blink) |

There is no periodic host timer: the Cocoa and GTK pumps block on the OS
queue, and the render thread only on its semaphore. A focused editor's caret
blinks every 500 ms (upstream `editor-canvas%`'s `blink-timer%`, stopped when
the window loses the focus, as natively); each blink frame is now a
caret-sized repaint. Minimized windows are not rendered (above).

**Heap (#20):** the "+17-20 MB skia platform heap" was `PLT_SKIA_METRICS`
itself (bench-final ran skia with metrics, native without): the recorder kept
every surface that presented a frame in a strong hash, so every closed window
stayed alive. Racket heap after GC for the app scenarios (startup, typing,
scroll, animation, guibench), one process each: native Cocoa 159.1 MB, skia
Cocoa host 159.1, skia headless 159.0; with metrics 174.6 before and **154.5**
after the fix. At load (racket/gui instantiated, nothing shown) skia is
141.2 MB vs native 138.0 (+3 MB: the draw shim and the platform modules).

## Performance (OpenGL canvases)

`swap-gl-buffers` is the whole present path (system: resolve blit, `glReadPixels`,
row flip, view invalidation; tinygl: `tglr_read`). "frame" is one `on-paint` of the
game's canvas (drawing + swap), from `frame-time.rkt`-style runs of 20 paints after
3 warm-ups, headless host, racket/draw on Skia; "scale" is the host's backing scale
(the games ask for hires mode, so at scale 2 the system provider draws 4x the
pixels). gl-test's 600x600 canvas: swap only.

| where | provider | canvas (px) | swap ms | frame ms |
|---|---|---|---|---|
| macOS, Apple M5 | system (CGL, "Apple M5") | gl-test 600x600 | 1.1-2.0 | |
| | | gl-test 1200x1200 (scale 2) | 7.4 (CPU frames), 5.6 (`PLT_SKIA_GPU=1`) | |
| | | checkers 800x574 / 1600x1148 | 1.2 / 4.3 | 1.8 / 5.2 |
| | | jewel 640x480 / 1280x960 | 1.2 / 3.1 | 3.6 / 4.7 |
| Linux VM (libkrun, 6 vCPU of the M5) | system (EGL, llvmpipe, Mesa 25) | gl-test 600x600 | 1.4-2.8 | |
| | | gl-test 1200x1200 (scale 2) | 5.9 | |
| | | checkers 800x574 / 1600x1148 | 2.4 / 9.9 | 8.2 / 26.7 |
| | | jewel 640x480 / 1280x960 | 1.8 / 6.8 | 7.1 / 23.0 |
| Linux VM | tinygl (1x) | gl-test 600x600 | 0.1-0.25 | |
| | | checkers 800x574 | 0.16 | 1.1 |
| | | jewel 640x480 | 0.2 | 1.2-2.5 |
| Linux VM | tinygl, `PLT_GL_SOFTWARE_HIRES=1`, scale 2 | checkers 1600x1148 / jewel 1280x960 | 0.6 / 0.6 | 3.4 / 4.2 |

With Cairo as racket/draw's backend the macOS swap of a 600x600 canvas measured
1.1-3.9 ms. The readback dominates the system provider's swap and grows with the
pixel count; TinyGL's frames are cheap because it does far less (no stencil,
blending, multisampling or perspective-correct texturing, 16-bit depth).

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

**v0.4.0-gaps**: incremental redraw with IOSurface presentation, live resize,
input methods and dead keys (macOS and iOS), clipboard images, image cursors,
file drag-and-drop, no half-drawn frames, motion compression, one paint per
resize, `PLT_SKIA_METRICS`, the performance harness, `PLT_SKIA_NO_ACTIVATE`.
271 headless checks pass on both draw backends (Skia and Cairo); 282 with the
live macOS tests (`PLT_SKIA_LIVE=1`).

**GPU window surfaces** (`v0.5.0-gpu`, issue #4): windows render into Skia GPU
surfaces on Metal; default on iOS, opt-in on macOS since 2026-09-25 (`PLT_SKIA_GPU=1`;
CPU: `PLT_SKIA_GPU=0`,
the Cairo backend, no Metal). Tests (2026-09-25): 313 checks pass with
`PLT_SKIA_GPU=1` (headless windows on offscreen Metal frames, live AppKit tests
on IOSurface-texture presentation) and 299 with `PLT_SKIA_GPU=0`; racket-draw's
dc.rkt 1386/1386 on both backends, skia-compare unchanged; on the iPad
simulator hello, form, notepad, canvas, bigbang and blackjack pass on GPU
frames, including a cold first launch.

**Linux GTK host** (`v0.6.0-gtk-host`, issue #7): `host-gtk.rkt`, real GTK 3
windows on Wayland and X11 (Xwayland) with CPU raster presentation of dirty
rectangles; the whole suite runs on it (`PLT_SKIA_TEST_HOST=gtk`) plus
gtk-host-test. Tests (2026-09-25, Linux VM above): 289 checks pass on the GTK
host under Wayland, the same 289 under X11 (`GDK_BACKEND=x11`), and 289 with
the headless host; racket/draw on Skia. Samples, games (mines, same,
lights-out, blackjack), big-bang, slideshow, plot and DrRacket (start, type,
Run, REPL) were run on it and checked by eye from screenshots (grim) of the
sway session, at scale 1, 2, 1.5 (compositor) and with
`PLT_DISPLAY_BACKING_SCALE=1.25`.

**Keystroke path and idle** (`v0.9.0-latency`, Opt2 #11 #16 #17 #18 #20): canvas
damage, rendering at the end of callbacks, minimized windows not rendered, the
metrics recorder no longer keeps closed windows. Tests (2026-09-25, macOS
headless): 303 checks pass on racket/draw's Skia and Cairo backends and 317
with `PLT_SKIA_GPU=1` (two GPU runs of five had hello-test report the Cairo
backend, 1/303 with the GPU checks of that worker skipped; not reproduced
with hello-test alone or in the other three runs; cause not found); Linux GTK host under Wayland: 271 of 272 (the one failure: `plot` is
not installed in the racket-skia-final image). The live AppKit tests
(`PLT_SKIA_LIVE=1`) were not run (they take the focus).

**OpenGL canvases** (`v0.10.0-gl`, racket-gui #21, #22, #23): `'gl` canvases,
`with-gl-context`, `swap-gl-buffers`, `get-gl-client-size` and `make-gl-bitmap` on
offscreen contexts (see "OpenGL canvases"): the `system` provider on macOS (CGL) and
Linux (EGL + Mesa), a `tinygl` provider (software, tinygl-racket) spiked on Linux.
checkers, gobblet, jewel and a games/doors scene run unmodified (`racket -l
games/checkers` etc.) on the macOS host, the headless host and the GTK host under
sway, played by scripted drags and clicks and checked by eye from screenshots; with
TinyGL on Linux too (with the fidelity gaps listed there). Tests (2026-09-26): the
whole suite passes with the GL tests included, 342 checks on macOS headless with
racket/draw on Skia and 342 on Cairo; on Linux 308 headless on both backends and
341 on the GTK host (one earlier run had halfdraw-test's timing check fail under
load; it passed on 3 reruns and in the final run).

## Limits (current)

* GPU window surfaces exist only for Metal (macOS, iOS). Linux (and the
  headless host by default) render on the CPU; Ganesh's GL and Vulkan back ends
  (`gr_direct_context_make_gl`/`_vulkan`, an EGL or Vulkan swapchain surface in
  a Wayland/X11 host) are the future work there. Canvases' backing stores stay
  CPU bitmaps (uploaded in their dirty part). A lost Metal device (eGPU
  unplugged) is not handled.
* Files dragged onto a window (macOS: the host's view takes file URLs) go to
  `on-drop-file` of the window under the drop point or the nearest parent that
  accepts dropped files (`accept-drop-files`). No native file/print dialogs.
* OpenGL (see "OpenGL canvases"): the system GL on macOS and Linux only; iOS and
  Android wait for TinyGL to be packaged (racket-mobile #36, #37) and have no
  OpenGL until then. Every system-provider `swap-gl-buffers` is a GPU-to-CPU
  readback of the whole canvas (see Performance), so GL canvases cost more per
  frame than on the native platforms, and `sync-swap` (vsync) has no effect.
  Contexts are offscreen, so there is no default framebuffer: a program that binds
  framebuffer 0 to draw "to the window" draws nowhere (bind the framebuffer that
  was bound on entry instead), and `glDrawBuffer(GL_BACK)`/`GL_FRONT` are errors on
  an FBO. Stereo and accumulation buffers are not provided. Contexts are not freed
  when their canvas is collected. The games/doors library's door bitmaps and key
  icon fail with the current sgl on every platform (`bitmap->gl-list` keyword
  arguments; a drawer taking `#:optional`), so samples/doors-demo.rkt uses neither.
* Linux (GTK host): Wayland ignores a window's position (`set-position`,
  centering) and toplevel opacity (dialog fades end without fading); GTK 3's
  scale is an integer, so a fractional compositor scale is the compositor's
  downsampling of a 2x buffer (or use `PLT_DISPLAY_BACKING_SCALE`); files
  dropped from other applications and image cursors are implemented but not
  exercised under headless sway (no drag source, no pointer device), nor is
  real pointer input through the compositor (keyboard input is, with wtype);
  frames are CPU rasters copied into GTK's buffer (no GL/Vulkan surface, no
  direct `wl_shm` path).
* Printing writes a PDF to the temporary directory (logged on `racket/gui`).
* Image cursors: macOS makes an NSCursor from the masked image; touch hosts
  have no cursor.
* Clipboard: text and images across processes (macOS: PNG, and TIFF for other
  applications; iOS: UIPasteboard PNG); other types (e.g. editor snips) stay
  in-process.
* Frames render in the low-priority event that ends a callback (in the
  eventspace's thread), or in a Racket thread of their own when a callback
  pauses (so that programs animating inside a callback are seen); a render
  waits up to 100 ms for a canvas that is drawing into its backing store.
  `PLT_SKIA_INLINE_RENDER=0`: always the render thread. A minimized window
  (or a hidden application on macOS) is not rendered until it is shown again.
* The iOS host runs on the simulator under racket-mobile's app runner (not yet
  on a device); UIKit wakes Racket's scheduler through a pipe.
* No native menu bar on macOS: menus are in the window; the application menu
  only has Hide and Quit.
* No tooltips.
* Accessibility (racket-gui#41, basic scope): `mred/private/wx/skia/a11y.rkt`
  gives every view an optional `a11y-node` (role, label, value, state,
  bounds; `press`-style actions), built lazily by walking the view tree, so
  nothing is computed while no assistive client is attached. Wired into
  button, check box, radio box, choice, list box and text-field-shaped
  canvases (buttons/checkboxes/radio buttons/choices/list rows carry a
  label and, for check boxes, a value; text fields expose role and state
  only -- reading the live editor text from here hit real lock contention
  in some editors, not chased down for this pass). Tabs, sliders, gauges,
  group panels and menus don't build a node yet. A macOS bridge
  (`host-cocoa.rkt`: `RacketA11yElement`, an `NSAccessibilityElement`
  subclass) exposes the tree to VoiceOver via
  `accessibilityRole`/`Label`/`Value`/`Children`/`Frame` and
  `accessibilityPerformPress`; proxies are rebuilt on every
  `accessibilityChildren` call rather than cached by identity, so VoiceOver's
  cursor can lose its place across updates. This was verified headless, by
  walking the tree over the widget gallery, notepad and mines
  (`gui-test/tests/racket/gui/skia/accessibility-test.rkt`: every
  button/check-box/radio-button/text-field/list-item node has a role and
  real bounds); a live on-screen check with System Events' AX bridge did
  not turn up the window's content view in its UI-element list at all
  (independent of the bridge code -- title-bar buttons showed up fine),
  so the macOS bridge is implemented and unit-tested but **not confirmed
  live with VoiceOver** in this pass -- worth a follow-up before relying on
  it. The tree itself is host-agnostic by design: an iOS/UIAccessibility,
  GTK/AT-SPI or Windows/UIA bridge (racket-gui#42) plugs in the same way
  host-cocoa.rkt does, by walking `a11y-tree-for-view` and calling
  `a11y-notify`; #42 is not implemented here.
* Changes made by a callback of the window's eventspace are presented when the
  callback returns (or when it pauses: sleeping or waiting lets the system go
  idle, so animations inside callbacks are seen; or after 100 ms of computing),
  so no frame shows a view tree or a canvas changed half-way. Drawing on a
  canvas's dc from another thread (not the eventspace's) can still be seen
  mid-sequence, as with the native backends.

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
