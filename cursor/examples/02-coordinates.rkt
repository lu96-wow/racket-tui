#lang racket

;; 教程 02：坐标、绝对定位与 tracked cursor。
;; 运行：racket cursor/examples/02-coordinates.rkt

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

   (put-at 1 3 "行号向下增加，列号向右增加；坐标从 1 开始。")

   ;; 画一个简单的坐标标尺：列号在 row 3，行号在 col 3
   (put-at 3 3 "col:")
   (for ([c (in-range 6)])
     (put-at 3 (+ 8 (* c 3)) (format "~a" (add1 c))))
   (for ([r (in-range 5)])
     (put-at (+ 4 r) 3 (format "row ~a" (+ 4 r))))

   ;; 三个绝对定位的点
   (put-at 4 8 "A")
   (put-at 6 14 "B")
   (put-at 8 11 "C")

   (put-at 10 3 "put-at  不改变 tracked cursor")
   (put-at! 12 3 "put-at! 更新 tracked cursor")
   (put-at 14 3 (format "tracked cursor = (~a, ~a)"
                        current-cursor-row current-cursor-col))

   (put-at 16 3 "相对移动只改变 tracked cursor，不画字符：")
   (cursor-move 18 3)
   (cursor-right 4)
   (cursor-down 1)
   (cursor-home)

   (put-at 20 3 (format "最后 tracked cursor = (~a, ~a)"
                        current-cursor-row current-cursor-col))
   (put-at 22 3 "按 Esc 退出。")
   (wait-for-escape)))
