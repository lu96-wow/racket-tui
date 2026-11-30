#lang racket

;; 教程 03：16 色、256 色、RGB 真彩色。
;; 运行：racket cursor/examples/03-colors.rkt

(require tui)

(define (wait-for-escape)
  (let loop ()
    (define ev (read-event))
    (unless (and (key-event? ev)
                 (eqv? (key-event-key ev) 'escape))
      (loop))))

(define (rgb-swatch rgb)
  (apply put-rgb-fg (append rgb (list "███"))))

(with-tui
 (λ ()
   (cursor-hide)
   (screen-clear)

   (put-at 1 3 "16 色 foreground")
   (for ([i (in-range 16)])
     (put-at 2 (+ 3 (* i 4)) (format "~a" i))
     (put-at 3 (+ 3 (* i 4)) (put-fg i "██")))

   (put-at 5 3 "256 色 foreground（抽样）")
   (define c256 '(16 21 45 46 51 196 201 208 226 244))
   (for ([i (in-range (length c256))] [c (in-list c256)])
     (put-at 6 (+ 3 (* i 7)) (format "~a" c))
     (put-at 7 (+ 3 (* i 7)) (put-256-fg c "███")))

   (put-at 9 3 "RGB truecolor（抽样）")
   (define rgbs '((255 0 0) (255 128 0) (255 255 0)
                  (0 255 0) (0 200 255) (80 80 255)
                  (200 0 255) (255 255 255)))
   (for ([i (in-range (length rgbs))] [rgb (in-list rgbs)])
     (put-at 10 (+ 3 (* i 7)) (rgb-swatch rgb)))

   (put-at 12 3 "base 序列 + 属性：")
   (put-fg-base 1) (put-bold) (put-string "red bold")
   (put-reset)
   (put-string "  ")
   (put-rgb-fg-base 0 255 0) (put-underline) (put-string "green underline")
   (put-reset)
   (put-string "  ")
   (put-rgb-fg-bg 255 255 0 0 0 255 "yellow on blue")

   (put-at 14 3 "put-fg / put-256-fg / put-rgb-fg 都会在内容后自动 reset。")
   (put-at 16 3 "按 Esc 退出。")
   (wait-for-escape)))
