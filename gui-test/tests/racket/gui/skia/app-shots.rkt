#lang racket/base
;; Headless screenshots of the 26 sample apps (racket-skia/bench-apps/apps.txt) and a
;; clipped-label check: every window an app shows is saved as
;; <dir>/<name>-<app>-<n>.png, and any button, check box, message or choice whose
;; box is smaller than its label is reported as "CLIP".
;;
;;   racket app-shots.rkt <out-dir> <name> <app> ...      (or "all")
;;   PLT_SKIA_DARK=1 / PLT_SKIA_THEME=classic|light|dark select the look
(require "harness.rkt"
         racket/class
         racket/gui/base
         racket/list
         racket/path
         racket/runtime-path
         racket/unit
         racket/file
         (only-in mred/private/wx/skia/theme label-size control-font))

(define-runtime-path samples "samples")
(define (sample . p) (apply build-path samples p))
(define (game name [file name]) (list 'game `(lib ,(format "games/~a/~a.rkt" name file))))
(define apps
  (hash "hello" (list 'module (sample "hello.rkt"))
        "form" (list 'module (sample "form.rkt"))
        "canvas" (list 'module (sample "canvas.rkt"))
        "notepad" (list 'module (sample "apps" "notepad.rkt"))
        "pict" (list 'module (sample "apps" "pict-canvas.rkt"))
        "bigbang" (list 'module (sample "apps" "bigbang-counter.rkt"))
        "slideshow" (list 'module (sample "apps" "slides.rkt"))
        "plot" (list 'module (sample "apps" "plot-frame.rkt"))
        "mines" (game "mines") "same" (game "same") "lights-out" (game "lights-out")
        "blackjack" (game "blackjack") "aces" (game "aces") "spider" (game "spider")
        "memory" (game "memory") "gofish" (game "gofish") "crazy8s" (game "crazy8s")
        "ginrummy" (game "ginrummy") "gcalc" (game "gcalc") "paint-by-numbers" (game "paint-by-numbers")
        "parcheesi" (game "parcheesi") "pousse" (game "pousse") "slidey" (game "slidey" "slidey-main")
        "chat-noir" (game "chat-noir" "chat-noir-unit")
        "tally-maze" (list 'game '(lib "games/tally-maze/game.rkt"))
        "drracket" (list 'module 'drracket)))
(define all-apps
  '("hello" "form" "canvas" "notepad" "pict" "bigbang" "slideshow" "plot" "mines" "same" "lights-out"
    "blackjack" "aces" "spider" "memory" "gofish" "crazy8s" "ginrummy" "gcalc" "paint-by-numbers"
    "parcheesi" "pousse" "slidey" "chat-noir" "tally-maze" "drracket"))

(define (clip-check app f)
  (for ([a (in-list (find-areas f (lambda (a) (or (is-a? a button%) (is-a? a check-box%)
                                                  (is-a? a message%) (is-a? a choice%)))))]
        #:when (and (send a is-shown?) (string? (send a get-label))))
    (define-values (lw lh) (label-size (send a get-label) control-font))
    (define need-w (cond [(is-a? a check-box%) (+ lw 26)] [(is-a? a choice%) 0] [else (- lw 1)]))
    (when (or (< (send a get-width) need-w) (< (send a get-height) (- lh 2)))
      (printf "CLIP ~a: ~a ~s box ~ax~a label ~ax~a\n" app (cond [(is-a? a button%) "button"] [(is-a? a check-box%) "check-box"] [(is-a? a choice%) "choice"] [else "message"]) (send a get-label)
              (send a get-width) (send a get-height) (round lw) (round lh)))))
(define (send-class-name a) (object-name a))

;; Geometry check (used to judge widget tiers, racket-skia #76): report a shown child that
;; sticks out of its container's client area ("OUTSIDE") or that overlaps a shown sibling
;; ("OVERLAP"), by more than a pixel. Compare the report between PLT_SKIA_WIDGET_TIER values.
(define (layout-check app f)
  (define (r a) (list (send a get-x) (send a get-y) (send a get-width) (send a get-height)))
  (define (nm a) (format "~a~a" (object-name a) (let ([l (and (is-a? a window<%>) (send a get-label))]) (if (string? l) (format " ~s" l) ""))))
  (let loop ([c f])
    (when (and (is-a? c area-container<%>) (is-a? c window<%>))
      (define kids (filter (lambda (k) (and (is-a? k window<%>) (send k is-shown?))) (send c get-children)))
      (define-values (cw ch) (send c get-client-size))
      (for ([k (in-list kids)])
        (define-values (x y w h) (apply values (r k)))
        (when (and (not (is-a? c frame%)) (not (is-a? c dialog%)) (or (> (+ x w) (+ cw 1)) (> (+ y h) (+ ch 1))))
          (printf "OUTSIDE ~a: ~a at ~a,~a ~ax~a in ~ax~a\n" app (nm k) x y w h cw ch)))
      (unless (is-a? c tab-panel%)
        (for* ([ks (in-list (let l ([k kids]) (if (null? k) null (cons k (l (cdr k))))))]
               #:when (pair? ks)
               [b (in-list (cdr ks))])
          (define a (car ks))
          (define-values (ax ay aw ah) (apply values (r a)))
          (define-values (bx by bw bh) (apply values (r b)))
          (when (and (> (- (min (+ ax aw) (+ bx bw)) (max ax bx)) 1) (> (- (min (+ ay ah) (+ by bh)) (max ay by)) 1))
            (printf "OVERLAP ~a: ~a ~a/~a and ~a ~a/~a\n" app (nm a) (list ax ay) (list aw ah) (nm b) (list bx by) (list bw bh)))))
      (for ([k (in-list kids)]) (loop k)))))

(define (run-app app dir name)
  (define spec (hash-ref apps app))
  (define before (skia-windows))
  (define es
    (case (car spec)
      [(module) (run-program (lambda () (dynamic-require (cadr spec) #f)) #:timeout 150)]
      [(game) (run-program (lambda () (invoke-unit (dynamic-require (cadr spec) 'game@))) #:timeout 60)]))
  (define drracket? (equal? app "drracket"))
  (cond
    [drracket?
     ;; the main window comes after the splash screen; type a program and run it
     (let loop ([n 0])
       (unless (or (> n 150)
                   (for/or ([w (skia-windows)]) (regexp-match? #rx"DrRacket$" (skia-window-title w))))
         (sleep 1)
         (loop (add1 n))))
     (define w (find-skia-window #rx"- DrRacket$"))
     (define f (for/first ([t (top-level-frames es)]
                           #:when (and (send t is-shown?) (regexp-match? #rx"^Untitled" (send t get-label))))
                 t))
     (when (and w f)
       (define ecs (find-areas f (lambda (a) (is-a? a editor-canvas%))))
       (click-area w (car ecs) 100 50)
       (skia-type w "#lang racket/base\n;; factorial\n(define (fact n)\n  (if (zero? n) 1 (* n (fact (sub1 n)))))\n(fact 20)")
       (skia-key w #\r #:mods (list (if (eq? (system-type) 'macosx) 'meta 'control)))
       (define ints (send (cadr ecs) get-editor))
       (let loop ([n 0])
         (unless (or (> n 120) (regexp-match? #rx"\n2432902008176640000\n" (send ints get-text)))
           (sleep 0.5)
           (pump-events)
           (loop (add1 n)))))
     (for ([i (in-range 20)]) (sleep 0.1) (pump-events 1))]
    [else
     (for ([i (in-range 40)])
       (sleep 0.1)
       (pump-events 1))])
  (define ws (filter (lambda (w) (not (memq w before))) (skia-windows)))
  (for ([w (in-list ws)] [i (in-naturals 1)])
    (skia-save-png w (build-path dir (format "~a-~a-~a.png" name app i))))
  (for ([f (in-list (top-level-frames es))] #:when (send f is-shown?))
    (clip-check app f)
    (layout-check app f))
  (for ([w (in-list ws)]) (skia-close w))
  (pump-events)
  (printf "~a: ~a window(s)\n" app (length ws))
  (flush-output))

(module+ main
  ;; (arguments come from APP_SHOTS_ARGS when set: racket/gui on macOS hands command-line
  ;; arguments to the application-file-handler, and DrRacket opens them as documents)
  (define args (let ([e (getenv "APP_SHOTS_ARGS")])
                 (if e (regexp-split #rx" +" e) (vector->list (current-command-line-arguments)))))
  (define dir (car args))
  (define name (cadr args))
  (make-directory* dir)
  (define which (let ([l (cddr args)]) (if (equal? l '("all")) all-apps l)))
  (for ([app which])
    (with-handlers ([exn:fail? (lambda (e) (printf "~a: ERROR ~a\n" app (exn-message e)))])
      (run-app app dir name)))
  (exit 0))
