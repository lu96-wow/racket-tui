#lang racket

;; ════════════════════════════════════════════════════════════════
;; kitty-key-parse.rkt —— kitty 键盘协议的纯 CSI 解析器
;;
;; 只做一件事：拿一整段已经成帧的 CSI 字节，判断是不是 kitty 键盘事件；
;; 是就返回 kitty-key 中间结构，不是就返回 #f。
;;
;; 不读端口、不改参数、不构造 base 事件。读取循环、ESC 超时、鼠标/粘贴/
;; resize 全部复用 base/io/input.rkt。
;;
;; 参考：kitty keyboard protocol
;;   CSI unicode-key-code:alternate-key-codes ; modifiers:event-type ; text u
;;   CSI number ; modifiers:event-type ~
;;   CSI 1 ; modifiers:event-type [ABCDEFHPQS]
;; ════════════════════════════════════════════════════════════════

(require "../base/ansi/ansi-var.rkt"
         "../base/ansi/input-var.rkt")

(provide (struct-out kitty-key)
         parse-kitty-csi
         kitty-modifier-mask
         kitty-event-type
         kitty-key-code->key
         kitty-csi-final?)

;; key        : char? | symbol? | #f（#f 表示纯 text 事件）
;; mods       : (list ctrl? alt? shift? super? hyper? meta? caps-lock? num-lock?)
;; event-type : 'press | 'repeat | 'release
;; text       : string | #f
;; shifted    : char? | #f
;; base       : char? | #f
;; raw        : bytes
(struct kitty-key (key mods event-type text shifted base raw)
  #:transparent)

;; ── 字节工具 ─────────────────────────────────────────────

(define (split-bytes bs sep)
  (let loop ([i 0] [start 0] [acc '()])
    (cond
      [(= i (bytes-length bs))
       (reverse (cons (subbytes bs start i) acc))]
      [(= (bytes-ref bs i) sep)
       (loop (add1 i) (add1 i) (cons (subbytes bs start i) acc))]
      [else (loop (add1 i) start acc)])))

(define (field fields i)
  (and (< i (length fields)) (list-ref fields i)))

(define (subfield subs i)
  (and (< i (length subs)) (list-ref subs i)))

(define (parse-uint bs)
  (and bs
       (positive? (bytes-length bs))
       (let loop ([i 0] [acc 0])
         (if (= i (bytes-length bs))
             acc
             (let ([b (bytes-ref bs i)])
               (and (<= ASCII-DIGIT-START b ASCII-DIGIT-END)
                    (loop (add1 i)
                          (+ (* acc 10) (- b ASCII-DIGIT-START)))))))))

(define (valid-scalar? n)
  (and (exact-nonnegative-integer? n)
       (<= n #x10FFFF)
       (not (<= #xD800 n #xDFFF))))

(define (code->char n)
  (and (valid-scalar? n) (integer->char n)))

;; 参数分隔符：';'，子参数分隔符：':'。
(define (fields-of body) (split-bytes body CSI-PARAM-SEP))
(define (subfields-of f) (split-bytes f 58)) ; ':'

;; ── modifiers / event type ───────────────────────────────

;; kitty: encoded = 1 + bitmask
;; bit: shift=1 alt=2 ctrl=4 super=8 hyper=16 meta=32 caps=64 num=128
(define (kitty-modifier-mask encoded)
  (define m (max 0 (sub1 (or encoded 1))))
  (list (bitwise-bit-set? m 2)   ; ctrl
        (bitwise-bit-set? m 1)   ; alt
        (bitwise-bit-set? m 0)   ; shift
        (bitwise-bit-set? m 3)   ; super
        (bitwise-bit-set? m 4)   ; hyper
        (bitwise-bit-set? m 5)   ; meta
        (bitwise-bit-set? m 6)   ; caps lock
        (bitwise-bit-set? m 7))) ; num lock

(define (kitty-event-type n)
  (case (or n 1)
    [(1) 'press]
    [(2) 'repeat]
    [(3) 'release]
    [else 'press]))

;; 从 "mods[:event]" 字段解析出 (values modifiers event-type)
(define (parse-mod-field f)
  (define subs (subfields-of (or f #"")))
  (values (kitty-modifier-mask (parse-uint (subfield subs 0)))
          (kitty-event-type (parse-uint (subfield subs 1)))))

;; ── functional key 映射 ──────────────────────────────────

;; kitty 的 Private Use Area 功能键。未列出的 PUA 码会退化为
;; 'kitty-<n> 符号，仍然可通过 #:key/#:any 看到。
(define pua-key-map
  (hash
   57358 'caps-lock
   57359 'scroll-lock
   57360 'num-lock
   57361 'print-screen
   57362 'pause
   57363 'menu
   57376 'f13 57377 'f14 57378 'f15 57379 'f16
   57380 'f17 57381 'f18 57382 'f19 57383 'f20
   57384 'f21 57385 'f22 57386 'f23 57387 'f24
   57399 'kp-0 57400 'kp-1 57401 'kp-2 57402 'kp-3
   57403 'kp-4 57404 'kp-5 57405 'kp-6 57407 'kp-7
   57408 'kp-8 57409 'kp-9 57410 'kp-decimal
   57411 'kp-divide 57412 'kp-multiply 57413 'kp-subtract
   57414 'kp-add 57415 'kp-enter 57416 'kp-equal
   57417 'kp-separator 57418 'kp-left 57419 'kp-right
   57420 'kp-up 57421 'kp-down 57422 'kp-page-up
   57423 'kp-page-down 57424 'kp-home 57425 'kp-end
   57426 'kp-insert 57427 'kp-delete))

(define tilde-key-map
  (hash
   1 'home 2 'insert 3 'del 4 'end 5 'pageup 6 'pagedown
   7 'home 8 'end
   11 'f1 12 'f2 13 'f3 14 'f4 15 'f5
   17 'f6 18 'f7 19 'f8 20 'f9 21 'f10
   23 'f11 24 'f12 29 'menu))

(define letter-key-map
  (hash
   (char->integer #\A) 'up
   (char->integer #\B) 'down
   (char->integer #\C) 'right
   (char->integer #\D) 'left
   (char->integer #\E) 'kp-begin
   (char->integer #\F) 'end
   (char->integer #\H) 'home
   (char->integer #\P) 'f1
   (char->integer #\Q) 'f2
   (char->integer #\S) 'f4))

(define (kitty-key-code->key code)
  (cond
    [(= code 27) 'escape]
    [(= code 13) 'enter]
    [(= code 9) 'tab]
    [(= code 127) 'backspace]
    [(= code 32) #\space]
    [(= code 0) #f]
    [(hash-ref pua-key-map code #f)]
    [(<= 57344 code 63743)
     (string->symbol (format "kitty-~a" code))]
    [else (code->char code)]))

;; ── 三种 CSI 形式 ────────────────────────────────────────

(define (parse-char-field f i)
  (code->char (parse-uint (subfield (subfields-of (or f #"")) i))))

(define (parse-u body raw)
  (define fs (fields-of body))
  (define key-subs (subfields-of (or (field fs 0) #"")))
  (define code (parse-uint (subfield key-subs 0)))
  (and code
       (let-values ([(mods event-type) (parse-mod-field (field fs 1))])
         (define shifted (parse-char-field (field fs 0) 1))
         (define base    (parse-char-field (field fs 0) 2))
         (define text
           (let* ([tf (field fs 2)]
                  [codes (and tf
                              (for/list ([s (in-list (subfields-of tf))])
                                (parse-uint s)))]
                  [chars (and codes
                              (andmap valid-scalar? codes)
                              (map integer->char codes))])
             (and chars (list->string chars))))
         (kitty-key (kitty-key-code->key code) mods event-type text
                    shifted base raw))))

(define (parse-tilde body raw)
  (define fs (fields-of body))
  (define code (parse-uint (field fs 0)))
  (define key (and code (hash-ref tilde-key-map code #f)))
  (and key
       (let-values ([(mods event-type) (parse-mod-field (field fs 1))])
         (kitty-key key mods event-type #f #f #f raw))))

(define (parse-letter body final raw)
  ;; CSI 1;mods A 或 CSI A（无参数）。
  ;; 注意不映射 R：CSI row;col R 是 CPR，F3 使用 CSI 13~。
  (define fs (fields-of body))
  (define key (hash-ref letter-key-map final #f))
  (and key
       (let-values ([(mods event-type)
                     (parse-mod-field (and (>= (length fs) 2) (field fs 1)))])
         (kitty-key key mods event-type #f #f #f raw))))

;; final: u / ~ / A B C D E F H P Q S Z（R 留给 CPR）
(define (kitty-csi-final? b)
  (or (= b (char->integer #\u))
      (= b TILDE)
      (memv b (map char->integer
                   '(#\A #\B #\C #\D #\E #\F #\H #\P #\Q #\S #\Z)))))

;; ── 入口 ─────────────────────────────────────────────────

(define (parse-kitty-csi seq)
  (and (bytes? seq)
       (>= (bytes-length seq) 3)
       (= (bytes-ref seq 0) ESC)
       (= (bytes-ref seq 1) CSI-OPEN)
       (let* ([n (bytes-length seq)]
              [final (bytes-ref seq (sub1 n))]
              [body (subbytes seq 2 (sub1 n))])
         (and (kitty-csi-final? final)
              ;; ? > < = 是查询/输出私有标记，不是按键。
              (or (zero? (bytes-length body))
                  (not (memv (bytes-ref body 0) (list 63 60 61 62))))
              (case final
                [(117) (parse-u body seq)]                  ; u
                [(126) (parse-tilde body seq)]              ; ~
                [(90)  ;; CSI Z = legacy Shift+Tab
                 (kitty-key 'backtab (kitty-modifier-mask 1) 'press #f #f #f seq)]
                [else (parse-letter body final seq)])))))
