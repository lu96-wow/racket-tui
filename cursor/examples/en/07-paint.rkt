#lang racket

;; Tutorial 07: final exercise — a paint app with mouse and resize support.
;; Run: racket cursor/examples/en/07-paint.rkt
;;
;;   ← ↑ ↓ →  move the cursor
;;   Space     paint at the cursor
;;   Left click paint
;;   Wheel      change color
;;   c          clear
;;   Esc        quit

(require tui
         racket/string)

(define rows 24)
(define cols 80)
(define cursor-row 12)
(define cursor-col 40)
(define marks (make-hash))
(define color-index 0)
(define running? #t)

(define palette
  '((255 96 96) (255 180 64) (255 240 96)
    (96 220 120) (96 200 255) (200 128 255)))

(define canvas-top 4)
(define canvas-left 2)

(define (canvas-bottom)
  (max canvas-top (- rows 1)))

(define (canvas-right)
  (max canvas-left (- cols 1)))

(define (clip s n)
  (if (> (string-length s) n)
      (substring s 0 n)
      s))

(define (pad-right s n)
  (define s* (clip s n))
  (string-append s* (make-string (max 0 (- n (string-length s*))) #\space)))

(define (clamp!)
  (set! cursor-row (max canvas-top (min (canvas-bottom) cursor-row)))
  (set! cursor-col (max canvas-left (min (canvas-right) cursor-col))))

(define (in-canvas? r c)
  (and (<= canvas-top r (canvas-bottom))
       (<= canvas-left c (canvas-right))))

(define (read-size!)
  (define-values (r c) (get-window-size))
  (when (and r c)
    (set! rows r)
    (set! cols c)))

(define (color-bytes ci)
  (define rgb (list-ref palette ci))
  (format-rgb-fg (car rgb) (cadr rgb) (caddr rgb) "█"))

(define (toggle! r c)
  (when (in-canvas? r c)
    (define key (cons r c))
    (if (hash-has-key? marks key)
        (hash-remove! marks key)
        (hash-set! marks key color-index))))

(define (move! dr dc)
  (set! cursor-row (+ cursor-row dr))
  (set! cursor-col (+ cursor-col dc))
  (clamp!))

(define (cycle-color! delta)
  (set! color-index
        (modulo (+ color-index delta) (length palette))))

(define (draw)
  (define status
    (format " ~a   ←↑↓→ move   Space mark   wheel color   c clear   Esc quit   |   ~a,~a   ~ax~a"
            (format "color ~a/~a" (add1 color-index) (length palette))
            cursor-row cursor-col rows cols))

  (define parts
    (append
     (list
      format-screen-clear
      (format-cursor-move 1 1)
      (format-styled 'title
                     (pad-right (format " TUI Paint   color #~a " (add1 color-index)) cols))
      (format-cursor-move 2 1)
      (format-styled 'subtitle
                     (clip " Arrow keys move · Space paint · Left click paint · Wheel color · c clear · Esc quit" cols)))
     (for/list ([(key ci) (in-hash marks)])
       (bytes-append
        (format-cursor-move (car key) (cdr key))
        (color-bytes ci)))
     (list
      (format-styled-at cursor-row cursor-col 'cursor " ")
      (format-cursor-move rows 1)
      (format-styled 'status-bar (pad-right status cols))
      format-reset)))

  (put-bytes (apply bytes-append parts)))

(define dispatch
  (build-input
   #:up (λ () (move! -1 0))
   #:down (λ () (move! 1 0))
   #:left (λ () (move! 0 -1))
   #:right (λ () (move! 0 1))
   #:space (λ () (toggle! cursor-row cursor-col))
   #:text (λ (s)
            (cond
              [(string=? s "c") (hash-clear! marks)]
              [else (void)]))
   #:escape (λ () (set! running? #f))
   #:mouse (λ (action button x y mods)
             (case action
               [(press)
                (when (eq? button 'left)
                  (toggle! y x))]
               [(scroll)
                (cycle-color! (if (eq? button 'up) 1 -1))]
               [else (void)]))
   #:resize (λ (r c)
              (set! rows r)
              (set! cols c)
              (clamp!))))

(define (handle ev)
  (dispatch ev)
  (draw))

(with-tui
 (λ ()
   (cursor-hide)
   (read-size!)
   (set! cursor-row (quotient (+ canvas-top (canvas-bottom)) 2))
   (set! cursor-col (quotient (+ canvas-left (canvas-right)) 2))
   (draw)
   (loop-input/stop (not running?) handle)))
