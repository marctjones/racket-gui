#lang racket/base
;; Clipboard driver over the host's text clipboard. Data of other types
;; (e.g. "WXME" from the editor) stays with the in-process client for as long
;; as the host clipboard still holds the text this process put there.
(require racket/class
         "the-host.rkt"
         "../../syntax.rkt")

(provide (protect-out clipboard-driver%))

(defclass clipboard-driver% object%
  (init x-selection?)
  (super-new)

  (define local? x-selection?) ; an X-style selection is kept in-process only
  (define client #f)
  (define owned-text #f)
  (define local-text #f)

  (define/private (host-text)
    (if local? local-text (send the-host clipboard-text)))
  (define/private (set-host-text! s)
    (if local? (set! local-text s) (send the-host set-clipboard-text! s)))

  (define/public (clear-client)
    (set! client #f))

  (define/public (get-client)
    (and client
         (if (equal? (host-text) owned-text)
             client
             (begin (set! client #f) #f))))

  (define/public (set-client c types)
    (define text
      (and (member "TEXT" types)
           (let ([d (send c get-data "TEXT")])
             (cond
               [(bytes? d) (bytes->string/utf-8 d #\?)]
               [(string? d) d]
               [else #f]))))
    (define s (or text ""))
    (set-host-text! s)
    (set! owned-text s)
    (set! client c))

  (define/public (get-data-for-type type)
    (log-error "didn't expect clipboard data request"))

  (define/public (get-text-data)
    (let ([bstr (get-data "TEXT")])
      (or (and bstr
               (bytes->string/utf-8 bstr #\?))
          "")))

  (define/public (get-data type)
    (define c (get-client))
    (cond
      [c
       (define d (send c get-data type))
       (if (string? d) (string->bytes/utf-8 d) d)]
      [(equal? type "TEXT")
       (define s (host-text))
       (and s (string->bytes/utf-8 s))]
      [else #f]))

  (define/public (get-bitmap-data)
    (if local? #f (send the-host clipboard-bitmap)))

  (define/public (set-bitmap-data bm timestamp)
    (set! client #f)
    (unless local?
      (send the-host set-clipboard-bitmap! bm))))
