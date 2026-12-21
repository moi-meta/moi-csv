(library (moi-csv)
  (export reader write-row! write-safe-row! csv-error? row-number column-number cancelled?)
  (import (chezscheme))

  (define-condition-type &csv &error make-csv-error csv-error?
    (row row-number) (column column-number) (cancelled cancelled?))
  (define (fail row column reason)
    (raise (condition (make-csv-error row column (eq? reason 'cancelled))
                      (make-who-condition 'csv)
                      (make-message-condition
                        (format "row ~a, column ~a: ~a" row column reason)))))
  (define (separator c)
    (unless (and (char? c) (not (memv c '(#\" #\return #\newline #\nul #\xFEFF))))
      (error 'csv "expected one delimiter other than quote, newline, NUL or BOM" c)))
  ;; Decode just one scalar. A transcoder in replacement mode loses the original
  ;; error location. Reads never require seeking or a complete input buffer.
  (define (decode port bad)
    (define (tail n low high left)
      (let ([v (get-u8 port)])
        (unless (and (integer? v) (<= low v high)) (bad))
        (let ([r (+ (* n 64) (- v 128))])
          (if (= left 1) (integer->char r) (tail r 128 191 (- left 1))))))
    (let ([v (get-u8 port)])
      (cond [(eof-object? v) v]
            [(< v 128) (integer->char v)]
            [(<= 194 v 223) (tail (- v 192) 128 191 1)]
            [(<= 224 v 239)
             (tail (- v 224) (if (= v 224) 160 128) (if (= v 237) 159 191) 2)]
            [(<= 240 v 244)
             (tail (- v 240) (if (= v 240) 144 128) (if (= v 244) 143 191) 3)]
            [else (bad)])))

  (define (make-reader port sep field-limit columns row-limit stop?)
    (define binary? (and (input-port? port) (binary-port? port)))
    (define row 1)
    (define col 1)
    (define skip-lf? #f)
    (define initial? #t)
    (define finished? #f)
    (define (reject reason) (set! finished? #t) (fail row col reason))
    (define (next)
      (if binary? (decode port (lambda () (reject "invalid UTF-8"))) (get-char port)))
    (define (first)
      (let ([c (next)])
        (cond [initial? (set! initial? #f) (if (eqv? c #\xFEFF) (next) c)]
              [skip-lf? (set! skip-lf? #f) (if (eqv? c #\newline) (next) c)]
              [else c])))
    (define (read-row)
      (define out (open-output-string))
      (define cells '())
      (define size 0)
      (define total 0)
      (define (poll) (when (stop?) (reject 'cancelled)))
      (define (push c)
        (when (>= size field-limit) (reject "field character limit exceeded"))
        (set! size (+ size 1))
        (put-char out c))
      (define (finish)
        (set! cells (cons (get-output-string out) cells))
        (set! size 0))
      (set! col 1)
      (poll)
      (let loop ([c (first)] [state 'start])
        (unless (eof-object? c)
          (set! total (+ total 1))
          (when (zero? (fxand total 1023)) (poll))
          (when (> total row-limit) (reject "record character limit exceeded")))
        (cond
          [(and (eof-object? c) (zero? total)) (set! finished? #t) c]
          [(eq? state 'quoted)
           (cond [(eof-object? c) (reject "unterminated quoted field")]
                 [(char=? c #\") (loop (next) 'after)]
                 [else (push c) (loop (next) 'quoted)])]
          [(or (eof-object? c) (memv c '(#\newline #\return)))
           (set! skip-lf? (eqv? c #\return))
           (set! finished? (eof-object? c))
           (finish)
           (set! row (+ row 1))
           (reverse cells)]
          [(char=? c sep)
           (finish)
           (set! col (+ 1 col))
           (when (> col columns) (reject "column limit exceeded"))
           (loop (next) 'start)]
          [(char=? c #\")
           (case state
             [(start) (loop (next) 'quoted)]
             [(after) (push c) (loop (next) 'quoted)]
             [else (reject "unexpected quote in unquoted field")])]
          [(eq? state 'after) (reject "expected delimiter or line break after closing quote")]
          [else (push c) (loop (next) 'plain)])))
    (separator sep)
    (unless (and (input-port? port) (procedure? stop?)
                 (for-all (lambda (n) (and (fixnum? n) (positive? n)))
                          (list field-limit columns row-limit)))
      (error 'csv "expected input port, positive limits and cancellation predicate"))
    (lambda () (if finished? (eof-object) (read-row))))
  (define reader
    (case-lambda
      [(p) (reader p #\,)]
      [(p sep) (reader p sep (lambda () #f))]
      [(p sep stop?) (make-reader p sep 1048576 4096 4194304 stop?)]
      [(p sep stop? field-limit columns row-limit)
       (make-reader p sep field-limit columns row-limit stop?)]))

  ;; Quoting alone does not disarm formulas. Check leading spaces, BOM,
  ;; direction marks and fullwidth operators before emitting any cell data.
  (define (formula? s)
    (let loop ([i 0])
      (and (< i (string-length s))
           (let ([c (string-ref s i)])
             (or (memv c '(#\+ #\- #\= #\@ #\tab #\return #\newline
                           #\xFF0B #\xFF0D #\xFF1D #\xFF20))
                 (and (or (char-whitespace? c) (memq (char-general-category c) '(Cc Cf)))
                      (loop (+ i 1))))))))
  (define (emit p cells sep safe?)
    (define binary? (and (output-port? p) (binary-port? p)))
    (define (send s)
      (if binary? (put-bytevector p (string->utf8 s)) (put-string p s)))
    (define (cell s)
      (define quote?
        (or safe? (let loop ([i 0])
                    (and (< i (string-length s))
                         (or (memv (string-ref s i) (list sep #\" #\newline #\return #\xFEFF))
                             (loop (+ i 1)))))))
      (if (not quote?) (send s)
          (begin
            (send (if (and safe? (formula? s)) "\"'" "\""))
            (let loop ([start 0] [i 0])
              (cond [(= i (string-length s)) (send (substring s start i))]
                    [(char=? (string-ref s i) #\")
                     (send (substring s start i)) (send "\"\"")
                     (loop (+ i 1) (+ i 1))]
                    [else (loop start (+ i 1))]))
            (send "\""))))
    (separator sep)
    (unless (and (output-port? p) (pair? cells) (list? cells) (for-all string? cells))
      (error 'csv "expected output port and a nonempty list of strings"))
    (cell (car cells))
    (for-each (lambda (s) (send (string sep)) (cell s)) (cdr cells))
    (send "\r\n"))
  (define write-row!
    (case-lambda [(p cells) (emit p cells #\, #f)] [(p cells sep) (emit p cells sep #f)]))
  (define write-safe-row!
    (case-lambda [(p cells) (emit p cells #\, #t)] [(p cells sep) (emit p cells sep #t)])))
