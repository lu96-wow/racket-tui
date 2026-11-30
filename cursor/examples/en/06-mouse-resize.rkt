#lang racket

(require tui
         racket/string)

(define rows 24)
(define cols 80)
(define last-event "(no events yet)")
(define running? #t)

(define (clip s n)
  (if (> (string-length s) n)
      (string-append (substring s 0 n) "…")
      s))

(define (read-size!)
  (define-values (r c) (get-window-size))
  (when (and r c)
    (set! rows r)
    (set! cols c)))

(define (draw)
  (define parts
    (list
     format-screen-clear
     (format-cursor-move 2 3)
     (format-styled 'title "Mouse / paste / resize")
     (format-cursor-move 3 3)
     (format-styled 'info "Click, scroll, paste text, resize the window; Esc quits")
     (format-cursor-move 5 3)
     (format-styled 'heading "Last event")
     (format-cursor-move 6 3)
     (format-styled 'success (clip last-event (max 10 (- cols 6))))
     (format-cursor-move 8 3)
     (format-styled 'heading "Current window")
     (format-cursor-move 9 3)
     (format-content (format "~a rows x ~a columns" rows cols))
     (format-cursor-move 11 3)
     (format-styled 'list-item "A resize event arrives when the window size changes; use it to re-layout.")))
  (put-bytes (apply bytes-append parts)))

(define dispatch
  (build-input
   #:mouse (λ (action button x y mods)
             (set! last-event
                   (format "mouse ~a button=~a at (~a, ~a)"
                           action button x y)))
   #:resize (λ (r c)
              (set! rows r)
              (set! cols c)
              (set! last-event (format "resize ~a x ~a" r c)))
   #:paste (λ (bs)
             (set! last-event (format "paste ~a bytes" (bytes-length bs))))
   #:text (λ (s)
            (set! last-event (format "text ~s" (clip s 40))))
   #:escape (λ () (set! running? #f))))

(define (handle ev)
  (dispatch ev)
  (draw))

(with-tui
 (λ ()
   (cursor-hide)
   (read-size!)
   (draw)
   (loop-input/stop (not running?) handle)))
