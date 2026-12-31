#lang racket/base
(require ffi/unsafe
         ffi/unsafe/objc
         "utils.rkt"
         "types.rkt")

(provide 
 (protect-out play-sound))

(import-class NSSound)

(define-objc-class RacketSound NSSound
  [result
   sema]
  [-a _void (sound: [_id sound] didFinishPlaying: [_BOOL ok?])
      (set! result ok?)
      (semaphore-post sema)
      (tellv self release)])

(define (play-sound path async?)
  (let ([s (tell (tell RacketSound alloc)
                 initWithContentsOfFile: #:type _NSString (path->string
                                                           (path->complete-path path))
                 byReference: #:type _BOOL #t)])
    ;; no object if the file doesn't exist or isn't a sound
    (and s
         (play (as-objc-allocation s) async?))))

(define (play s async?)
  (let ([sema (make-semaphore)])
    (tellv s setDelegate: s)
    (set-ivar! s sema sema)

    ; use the `retain' method instead of the `retain' function, because we
    ; don't want a finalization-triggered release:
    (tellv s retain)
    
    (cond
      [(tell #:type _BOOL s play)
       (or async?
           (begin
             (semaphore-wait sema)
             (get-ivar s result)))]
      [else
       (tellv s release) ; for `retain` above
       #f])))
