#lang racket/base
;; The scenarios of metrics-harness.rkt, run in one process on whichever
;; racket/gui backend the environment selects (the native Cocoa backend, or the
;; skia platform with its macOS host). Only public racket/gui hooks are used to
;; observe the program, so the numbers mean the same thing on both backends:
;;  * an event "arrives" when the frame's on-subwindow-event / on-subwindow-char
;;    sees it (the program's first chance to handle it);
;;  * it is "painted" when the next paint that ends after the arrival ends: a
;;    canvas's on-paint returning, or an editor's on-paint after the region was
;;    drawn (text% on-paint with before? = #f);
;;  * "idle" is the first moment afterwards when every Racket thread is blocked
;;    (for the skia platform this includes rendering the window and handing it
;;    to AppKit; for the native backend AppKit draws later, outside Racket).
;; Input is injected as real NSEvents given to the NSWindow (sendEvent:), or
;; posted to the application queue where a menu's tracking loop must see them.
;;
;;   racket metrics-scenarios.rkt <backend-name> <run> <out-file> <scenario> ...
;; Scenarios: typing scroll animation menu dialog resize drracket
;; Writes JSON lines {"backend","run","scenario","metric","value"} (values in ms or KB).
(require racket/class
         racket/gui/base
         racket/list
         racket/string
         ffi/unsafe
         ffi/unsafe/objc
         (only-in mred/private/wx/cocoa/types _NSString)
         (only-in mred/private/wx/skia/metrics process-rss-kb process-footprint-kb since-process-start))

(define args (current-command-line-arguments))
(define backend (vector-ref args 0))
(define run (string->number (vector-ref args 1)))
(define out-file (vector-ref args 2))
(define scenarios (map string->symbol (cddr (cdr (vector->list args)))))

(define out (open-output-file out-file #:exists 'append))
(define (emit! scenario metric value . more)
  (fprintf out "{\"backend\":~s,\"run\":~a,\"scenario\":~s,\"metric\":~s,\"value\":~a~a}\n"
           backend run (symbol->string scenario) metric
           (cond [(not value) "null"] [(exact? value) value] [else (/ (round (* 1000.0 value)) 1000.0)])
           (apply string-append (for/list ([kv (pairs more)])
                                  (format ",~s:~s" (car kv) (cadr kv)))))
  (flush-output out))
(define (pairs l) (if (null? l) null (cons (take l 2) (pairs (drop l 2)))))

(define (now) (current-inexact-monotonic-milliseconds))

;; ------------------------------------------------------------ observation hooks
(define arrivals null)   ; times, newest first
(define paints null)     ; paint-end times, newest first
(define (note-arrival!) (set! arrivals (cons (now) arrivals)))
(define first-paint-since-start #f)
(define interactive-since-start #f)
(define (note-paint!)
  (when (null? paints)
    (set! first-paint-since-start (since-process-start))
    (void (thread (lambda ()
                    (sync (system-idle-evt))
                    (set! interactive-since-start (since-process-start))))))
  (set! paints (cons (now) paints)))

(define timed-frame%
  (class frame%
    (define/override (on-subwindow-event r e)
      (unless (eq? (send e get-event-type) 'motion) (note-arrival!))
      #f)
    (define/override (on-subwindow-char r e)
      (unless (eq? (send e get-key-code) 'release) (note-arrival!))
      #f)
    (super-new)))
(define timed-text%
  (class text%
    (define/override (on-paint before? dc l t r b dx dy caret)
      (super on-paint before? dc l t r b dx dy caret)
      (unless before? (note-paint!)))
    (super-new)))
(define timed-canvas%
  (class canvas%
    (init-field [paint void] [event void] [char void])
    (define/override (on-paint) (paint this (send this get-dc)) (note-paint!))
    (define/override (on-event e) (event this e))
    (define/override (on-char e) (char this e))
    (super-new)))

(define (pump-until pred #:timeout [timeout 2000])
  (define deadline (+ (now) timeout))
  (let loop ()
    (cond [(pred) #t]
          [((now) . > . deadline) #f]
          [else (unless (yield) (sleep 0.0005)) (loop)])))
(define (settle [ms 150])
  ;; handle events until nothing happened for `ms`
  (define end (+ (now) ms))
  (let loop ()
    (when (yield) (loop))
    (when ((now) . < . end) (sleep 0.005) (loop))))
(define (wait-idle)
  (let loop () (when (yield) (loop)))
  (sync/timeout 2 (system-idle-evt))
  (now))

;; the latency of one injected event: returns (values arrival-delay input->paint input->idle)
(define (measure-one inject!)
  (define n-arr (length arrivals))
  (define t0 (now))
  (inject!)
  (pump-until (lambda () (> (length arrivals) n-arr)))
  (define arr (if (> (length arrivals) n-arr) (car arrivals) #f))
  (define painted? (and arr (pump-until (lambda () (and (pair? paints) (> (car paints) arr))))))
  (define p (and painted? (car paints)))
  (define idle (wait-idle))
  (values (and arr (- arr t0)) (and p (- p arr)) (and arr (- idle arr))))

;; ------------------------------------------------------------ NSEvents
(import-class NSApplication NSEvent)
(define-cstruct _NSPoint ([x _double] [y _double]))
(define-cstruct _NSSize ([width _double] [height _double]))
(define-cstruct _NSRect ([origin _NSPoint] [size _NSSize]))
(define app (tell NSApplication sharedApplication))

(define (ns-window title #:prefix? [prefix? #f])
  (define wins (tell app windows))
  (for/or ([i (in-range (tell #:type _long wins count))])
    (define w (tell wins objectAtIndex: #:type _long i))
    (define t (tell #:type _NSString w title))
    (and t
         (if prefix?
             (and (>= (string-length t) (string-length title)) (equal? (substring t 0 (string-length title)) title))
             (equal? t title))
         (tell #:type _BOOL w isVisible)
         w)))
(define (content-height win)
  (NSSize-height (NSRect-size (tell #:type _NSRect (tell win contentView) frame))))

;; a point of `area` (client coords) in its window's coordinates
(define (area->window area x y)
  (define-values (sx sy) (send area client->screen x y))
  (define-values (fx fy) (send (send area get-top-level-window) client->screen 0 0))
  (values (- sx fx) (- sy fy)))

(define (mouse-event win type x y)
  (tell NSEvent mouseEventWithType: #:type _long type
        location: #:type _NSPoint (make-NSPoint (exact->inexact x) (- (content-height win) y))
        modifierFlags: #:type _long 0
        timestamp: #:type _double 0.0
        windowNumber: #:type _long (tell #:type _long win windowNumber)
        context: #:type _pointer #f
        eventNumber: #:type _long 0
        clickCount: #:type _long 1
        pressure: #:type _float 1.0))
(define (key-event win chars key-code [type 10] [flags 0])
  (tell NSEvent keyEventWithType: #:type _long type
        location: #:type _NSPoint (make-NSPoint 0.0 0.0)
        modifierFlags: #:type _long flags
        timestamp: #:type _double 0.0
        windowNumber: #:type _long (tell #:type _long win windowNumber)
        context: #:type _pointer #f
        characters: #:type _NSString chars
        charactersIgnoringModifiers: #:type _NSString chars
        isARepeat: #:type _BOOL #f
        keyCode: #:type _ushort key-code))
(define (send-event! win e) (tellv win sendEvent: e))
(define (post-event! e) (tellv app postEvent: e atStart: #:type _BOOL #f))
(define (type-key! win c [code 0])
  (define str (if (char? c) (string c) c))
  (send-event! win (key-event win str code))
  (send-event! win (key-event win str code 11)))
;; A native NSButton tracks the mouse in a loop of its own that reads the application queue,
;; so the release is queued first and the press is given to the window.
(define (click! win x y [down 1] [up 2])
  (post-event! (mouse-event win up x y))
  (send-event! win (mouse-event win down x y)))
(define PAGE-DOWN (string (integer->char #xF72D)))

;; ------------------------------------------------------------ memory
(define peak-rss 0)
(define peak-footprint 0)
(define (sample-memory!)
  (define r (process-rss-kb)) (define f (process-footprint-kb))
  (when (and r (> r peak-rss)) (set! peak-rss r))
  (when (and f (> f peak-footprint)) (set! peak-footprint f)))
(void (thread (lambda () (let loop () (sample-memory!) (sleep 0.1) (loop)))))

(define (report-many! scenario metric vals)
  (for ([v vals] #:when v) (emit! scenario metric v)))

;; ------------------------------------------------------------ scenarios
(define code-lines
  (for/list ([i 400])
    (format "(define (f~a x) (if (zero? x) ~a (+ x (f~a (- x 1)))))  ; line ~a\n" i i i i)))

(define (with-editor-frame label proc #:lines [lines 60])
  (define f (new timed-frame% [label label] [width 800] [height 600]))
  (define ec (new editor-canvas% [parent f]))
  (define t (new timed-text%))
  (send t insert (apply string-append (take code-lines lines)))
  (send ec set-editor t)
  (send f show #t)
  (send ec focus)
  (settle 300)
  (proc f ec t (ns-window label))
  (send f show #f)
  (settle 100))

(define (scenario-typing)
  (with-editor-frame "metrics typing"
    (lambda (f ec t win)
      (send t set-position (send t last-position))
      (define-values (arr lat idle)
        (for/lists (l-arr l-lat l-idle) ([c (in-string (string-append "(define (hello name) (string-append \"hi \" name))\n"
                                                          "(hello \"world\")  ; a comment that goes on and on\n"))])
          (measure-one (lambda () (if (char=? c #\newline)
                                      (type-key! win "\r" 36)
                                      (type-key! win c))))))
      (report-many! 'typing "input_to_paint" lat)
      (report-many! 'typing "input_to_idle" idle)
      (report-many! 'typing "queue_delay" arr)
      ;; a burst: 60 keys without waiting, then the time until everything was painted
      (define n0 (length paints))
      (define t0 (now))
      (for ([i 60]) (type-key! win #\x))
      (define t1 (wait-idle))
      (emit! 'typing "burst60_to_idle" (- t1 t0))
      (define ps (reverse (filter (lambda (p) (> p t0)) paints)))
      (report-many! 'typing "burst_frame_interval" (for/list ([a ps] [b (if (pair? ps) (cdr ps) null)]) (- b a))))))

;; typing at a person's pace (a key every 80 ms), not as fast as the program goes idle: with
;; frame pacing (one frame per display refresh), keys that come faster than the display
;; wait for the next refresh, which the fast `typing` scenario measures as latency
(define (scenario-typing-paced)
  (with-editor-frame "metrics typing paced"
    (lambda (f ec t win)
      (send t set-position (send t last-position))
      (define-values (arr lat idle)
        (for/lists (l-arr l-lat l-idle) ([c (in-string "(define (greet name) (string-append \"hello \" name)) ; paced")])
          (settle 80)
          (measure-one (lambda () (type-key! win c)))))
      (report-many! 'typing-paced "input_to_paint" lat)
      (report-many! 'typing-paced "input_to_idle" idle))))

(define (scenario-scroll)
  (with-editor-frame "metrics scroll" #:lines 400
    (lambda (f ec t win)
      (send t set-position 0)
      (define-values (arr lat idle)
        (for/lists (l-arr l-lat l-idle) ([i 25])
          (measure-one (lambda () (type-key! win PAGE-DOWN 121)))))
      (report-many! 'scroll "input_to_paint" lat)
      (report-many! 'scroll "input_to_idle" idle))))

(define (scenario-animation)
  (define f (new timed-frame% [label "metrics animation"] [width 800] [height 600]))
  (define frame-no 0)
  (define c (new timed-canvas% [parent f]
                 [paint (lambda (c dc)
                          (set! frame-no (add1 frame-no))
                          (send dc set-pen "black" 1 'transparent)
                          (for ([i 800])
                            (send dc set-brush (make-color (modulo (* i 7) 255) (modulo (+ i frame-no) 255) 150) 'solid)
                            (send dc draw-rectangle (modulo (+ (* i 13) (* 3 frame-no)) 760) (modulo (* i 29) 560) 30 20))
                          (for ([i 60]) (send dc draw-text (format "frame ~a line ~a" frame-no i) 10 (* i 9))))]))
  (send f show #t)
  (settle 300)
  (define t0 (now))
  (define tm (new timer% [interval 16] [notify-callback (lambda () (send c refresh))]))
  (let loop () (when ((now) . < . (+ t0 3000)) (yield) (sleep 0.001) (loop)))
  (send tm stop)
  (define ps (reverse (filter (lambda (p) (> p t0)) paints)))
  (define ints (for/list ([a ps] [b (if (pair? ps) (cdr ps) null)]) (- b a)))
  (report-many! 'animation "frame_interval" ints)
  (emit! 'animation "frames_in_3s" (length ps))
  (send f show #f)
  (settle 100))

(define (scenario-menu)
  (define opened #f)
  (define closed #f)
  (define m (new popup-menu% [title "m"]
                 [demand-callback (lambda (m) (set! opened (now)))]
                 [popdown-callback (lambda (m e) (set! closed (now)))]))
  (for ([i 12]) (new menu-item% [parent m] [label (format "Item ~a" i)] [callback void]))
  (define f (new timed-frame% [label "metrics menu"] [width 600] [height 400]))
  (define c (new timed-canvas% [parent f]
                 [paint (lambda (c dc) (send dc draw-text "right-click" 10 10))]
                 [event (lambda (c e) (when (send e button-down? 'right)
                                        (send c popup-menu m (send e get-x) (send e get-y))))]))
  (send f show #t)
  (settle 300)
  (define win (ns-window "metrics menu"))
  (define-values (x y) (area->window c 100 100))
  (for ([i 8])
    (set! opened #f) (set! closed #f)
    (define n (length arrivals))
    (define t0 (now))
    ;; A native popup menu tracks the mouse in AppKit's own loop, during which Racket threads
    ;; do not run: the release and the Escape that closes the menu are queued beforehand
    ;; (the skia host reads the same queue).
    (post-event! (mouse-event win 4 x y))
    (post-event! (key-event win "\e" 53))
    (post-event! (key-event win "\e" 53 11))
    (send-event! win (mouse-event win 3 x y))
    (pump-until (lambda () closed) #:timeout 3000)
    (define arr (and (> (length arrivals) n) (list-ref arrivals (- (length arrivals) n 1))))
    (when (and arr opened) (emit! 'menu "click_to_menu_demand" (- opened arr)))
    (when (and arr closed) (emit! 'menu "click_to_menu_closed_by_queued_escape" (- closed arr)))
    (settle 200))
  (send f show #f)
  (settle 100))

(define (scenario-dialog)
  (define f (new timed-frame% [label "metrics dialog"] [width 600] [height 400]))
  (define d-painted #f)
  (define d-closed #f)
  ;; Return in a focused canvas opens the dialog (a native NSButton tracks a click in a
  ;; loop of its own that injected events do not reach reliably)
  (define (open-dialog)
    (define d (new dialog% [label "metrics d"] [parent f] [width 300] [height 200]))
    (new timed-canvas% [parent d] [paint (lambda (c dc) (set! d-painted (now)) (send dc draw-text "dialog" 10 10))])
    (new button% [parent d] [label "Close"] [callback (lambda (b e) (send d show #f))])
    (send d show #t)
    (set! d-closed (now)))
  (define b (new timed-canvas% [parent f]
                 [paint (lambda (c dc) (send dc draw-text "Return opens a dialog" 10 10))]
                 [char (lambda (c e) (when (eqv? (send e get-key-code) #\return) (open-dialog)))]))
  (send f show #t)
  (send b focus)
  (settle 300)
  (define win (ns-window "metrics dialog"))
  (define-values (x y) (area->window b (quotient (send b get-width) 2) (quotient (send b get-height) 2)))
  (for ([i 6])
    (set! d-painted #f) (set! d-closed #f)
    (define n (length arrivals))
    (define t-esc #f)
    ;; the dialog is modal: its `show` runs a nested event loop inside the click's callback,
    ;; so the Escape that closes it comes from another thread once it is painted
    (void (thread (lambda ()
                    (let loop () (unless d-painted (sleep 0.005) (loop)))
                    (sleep 0.1)
                    (define dwin (ns-window "metrics d"))
                    (set! t-esc (now))
                    (when dwin
                      (send-event! dwin (key-event dwin "\e" 53))
                      (send-event! dwin (key-event dwin "\e" 53 11))))))
    (type-key! win "\r" 36)
    (pump-until (lambda () d-closed) #:timeout 5000)
    (when (getenv "MH_DEBUG") (eprintf "dialog ~a: painted ~a closed ~a esc ~a arrivals +~a\n" i d-painted d-closed t-esc (- (length arrivals) n)))
    (define arr (and (> (length arrivals) n) (list-ref arrivals (- (length arrivals) n 1))))
    (when (and arr d-painted) (emit! 'dialog "return_to_dialog_paint" (- d-painted arr)))
    (when (and d-closed t-esc) (emit! 'dialog "escape_to_closed" (- d-closed t-esc)))
    (settle 100))
  (send f show #f)
  (settle 100))

(define (scenario-resize)
  (define f (new timed-frame% [label "metrics resize"] [width 700] [height 500]))
  (define hp (new horizontal-panel% [parent f]))
  (define left (new vertical-panel% [parent hp] [stretchable-width #f]))
  (for ([i 8]) (new button% [parent left] [label (format "Button ~a" i)]))
  (new list-box% [parent left] [label #f] [choices (for/list ([i 40]) (format "item ~a" i))] [min-height 120])
  (define c (new timed-canvas% [parent hp]
                 [paint (lambda (c dc) (for ([i 300]) (send dc draw-rectangle (modulo (* i 13) 400) (modulo (* i 29) 400) 20 10)))]))
  (send f show #t)
  (settle 300)
  (for ([i 30])
    (define n (length paints))
    (define t0 (now))
    (send f resize (+ 700 (* 7 (modulo i 10))) (+ 500 (* 5 (modulo i 7))))
    (pump-until (lambda () (> (length paints) n)))
    (when (> (length paints) n) (emit! 'resize "resize_to_paint" (- (car paints) t0)))
    (emit! 'resize "resize_to_idle" (- (wait-idle) t0)))
  (send f show #f)
  (settle 100))

(define (scenario-drracket)
  ;; DrRacket opens the files named on the command line (read later, in its own threads)
  (current-command-line-arguments (vector))
  (define es (make-eventspace))
  (define t-start (now))
  (parameterize ([current-eventspace es])
    (queue-callback (lambda () (parameterize ([current-command-line-arguments (vector)])
                                 (dynamic-require 'drracket #f)))))
  (define last-debug 0)
  (define (main-frame)
    (when (and (getenv "MH_DEBUG") ((now) . > . (+ last-debug 5000)))
      (set! last-debug (now))
      (eprintf "windows: ~s\n" (parameterize ([current-eventspace es])
                                 (for/list ([w (get-top-level-windows)])
                                   (list (send w get-label) (send w is-shown?) w
                                         (let loop ([a w]) (if (is-a? a area-container<%>)
                                                               (map loop (send a get-children))
                                                               (and (is-a? a message%) (send a get-label)))))))))
    (parameterize ([current-eventspace es])
      (for/first ([w (get-top-level-windows)]
                  #:when (and (send w is-shown?) (object-method-arity-includes? w 'get-definitions-text 0)))
        w)))
;; DrRacket starts in its own eventspace: just wait (a busy `yield` loop here
  ;; slows its startup on the native backend)
  (let loop ([n 0]) (unless (or (main-frame) (> n 2400)) (sleep 0.05) (loop (add1 n))))
  (define fr (main-frame))
  (emit! 'drracket "main_window_since_process_start" (since-process-start))
  (emit! 'drracket "main_window_since_require" (- (now) t-start))
  (sync/timeout 30 (system-idle-evt))
  (emit! 'drracket "interactive_since_process_start" (since-process-start))
  (when fr
    (define defs (parameterize ([current-eventspace es]) (send fr get-definitions-text)))
    (define win (ns-window (send fr get-label) #:prefix? #t))
    (emit! 'drracket "window_found" (if win 1 0))
    (parameterize ([current-eventspace es])
      (queue-callback (lambda () (send (send fr get-definitions-canvas) focus))))
    (settle 1000)
    (define lat
      (for/list ([c (in-string "(define (fact n) (if (zero? n) 1 (* n (fact (- n 1)))))")])
        (define len (send defs last-position))
        (define t0 (now))
        (type-key! win c)
        (pump-until (lambda () (> (send defs last-position) len)) #:timeout 3000)
        (define handled (now))
        (define idle (wait-idle))
        (list (- handled t0) (- idle t0))))
    (report-many! 'drracket "keystroke_handled" (map car lat))
    (report-many! 'drracket "keystroke_to_idle" (map cadr lat))
    (emit! 'drracket "text_typed_ok" (if (regexp-match? #rx"fact" (send defs get-text)) 1 0))
    (parameterize ([current-eventspace es])
      (queue-callback (lambda () (send defs set-modified #f) (send fr show #f)))))
  (settle 500))

;; ------------------------------------------------------------ input to screen (external check)
;; Needs the screen-recording permission (CGWindowListCreateImage of another
;; window's pixels) and posting CGEvents to this process; skipped when absent.
(define cg (ffi-lib "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"))
(define CGPreflightScreenCaptureAccess (get-ffi-obj "CGPreflightScreenCaptureAccess" cg (_fun -> _bool) (lambda () (lambda () #f))))
(define (scenario-screen)
  (cond
    [(not (CGPreflightScreenCaptureAccess))
     (emit! 'screen "skipped" #f "reason" "no screen recording permission for this process (CGPreflightScreenCaptureAccess = false)")]
    [else
     (define CGWindowListCreateImage
       (get-ffi-obj "CGWindowListCreateImage" cg (_fun _NSRect _uint32 _uint32 _uint32 -> _pointer)))
     (define CGImageRelease (get-ffi-obj "CGImageRelease" cg (_fun _pointer -> _void)))
     (define CGImageGetDataProvider (get-ffi-obj "CGImageGetDataProvider" cg (_fun _pointer -> _pointer)))
     (define CGDataProviderCopyData (get-ffi-obj "CGDataProviderCopyData" cg (_fun _pointer -> _pointer)))
     (define cf (ffi-lib "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"))
     (define CFDataGetLength (get-ffi-obj "CFDataGetLength" cf (_fun _pointer -> _long)))
     (define CFDataGetBytePtr (get-ffi-obj "CFDataGetBytePtr" cf (_fun _pointer -> _pointer)))
     (define CFRelease (get-ffi-obj "CFRelease" cf (_fun _pointer -> _void)))
     (with-editor-frame "metrics screen" #:lines 5
       (lambda (f ec t win)
         (define wid (tell #:type _uint32 win windowNumber))
         (define (grab)
           ;; kCGWindowListOptionIncludingWindow = 8, kCGWindowImageBoundsIgnoreFraming = 1
           (define img (CGWindowListCreateImage (make-NSRect (make-NSPoint 0.0 0.0) (make-NSSize 0.0 0.0)) 8 wid 1))
           (and img
                (let* ([d (CGDataProviderCopyData (CGImageGetDataProvider img))]
                       [n (CFDataGetLength d)]
                       [b (make-bytes n)])
                  (memcpy b (CFDataGetBytePtr d) n)
                  (CFRelease d) (CGImageRelease img)
                  b)))
         (send t set-position (send t last-position))
         (define probe (grab))
         (define blank? (or (not probe) (for/and ([i (in-range 0 (bytes-length probe) 997)]) (zero? (bytes-ref probe i)))))
         (when blank?
           (emit! 'screen "skipped" #f "reason"
                  "CGWindowListCreateImage returns blank pixels: no screen-recording access for this process"))
         (define lat
           (for/list ([c (in-string (if blank? "" "abcdefghijklmnopqrst"))])
             (define before (grab))
             (define t0 (now))
             (type-key! win c)
             (when (getenv "MH_DEBUG")
               (eprintf "grab ~a bytes, sum ~a, text ~s\n" (and before (bytes-length before))
                        (for/sum ([i (in-range 0 (bytes-length before) 4001)]) (bytes-ref before i))
                        (send t get-text (max 0 (- (send t last-position) 5)) (send t last-position))))
             (let loop ()
               (yield)
               (define now-img (grab))
               (cond [(and now-img before (not (equal? now-img before))) (- (now) t0)]
                     [((now) . > . (+ t0 2000)) #f]
                     [else (loop)]))))
         (report-many! 'screen "input_to_screen" lat)))]))

;; ------------------------------------------------------------ main
(uncaught-exception-handler
 (lambda (e) ((error-display-handler) (if (exn? e) (exn-message e) (format "~s" e)) e) (exit 1)))
(for ([s scenarios])
  (define t0 (now))
  (case s
    [(typing) (scenario-typing)]
    [(typing-paced) (scenario-typing-paced)]
    [(scroll) (scenario-scroll)]
    [(animation) (scenario-animation)]
    [(menu) (scenario-menu)]
    [(dialog) (scenario-dialog)]
    [(resize) (scenario-resize)]
    [(drracket) (scenario-drracket)]
    [(screen) (scenario-screen)]
    [else (eprintf "unknown scenario ~a\n" s)])
  (emit! s "scenario_ms" (- (now) t0)))
(sample-memory!)
;; per process: named after the first scenario the process ran ("process:typing", "process:drracket")
(define proc (string->symbol (format "process:~a" (if (pair? scenarios) (car scenarios) "none"))))
(emit! proc "peak_rss_kb" peak-rss)
(emit! proc "peak_footprint_kb" peak-footprint)
(emit! proc "racket_memory_kb" (quotient (current-memory-use) 1024))
(emit! proc "gc_ms" (current-gc-milliseconds))
(emit! proc "first_paint_since_process_start" first-paint-since-start)
(emit! proc "interactive_since_process_start" interactive-since-start)
(close-output-port out)
(exit 0)
