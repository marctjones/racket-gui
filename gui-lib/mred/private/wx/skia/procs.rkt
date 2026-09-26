#lang racket/base
;; The procedure values of `platform-values` (see ../platform.rkt).
(require racket/class
         racket/draw
         "../../syntax.rkt"
         "the-host.rkt"
         "theme.rkt"
         "window.rkt"
         "frame.rkt"
         racket/lazy-require
         "../common/handlers.rkt"
         (except-in "../common/default-procs.rkt"
                    special-control-key
                    special-option-key))

(provide
 (protect-out color-from-user-platform-mode
              font-from-user-platform-mode
              get-font-from-user
              get-color-from-user
              find-graphical-system-path
              register-collecting-blit
              unregister-collecting-blit
              shortcut-visible-in-label?
              get-double-click-time
              get-control-font-face
              get-control-font-size
              get-control-font-size-in-pixels?
              cancel-quit
              display-origin
              display-size
              display-count
              display-bitmap-resolution
              bell
              hide-cursor
              get-display-depth
              is-color-display?
              id-to-menu-item
              can-show-print-setup?
              show-print-setup
              get-highlight-background-color
              get-highlight-text-color
              get-label-foreground-color
              get-label-background-color
              check-for-break
              make-screen-bitmap
              make-gl-bitmap
              get-panel-background
              play-sound
              file-selector
              key-symbol-to-menu-key
              needs-grow-box-spacer?
              get-current-mouse-state
              graphical-system-type
              white-on-black-panel-scheme?
              has-x-selection?
              tab-panel-available?)
 fill-private-color
 file-creator-and-type
 any-control+alt-is-altgr
 location->window
 special-control-key
 special-option-key
 flush-display)

(define (find-graphical-system-path what) #f)

;; #f => racket/gui's own dialogs (mred/private/fontdialog.rkt, moredialogs.rkt)
(define (color-from-user-platform-mode) #f)
(define (font-from-user-platform-mode) #f)
(define (get-font-from-user . args) #f)
(define (get-color-from-user . args) #f)

(define (register-collecting-blit canvas x y w h on off on-x on-y off-x off-y)
  (send canvas register-collecting-blit x y w h on off on-x on-y off-x off-y))
(define (unregister-collecting-blit canvas)
  (send canvas unregister-collecting-blits))
(define (shortcut-visible-in-label? [x #f]) #f)

(define (get-double-click-time) 500)
(define (get-control-font-face) control-font-face)
(define (get-control-font-size) control-font-size)
(define (get-control-font-size-in-pixels?) #t)
(define (cancel-quit) (void))
(define (check-for-break) #f)

;; `avoid-bars?` (get-display-left-top-inset's argument): the usable area's
;; origin, below menu and task bars; otherwise the screen's origin
(define (display-origin xb yb avoid-bars? num fail)
  (if (< num (send the-host screen-count))
      (let-values ([(x y) (send the-host screen-origin (not avoid-bars?))])
        (set-box! xb x)
        (set-box! yb y))
      (fail)))

(define (display-size xb yb all? num fail)
  (if (< num (send the-host screen-count))
      (let-values ([(w h) (send the-host screen-size all?)])
        (set-box! xb w)
        (set-box! yb h))
      (fail)))

(define (display-count) (send the-host screen-count))

(define (display-bitmap-resolution num fail)
  (if (< num (send the-host screen-count))
      (send the-host backing-scale)
      (fail)))

(define (bell) (send the-host bell))
(define (hide-cursor) (void))
(define (get-display-depth) 32)
(define (is-color-display?) #t)
(define (id-to-menu-item id) id)

;; Printing is not implemented on this platform yet.
(define (can-show-print-setup?) #f)
(define (show-print-setup parent) #f)

(define (get-highlight-background-color) (T 'sel-solid))
(define (get-highlight-text-color) #f)
(define (get-label-foreground-color) (T 'text))
(define (get-label-background-color) (T 'bg))
(define (white-on-black-panel-scheme?) (dark-theme?))
(define (get-panel-background) (T 'bg))

(define/top (make-screen-bitmap [exact-positive-integer? w]
                                [exact-positive-integer? h])
  (make-bitmap w h #t #:backing-scale (send the-host backing-scale)))

;; gl.rkt loads OpenGL (CGL, EGL) only when a program uses it
(lazy-require ["gl.rkt" (make-skia-gl-bitmap)])

(define/top (make-gl-bitmap [exact-positive-integer? w]
                            [exact-positive-integer? h]
                            [gl-config% c])
  (make-skia-gl-bitmap w h c))

(define (play-sound path async?) #f)

;; The platform "native" file dialog is racket/gui's own path-dialog%
;; (the 'common style), drawn like every other dialog.
(define (file-selector message directory filename extension filters style parent)
  (define kind (car style))
  (define rest-style (cons 'common (remq 'common (cdr style))))
  (define get-file (dynamic-require 'mred/private/filedialog 'get-file))
  (define get-file-list (dynamic-require 'mred/private/filedialog 'get-file-list))
  (define put-file (dynamic-require 'mred/private/filedialog 'put-file))
  (define get-directory (dynamic-require 'mred/private/filedialog 'get-directory))
  (case kind
    [(dir) (get-directory message parent directory (remq 'packages (remq 'enter-packages rest-style)))]
    [(put) (put-file message parent directory filename extension rest-style filters)]
    [(multi) (get-file-list message parent directory filename extension rest-style filters)]
    [else (get-file message parent directory filename extension rest-style filters)]))

(define (key-symbol-to-menu-key k) k)
(define (needs-grow-box-spacer?) #f)
(define (graphical-system-type) 'skia)
(define (has-x-selection?) #f)
(define (tab-panel-available?) #t)

(define (get-current-mouse-state)
  (define-values (x y buttons mods) (send the-host mouse-position))
  (values (make-object point% x y)
          (append buttons mods)))
