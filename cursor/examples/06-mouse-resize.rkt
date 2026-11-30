#lang racket

;; 教程 06：鼠标、粘贴、窗口尺寸事件。
;; 运行：racket cursor/examples/06-mouse-resize.rkt
;; 点击 / 拖动 / 滚轮 / 粘贴 / 改变窗口大小；Esc 退出。

(require tui
         racket/string)

(define rows 24)
(define cols 80)
(define last-event "（还没有事件）")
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
     (format-styled 'title "鼠标 / 粘贴 / resize")
     (format-cursor-move 3 3)
     (format-styled 'info "点击、滚轮、粘贴文字、拖动窗口；Esc 退出")
     (format-cursor-move 5 3)
     (format-styled 'heading "最近事件")
     (format-cursor-move 6 3)
     (format-styled 'success (clip last-event (max 10 (- cols 6))))
     (format-cursor-move 8 3)
     (format-styled 'heading "当前窗口")
     (format-cursor-move 9 3)
     (format-content (format "~a 行 x ~a 列" rows cols))
     (format-cursor-move 11 3)
     (format-styled 'list-item "resize 事件会在窗口大小变化时到达，可用于重新布局。")))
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
