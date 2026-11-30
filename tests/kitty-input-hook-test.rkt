#lang racket

;; 验证 kitty parser 接在 base 读取循环里的行为：
;;   · kitty CSI 被认领
;;   · legacy ANSI 仍然工作
;;   · mouse / paste 不被 kitty parser 吞掉

(require rackunit
         racket/port
         (file "../base/io/input.rkt")
         (file "../base/io/event.rkt")
         (file "../base-kitty/input.rkt")
         (file "../base-kitty/event.rkt"))

(define (read1 bs)
  (define-values (in out) (make-pipe 4096))
  (write-bytes bs out)
  (close-output-port out)
  (parameterize ([current-input-port in]
                 [current-key-protocol 'kitty]
                 [current-csi-event-parser kitty-csi->event])
    (let-values ([(t d m) (read-event/raw)])
      (normalize-event t d m))))

(module+ test

  (test-case "kitty CSI 通过 base 读取循环"
    (define ev (read1 #"\e[97;5u"))
    (check-true (kitty-key-event? ev))
    (check-equal? (key-event-key ev) #\A)
    (check-true (mods-ctrl? (key-event-mods ev))))

  (test-case "event type 保留"
    (define ev (read1 #"\e[1;5:3A"))
    (check-equal? (key-event-key ev) 'up)
    (check-equal? (kitty-key-event-event-type ev) 'release))

  (test-case "legacy ANSI 回退"
    (define ev (read1 #"\e\x18"))
    (check-true (key-event? ev))
    (check-false (kitty-key-event? ev))
    (check-equal? (key-event-key ev) #\X)
    (check-true (mods-ctrl? (key-event-mods ev)))
    (check-true (mods-alt? (key-event-mods ev))))

  (test-case "鼠标 / 粘贴不归 kitty parser"
    (let ([ev (read1 #"\e[<0;5;3M")])
      (check-true (mouse-event? ev))
      (check-equal? (mouse-event-action ev) 'press))
    (let ([ev (read1 #"\e[200~hi\e[201~")])
      (check-true (paste-event? ev))
      (check-equal? (paste-event-text ev) "hi")))

  (test-case "关闭 hook 后保持原 ANSI 行为"
    (define-values (in out) (make-pipe 4096))
    (write-bytes #"\e[97;5u" out)
    (close-output-port out)
    (parameterize ([current-input-port in]
                   [current-key-protocol 'ansi]
                   [current-csi-event-parser #f])
      (let-values ([(t d m) (read-event/raw)])
        (check-equal? t 'mod-seq)))))
