# moi-csv

Streaming CSV for moi with strict UTF-8, bounded records, cancellation and spreadsheet-aware export.

**0.4.0** for moi 2.0.0-beta.1 · [API reference](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0) · [Registry](https://moi-meta.github.io/moi-registry/?package=moi-csv@0.4.0) · [For moi 1.1](https://github.com/moi-meta/moi-csv/tree/v0.3.0)

Stream delimited records between a measurement log and a spreadsheet. Install with `moi add moi-csv@0.4.0` using [moi 2.0.0-beta.1](https://github.com/moi-meta/moi). MIT licensed.

```scheme
(import moi-csv:csv)

(def next (csv/reader (open-string-input-port "volts,3.3\nvolts,5.0")))
(def output (open-output-string))
(let loop []
  (let [row (next)]
    (unless (eof-object? row)
      (csv/write-safe-row! output row)
      (loop))))
(display (get-output-string output))
```

## Input

Give `reader` a binary UTF-8 port for strict decoding, or a text port to use its existing transcoder. An optional initial BOM is consumed. The caller opens and closes ports. The returned procedure consumes one record and returns a list of strings or EOF. A blank line is one empty string. CR, LF and CRLF end records. Quoted newlines and doubled quotes follow [RFC 4180](https://www.rfc-editor.org/rfc/rfc4180). There is no header or field type inference.

Supply a delimiter character as the second argument and optionally a zero-argument cancellation predicate as the third. It runs before a record and every 1024 characters. The six-argument form adds three positive integer bounds in order. Defaults are 1,048,576 decoded characters per cell, 4096 columns and 4,194,304 input characters per record including quoting, separators and the first terminating newline character. Memory scales with one bounded record. On malformed input, cancellation or a limit, catch `csv/csv-error?` and read `csv/row-number`, `csv/column-number` (both one-based) and `csv/cancelled?`. The reader is exhausted after these errors. Underlying I/O errors propagate separately.

## Output

Both writers take an output port, a nonempty list of strings and an optional delimiter. Binary output uses UTF-8 without a BOM. Text ports use their own newline policy. For round trips use `write-row!`. For untrusted spreadsheet data use `write-safe-row!`. It quotes every cell and prefixes possible formulas with an apostrophe, including leading control characters, common fullwidth operators and negative numbers. This changes data. Spreadsheet import and re-saving behavior varies. Treat untrusted columns as text and review [OWASP's CSV guidance](https://owasp.org/www-community/attacks/CSV_Injection). For large exports check cancellation between rows and use a temporary file before replacing a previous export.

## Build and test

From this checkout beside the moi SDK, run the host suite with threaded Chez 10.4.1.

```sh
scheme --libdirs "src:../moi/scheme" --script tests/check.ss
```

On Windows use `;` between paths. From the SDK run `moi test --suite package-probe --source ../moi-csv` to build a fresh ZIP and run the release fixture on the desktop. Add `--target x86_64 --serial emulator-5584` to run it on a disposable Android emulator. See the [package guide](https://github.com/moi-meta/moi/blob/main/docs/plugins.md).

## Public API

Select a call for its parameters, return value, examples and source. For local help use `moi api list moi-csv`.

### `moi-csv`

`(import moi-csv:csv)`

| Call | Purpose |
| --- | --- |
| [`(csv/cancelled? condition)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/cancelled%3F) | Distinguish a cancellation from malformed input on a CSV condition. |
| [`(csv/column-number condition)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/column-number) | Get the field of a CSV condition, independent of byte length. |
| [`(csv/csv-error? condition)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/csv-error%3F) | Identify CSV parsing, limit or cancellation conditions. |
| [`(csv/reader input)`<br>`(csv/reader input delimiter)`<br>`(csv/reader input delimiter cancelled?)`<br>`(csv/reader input delimiter cancelled? field-limit column-limit record-limit)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/reader) | Read one CSV record per call from a text or strict UTF-8 binary input port. Defaults are comma, 1 Mi characters per field, 4096 columns and 4 Mi characters per record. The caller owns the port. |
| [`(csv/row-number condition)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/row-number) | Get the logical record of a CSV condition. Quoted newlines stay in their record. |
| [`(csv/write-row! output cells)`<br>`(csv/write-row! output cells delimiter)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/write-row!) | Write one nonempty list of strings with CRLF and minimal quoting. A binary port receives UTF-8. Leaves the port open. |
| [`(csv/write-safe-row! output cells)`<br>`(csv/write-safe-row! output cells delimiter)`](https://moi-meta.github.io/moi/v2.0.0-beta.1/#moi-csv@0.4.0/write-safe-row!) | Quote all cells and prefix possible spreadsheet formulas with an apostrophe. This changes negative numbers and other risky text. Use write-row! for lossless exchange. |
