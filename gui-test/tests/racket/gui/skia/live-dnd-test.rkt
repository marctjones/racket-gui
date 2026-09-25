#lang racket/base
;; macOS file drag-and-drop into a skia window: the host's view is a dragging
;; destination for file URLs; a drop (here from a stand-in for AppKit's dragging info,
;; with the file on a private pasteboard) reaches on-drop-file of the canvas under the
;; drop point. PLT_SKIA_LIVE=1 only (opens a window).
(require "live-env.rkt")
(require racket/class
         racket/gui/base
         ffi/unsafe
         ffi/unsafe/objc
         (only-in mred/private/wx/cocoa/types _NSString _NSPoint make-NSPoint _NSSize _NSUInteger)
         rackunit)

(when (and (getenv "PLT_SKIA_LIVE") (eq? (system-type) 'macosx))
  (import-class NSApplication NSPasteboard NSURL NSArray NSObject)
  (define got #f)
  (define f (new frame% [label "Live DnD"] [width 300] [height 200]))
  (define c (new (class canvas% (define/override (on-drop-file p) (set! got p)) (super-new)) [parent f]))
  (send c accept-drop-files #t)
  (send f show #t)
  (define (pump [n 25]) (let loop ([i 0]) (when (< i n) (yield) (sleep 0.02) (loop (add1 i)))))
  (pump)
  (define nswin
    (let ([wins (tell (tell NSApplication sharedApplication) windows)])
      (for/or ([i (in-range (tell #:type _long wins count))])
        (define w (tell wins objectAtIndex: #:type _long i))
        (and (equal? (tell #:type _NSString w title) "Live DnD") w))))
  (define view (tell nswin contentView))
  (define pb (tell NSPasteboard pasteboardWithName: #:type _NSString (format "racket-skia-dnd-~a" (current-milliseconds))))
  (tellv pb clearContents)
  (define file "/tmp/racket skia dropped.rkt")
  (tellv pb writeObjects: (tell NSArray arrayWithObject: (tell NSURL fileURLWithPath: #:type _NSString file)))
  (define-objc-class RacketSkiaFakeDrag NSObject
    [board]
    [-a _id (draggingPasteboard) board]
    [-a _NSPoint (draggingLocation) (make-NSPoint 100.0 100.0)]) ; window coordinates, y up
  (define info (tell (tell RacketSkiaFakeDrag alloc) init))
  (set-ivar! info board pb)
  (check-equal? (tell #:type _NSUInteger view draggingEntered: info) 1 "copy operation offered")
  (check-true (tell #:type _BOOL view performDragOperation: info))
  (pump)
  (check-equal? got (string->path file) "on-drop-file gets the path")
  (tellv pb releaseGlobally)
  (send f show #f))
