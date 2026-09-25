#lang racket/base
;; macOS text input through the NSTextInputClient of the skia host's view: an input
;; method's marked text and commit, and a dead key (Option-e, e) through AppKit's own
;; input context with real NSEvents. PLT_SKIA_LIVE=1 only (opens a window).
(require "live-env.rkt")
(require racket/class
         racket/gui/base
         ffi/unsafe
         ffi/unsafe/objc
         (only-in mred/private/wx/cocoa/types _NSString _NSRange make-NSRange _NSPoint make-NSPoint _NSRect NSRect-origin NSRect-size NSPoint-x NSSize-width)
         (only-in mred/private/wx/skia/the-host the-host)
         rackunit)

(when (and (getenv "PLT_SKIA_LIVE") (eq? (system-type) 'macosx))
  (import-class NSApplication NSEvent NSString)
  (define f (new frame% [label "Live IME"] [width 300] [height 120]))
  (define tf (new text-field% [parent f] [label "Text"]))
  (send f show #t)
  (define (pump [n 25]) (let loop ([i 0]) (when (< i n) (yield) (sleep 0.02) (loop (add1 i)))))
  (pump)
  (send tf focus)
  (pump)
  (define nswin
    (let ([wins (tell (tell NSApplication sharedApplication) windows)])
      (for/or ([i (in-range (tell #:type _long wins count))])
        (define w (tell wins objectAtIndex: #:type _long i))
        (and (equal? (tell #:type _NSString w title) "Live IME") w))))
  (define view (tell nswin contentView))
  (define (ns s) (tell NSString stringWithUTF8String: #:type _string s))
  (define none (make-NSRange (sub1 (arithmetic-shift 1 63)) 0))
  ;; an input method: composition, then commit
  (tellv view setMarkedText: (ns "にほ") selectedRange: #:type _NSRange (make-NSRange 2 0)
         replacementRange: #:type _NSRange none)
  (pump 25)
  (check-true (tell #:type _BOOL view hasMarkedText))
  (check-equal? (send tf get-value) "" "marked text is not inserted")
  (tellv view insertText: (ns "日本") replacementRange: #:type _NSRange none)
  (pump 25)
  (when (getenv "LIVE_IME_DEBUG")
    (printf "value ~s focus ~s\n" (send tf get-value) (send f get-focus-window)))
  (check-false (tell #:type _BOOL view hasMarkedText))
  (check-equal? (send tf get-value) "日本")
  ;; the candidate window's position: the caret, in screen coordinates, inside the window
  (define r (tell #:type _NSRect view firstRectForCharacterRange: #:type _NSRange (make-NSRange 0 1)
                  actualRange: #:type _pointer #f))
  (check-true (let ([fr (tell #:type _NSRect nswin frame)])
                (and (<= (NSPoint-x (NSRect-origin fr)) (NSPoint-x (NSRect-origin r))
                         (+ (NSPoint-x (NSRect-origin fr)) (NSSize-width (NSRect-size fr))))))
              "the caret rectangle is inside the window")
  ;; a dead key with real key events (US layouts: Option-e then e composes é)
  ;; key events made from CGEvents (they carry the keyboard type the layout translation needs)
  (define cg (ffi-lib "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics"))
  (define CGEventCreateKeyboardEvent (get-ffi-obj "CGEventCreateKeyboardEvent" cg (_fun _pointer _uint16 _bool -> _pointer)))
  (define CGEventSetFlags (get-ffi-obj "CGEventSetFlags" cg (_fun _pointer _uint64 -> _void)))
  (define (key chars code flags)
    (define ce (CGEventCreateKeyboardEvent #f code #t))
    (CGEventSetFlags ce flags)
    (tellv nswin sendEvent: (tell NSEvent eventWithCGEvent: #:type _pointer ce)))
  (when (getenv "LIVE_IME_DEBUG")
    (printf "first responder is view: ~a, inputContext: ~a, key window: ~a\n"
            (ptr-equal? (tell nswin firstResponder) view) (tell view inputContext)
            (tell #:type _BOOL nswin isKeyWindow)))
;; AppKit activates the input context of the key window; a test process started from a
  ;; terminal may not be the active application, so activate it directly
  (tellv (tell view inputContext) activate)
  (key "" 14 (arithmetic-shift 1 19)) ; Option-e
  (pump 25)
  (define composing? (tell #:type _BOOL view hasMarkedText))
  (key "e" 14 0)
  (pump 25)
  (if composing?
      (check-equal? (send tf get-value) "日本é" "Option-e, e composes é")
      (printf "live-ime-test: this keyboard layout has no dead key on Option-e; skipped\n"))
  (send f show #f))
