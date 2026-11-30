#lang racket

;; kitty graphics / Unicode placeholder 演示。
;;
;;   racket demo/kitty-graphics.rkt
;;
;; 需要支持 kitty graphics 的终端。按任意键退出；退出时自动删除图片。

(require "../kitty.rkt")

(define w 48)
(define h 24)

(define pixels
  (let ([b (make-bytes (* w h 3))])
    (for ([y (in-range h)] [x (in-range w)])
      (define i (* 3 (+ (* y w) x)))
      (bytes-set! b i (inexact->exact (round (* 255 (/ x (sub1 w))))))
      (bytes-set! b (+ i 1) (inexact->exact (round (* 255 (/ y (sub1 h))))))
      (bytes-set! b (+ i 2) 160))
    b))

(define img (kitty-image 42 w h 'rgb pixels))

(with-kitty #:probe-graphics? #t
  (λ ()
    (screen-clear)
    (cursor-hide)
    (put-at 1 1 "kitty graphics demo  (press any key to quit)")
    (put-at 2 1 "normal placement:")
    (put-at 3 2 "")
    (put-kitty-image-at 3 2 img #:columns 24 #:rows 8 #:placement-id 1)
    (put-at 13 1 "Unicode placeholder (8x24 cells):")
    (put-kitty-unicode-placeholder-at 14 2 img 8 24 #:placement-id 2)
    (flush!)
    (read-event)))
