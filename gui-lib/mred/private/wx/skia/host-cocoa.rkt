#lang racket/base
;; macOS host: NSApplication + one NSWindow per top-level window, whose content
;; view shows the frame bitmap as layer contents and forwards input. The event
;; loop integration follows cocoa/queue.rkt: AppKit events are pulled from
;; Racket's scheduler (nextEventMatchingMask:) and `sendEvent:` runs in atomic
;; mode in a Racket thread; the view's handlers only translate the event and
;; call the window's handler, which queues work into an eventspace.
(require ffi/unsafe
         ffi/unsafe/objc
         ffi/unsafe/schedule
         ffi/unsafe/atomic
         racket/class
         racket/draw
         racket/draw/unsafe/cairo
         (only-in racket/draw/private/local get-cairo-surface)
         "host.rkt"
         "a11y.rkt"
         "metal-cocoa.rkt"
         "../cocoa/utils.rkt"
         "../cocoa/types.rkt"
         "../cocoa/const.rkt"
         "../cocoa/keycode.rkt"
         "../common/queue.rkt"
         "../common/freeze.rkt"
         "../common/handlers.rkt"
         "../../lock.rkt")

(provide host%
         ;; for tests:
         (protect-out bitmap->cgimage cgimage-argb-at cursor-for))

(import-class NSApplication NSWindow NSView NSEvent NSDate NSScreen NSCursor
              NSPasteboard NSMenu NSMenuItem NSArray NSDictionary NSUserDefaults
              NSThread NSProcessInfo NSColor NSAppearance NSImage NSBitmapImageRep
              NSTrackingArea NSRunLoop NSAutoreleasePool)

