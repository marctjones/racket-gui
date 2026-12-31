#lang racket/base
(require racket/class
         racket/gui/base
         framework
         rackunit)

;; Check details of dialogs, menus and preferences

(define store (make-hash))
(preferences:low-level-put-preferences
 (lambda (syms vals) (for ([s (in-list syms)] [v (in-list vals)]) (hash-set! store s v))))
(preferences:low-level-get-preference
 (lambda (sym [fail (lambda () #f)]) (hash-ref store sym fail)))

;; ---- busy cursor
(check-equal? (gui-utils:show-busy-cursor (lambda () 'ran) 0.1) 'ran)
(check-equal? (gui-utils:show-busy-cursor (lambda () 'ran) (gui-utils:cursor-delay)) 'ran)
(check-equal? (gui-utils:local-busy-cursor #f (lambda () 'ran) 0.1) 'ran)
(check-equal? (gui-utils:local-busy-cursor (new frame% [label "f"]) (lambda () 'ran) 1) 'ran)
(check-exn exn:fail:contract? (lambda () (gui-utils:show-busy-cursor void -1)))

;; ---- literal labels
(define label gui-utils:quote-literal-label)
(check-equal? (label "a & b") "a && b")
(check-equal? (label (make-string 100 #\&)) (make-string 200 #\&))
(check-equal? (string-length (label (make-string 300 #\a))) 200)
(define (ok-label? l)
  (and (<= (string-length l) 200)
       ;; every & is doubled
       (not (regexp-match? #rx"&" (regexp-replace* #rx"&&" l "")))))
(check-equal? (for*/list ([n (in-list '(100 195 196 197 198 199 200 201 300))]
                          [before (in-range 0 110)]
                          [str (in-value (string-append (make-string before #\a) "&&&"
                                                        (make-string n #\b)))]
                          #:unless (ok-label? (label str)))
                (list before n))
              '())
(check-equal? (for/list ([n (in-range 95 210)]
                         #:unless (ok-label? (label (make-string n #\&))))
                n)
              '())
(check-equal? (gui-utils:quote-literal-label "a & b" #:quote-amp? #f) "a & b")

;; ---- tabs in the preferences dialog
(preferences:add-panel '("Aaa" "Bbb") (lambda (p) (new panel% [parent p])))
(preferences:add-panel '("Aaa" "Ccc") (lambda (p) (new panel% [parent p])))
(preferences:add-panel "Ddd" (lambda (p) (new panel% [parent p])))
(define (tabs-selected)
  (define (all w)
    (append (if (and (is-a? w tab-panel%) (send w is-shown?)) (list (send w get-item-label (send w get-selection))) '())
            (if (is-a? w area-container<%>)
                (apply append (map all (filter-shown (send w get-children))))
                '())))
  (define (filter-shown l) (for/list ([c l] #:when (or (not (is-a? c window<%>)) (send c is-shown?))) c))
  (all (for/first ([w (get-top-level-windows)] #:when (regexp-match? #rx"Preferences" (send w get-label))) w)))
(check-not-exn (lambda () (preferences:show-tab-panel '("Aaa" "Ccc"))))
(sleep/yield 0.2)
(check-equal? (tabs-selected) '("Aaa" "Ccc"))
(check-not-exn (lambda () (preferences:show-tab-panel '("Aaa" "Bbb"))))
(check-equal? (tabs-selected) '("Aaa" "Bbb"))
(check-not-exn (lambda () (preferences:show-tab-panel '("Ddd"))))
(check-equal? (tabs-selected) '("Ddd"))

;; ---- menus without underscores
(define mb (new menu-bar% [parent (new frame% [label "menus"])]))
(for ([on? (in-list '(#f #t))])
  (preferences:set 'framework:menu-bindings on?)
  (define m (new menu:can-restore-underscore-menu% [parent mb] [label "Cut && &Paste"]))
  (check-equal? (send m get-plain-label) "Cut & Paste")
  (check-equal? (send m get-label) (if on? "Cut && &Paste" "Cut && Paste"))
  (send m erase-underscores)
  (check-equal? (send m get-label) "Cut && Paste")
  (send m restore-underscores)
  (check-equal? (send m get-label) "Cut && &Paste"))

;; ---- saved color preferences
(define (saved-and-loaded change)
  (define name (string->symbol (format "test:style~a" (random 1000000))))
  (color-prefs:register-color-preference name "A Style" (make-object color% 1 2 3))
  (define sd (new style-delta%))
  (send sd copy (preferences:get name))
  (change sd)
  (preferences:set name sd)
  (define saved
    (for/first ([(k v) (in-hash store)]
                #:when (regexp-match? (regexp-quote (symbol->string name)) (format "~a" k)))
      v))
  ;; as if the program was started again
  (define name2 (string->symbol (format "test:style~a" (random 1000000))))
  (hash-set! store (string->symbol (format "plt:framework-pref:~a" name2)) saved)
  (color-prefs:register-color-preference name2 "A Style" (make-object color% 1 2 3))
  (preferences:get name2))
(let ([sd (saved-and-loaded (lambda (sd)
                              (send sd set-smoothing-on 'unsmoothed)
                              (send sd set-weight-on 'bold)))])
  (check-equal? (send sd get-weight-on) 'bold)
  (check-equal? (send sd get-smoothing-on) 'unsmoothed))
(check-equal? (send (saved-and-loaded void) get-smoothing-on)
              (send (new style-delta%) get-smoothing-on))

;; ---- warning about unsaved files
(define (unsaved-buttons . args)
  (define labels '())
  (define result
    (let ([t (new timer% [interval 300]
                  [notify-callback
                   (lambda ()
                     (define d (get-top-level-focus-window))
                     (define dialogs
                       (filter (lambda (w) (is-a? w dialog%)) (get-top-level-windows)))
                     (when (pair? dialogs)
                       (define (all w)
                         (cond [(is-a? w button%) (list w)]
                               [(is-a? w area-container<%>) (apply append (map all (send w get-children)))]
                               [else '()]))
                       (define bs (all (car dialogs)))
                       (set! labels (map (lambda (b) (send b get-label)) bs))
                       (define cancel
                         (or (for/first ([b bs] #:when (equal? "Cancel" (send b get-label))) b) (car bs)))
                       (send cancel command (new control-event% [event-type 'button]))))])])
      (begin0 (apply gui-utils:unsaved-warning args)
              (send t stop))))
  (cons result (sort labels string<?)))
(define (with-save? l) (and (member "Save" (cdr l)) #t))
(let ([l (unsaved-buttons "file" "Close Anyway" #f)])
  (check-equal? (car l) 'cancel)
  (check-false (with-save? l))
  (check-not-false (member "Close Anyway" l)))
(let ([l (unsaved-buttons "file" "Close Anyway" #t)])
  (check-equal? (car l) 'cancel)
  (check-true (with-save? l)))
(exit)
