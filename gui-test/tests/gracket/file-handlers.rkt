#lang racket/base
(require racket/class
         racket/gui/base
         racket/file
         framework
         rackunit)

;; Check that file handlers are found by extension, and that a
;; newly opened file starts at the requested position

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

(define called #f)
(define result (new frame:text%))
(define ((note name) path) (set! called name) result)
(define (handler-name path)
  (set! called #f)
  (define h (handler:find-format-handler path))
  (when h (h path))
  called)

(handler:insert-format-handler "one" "zz1" (note 'one))
(handler:insert-format-handler "several" '("zz2" "zz3") (note 'several))
(handler:insert-format-handler "predicate"
                               (lambda (p) (regexp-match? #rx"special" (path->string p)))
                               (note 'predicate))

(check-equal? (handler-name (string->path "/tmp/a.zz1")) 'one)
(check-equal? (handler-name (string->path "/tmp/a.zz2")) 'several)
(check-equal? (handler-name (string->path "/tmp/a.zz3")) 'several)
(check-equal? (handler-name (string->path "/tmp/special")) 'predicate)
(check-equal? (handler-name (string->path "/tmp/a.zz4")) #f)
(check-equal? (handler-name (string->path "/tmp/zz1")) #f)

;; opening a file at a position
(define file (make-temporary-file "handlers~a.zz5"))
(display-to-file "0123456789" file #:exists 'truncate)

(define (open-frame path)
  (define f (new frame:text% [filename path]))
  (send f show #t)
  f)
(handler:insert-format-handler "text" "zz5" open-frame)

(define (selection-after thunk)
  (define f (thunk))
  (define t (send f get-editor))
  (begin0
    (list (send t get-text) (send t get-start-position) (send t get-end-position))
    (send f show #f)
    (send (group:get-the-frame-group) remove-frame f)))

(check-equal? (selection-after (lambda () (handler:edit-file file)))
              '("0123456789" 0 0))
(check-equal? (selection-after (lambda () (handler:edit-file file #:start-pos 3 #:end-pos 5)))
              '("0123456789" 3 5))
(check-equal? (selection-after (lambda () (handler:edit-file file #:start-pos 4)))
              '("0123456789" 4 4))

;; the menu of recent files uses the saved position
(define (open-recent start end)
  (preferences:set 'framework:recently-opened-files/pos (list (list file start end)))
  (define menu (new menu% [label "Recent"] [parent (new menu-bar% [parent (new frame% [label "menus"])])]))
  (handler:install-recent-items menu)
  (send (car (send menu get-items)) command (new control-event% [event-type 'menu]))
  (send (group:get-the-frame-group) locate-file file))
(check-equal? (selection-after (lambda () (open-recent 2 6)))
              '("0123456789" 2 6))
(check-equal? (selection-after (lambda () (open-recent 0 0)))
              '("0123456789" 0 0))

(delete-file file)
(exit)