(unless (tell #:type _BOOL NSThread isMainThread)
  (error 'racket/gui "cannot instantiate in a non-main place on Mac OS"))

;; Hide the command-line arguments from NSApplication (see cocoa/queue.rkt)
(void
 (tell (tell NSUserDefaults standardUserDefaults)
       registerDefaults:
       (tell NSDictionary
             dictionaryWithObjects:
             (tell NSArray
                   arrayWithObjects: #:type (_vector i _NSString) (vector "NO")
                   count: #:type _NSUInteger 1)
             forKeys:
             (tell NSArray
                   arrayWithObjects: #:type (_vector i _NSString) (vector "NSTreatUnknownArgumentsAsOpen")
                   count: #:type _NSUInteger 1))))

(define app (tell NSApplication sharedApplication))

;; ------------------------------------------------------------
;; wake-up event

(define wake-evt
  (tell NSEvent
        otherEventWithType: #:type _NSUInteger NSApplicationDefined
        location: #:type _NSPoint (make-NSPoint 0.0 0.0)
        modifierFlags: #:type _NSUInteger 0
        timestamp: #:type _double 0.0
        windowNumber: #:type _NSUInteger 0
        context: #:type _pointer #f
        subtype: #:type _short 0
        data1: #:type _NSInteger 0
        data2: #:type _NSInteger 0))
(retain wake-evt)
(define (post-dummy-event)
  (tell #:type _void app postEvent: wake-evt atStart: #:type _BOOL YES))

;; ------------------------------------------------------------
;; application delegate

(define-objc-class RacketSkiaAppDelegate NSObject
  []
  [-a _NSUInteger (applicationShouldTerminate: [_id a])
      (queue-quit-event)
      0]
  [-a _BOOL (application: [_id theApplication] openFile: [_NSString filename])
      (queue-file-event (string->path filename))
      (post-dummy-event)
      #t]
  [-a _void (applicationDidFinishLaunching: [_id notification])
      (queue-start-empty-event)]
  [-a _BOOL (applicationShouldHandleReopen: [_id a] hasVisibleWindows: [_BOOL has-visible?])
      has-visible?])

(define app-delegate (tell (tell RacketSkiaAppDelegate alloc) init))
(tellv app setDelegate: app-delegate)

(define NSApplicationActivationPolicyRegular 0)
(define NSApplicationActivationPolicyAccessory 1)
(tellv app setActivationPolicy: #:type _int NSApplicationActivationPolicyAccessory)

;; PLT_SKIA_NO_ACTIVATE=1 (set by the tests and benchmarks): never take the focus from the
;; user: stay an accessory application (no Dock icon, no menu bar), never activate, and
;; order windows in without making them key.
(define no-activate? (equal? (getenv "PLT_SKIA_NO_ACTIVATE") "1"))
(define promoted? #f)
(define (promote-to-gui!)
  (unless (or promoted? no-activate?)
    (set! promoted? #t)
    (tellv app setActivationPolicy: #:type _int NSApplicationActivationPolicyRegular)
    (install-app-menu)
    (tellv app activateIgnoringOtherApps: #:type _BOOL #t)))

;; A minimal application menu (the program's own menus are drawn in its
;; windows): Hide, Hide Others, Quit.
(define (install-app-menu)
  (with-autorelease
    (define mb (tell (tell NSMenu alloc) init))
    (define app-item (tell (tell NSMenuItem alloc) init))
    (tellv mb addItem: app-item)
    (define app-menu (tell (tell NSMenu alloc) init))
    (define name (let ([n (tell #:type _NSString (tell NSProcessInfo processInfo) processName)])
                   (or n "Racket")))
    (define (add title sel key)
      (tellv app-menu addItem:
             (tell (tell NSMenuItem alloc)
                   initWithTitle: #:type _NSString title
                   action: #:type _SEL sel
                   keyEquivalent: #:type _NSString key)))
    (add (string-append "Hide " name) (selector hide:) "h")
    (add (string-append "Quit " name) (selector terminate:) "q")
    (tellv app-item setSubmenu: app-menu)
    (tellv app setMainMenu: mb)))

(tellv app finishLaunching)

;; ------------------------------------------------------------
;; pipe + CFSocket: a background `sleep` in Racket's scheduler wakes AppKit

(define pipe2 (get-ffi-obj 'pipe #f (_fun _pointer -> _int)))
(define read2 (get-ffi-obj 'read #f (_fun _int _pointer _long -> _long)))
(define read-buf (make-bytes 1))
(define-values (ready_sock write_sock)
  (let ([s (malloc 'raw 2 _int)])
    (unless (zero? (pipe2 s))
      (error "pipe didn't create fds"))
    (let ([r (ptr-ref s _int 0)]
          [w (ptr-ref s _int 1)])
      (free s)
      (values r w))))

(define (socket_callback)
  (read2 ready_sock read-buf 1)
  (post-dummy-event))

(define _CFIndex _uint)
(define-cstruct _CFSocketContext ([version _CFIndex]
                                  [info _pointer]
                                  [retain (_fun #:atomic? #t #:async-apply (lambda (f) (f))
                                                _pointer -> _pointer)]
                                  [release (_fun #:atomic? #t #:async-apply (lambda (f) (f))
                                                 _pointer -> _void)]
                                  [copyDescription (_fun #:atomic? #t #:async-apply (lambda (f) (f))
                                                         _pointer -> _NSString)]))
(define (sock_retain v) #f)
(define (sock_release v) (void))
(define (sock_copy_desc v) "sock")
(define sock-context (make-CFSocketContext 0 #f sock_retain sock_release sock_copy_desc))
(define _CFSocketCallBack (_fun #:atomic? #t #:async-apply (lambda (f) (f)) -> _void))
(define-cf CFAllocatorGetDefault (_fun -> _pointer))
(define-cf CFSocketCreateWithNative (_fun _pointer _int _uint _CFSocketCallBack
                                          _CFSocketContext-pointer -> _pointer))
(define-cf CFSocketCreateRunLoopSource (_fun _pointer _pointer _CFIndex -> _pointer))
(define-cf CFRunLoopAddSource (_fun _pointer _pointer _pointer -> _void))
(define-cf kCFRunLoopDefaultMode _pointer)
(define kCFSocketReadCallBack 1)
(let* ([rl (tell #:type _pointer (tell NSRunLoop currentRunLoop) getCFRunLoop)]
       [cfs (CFSocketCreateWithNative (CFAllocatorGetDefault) ready_sock kCFSocketReadCallBack
                                      socket_callback sock-context)]
       [source (CFSocketCreateRunLoopSource (CFAllocatorGetDefault) cfs 0)])
  (CFRunLoopAddSource rl source kCFRunLoopDefaultMode))

;; ------------------------------------------------------------
;; event pump

(define-cocoa NSDefaultRunLoopMode _id)
(define distantFuture (tell NSDate distantFuture))
(define NSAnyEventMask (sub1 (arithmetic-shift 1 (* 8 (ctype-sizeof _NSUInteger)))))

;; atomic mode
(define (check-one-event wait? dequeue?)
  (pre-event-sync wait?)
  (let ([pool (tell (tell NSAutoreleasePool alloc) init)])
    (begin0
      (let ([evt (with-blocking-tell
                   (tell app nextEventMatchingMask: #:type _NSUInteger NSAnyEventMask
                         untilDate: (if wait? distantFuture #f)
                         inMode: NSDefaultRunLoopMode
                         dequeue: #:type _BOOL dequeue?))])
        (and evt
             (begin
               (when dequeue?
                 (define es (and (= NSLeftMouseDown (tell #:type _NSUInteger evt type))
                                 (window-eventspace (tell evt window))))
                 (cond
                   [es
                    ;; A press may start AppKit's live-resize (or window-drag) loop inside
                    ;; `sendEvent:`. As in cocoa/queue.rkt, it is sent from the window's
                    ;; eventspace thread at a retry point, so that windowDidResize: can run
                    ;; that eventspace's work there with `constrained-reply`.
                    (retain evt)
                    (queue-event es (lambda ()
                                      (call-as-nonatomic-retry-point
                                       (lambda ()
                                         (with-autorelease
                                           (tellv app sendEvent: evt)
                                           (release evt))))))]
                   [else (tellv app sendEvent: evt)]))
               #t)))
      (tellv pool release))))

(define (window-eventspace w)
  (and w
       (let ([owner (and (tell #:type _BOOL w isKindOfClass: (tell RacketSkiaWindow class))
                         (get-ivar w owner))])
         (and owner (send owner get-eventspace-or-false)))))

(define (dispatch-all-ready)
  (when (check-one-event #f #t)
    (dispatch-all-ready)))

(define (sleep-until-event)
  (check-one-event #t #f))

(define started? #f)
(define (start-event-pump!)
  (unless started?
    (set! started? #t)
    (set-check-queue! (lambda () (check-one-event #f #f)))
    (set-platform-queue-sync! (lambda () (dispatch-all-ready)))
    (thread (lambda ()
              (let loop ()
                (sync/timeout 0.05 (system-idle-evt))
                (sync queue-evt)
                (atomically (dispatch-all-ready))
                (loop))))
    (post-dummy-event)
    (unsafe-set-sleep-in-thread! sleep-until-event write_sock)))

;; ------------------------------------------------------------
;; geometry helpers (Cocoa screen coordinates are y-up from the main screen's bottom)

(define (main-screen-height)
  (NSSize-height (NSRect-size (tell #:type _NSRect (tell NSScreen mainScreen) frame))))

(define (->int v) (inexact->exact (round v)))

;; ------------------------------------------------------------
;; images for presentation

(define-cg CGColorSpaceCreateDeviceRGB (_fun -> _pointer))
(define-cg CGColorSpaceRelease (_fun _pointer -> _void))
(define-cf CFDataCreate (_fun _pointer _pointer _long -> _pointer))
(define-cf CFRelease (_fun _pointer -> _void))
(define-cg CGDataProviderCreateWithCFData (_fun _pointer -> _pointer))
(define-cg CGDataProviderRelease (_fun _pointer -> _void))
(define-cg CGImageCreate (_fun _size _size _size _size _size _pointer _uint32 _pointer
                               _pointer _bool _int -> _pointer))
(define-cg CGImageRelease (_fun _pointer -> _void))
(define kCGImageAlphaPremultipliedFirst 2)
(define kCGBitmapByteOrder32Little (arithmetic-shift 2 12))
(define kCGBitmapByteOrder32Big (arithmetic-shift 4 12))
(define color-space (CGColorSpaceCreateDeviceRGB))

;; PLT_SKIA_PRESENT=argb: always copy pixels with get-argb-pixels (slower; for testing)
(define force-argb? (equal? (getenv "PLT_SKIA_PRESENT") "argb"))

;; -> CGImageRef (caller releases), from a racket/draw bitmap
(define (bitmap->cgimage bm #:force-argb? [force-argb? force-argb?])
  (define s (send bm get-backing-scale))
  (define pw (inexact->exact (ceiling (* s (send bm get-width)))))
  (define ph (inexact->exact (ceiling (* s (send bm get-height)))))
  (define surface (and (not force-argb?)
                       (with-handlers ([exn:fail? (lambda (e) #f)])
                         (send bm get-cairo-surface))))
  (define-values (data stride order)
    (cond
      [(and surface
            (begin (cairo_surface_flush surface) #t)
            (cairo_image_surface_get_data* surface))
       => (lambda (p)
            ;; Cairo ARGB32: native-endian premultiplied = BGRA bytes on little-endian
            (values (CFDataCreate #f p (* (cairo_image_surface_get_stride surface) ph))
                    (cairo_image_surface_get_stride surface)
                    kCGBitmapByteOrder32Little))]
      [else
       (define bstr (make-bytes (* 4 pw ph)))
       (send bm get-argb-pixels 0 0 pw ph bstr #f #t #:unscaled? #t)
       (values (CFDataCreate #f bstr (bytes-length bstr)) (* 4 pw) kCGBitmapByteOrder32Big)]))
  (define prov (CGDataProviderCreateWithCFData data))
  (define img (CGImageCreate pw ph 8 32 stride color-space
                             (bitwise-ior order kCGImageAlphaPremultipliedFirst)
                             prov #f #f 0))
  (CGDataProviderRelease prov)
  (CFRelease data)
  img)

;; ------------------------------------------------------------
;; IOSurface presentation: the layer shows an IOSurface, which Core Animation
;; composites without copying. A new CGImage per frame costs a ~5 ms commit for
;; a 1600x1200-pixel window (Core Animation copies the image); with IOSurfaces
;; only the rows of the dirty rectangles are copied, and the commit is ~0.1 ms.
;; Two surfaces alternate, so the one being written is never the one on screen;
;; each keeps the region it has not received yet (the other surface's updates).
;; PLT_SKIA_PRESENT=cgimage selects the CGImage path.
(define iosurface-lib (with-handlers ([exn:fail? (lambda (e) #f)])
                        (ffi-lib "/System/Library/Frameworks/IOSurface.framework/IOSurface")))
(define (ios-ffi name type) (and iosurface-lib (get-ffi-obj name iosurface-lib type (lambda () #f))))
(define IOSurfaceCreate (ios-ffi "IOSurfaceCreate" (_fun _pointer -> _pointer)))
(define IOSurfaceLock (ios-ffi "IOSurfaceLock" (_fun _pointer _uint32 _pointer -> _int)))
(define IOSurfaceUnlock (ios-ffi "IOSurfaceUnlock" (_fun _pointer _uint32 _pointer -> _int)))
(define IOSurfaceGetBaseAddress (ios-ffi "IOSurfaceGetBaseAddress" (_fun _pointer -> _pointer)))
(define IOSurfaceGetBytesPerRow (ios-ffi "IOSurfaceGetBytesPerRow" (_fun _pointer -> _size)))
(define use-iosurface? (and IOSurfaceCreate
                            (not (equal? (getenv "PLT_SKIA_PRESENT") "cgimage"))
                            (not force-argb?)))
(import-class NSNumber NSAttributedString NSData NSURL NSWorkspace
              NSString NSMutableArray NSAccessibilityElement)

;; the general pasteboard, or a private one named by PLT_SKIA_PASTEBOARD (tests)
(define (the-pasteboard)
  (define n (getenv "PLT_SKIA_PASTEBOARD"))
  (if n
      (tell NSPasteboard pasteboardWithName: #:type _NSString n)
      (tell NSPasteboard generalPasteboard)))
(define (nsdata->bytes d)
  (define n (tell #:type _NSUInteger d length))
  (define b (make-bytes n))
  (memcpy b (tell #:type _pointer d bytes) n)
  b)
(import-protocol NSTextInputClient)
(define NSNotFound (sub1 (arithmetic-shift 1 63)))
(define (make-iosurface pw ph)
  (define (key n) (get-ffi-obj n iosurface-lib _pointer))
  (define (num n) (tell NSNumber numberWithLong: #:type _long n))
  (define keys (list (key "kIOSurfaceWidth") (key "kIOSurfaceHeight")
                     (key "kIOSurfaceBytesPerElement") (key "kIOSurfacePixelFormat")))
  (define vals (list (num pw) (num ph) (num 4) (num #x42475241))) ; 'BGRA', premultiplied like Cairo's ARGB32
  (with-autorelease
    (IOSurfaceCreate
     (tell NSDictionary dictionaryWithObjects: (tell NSArray arrayWithObjects: #:type (_list i _id) vals
                                                     count: #:type _NSUInteger 4)
           forKeys: (tell NSArray arrayWithObjects: #:type (_list i _pointer) keys
                          count: #:type _NSUInteger 4)))))

;; rects: list of #(l t r b) in device pixels; copies those rows of src into the surface
(define (copy-rects-to-iosurface! surf src src-stride pw ph rects)
  (IOSurfaceLock surf 0 #f)
  (define dst (IOSurfaceGetBaseAddress surf))
  (define dst-stride (IOSurfaceGetBytesPerRow surf))
  (for ([r (in-list rects)])
    (define l (max 0 (vector-ref r 0))) (define t (max 0 (vector-ref r 1)))
    (define rr (min pw (vector-ref r 2))) (define b (min ph (vector-ref r 3)))
    (when (and (< l rr) (< t b))
      (define n (* 4 (- rr l)))
      (for ([y (in-range t b)])
        (memcpy dst (+ (* y dst-stride) (* 4 l)) src (+ (* y src-stride) (* 4 l)) n))))
  (IOSurfaceUnlock surf 0 #f))

(define (rect-union a b)
  (vector (min (vector-ref a 0) (vector-ref b 0)) (min (vector-ref a 1) (vector-ref b 1))
          (max (vector-ref a 2) (vector-ref b 2)) (max (vector-ref a 3) (vector-ref b 3))))
(define (rects-touch? a b)
  (and (<= (vector-ref a 0) (vector-ref b 2)) (<= (vector-ref b 0) (vector-ref a 2))
       (<= (vector-ref a 1) (vector-ref b 3)) (<= (vector-ref b 1) (vector-ref a 3))))
;; the rectangles of `rs` added to the list `into`: one that touches another is merged into
;; it; beyond 8 rectangles, their bounding box
(define (merge-rects into rs)
  (define l
    (for/fold ([l into]) ([r (in-list rs)])
      (let loop ([r r] [l l] [kept null])
        (cond
          [(null? l) (cons r kept)]
          [(rects-touch? r (car l)) (loop (rect-union r (car l)) (append kept (cdr l)) null)]
          [else (loop r (cdr l) (cons (car l) kept))]))))
  (if ((length l) . > . 8)
      (list (for/fold ([u (car l)]) ([r (in-list (cdr l))]) (rect-union u r)))
      l))

;; draws a CGImage into a one-pixel ARGB context: (list a r g b) at device pixel x, y
(define-cg CGBitmapContextCreate (_fun _pointer _size _size _size _size _pointer _uint32 -> _pointer))
(define-cg CGContextDrawImage (_fun _pointer _NSRect _pointer -> _void))
(define-cg CGContextRelease (_fun _pointer -> _void))
(define-cg CGImageGetWidth (_fun _pointer -> _size))
(define-cg CGImageGetHeight (_fun _pointer -> _size))
(define (cgimage-argb-at img x y)
  (define buf (make-bytes 4 0))
  (define ctx (CGBitmapContextCreate buf 1 1 8 4 color-space
                                     (bitwise-ior kCGBitmapByteOrder32Big kCGImageAlphaPremultipliedFirst)))
  (define w (CGImageGetWidth img))
  (define h (CGImageGetHeight img))
  ;; CG's origin is bottom-left: place the image so that pixel (x, y) lands on (0, 0)
  (CGContextDrawImage ctx (make-NSRect (make-NSPoint (- x) (- (- h y 1))) (make-NSSize w h)) img)
  (CGContextRelease ctx)
  (bytes->list buf))

;; ------------------------------------------------------------
;; cursors

(define cursors (make-hasheq))
(define image-cursors (make-weak-hasheq)) ; bitmap -> NSCursor
(define (cursor-for sym)
  (if (vector? sym) (image-cursor-for sym) (standard-cursor-for sym)))
;; an image cursor: #(bitmap hot-x hot-y), the bitmap at backing scale 1 in points
(define (image-cursor-for v)
  (define bm (vector-ref v 0))
  (or (hash-ref image-cursors bm #f)
      (let ()
        (define o (open-output-bytes))
        (send bm save-file o 'png)
        (define png (get-output-bytes o))
        (define c
          (with-autorelease
            (define data (tell NSData dataWithBytes: #:type _bytes png length: #:type _NSUInteger (bytes-length png)))
            (define img (tell (tell NSImage alloc) initWithData: data))
            (tellv img setSize: #:type _NSSize (make-NSSize (send bm get-width) (send bm get-height)))
            (define cur (tell (tell NSCursor alloc) initWithImage: img
                              hotSpot: #:type _NSPoint (make-NSPoint (vector-ref v 1) (vector-ref v 2))))
            (tellv img release)
            cur))
        (hash-set! image-cursors bm c)
        c)))
(define (standard-cursor-for sym)
  (or (hash-ref cursors sym #f)
      (let ([c (case sym
                 [(ibeam) (tell NSCursor IBeamCursor)]
                 [(hand) (tell NSCursor pointingHandCursor)]
                 [(cross bullseye) (tell NSCursor crosshairCursor)]
                 [(size-n/s) (tell NSCursor resizeUpDownCursor)]
                 [(size-e/w) (tell NSCursor resizeLeftRightCursor)]
                 [(blank) (tell NSCursor arrowCursor)]
                 [else (tell NSCursor arrowCursor)])])
        (retain c)
        (hash-set! cursors sym c)
        c)))

;; ------------------------------------------------------------
;; input translation

(define (mods-of flags)
  (define (bit m s) (if (zero? (bitwise-and flags m)) null (list s)))
  (append (bit NSShiftKeyMask 'shift)
          (bit NSControlKeyMask 'control)
          (bit NSCommandKeyMask 'meta)
          (bit NSAlternateKeyMask 'alt)
          (bit NSAlphaShiftKeyMask 'caps)))

(define (buttons-now)
  (define b (tell #:type _NSUInteger NSEvent pressedMouseButtons))
  (append (if (bitwise-bit-set? b 0) '(left) null)
          (if (bitwise-bit-set? b 1) '(right) null)
          (if (bitwise-bit-set? b 2) '(middle) null)))

(define (event-point view evt)
  (define p (tell #:type _NSPoint view
                  convertPoint: #:type _NSPoint (tell #:type _NSPoint evt locationInWindow)
                  fromView: #f))
  (values (NSPoint-x p) (NSPoint-y p)))

(define (evt-time evt)
  (inexact->exact (floor (* 1000 (tell #:type _double evt timestamp)))))

(define (call-handler view e)
  (define win (get-ivar view owner))
  (when win ((send win get-handler) e)))

(define (mouse view evt kind button)
  (define-values (x y) (event-point view evt))
  (call-handler view
                (hevent kind x y button (buttons-now)
                        (mods-of (tell #:type _NSUInteger evt modifierFlags))
                        #f #f #f 0 0
                        ;; clickCount is defined only for button presses and releases: AppKit raises
                        ;; for other events (tracking-area enter/exit reach this path too)
                        (if (memq kind '(mouse-down mouse-up))
                            (tell #:type _NSInteger evt clickCount)
                            0)
                        (evt-time evt)))
  (define win (get-ivar view owner))
  (when win (send win apply-cursor)))

;; Text input (NSTextInputClient). A key press that is not a shortcut or a special key
;; goes through the input system ([view interpretKeyEvents:]), which calls back
;; insertText: (text, possibly composed: a dead key followed by a letter, an IME's
;; conversion), setMarkedText: (the composition so far, shown by the platform at the caret)
;; or doCommandBySelector: (not text: handled as an ordinary key press). Plain characters
;; still arrive as key-down events with that character, so keymaps and on-char see them.
(define current-key-evt #f)      ; the key press being interpreted
(define key-produced? #f)        ; did the input system produce text/marked text/a command for it
(define marked-text "")          ; composition in progress ("" = none)
(define marked-sel (cons 0 0))

(define (->string s)
  ;; an NSString or NSAttributedString
  (cond
    [(not s) ""]
    [(tell #:type _BOOL s isKindOfClass: (tell NSAttributedString class))
     (tell #:type _NSString s string)]
    [else (tell #:type _NSString s description)]))

(define (send-marked view str start len)
  (set! marked-text str)
  (set! marked-sel (cons start len))
  (call-handler view (hevent 'marked start len #f null null #f #f str 0 0 0
                             (if current-key-evt (evt-time current-key-evt) 0))))

(define (insert-text view str)
  (set! key-produced? #t)
  (define had-marked? (positive? (string-length marked-text)))
  (when had-marked? (send-marked view "" 0 0))
  (define evt current-key-evt)
  (define chars (and evt (tell #:type _NSString evt characters)))
  (cond
    [(and evt (not had-marked?) (equal? str chars) (= 1 (string-length str)))
     ;; an ordinary key: a key-down event with its character
     (key-event view evt 'key-down)]
    [(positive? (string-length str))
     (call-handler view (hevent 'text #f #f #f null null #f #f str 0 0 0
                                (if evt (evt-time evt) 0)))]
    [else (void)]))

(define (key view evt kind)
  (define flags (tell #:type _NSUInteger evt modifierFlags))
  (define mods (mods-of flags))
  (cond
    [(and (eq? kind 'key-down)
          (or (positive? (string-length marked-text))
              (and (null? (remq 'shift (remq 'caps (remq 'alt mods))))
                   (not (map-key-code (tell #:type _ushort evt keyCode))))))
     ;; text, or anything while composing: through the input system
     (set! current-key-evt evt)
     (set! key-produced? #f)
     (tellv view interpretKeyEvents: (tell NSArray arrayWithObject: evt))
     (set! current-key-evt #f)]
    [else (key-event view evt kind)]))

(define (key-event view evt kind)
  (define flags (tell #:type _NSUInteger evt modifierFlags))
  (define code (tell #:type _ushort evt keyCode))
  (define chars (tell #:type _NSString evt characters))
  (define ign (tell #:type _NSString evt charactersIgnoringModifiers))
  (define mods (mods-of flags))
  (define special (map-key-code code))
  (define k
    (cond
      [special special]
      [(and (memq 'control mods) (string? ign) (= 1 (string-length ign)))
       (string-ref ign 0)]
      [(and (string? chars) (= 1 (string-length chars)))
       (let ([c (string-ref chars 0)])
         (case c
           [(#\u7F) #\backspace]
           [(#\u3) #\return]
           [else c]))]
      [else #f]))
  (cond
    [k
     (call-handler view
                   (hevent kind #f #f #f null mods k
                           (and (string? ign) (= 1 (string-length ign)) (string-ref ign 0))
                           #f 0 0 0 (evt-time evt)))]
    [(and (eq? kind 'key-down) (string? chars) (positive? (string-length chars)))
     (call-handler view (hevent 'text #f #f #f null mods #f #f chars 0 0 0 (evt-time evt)))]
    [else (void)]))

;; ------------------------------------------------------------
;; accessibility (racket-gui#41, basic scope): a minimal bridge from the
;; host-agnostic tree in a11y.rkt to VoiceOver, via one NSAccessibilityElement
;; proxy per a11y-node. Deliberately basic: proxies are rebuilt on every
;; `accessibilityChildren` call (no stable identity across calls), there are
;; no line/caret/selection ranges and no change notifications. Covers the
;; controls that build an a11y-node today (button, check box, radio box,
;; choice, list box, text fields); see SKIA.md and racket-gui#42 for the
;; rest (other-platform bridges, richer semantics), left for later.

(define (a11y-role-string role)
  (case role
    [(button) "AXButton"]
    [(check-box) "AXCheckBox"]
    [(radio-button) "AXRadioButton"]
    [(radio-group) "AXRadioGroup"]
    [(combo-box) "AXPopUpButton"]
    [(list-box) "AXList"]
    [(list-item) "AXRow"]
    [(text-field) "AXTextField"]
    [else "AXGroup"]))

;; a container role exposes itself only through its children (VoiceOver
;; steps into it, never lands "on" it)
(define (a11y-container-role? role) (memq role '(radio-group list-box)))

(define-objc-class RacketA11yElement NSAccessibilityElement
  ;; node: the a11y-node (a11y.rkt) this proxy shows
  ;; owner-view: the RacketSkiaView whose coordinate space `node`'s bounds are in
  [node owner-view]
  [-a _NSString (accessibilityRole)
      (a11y-role-string (a11y-node-role (get-ivar self node)))]
  [-a _NSString (accessibilityLabel)
      (or (a11y-node-label (get-ivar self node)) "")]
  [-a _id (accessibilityValue)
      (define v (a11y-node-value (get-ivar self node)))
      (cond
        [(string? v) (tell NSString stringWithString: #:type _NSString v)]
        [(boolean? v) (tell NSNumber numberWithBool: #:type _BOOL v)]
        [(real? v) (tell NSNumber numberWithDouble: #:type _CGFloat (exact->inexact v))]
        [else #f])]
  [-a _BOOL (isAccessibilityEnabled)
      (not (memq 'disabled (a11y-node-state (get-ivar self node))))]
  [-a _BOOL (isAccessibilityFocused)
      (and (memq 'focused (a11y-node-state (get-ivar self node))) #t)]
  [-a _BOOL (isAccessibilityElement)
      (not (a11y-container-role? (a11y-node-role (get-ivar self node))))]
  [-a _NSRect (accessibilityFrame)
      (define n (get-ivar self node))
      (define ov (get-ivar self owner-view))
      (define-values (x y w h) (apply values (a11y-node-bounds n)))
      (define r-in-win (tell #:type _NSRect ov convertRect: #:type _NSRect
                             (make-NSRect (make-NSPoint x y) (make-NSSize w h)) toView: #f))
      (define win (tell ov window))
      (if win (tell #:type _NSRect win convertRectToScreen: #:type _NSRect r-in-win) r-in-win)]
  [-a _id (accessibilityChildren)
      (a11y-node-array (a11y-node-children (get-ivar self node)) (get-ivar self owner-view) self)]
  [-a _BOOL (accessibilityPerformPress)
      (a11y-perform (get-ivar self node) 'press)
      #t])

;; build an NSArray of RacketA11yElement, one per node, parented to `parent`
(define (a11y-node-array nodes owner-view parent)
  (define arr (tell NSMutableArray array))
  (for ([n (in-list nodes)])
    (define el (as-objc-allocation (tell (tell RacketA11yElement alloc) init)))
    (set-ivar! el node n)
    (set-ivar! el owner-view owner-view)
    (tellv el setAccessibilityParent: parent)
    (tellv arr addObject: el)
    (tellv el release))
  arr)

;; ------------------------------------------------------------
;; the content view

(define-objc-class RacketSkiaView NSView
  #:protocols (NSTextInputClient)
  [owner]
  [-a _BOOL (isFlipped) #t]
  [-a _BOOL (acceptsFirstResponder) #t]
  [-a _BOOL (acceptsFirstMouse: [_id e]) #t]
  [-a _BOOL (wantsUpdateLayer) #t]
  [-a _void (updateLayer)
      (define win (get-ivar self owner))
      (when win (send win refresh-layer))]
  [-a _void (mouseDown: [_id e]) (mouse self e 'mouse-down 'left)]
  [-a _void (mouseUp: [_id e]) (mouse self e 'mouse-up 'left)]
  [-a _void (mouseDragged: [_id e]) (mouse self e 'mouse-move #f)]
  [-a _void (mouseMoved: [_id e]) (mouse self e 'mouse-move #f)]
  [-a _void (mouseExited: [_id e]) (mouse self e 'mouse-leave #f)]
  [-a _void (rightMouseDown: [_id e]) (mouse self e 'mouse-down 'right)]
  [-a _void (rightMouseUp: [_id e]) (mouse self e 'mouse-up 'right)]
  [-a _void (rightMouseDragged: [_id e]) (mouse self e 'mouse-move #f)]
  [-a _void (otherMouseDown: [_id e]) (mouse self e 'mouse-down 'middle)]
  [-a _void (otherMouseUp: [_id e]) (mouse self e 'mouse-up 'middle)]
  [-a _void (otherMouseDragged: [_id e]) (mouse self e 'mouse-move #f)]
  [-a _void (scrollWheel: [_id e])
      (define-values (x y) (event-point self e))
      (define precise? (tell #:type _BOOL e hasPreciseScrollingDeltas))
      (define (d v) (if precise? (/ v 12.0) v))
      (call-handler self
                    (hevent 'wheel x y #f (buttons-now)
                            (mods-of (tell #:type _NSUInteger e modifierFlags))
                            #f #f #f
                            (d (tell #:type _CGFloat e scrollingDeltaX))
                            (d (tell #:type _CGFloat e scrollingDeltaY))
                            0 (evt-time e)))]
  [-a _void (keyDown: [_id e]) (key self e 'key-down)]
  [-a _void (keyUp: [_id e]) (key-event self e 'key-up)]
  ;; NSTextInputClient
  [-a _void (insertText: [_id str] replacementRange: [_NSRange r])
      (insert-text self (->string str))]
  [-a _void (setMarkedText: [_id str] selectedRange: [_NSRange sel] replacementRange: [_NSRange r])
      (set! key-produced? #t)
      (define s (->string str))
      ;; ranges are in UTF-16 units; the composition is short, convert through a Racket string
      (define (cp i) (let loop ([k 0] [u 0])
                       (if (or (>= k (string-length s)) (>= u i)) k
                           (loop (add1 k) (+ u (if (> (char->integer (string-ref s k)) #xFFFF) 2 1))))))
      (define start (cp (NSRange-location sel)))
      (send-marked self s start (- (cp (+ (NSRange-location sel) (NSRange-length sel))) start))]
  [-a _void (unmarkText)
      (when (positive? (string-length marked-text)) (send-marked self "" 0 0))]
  [-a _BOOL (hasMarkedText) (positive? (string-length marked-text))]
  [-a _NSRange (markedRange)
      (if (positive? (string-length marked-text))
          (make-NSRange 0 (string-length marked-text))
          (make-NSRange NSNotFound 0))]
  [-a _NSRange (selectedRange)
      (make-NSRange (car marked-sel) (cdr marked-sel))]
  [-a _id (validAttributesForMarkedText) (tell NSArray array)]
  [-a _id (attributedSubstringForProposedRange: [_NSRange r] actualRange: [_pointer ar]) #f]
  [-a _NSUInteger (characterIndexForPoint: [_NSPoint p]) NSNotFound]
  [-a _NSRect (firstRectForCharacterRange: [_NSRange r] actualRange: [_pointer ar])
      ;; the caret the platform reported (window points, y down) -> screen (y up)
      (define win (get-ivar self owner))
      (define c (and win (send win get-text-caret)))
      (define w (tell self window))
      (define-values (x y cw ch) (if c (apply values c) (values 0 0 1 16)))
      (define in-win (tell #:type _NSPoint self convertPoint: #:type _NSPoint (make-NSPoint x (+ y ch))
                           toView: #f))
      (define r2 (tell #:type _NSRect w convertRectToScreen:
                       #:type _NSRect (make-NSRect in-win (make-NSSize cw ch))))
      r2]
  [-a _void (doCommandBySelector: [_SEL sel])
      ;; not text (Return, arrows, Delete, Escape ... without a composition): an ordinary key
      (set! key-produced? #t)
      (when current-key-evt (key-event self current-key-evt 'key-down))]
  ;; files dragged from the Finder (NSDraggingDestination): each file becomes a 'drop-file
  ;; event at the drop point, which the surface gives to the window under it (on-drop-file)
  [-a _NSUInteger (draggingEntered: [_id info]) 1] ; NSDragOperationCopy
  [-a _NSUInteger (draggingUpdated: [_id info]) 1]
  [-a _BOOL (prepareForDragOperation: [_id info]) #t]
  [-a _BOOL (performDragOperation: [_id info])
      (define p (tell #:type _NSPoint self convertPoint: #:type _NSPoint
                      (tell #:type _NSPoint info draggingLocation) fromView: #f))
      (define urls (tell (tell info draggingPasteboard)
                         readObjectsForClasses: (tell NSArray arrayWithObject: (tell NSURL class))
                         options: #f))
      (when urls
        (for ([i (in-range (tell #:type _NSUInteger urls count))])
          (define u (tell urls objectAtIndex: #:type _NSUInteger i))
          (when (tell #:type _BOOL u isFileURL)
            (call-handler self (hevent 'drop-file (NSPoint-x p) (NSPoint-y p) #f null null #f #f
                                       (tell #:type _NSString u path) 0 0 0 0)))))
      #t]
  [-a _void (cursorUpdate: [_id e])
      (define win (get-ivar self owner))
      (when win (send win apply-cursor))]
  ;; accessibility (racket-gui#41 basic scope): this view is a container --
  ;; VoiceOver descends straight into the a11y tree's top-level nodes
  [-a _id (accessibilityChildren)
      (define win (get-ivar self owner))
      (define root (and win (send win get-a11y-root)))
      (if root
          (a11y-node-array (a11y-tree-for-view root) self self)
          (tell NSArray array))])

;; window delegate
(define-objc-class RacketSkiaWindow NSWindow
  [owner]
  [-a _BOOL (canBecomeKeyWindow) #t]
  [-a _BOOL (canBecomeMainWindow) #t]
  [-a _BOOL (windowShouldClose: [_id w])
      (define win (get-ivar self owner))
      (when win (send win notify 'close))
      #f]
  [-a _void (windowDidResize: [_id n])
      (define win (get-ivar self owner))
      (when win
        (send win notify 'resize)
        ;; AppKit's live-resize loop runs inside the `sendEvent:` of the mouse-down, where
        ;; Racket threads do not run: lay out and render right here (see `live-resize`)
        (when (tell #:type _BOOL self inLiveResize)
          (send win notify 'live-resize)))]
  [-a _void (windowDidMove: [_id n])
      (define win (get-ivar self owner))
      (when win (send win notify 'move))]
  [-a _void (windowDidBecomeKey: [_id n])
      (define win (get-ivar self owner))
      (when win (send win set-active! #t) (send win notify 'activate))]
  [-a _void (windowDidResignKey: [_id n])
      (define win (get-ivar self owner))
      (when win (send win set-active! #f) (send win notify 'deactivate))]
  [-a _void (windowDidChangeBackingProperties: [_id n])
      (define win (get-ivar self owner))
      (when win (send win notify 'scale))]
  ;; deminiaturized, the application unhidden (or just covered/uncovered)
  [-a _void (windowDidChangeOcclusionState: [_id n])
      (define win (get-ivar self owner))
      (when win (send win visibility-changed))])

(define NSTrackingMouseEnteredAndExited #x01)
(define NSTrackingMouseMoved #x02)
(define NSTrackingCursorUpdate #x04)
(define NSTrackingActiveInKeyWindow #x20)
(define NSTrackingActiveAlways #x80)
(define NSTrackingInVisibleRect #x200)

(define NSWindowStyleMaskFullScreen (arithmetic-shift 1 14))

(define cocoa-window%
  (class* object% (host-window<%>)
    (init-field handler
                [title ""] [x #f] [y #f] [w 100] [h 100]
                [dialog? #f] [style null]
                [get-eventspace #f]    ; -> the eventspace of the window's frame, or #f
                [gpu? #t])             ; #f: present CPU frames even when Metal is available
    (super-new)

    (define/public (get-handler) handler)
    ;; the text caret of the focused control (window points, y down), for input methods
    (define text-caret #f)
    (define/public (set-text-caret x y w h) (set! text-caret (list x y w h)))
    (define/public (get-text-caret) text-caret)
    ;; accessibility (racket-gui#41): the frame's root view, so the content
    ;; NSView's accessibilityChildren can walk the a11y tree (a11y.rkt);
    ;; surface.rkt sets this once, right after making the window
    (define a11y-root #f)
    (define/public (set-a11y-root! v) (set! a11y-root v))
    (define/public (get-a11y-root) a11y-root)
    (define/public (get-eventspace-or-false)
      (define es (and get-eventspace (get-eventspace)))
      (and es (not (eventspace-shutdown? es)) es))

    (define no-caption? (memq 'no-caption style))
    (define resizable? (not (memq 'no-resize-border style)))
    (define mask
      (bitwise-ior
       (if no-caption? NSBorderlessWindowMask NSTitledWindowMask)
       (if dialog?
           (bitwise-ior (if (memq 'close-button style) NSClosableWindowMask 0)
                        (if (memq 'resize-border style) NSResizableWindowMask 0))
           (bitwise-ior (if no-caption? 0 (bitwise-ior NSClosableWindowMask NSMiniaturizableWindowMask))
                        (if resizable? NSResizableWindowMask 0)))))

    (define win
      (as-objc-allocation
       (tell (tell RacketSkiaWindow alloc)
             initWithContentRect: #:type _NSRect (make-NSRect (make-NSPoint 0 0) (make-NSSize (max 1 w) (max 1 h)))
             styleMask: #:type _NSUInteger mask
             backing: #:type _NSUInteger NSBackingStoreBuffered
             defer: #:type _BOOL NO)))
    (set-ivar! win owner this)
    (tellv win setDelegate: win)
    (tellv win setReleasedWhenClosed: #:type _BOOL #f)
    (tellv win setAcceptsMouseMovedEvents: #:type _BOOL #t)
    (tellv win setTitle: #:type _NSString (or title ""))
    (when (memq 'float style)
      (tellv win setLevel: #:type _NSInteger 3))

    (define view
      (as-objc-allocation
       (tell (tell RacketSkiaView alloc)
             initWithFrame: #:type _NSRect (make-NSRect (make-NSPoint 0 0) (make-NSSize (max 1 w) (max 1 h))))))
    (set-ivar! view owner this)
    (tellv view registerForDraggedTypes: (tell NSArray arrayWithObject: #:type _NSString "public.file-url"))
    ;; GPU window surface (metal-cocoa.rkt), or #f
    (define metal (and gpu? (metal-context) (new metal-presenter% [view view])))
    (tellv view setWantsLayer: #:type _BOOL #t)
    ;; don't stretch the last frame during a live resize
    (tellv view setLayerContentsPlacement: #:type _NSInteger 11) ; NSViewLayerContentsPlacementTopLeft
    (tellv view setLayerContentsRedrawPolicy: #:type _NSInteger 2) ; OnSetNeedsDisplay
    (tellv win setContentView: view)
    (let ([ta (tell (tell NSTrackingArea alloc)
                    initWithRect: #:type _NSRect (make-NSRect (make-NSPoint 0 0) (make-NSSize 0 0))
                    options: #:type _NSUInteger (bitwise-ior NSTrackingMouseEnteredAndExited
                                                             NSTrackingMouseMoved
                                                             NSTrackingCursorUpdate
                                                             NSTrackingActiveAlways
                                                             NSTrackingInVisibleRect)
                    owner: view
                    userInfo: #f)])
      (tellv view addTrackingArea: ta)
      (tellv ta release))

    (when (or x y) (set-position (or x 0) (or y 0)))

    (define shown? #f)
    (define active? #f)
    (define image #f)
    (define cursor 'arrow)

    (define/public (notify kind)
      (handler (hevent kind 0 0 #f null null #f #f #f 0 0 0 (current-milliseconds))))
    (define/public (set-active! on?) (set! active? on?))

    (define/public (show on?)
      (unless (eq? shown? (and on? #t))
        (set! shown? (and on? #t))
        (cond
          [on?
           (promote-to-gui!)
           (if no-activate?
               (tellv win orderFrontRegardless)
               (tellv win makeKeyAndOrderFront: #f))
           (notify 'expose)]
          [else
           (tellv win orderOut: #f)])))
    (define/public (is-shown?) shown?)
    (define/public (set-title s) (tellv win setTitle: #:type _NSString s))
    (define/public (get-title) (tell #:type _NSString win title))

    (define/public (set-client-size nw nh)
      (define-values (cx cy) (get-position))
      (tellv win setContentSize: #:type _NSSize (make-NSSize (max 1 nw) (max 1 nh)))
      (set-position cx cy))
    (define/public (get-client-size)
      (define r (tell #:type _NSRect view bounds))
      (values (->int (NSSize-width (NSRect-size r)))
              (->int (NSSize-height (NSRect-size r)))))

    ;; client (content view) top-left in top-left-origin screen coordinates
    (define/public (set-position nx ny)
      (define f (tell #:type _NSRect win frame))
      (define c (tell #:type _NSRect win contentRectForFrameRect: #:type _NSRect f))
      (define title-h (- (NSSize-height (NSRect-size f)) (NSSize-height (NSRect-size c))))
      (tellv win setFrameTopLeftPoint: #:type _NSPoint
             (make-NSPoint nx (+ (- (main-screen-height) ny) title-h))))
    (define/public (get-position)
      (define f (tell #:type _NSRect win frame))
      (define c (tell #:type _NSRect win contentRectForFrameRect: #:type _NSRect f))
      (values (->int (NSPoint-x (NSRect-origin c)))
              (->int (- (main-screen-height)
                        (+ (NSPoint-y (NSRect-origin c)) (NSSize-height (NSRect-size c)))))))

    (define/public (get-backing-scale)
      (tell #:type _CGFloat win backingScaleFactor))

    ;; rects: what changed since the last present, as #(l t r b) in points, or #f for everything
    ;; the window's frame bitmap: a GPU surface when the window presents with Metal
    (define/public (make-frame-bitmap w h s)
      (and metal (send metal make-frame-bitmap w h s)))
    (define/public (get-metal) metal)
    ;; frame pacing (metal-cocoa.rkt): ms the surface should wait before its next frame
    (define/public (present-delay) (if metal (send metal present-delay) 0.0))

    (define/public (present bm [rects #f])
      (cond
        [metal (send metal present bm (tell #:type _BOOL win inLiveResize) rects)]
        [(and use-iosurface? (present-iosurface bm rects)) (void)]
        [else
         (define img (bitmap->cgimage bm))
         (atomically
          (with-autorelease
            (define layer (tell view layer))
            (when layer
              (tellv layer setContentsScale: #:type _CGFloat (send bm get-backing-scale))
              (tellv layer setContents: #:type _pointer img))))
         (when image (CGImageRelease image))
         (set! image img)
         (set! contents img)]))

    ;; two IOSurfaces (vector surf pending-rect-or-#f) of size ios-w x ios-h device pixels
    (define ios-bufs #f)
    (define ios-w 0) (define ios-h 0)
    (define ios-front 0)
    (define contents #f) ; what the layer shows (CGImage or IOSurface)
    (define/private (present-iosurface bm rects)
      (define sc (send bm get-backing-scale))
      (define pw (inexact->exact (ceiling (* sc (send bm get-width)))))
      (define ph (inexact->exact (ceiling (* sc (send bm get-height)))))
      (define cs (with-handlers ([exn:fail? (lambda (e) #f)]) (send bm get-cairo-surface)))
      (define src (and cs (begin (cairo_surface_flush cs) (cairo_image_surface_get_data* cs))))
      (and
       src
       (let ()
         (define stride (cairo_image_surface_get_stride cs))
         (define all (vector 0 0 pw ph))
         (unless (and ios-bufs (= ios-w pw) (= ios-h ph))
           (when ios-bufs
             (for ([b (in-vector ios-bufs)]) (CFRelease (vector-ref b 0))))
           (define a (make-iosurface pw ph))
           (define b (make-iosurface pw ph))
           (set! ios-bufs (and a b (vector (vector a (list all)) (vector b (list all)))))
           (set! ios-w pw) (set! ios-h ph))
         (and
          ios-bufs
          (let ()
            (define dev-rects
              (if rects
                  (for/list ([r (in-list rects)])
                    (vector (inexact->exact (floor (* sc (vector-ref r 0))))
                            (inexact->exact (floor (* sc (vector-ref r 1))))
                            (inexact->exact (ceiling (* sc (vector-ref r 2))))
                            (inexact->exact (ceiling (* sc (vector-ref r 3))))))
                  (list all)))
            (define back-i (- 1 ios-front))
            (define back (vector-ref ios-bufs back-i))
            (define front (vector-ref ios-bufs ios-front))
            ;; the back surface also lacks what went to the front one since it was last written;
            ;; kept as separate rectangles (a keystroke's editor line and a status-bar canvas far
            ;; below it must not become one full-height copy on the next present)
            (define to-copy (merge-rects (vector-ref back 1) dev-rects))
            (copy-rects-to-iosurface! (vector-ref back 0) src stride pw ph to-copy)
            (vector-set! back 1 null)
            (vector-set! front 1 (merge-rects (vector-ref front 1) dev-rects))
            (set! ios-front back-i)
            (atomically
             (with-autorelease
               (define layer (tell view layer))
               (when layer
                 (tellv layer setContentsScale: #:type _CGFloat sc)
                 (tellv layer setContents: #:type _pointer (vector-ref back 0)))))
            (set! contents (vector-ref back 0))
            (when image (CGImageRelease image) (set! image #f))
            #t)))))

;; for tests: (list a r g b) at device pixel x, y of what the layer shows, and which path
    (define/public (get-present-path) (if metal 'metal (get-present-path/cpu)))
    (define/private (get-present-path/cpu) (if (and ios-bufs (eq? contents (vector-ref (vector-ref ios-bufs ios-front) 0)))
                                           'iosurface 'cgimage))
    (define/public (presented-argb-at x y)
      (cond
        [metal (send metal presented-argb-at x y)]
        [(eq? (get-present-path) 'iosurface)
         (IOSurfaceLock contents 1 #f) ; read-only
         (define p (IOSurfaceGetBaseAddress contents))
         (define off (+ (* y (IOSurfaceGetBytesPerRow contents)) (* 4 x)))
         (define bgra (for/list ([i 4]) (ptr-ref p _uint8 (+ off i))))
         (IOSurfaceUnlock contents 1 #f)
         (list (list-ref bgra 3) (list-ref bgra 2) (list-ref bgra 1) (list-ref bgra 0))]
        [contents (cgimage-argb-at contents x y)]
        [else #f]))

    (define/public (refresh-layer)
      (when metal (send metal refresh-layer))
      (when contents
        (define layer (tell view layer))
        (when layer (tellv layer setContents: #:type _pointer contents))))

    ;; make this the key window, without pulling a background app forward
    (define/public (activate)
      (when (tell #:type _BOOL app isActive)
        (tellv win makeKeyAndOrderFront: #f)))
    (define/public (is-active?) active?)

    (define/public (set-min-size mw mh)
      (tellv win setContentMinSize: #:type _NSSize (make-NSSize (max 1 mw) (max 1 mh))))
    (define/public (set-max-size mw mh)
      (tellv win setContentMaxSize: #:type _NSSize (make-NSSize (or mw 32000) (or mh 32000))))

    ;; opacity (dialog animations); a window that fades out ignores the mouse and gives
    ;; the keyboard to the next of our windows at once
    (define/public (set-alpha a)
      (atomically (tellv win setAlphaValue: #:type _CGFloat (exact->inexact a))))
    (define/public (get-alpha) (tell #:type _CGFloat win alphaValue))
    (define/public (set-ignore-input on?)
      (atomically
       (with-autorelease
         (tellv win setIgnoresMouseEvents: #:type _BOOL on?)
         (when (and on? (tell #:type _BOOL win isKeyWindow))
           (define wins (tell app orderedWindows))
           (define next
             (for/or ([i (in-range (tell #:type _NSUInteger wins count))])
               (define w (tell wins objectAtIndex: #:type _NSUInteger i))
               (and (not (ptr-equal? w win))
                    (tell #:type _BOOL w isVisible)
                    (tell #:type _BOOL w isKindOfClass: (tell RacketSkiaWindow class))
                    w)))
           (when next (tellv next makeKeyWindow))))))

    (define/public (set-cursor c)
      (set! cursor c)
      (apply-cursor))
    (define/public (apply-cursor)
      (tellv (cursor-for cursor) set))

    (define/public (set-modified on?)
      (tellv win setDocumentEdited: #:type _BOOL on?))
    (define/public (minimize on?)
      (if on? (tellv win miniaturize: #f) (tellv win deminiaturize: #f)))
    (define/public (maximize on?)
      (unless (eq? (and on? #t) (is-maximized?))
        (tellv win zoom: #f)))
    (define/public (is-minimized?) (tell #:type _BOOL win isMiniaturized))
    (define/public (is-maximized?) (tell #:type _BOOL win isZoomed))
    ;; Nothing of a minimized window or of a hidden application is on screen: the surface
    ;; does not render or present (it keeps what is dirty), and the window is exposed again
    ;; when it comes back. A window that is merely covered keeps rendering (the harnesses
    ;; and tests present into windows other applications may cover).
    (define render-skipped? #f)
    (define/public (showing-content?)
      (not (or (tell #:type _BOOL win isMiniaturized) (tell #:type _BOOL app isHidden))))
    (define/public (render-skipped!) (set! render-skipped? #t))
    (define/public (visibility-changed)
      (when (and render-skipped? (showing-content?))
        (set! render-skipped? #f)
        (notify 'expose)))
    (define/public (fullscreen on?)
      (unless (eq? (and on? #t) (is-fullscreen?))
        (tellv win toggleFullScreen: #f)))
    (define/public (is-fullscreen?)
      (positive? (bitwise-and (tell #:type _NSUInteger win styleMask) NSWindowStyleMaskFullScreen)))
    (define/public (destroy)
      (show #f))))

;; ------------------------------------------------------------

(define-appkit NSBeep (_fun -> _void))
(define-appkit NSPasteboardTypeString _id)

(define host%
  (class* object% (host<%>)
    (super-new)
    (define/public (start!) (start-event-pump!))
    (define/public (make-window handler
                                #:title [title ""]
                                #:x [x #f] #:y [y #f] #:w [w 100] #:h [h 100]
                                #:dialog? [dialog? #f]
                                #:parent [parent #f]
                                #:style [style null]
                                #:eventspace [get-es #f]
                                #:gpu? [gpu? #t])
      (new cocoa-window% [handler handler] [title title] [x x] [y y] [w w] [h h]
           [dialog? dialog?] [style style] [get-eventspace get-es] [gpu? gpu?]))

    (define/public (screen-size all?)
      (define s (tell NSScreen mainScreen))
      (define r (if all?
                    (tell #:type _NSRect s frame)
                    (tell #:type _NSRect s visibleFrame)))
      (values (->int (NSSize-width (NSRect-size r))) (->int (NSSize-height (NSRect-size r)))))
    (define/public (screen-origin all?)
      (define s (tell NSScreen mainScreen))
      (define f (tell #:type _NSRect s frame))
      (define r (if all? f (tell #:type _NSRect s visibleFrame)))
      (values (->int (NSPoint-x (NSRect-origin r)))
              (->int (- (NSSize-height (NSRect-size f))
                        (+ (NSPoint-y (NSRect-origin r)) (NSSize-height (NSRect-size r)))))))
    (define/public (screen-count)
      (tell #:type _NSUInteger (tell NSScreen screens) count))
    (define/public (backing-scale)
      (tell #:type _CGFloat (tell NSScreen mainScreen) backingScaleFactor))

    (define/public (clipboard-text)
      (atomically
       (with-autorelease
         (tell #:type _NSString (the-pasteboard) stringForType: NSPasteboardTypeString))))
    (define/public (set-clipboard-text! s)
      (atomically
       (with-autorelease
         (define pb (the-pasteboard))
         (tellv pb clearContents)
         (tell #:type _BOOL pb setString: #:type _NSString s forType: NSPasteboardTypeString))))
    ;; images: PNG (and TIFF, which many Mac applications read) on the pasteboard
    (define/public (clipboard-bitmap)
      (define png
        (atomically
         (with-autorelease
           (define pb (the-pasteboard))
           (define d (or (tell pb dataForType: #:type _NSString "public.png")
                         (let ([tiff (tell pb dataForType: #:type _NSString "public.tiff")])
                           (and tiff
                                (let ([rep (tell NSBitmapImageRep imageRepWithData: tiff)])
                                  (and rep
                                       (tell rep representationUsingType: #:type _NSUInteger 4 ; PNG
                                             properties: (tell NSDictionary dictionary))))))))
           (and d (nsdata->bytes d)))))
      (and png
           (with-handlers ([exn:fail? (lambda (e) #f)])
             (read-bitmap (open-input-bytes png) 'png/alpha))))
    (define/public (set-clipboard-bitmap! bm)
      (define o (open-output-bytes))
      (send bm save-file o 'png)
      (define png (get-output-bytes o))
      (atomically
       (with-autorelease
         (define pb (the-pasteboard))
         (define data (tell NSData dataWithBytes: #:type _bytes png length: #:type _NSUInteger (bytes-length png)))
         (tellv pb clearContents)
         (tellv pb setData: data forType: #:type _NSString "public.png")
         (define rep (tell NSBitmapImageRep imageRepWithData: data))
         (when rep
           (tellv pb setData: (tell rep TIFFRepresentation) forType: #:type _NSString "public.tiff")))))

    (define/public (bell) (NSBeep))
    (define/public (has-hover?) #t)
    (define/public (mouse-position)
      (define p (tell #:type _NSPoint NSEvent mouseLocation))
      (values (->int (NSPoint-x p))
              (->int (- (main-screen-height) (NSPoint-y p)))
              (buttons-now)
              (mods-of (tell #:type _NSUInteger NSEvent modifierFlags))))
    ;; the system's Reduce Motion setting (read only)
    (define/public (reduce-motion?)
      (tell #:type _BOOL (tell NSWorkspace sharedWorkspace) accessibilityDisplayShouldReduceMotion))
    ;; the system's Increase Contrast setting (read only); theme.rkt then uses the
    ;; high-contrast token set
    (define/public (high-contrast?)
      (tell #:type _BOOL (tell NSWorkspace sharedWorkspace) accessibilityDisplayShouldIncreaseContrast))
    (define/public (dark-mode?)
      (define name (tell #:type _NSString (tell (tell app effectiveAppearance) name) description))
      (and name (regexp-match? #rx"Dark" name)))
    (define/public (single-surface?) #f)
    (define/public (show-keyboard on?) (void))
    (define/public (wake!) (post-dummy-event))))
