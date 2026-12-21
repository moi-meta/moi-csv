(import (chezscheme) (moi test) (prefix (moi-csv) csv/))
(define (read-from s) (csv/reader (open-string-input-port s)))
(test "CRLF, empty cells, doubled quotes, embedded line breaks and terminal EOF"
  (define next (read-from "\xFEFF;a,,\"b\"\"c\r\nd\"\r\n\rx,\nlast,"))
  (expect (next) => '("a" "" "b\"c\r\nd"))
  (expect (next) => '(""))
  (expect (next) => '("x" ""))
  (expect (next) => '("last" ""))
  (expect (eof-object? (next)))
  (expect (eof-object? ((read-from "")))))
(test "Round trip UTF-8 bytes with a custom delimiter and data BOM"
  (define row '("\xFEFF;id" "روز" "🥁" "A;B" "\"" "" "a\rb"))
  (let-values ([(p data) (open-bytevector-output-port)])
    (csv/write-row! p row #\;)
    (expect ((csv/reader (open-bytevector-input-port (data)) #\;)) => row)))
(test "Position is the record and field even when a quoted field spans lines"
  (for-each
    (lambda (broken)
      (let ([r (read-from (string-append "a,b\n\"long\nline\"," broken))])
        (r)
        (expect-raises (lambda (c) (and (csv/csv-error? c) (= 2 (csv/row-number c) (csv/column-number c)))) (r))
        (expect (eof-object? (r)))))
    '("bad\"" "\"bad\" x" "\"never ends")))
(test "UTF-8 rejects overlong sequences, surrogates, truncation and out-of-range scalars"
  (for-each (lambda (b)
    (expect-raises csv/csv-error? ((csv/reader (open-bytevector-input-port b)))))
    '(#vu8(192 128) #vu8(237 160 128) #vu8(226) #vu8(244 144 128 128) #vu8(128))))
(test "Bound both cell count and the entire record. Poll within large fields"
  (define calls 0)
  (for-each (lambda (s)
    (expect-raises csv/csv-error?
      ((csv/reader (open-string-input-port s) #\, (lambda () #f) 3 2 6)))) '("abcd" ",," "abc,def"))
  (expect-raises (lambda (c) (and (csv/csv-error? c) (csv/cancelled? c)))
    ((csv/reader (open-string-input-port (make-string 3000 #\a)) #\,
       (lambda () (set! calls (+ calls 1)) (> calls 1)))))
  (expect (= calls 2)))
(test "Spreadsheet mode is explicit and protects each quoted cell"
  (define p (open-output-string))
  (csv/write-safe-row! p '(" =1" "+2" "＠SUM" "ok\",\"=BAD" "\ttext" "-3" "\x200E;@a"))
  (expect ((read-from (get-output-string p))) => '("' =1" "'+2" "'＠SUM" "ok\",\"=BAD" "'\ttext" "'-3" "'\x200E;@a"))
  (csv/write-row! p '("-42" "=1"))
  (expect (get-output-string p) => "-42,=1\r\n")
  (expect-raises error? (csv/write-row! p '("a" 2))))
