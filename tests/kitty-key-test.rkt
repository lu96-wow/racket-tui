#lang racket

;; kitty 键盘协议纯解析测试。

(require rackunit
         (file "../base/io/event.rkt")
         (file "../base-kitty/key-parse.rkt")
         (file "../base-kitty/event.rkt")
         (file "../base-kitty/build-input.rkt"))

(define (parse s) (parse-kitty-csi s))
(define (key-of s) (kitty-key->event (parse s)))

(module+ test

  (test-case "CSI u：Ctrl+a"
    (define k (parse #"\e[97;5u"))
    (check-true (kitty-key? k))
    (check-equal? (kitty-key-key k) #\a)
    (check-equal? (kitty-key-mods k) '(#t #f #f #f #f #f #f #f))
    (define ev (kitty-key->event k))
    (check-true (kitty-key-event? ev))
    (check-true (key-event? ev))
    (check-equal? (key-event-key ev) #\A)
    (check-true (mods-ctrl? (key-event-mods ev))))

  (test-case "CSI u：Escape 不再依赖 ESCDELAY"
    (define ev (key-of #"\e[27u"))
    (check-equal? (key-event-key ev) 'escape))

  (test-case "CSI u：enter/tab/backspace"
    (check-equal? (key-event-key (key-of #"\e[13u")) 'enter)
    (check-equal? (key-event-key (key-of #"\e[9u")) 'tab)
    (check-equal? (key-event-key (key-of #"\e[127u")) 'backspace))

  (test-case "event type：release / repeat"
    (let ([ev (key-of #"\e[1;5:3A")])
      (check-equal? (key-event-key ev) 'up)
      (check-equal? (kitty-key-event-event-type ev) 'release)
      (check-true (mods-ctrl? (key-event-mods ev))))
    (let ([ev (key-of #"\e[1;5:2A")])
      (check-equal? (kitty-key-event-event-type ev) 'repeat)))

  (test-case "alternate key（flag 4）"
    (define k (parse #"\e[97:65;2u"))
    (check-equal? (kitty-key-key k) #\a)
    (check-equal? (kitty-key-shifted k) #\A)
    (define ev (kitty-key->event k))
    (check-equal? (key-event-key ev) #\A)
    (check-true (mods-shift? (key-event-mods ev))))

  (test-case "associated text（flag 16）"
    (define ev (key-of #"\e[97;2;65u"))
    (check-equal? (kitty-key-event-text ev) "A")
    (check-equal? (key-event-key ev) #\A)
    (let ([ev (key-of #"\e[0;;229u")])
      (check-equal? (kitty-key-event-text ev) "å")
      (check-equal? (key-event-key ev) #\å))
    (let ([ev (key-of #"\e[97;1;97:98u")])
      (check-equal? (kitty-key-event-text ev) "ab")))

  (test-case "functional keys"
    (check-equal? (key-event-key (key-of #"\e[13~")) 'f3)
    (check-equal? (key-event-key (key-of #"\e[1;5P")) 'f1)
    (check-equal? (key-event-key (key-of #"\e[1;5Q")) 'f2)
    (check-equal? (key-event-key (key-of #"\e[1;5S")) 'f4)
    (check-equal? (key-event-key (key-of #"\e[15;2~")) 'f5)
    (check-true (mods-shift? (key-event-mods (key-of #"\e[15;2~"))))
    (check-equal? (key-event-key (key-of #"\e[57358u")) 'caps-lock)
    (check-equal? (key-event-key (key-of #"\e[Z")) 'backtab))

  (test-case "legacy 功能键仍可解析"
    (let ([ev (key-of #"\e[1;5A")])
      (check-equal? (key-event-key ev) 'up)
      (check-true (mods-ctrl? (key-event-mods ev))))
    (check-equal? (key-event-key (key-of #"\e[Z")) 'backtab))

  (test-case "不认领：查询回复 / modifyOtherKeys / 未知编号"
    (check-false (parse #"\e[?1u"))
    (check-false (parse #"\e[>1u"))
    (check-false (parse #"\e[<u"))
    (check-false (parse #"\e[27;5;120~"))
    (check-false (parse #"\e[1;5R")) ; CPR 不能被误认成 F3
    (check-false (parse #"\e[999~")))

  (test-case "扩展 mods"
    (define ev (key-of #"\e[97;13u")) ; ctrl+super
    (check-true (kitty-mods? (key-event-mods ev)))
    (check-true (mods-ctrl? (key-event-mods ev)))
    (check-true (kitty-mods-super? (key-event-mods ev)))
    (check-false (kitty-mods-hyper? (key-event-mods ev))))

  (test-case "build-input：release / repeat / super / text"
    (define hits (box '()))
    (define h
      (build-input
       #:key (λ (k m) (set-box! hits (cons (list 'key k) (unbox hits))))
       #:key-release (λ (k m) (set-box! hits (cons (list 'release k) (unbox hits))))
       #:key-repeat (λ (k m) (set-box! hits (cons (list 'repeat k) (unbox hits))))
       #:text (λ (s) (set-box! hits (cons (list 'text s) (unbox hits))))
       #:any (λ (ev) (set-box! hits (cons (list 'any) (unbox hits))))))
    (h (key-of #"\e[1;5:3A"))
    (check-equal? (unbox hits) '((release up)))
    (set-box! hits '())
    (h (key-of #"\e[1;5:2A"))
    (check-equal? (unbox hits) '((repeat up)))
    (set-box! hits '())
    ;; Super+a 不能被当成普通文本 'a'
    (h (key-of #"\e[97;9u"))
    (check-equal? (unbox hits) '((key #\a)))
    (set-box! hits '())
    (h (key-of #"\e[97;1;97:98u"))
    (check-equal? (unbox hits) '((text "ab"))))

  (test-case "统一 key-event 访问器"
    (define ev (key-of #"\e[1;5:3A"))
    (check-true (key-event? ev))
    (check-equal? (key-event-type ev) 'release)
    (check-true (key-event-release? ev))
    (check-false (key-event-text ev))
    ;; 旧 pattern 仍然工作，不需要区分 kitty-key-event
    (check-equal? (match ev [(key-event k m) k]) 'up)
    (define text-ev (key-of #"\e[97;2;65u"))
    (check-equal? (key-event-text text-ev) "A")
    (check-equal? (key-event-shifted-key text-ev) #f)
    ;; base key-event 也能用同一组访问器
    (define base-ev (key-event #\a no-mods))
    (check-equal? (key-event-type base-ev) 'press)
    (check-true (key-event-press? base-ev))
    (check-false (key-event-text base-ev))
    (check-false (mods-super? (key-event-mods base-ev)))
    (define super-ev (key-of #"\e[97;9u"))
    (check-true (mods-super? (key-event-mods super-ev)))))
