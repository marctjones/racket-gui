#lang racket/base
;; A small scene made with the `games/doors` library (a gl-board% of 2x2 rooms with walls,
;; a door and a player); the games collection has no doors game of its own.
;; Dragging the player to another room moves it there. (Doors drawn from a bitmap,
;; `door-drawer`, do not work with the current sgl on any platform: doors.rkt passes
;; keyword arguments that sgl/bitmap's `bitmap->gl-list` no longer accepts, so the door
;; here is an open one; and utils.rkt's key icon has a drawer that takes `#:optional` as
;; a keyword, which gl-board% does not pass, so there is no key.)
(require racket/class
         racket/gui/base
         games/doors/doors
         games/doors/utils)

(provide f game player)

(define f (new frame% [label "Doors"] [width 500] [height 500]))

(define player #f)

(define game
  (new door-game%
       [parent f]
       [x-rooms 2]
       [y-rooms 2]
       [move-callback (lambda (data room i j)
                        (send game move-player-icon player (list i j)))]))

;; outer walls, and a wall with a door between the two bottom rooms
(for ([i (in-range 2)])
  (send game set-wall-image (list i 0 's) #t null)
  (send game set-wall-image (list i 1 'n) #t null)
  (send game set-wall-image (list 0 i 'w) #t null)
  (send game set-wall-image (list 1 i 'e) #t null))
(send game set-wall-image (list 0 0 'e) #t (open-door-drawer game))

(set! player (make-i-player-icon game))
(send game move-player-icon player '(0 0))

(send f show #t)
