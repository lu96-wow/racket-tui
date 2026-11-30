#lang racket

(require tui)

(define (wait-for-escape)
  (let loop ()
    (define ev (read-event))
    (unless (and (key-event? ev)
                 (eqv? (key-event-key ev) 'escape))
      (loop))))

(with-tui
 (λ ()
   (cursor-hide)
   (screen-clear)

   (put-at 1 3 "Rows grow downward, columns grow right; coordinates start at 1.")

   ;; A small coordinate ruler: column numbers on row 3, row numbers at col 3
   (put-at 3 3 "col:")
   (for ([c (in-range 6)])
     (put-at 3 (+ 8 (* c 3)) (format "~a" (add1 c))))
   (for ([r (in-range 5)])
     (put-at (+ 4 r) 3 (format "row ~a" (+ 4 r))))

   ;; Three absolutely positioned points
   (put-at 4 8 "A")
   (put-at 6 14 "B")
   (put-at 8 11 "C")

   (put-at 10 3 "put-at  leaves the tracked cursor unchanged")
   (put-at! 12 3 "put-at! updates the tracked cursor")
   (put-at 14 3 (format "tracked cursor = (~a, ~a)"
                        current-cursor-row current-cursor-col))

   (put-at 16 3 "Relative movement changes only the tracked cursor:")
   (cursor-move 18 3)
   (cursor-right 4)
   (cursor-down 1)
   (cursor-home)

   (put-at 20 3 (format "final tracked cursor = (~a, ~a)"
                        current-cursor-row current-cursor-col))
   (put-at 22 3 "Press Esc to quit.")
   (wait-for-escape)))
