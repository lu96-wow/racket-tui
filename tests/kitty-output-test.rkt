#lang racket

;; kitty 输出侧测试：键盘控制序列、graphics APC 分块、能力门控、
;; 图片缓存、placement、Unicode placeholder。

(require rackunit
         racket/port
         (file "../base/terminal/session.rkt")
         (file "../base/terminal/features.rkt")
         (file "../base-kitty/keys.rkt")
         (file "../base-kitty/graphics.rkt")
         (file "../base-kitty/output.rkt"))

(define (starts? bs prefix)
  (and (>= (bytes-length bs) (bytes-length prefix))
       (bytes=? (subbytes bs 0 (bytes-length prefix)) prefix)))

(define (ends? bs suffix)
  (define n (bytes-length suffix))
  (and (>= (bytes-length bs) n)
       (bytes=? (subbytes bs (- (bytes-length bs) n) (bytes-length bs)) suffix)))

(define (contains? bs needle)
  (regexp-match? (regexp (regexp-quote needle))
                 (bytes->string/latin-1 bs)))

(define (truecolor-features)
  (features 'truecolor #t #t #t #t #t))

(define (run/out thunk)
  (with-output-to-bytes thunk))

(module+ test

  (test-case "keyboard flags"
    (check-equal? (format-kitty-keyboard-enable 1) #"\e[>1u")
    (check-equal? (format-kitty-keyboard-enable 3) #"\e[>3u")
    (check-equal? format-kitty-keyboard-disable #"\e[<u")
    (check-equal? format-kitty-keyboard-query #"\e[?u")
    (check-exn exn:fail? (λ () (format-kitty-keyboard-enable -1)))
    (check-exn exn:fail? (λ () (format-kitty-keyboard-enable 32))))

  (test-case "delete / query commands"
    (define q (car (format-kitty-graphics-query)))
    (check-true (bytes=? q #"\e_Gi=31,s=1,v=1,a=q,t=d,f=24;AAAA\e\\"))
    (check-equal? (car (format-kitty-graphics-delete-all)) #"\e_Ga=d,d=A\e\\")
    (check-equal? (car (format-kitty-graphics-delete 7)) #"\e_Ga=d,d=I,i=7\e\\")
    (check-equal? (car (format-kitty-delete-placement 7 #:placement-id 3))
                  #"\e_Ga=d,d=i,i=7,p=3\e\\"))

  (test-case "graphics chunking"
    (define payload (make-bytes 5000 65))
    (define chunks (format-kitty-graphics-command "a=T,f=24,s=1,v=1,i=1" payload))
    (check-equal? (length chunks) 2)
    (check-true (starts? (car chunks) #"\e_Ga=T,f=24,s=1,v=1,i=1,m=1;"))
    (check-true (ends? (car chunks) #"\e\\"))
    (check-true (starts? (cadr chunks) #"\e_Gm=0;"))
    (check-true (ends? (cadr chunks) #"\e\\")))

  (test-case "kitty-image formatting"
    (define img (kitty-image 1 2 1 'rgb (make-bytes 6 0)))
    (define chunks (format-kitty-image img))
    (check-equal? (length chunks) 1)
    (check-true (starts?
                 (car chunks)
                 #"\e_Ga=T,f=24,s=2,v=1,i=1,C=1,q=2,m=0;"))
    (check-true (ends? (car chunks) #";AAAAAAAA\e\\")))

  (test-case "kitty 原生载荷：indexed / 压缩 / 介质 / S O"
    ;; 新增的 f=8 / f=16：每像素 1 / 2 字节，必须 s*v*bpp
    (check-true (starts? (car (format-kitty-transmit
                               (kitty-image 1 3 2 'indexed (make-bytes 6 0))))
                         #"\e_Ga=t,f=8,s=3,v=2,i=1,q=2,m=0;"))
    (check-true (starts? (car (format-kitty-transmit
                               (kitty-image 1 3 2 'indexed-alpha (make-bytes 12 0))))
                         #"\e_Ga=t,f=16,s=3,v=2,i=1,q=2,m=0;"))
    (check-exn exn:fail?
               (λ () (format-kitty-transmit
                      (kitty-image 1 3 2 'indexed (make-bytes 5 0)))))

    ;; 文件介质：payload 是路径的 base64，没有 s/v
    (define png-file (kitty-image 2 #f #f 'png
                                 (make-kitty-payload "/tmp/a.png" #:medium 'file)))
    (define chunks (format-kitty-transmit png-file))
    (check-equal? (length chunks) 1)
    (check-true (contains? (car chunks) "f=100"))
    (check-true (contains? (car chunks) "t=f"))
    (check-false (contains? (car chunks) "s="))
    (check-true (ends? (car chunks) #";L3RtcC9hLnBuZw==\e\\"))

    ;; 临时文件 / 共享内存 + S / O
    (check-true (contains?
                 (car (format-kitty-transmit
                       (kitty-image 3 1 1 'rgb
                                    (make-kitty-payload "/tmp/tty-graphics-protocol-x"
                                                        #:medium 'temp-file))))
                 "t=t"))
    (check-true (contains?
                 (car (format-kitty-transmit
                       (kitty-image 4 1 1 'rgba
                                    (make-kitty-payload "/my-shm" #:medium 'shm
                                                        #:size 4 #:offset 1))))
                 "t=s,S=4,O=1"))

    ;; 压缩（调用方自己压，本模块只加 o=z）
    (check-true (contains?
                 (car (format-kitty-transmit
                       (kitty-image 5 1 1 'rgb
                                    (make-kitty-payload (make-bytes 3 0)
                                                        #:compression 'zlib))))
                 "o=z"))
    ;; PNG + 压缩 + 直接传输必须给 S
    (check-exn exn:fail?
               (λ () (format-kitty-transmit
                      (kitty-image 6 #f #f 'png
                                   (make-kitty-payload (make-bytes 3 0)
                                                       #:compression 'zlib)))))
    (check-true (contains?
                 (car (format-kitty-transmit
                       (kitty-image 6 #f #f 'png
                                    (make-kitty-payload (make-bytes 3 0)
                                                        #:compression 'zlib
                                                        #:size 3))))
                 "o=z,S=3"))

    ;; 不合法组合
    (check-exn exn:fail? (λ () (format-kitty-transmit
                               (kitty-image 7 #f #f 'png
                                            (make-kitty-payload (make-bytes 1 0)
                                                                #:medium 'file)))))
    (check-exn exn:fail? (λ () (format-kitty-transmit
                               (kitty-image 7 1 1 'rgb
                                            (make-kitty-payload (make-bytes 3 0)
                                                                #:offset 1)))))
    (check-exn exn:fail? (λ () (format-kitty-transmit
                               (kitty-image 7 1 1 'rgb
                                            (make-kitty-payload (make-bytes 3 0)
                                                                #:compression 'gzip)))))
    (check-exn exn:fail? (λ () (format-kitty-transmit
                               (kitty-image 7 1 1 'unknown (make-bytes 3 0))))))

  (test-case "transmit / place / virtual placement"
    (define img (kitty-image 7 2 1 'rgb (make-bytes 6 0)))
    (check-true (starts? (car (format-kitty-transmit img))
                         #"\e_Ga=t,f=24,s=2,v=1,i=7,q=2,m=0;"))
    (check-equal? (car (format-kitty-place 7 3))
                  #"\e_Ga=p,i=7,p=3,C=1,q=2\e\\")
    (check-equal? (car (format-kitty-place 7 3 #:columns 2 #:rows 1))
                  #"\e_Ga=p,i=7,p=3,c=2,r=1,C=1,q=2\e\\")
    (check-equal? (car (format-kitty-virtual-placement 7 3 2 2))
                  #"\e_Ga=p,U=1,i=7,p=3,c=2,r=2,C=1,q=2\e\\"))

  (test-case "graphics 能力门控"
    (define img (kitty-image 1 2 1 'rgb (make-bytes 6 0)))
    (parameterize ([current-kitty-graphics? #f]
                   [current-kitty-image-cache (make-kitty-image-cache)])
      (define out
        (run/out (λ ()
                   (check-false (put-kitty-image img))
                   (check-false (put-kitty-graphics-command "a=d,d=A" #"")))))
      (check-equal? out #""))
    (parameterize ([current-kitty-graphics? #f]
                   [current-kitty-image-cache (make-kitty-image-cache)])
      (define out
        (run/out (λ () (check-true (put-kitty-image img #:force? #t)))))
      (check-true (starts? out #"\e_G"))))

  (test-case "图片缓存：相同数据只传一次"
    (define img (kitty-image 9 2 1 'rgb (make-bytes 6 0)))
    (parameterize ([current-kitty-graphics? #t]
                   [current-kitty-image-cache (make-kitty-image-cache)])
      (define out1 (run/out (λ () (check-true (put-kitty-image img)))))
      (check-true (contains? out1 "a=t"))
      (check-true (contains? out1 "a=p"))
      (define out2 (run/out (λ () (check-true (put-kitty-image img)))))
      (check-false (contains? out2 "a=t"))
      (check-true (contains? out2 "a=p"))
      (check-equal? (length (kitty-cache-placements)) 2)
      ;; 同 id 不同数据 -> 重传，并清掉旧 placement
      (define img2 (kitty-image 9 2 1 'rgb (make-bytes 6 1)))
      (run/out (λ () (put-kitty-image img2)))
      (check-equal? (length (kitty-cache-placements)) 1)))

  (test-case "placement 删除会更新缓存"
    (define img (kitty-image 10 2 1 'rgb (make-bytes 6 0)))
    (parameterize ([current-kitty-graphics? #t]
                   [current-kitty-image-cache (make-kitty-image-cache)])
      (define p-box (box #f))
      (run/out (λ () (set-box! p-box (kitty-place-image img))))
      (define p (unbox p-box))
      (check-true (kitty-placement? p))
      (check-not-false (kitty-cache-placement 10 (kitty-placement-placement-id p)))
      (run/out (λ ()
                 (check-true (kitty-placement-delete 10 (kitty-placement-placement-id p)))))
      (check-false (kitty-cache-placement 10 (kitty-placement-placement-id p)))
      (run/out (λ () (check-true (kitty-image-delete 10))))
      (check-false (kitty-cache-image 10))))

  (test-case "Unicode placeholder 格式"
    (define ph kitty-placeholder-char)
    (define d0 (string (kitty-placeholder-diacritic 0)))
    (define d1 (string (kitty-placeholder-diacritic 1)))
    (define got (format-kitty-unicode-placeholder
                 42 7 2 2 #:row 5 #:col 10 #:color-mode 'truecolor))
    (define want
      (string->bytes/utf-8
       (string-append
        "\e[38;2;0;0;42;58;2;0;0;7m"
        "\e[5;10H" ph d0 d0 ph d0 d1
        "\e[6;10H" ph d1 d0 ph d1 d1
        "\e[0m")))
    (check-equal? got want)
    ;; 256 色模式限制 id <= 255
    (check-true (bytes? (format-kitty-unicode-placeholder
                         42 7 2 2 #:color-mode '256)))
    (check-exn exn:fail?
               (λ () (format-kitty-unicode-placeholder
                      300 7 2 2 #:color-mode '256))))

  (test-case "Unicode placeholder 输出与缓存"
    (define img (kitty-image 42 2 1 'rgb (make-bytes 6 0)))
    (parameterize ([current-kitty-graphics? #t]
                   [current-kitty-unicode-placeholders? #t]
                   [current-features (truecolor-features)]
                   [current-kitty-image-cache (make-kitty-image-cache)])
      (define out
        (run/out (λ () (check-true (put-kitty-unicode-placeholder-at 5 10 img 2 2)))))
      (check-true (contains? out "a=t"))
      (check-true (contains? out "U=1"))
      (check-true (contains? out "38;2;0;0;42"))
      (check-true (contains? out "58;2;0;0;1"))
      (check-equal? (length (kitty-cache-placements)) 1)
      ;; 再画一次复用 virtual placement，不再发 a=t / U=1
      (define out2
        (run/out (λ () (check-true (put-kitty-unicode-placeholder-at 5 10 img 2 2)))))
      (check-false (contains? out2 "a=t"))
      (check-false (contains? out2 "U=1"))
      (check-true (contains? out2 "38;2;0;0;42"))))

  (test-case "Unicode capability / force"
    (define img (kitty-image 42 2 1 'rgb (make-bytes 6 0)))
    (parameterize ([current-kitty-graphics? #t]
                   [current-kitty-unicode-placeholders? #f]
                   [current-features (truecolor-features)]
                   [current-kitty-image-cache (make-kitty-image-cache)])
      (define r (box #f))
      (define out
        (run/out (λ () (set-box! r (put-kitty-unicode-placeholder-at 1 1 img 1 1)))))
      (check-false (unbox r))
      (check-equal? out #"")
      (define r2 (box #f))
      (define out2
        (run/out (λ () (set-box! r2 (put-kitty-unicode-placeholder-at
                                     1 1 img 1 1 #:force? #t)))))
      (check-true (unbox r2))
      (check-true (starts? out2 #"\e_G"))))

  (test-case "feature query / reply 解析"
    (check-equal? format-kitty-feature-query
                  #"\e_Ga=q,i=31,e=T,U=1\e\\")
    (check-true (kitty-unicode-feature-reply?
                 #"\e_Gi=31,e=T,C=1,U=1;OK\e\\"))
    (check-false (kitty-unicode-feature-reply?
                  #"\e_Gi=31,e=T,C=1;OK\e\\"))))
