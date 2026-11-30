#lang racket

(require tui
         racket/list
         racket/string)

(define text "")
(define submitted '())
(define running? #t)

(define (clip s n)
  (if (> (string-length s) n)
      (string-append (substring s 0 n) "…")
      s))

(define (draw)
  (define log-lines
    (for/list ([line (in-list (take submitted (min 5 (length submitted))))]
               [i (in-naturals)])
      (bytes-append
       (format-cursor-move (+ 10 i) 3)
       (format-styled 'list-item (format "~a. ~a" (+ i 1) (clip line 60))))))

  (define parts
    (append
     (list
      format-screen-clear
      (format-cursor-move 2 3)
      (format-styled 'title "Input and events")
      (format-cursor-move 3 3)
      (format-styled 'subtitle "Enter submit · Backspace delete · Esc quit")
      (format-cursor-move 5 3)
      (format-styled 'heading "Current input")
      (format-cursor-move 6 3)
      (format-styled 'input-focus (string-append "> " text " ▌"))
      (format-cursor-move 8 3)
      (format-styled 'heading "Submitted"))
     log-lines
     (list
      (format-cursor-move 16 3)
      (format-styled 'info "Tip: pasted text arrives at #:text as one string.")))
    )
  (put-bytes (apply bytes-append parts)))

(define dispatch
  (build-input
   #:text (λ (s) (set! text (string-append text s)))
   #:backspace (λ ()
                 (when (positive? (string-length text))
                   (set! text (substring text 0 (sub1 (string-length text))))))
   #:enter (λ ()
             (unless (string=? text "")
               (set! submitted (cons text submitted))
               (set! text "")))
   #:escape (λ () (set! running? #f))))

(define (handle ev)
  (dispatch ev)
  (draw))

(with-tui
 (λ ()
   (cursor-hide)
   (draw)
   (loop-input/stop (not running?) handle)))
