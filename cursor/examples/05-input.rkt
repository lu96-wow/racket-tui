#lang racket

;; 教程 05：规范化输入事件与 build-input。
;; 运行：racket cursor/examples/05-input.rkt
;; 输入文字；Enter 提交；Backspace 删除；Esc 退出。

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
      (format-styled 'title "输入与事件")
      (format-cursor-move 3 3)
      (format-styled 'subtitle "Enter 提交 · Backspace 删除 · Esc 退出")
      (format-cursor-move 5 3)
      (format-styled 'heading "当前输入")
      (format-cursor-move 6 3)
      (format-styled 'input-focus (string-append "> " text " ▌"))
      (format-cursor-move 8 3)
      (format-styled 'heading "已提交"))
     log-lines
     (list
      (format-cursor-move 16 3)
      (format-styled 'info "提示：粘贴的整段文字会一次到达 #:text。")))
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
