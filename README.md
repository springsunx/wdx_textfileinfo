# wdx_convert

Text file encoding and line ending detector — a WDX content plugin for
[Total Commander] and [Double Commander].

Detects the encoding type and line-ending style of text files by reading
the first 64 KB of each file.

[Total Commander]: http://www.ghisler.com/
[Double Commander]: http://doublecmd.sourceforge.net/


## Available fields

* **File Encoding** — detected text encoding:
  `UTF-32 BE`, `UTF-32 LE`, `UTF-16 BE`, `UTF-16 LE`,
  `UTF-8 BOM`, `UTF-8`, `ANSI`, `Binary`
* **Line Ending** — detected line-ending style:
  `CRLF (Win)`, `LF (Unix)`, `CR (Mac)`,
  `Mixed` (more than one style), empty if no line endings found


## Detection logic

**Encoding** — checks BOM first (UTF-32 > UTF-16 > UTF-8), then
falls back to heuristics: if all bytes are < $80 → `ASCII`; if valid
UTF-8 multi-byte sequences exist → `UTF-8`; otherwise → `ANSI`.

**Line endings** — scans the buffer for `\r\n` (CRLF), standalone
`\n` (LF), and standalone `\r` (CR). If exactly one style is found,
returns that style; if multiple are present, returns `Mixed`.


## Building

Get [FPC](https://www.freepascal.org/) version 3.1.1 or newer and run

    fpc src\wdx_textfileinfo.pas @compile.cfg

To build a 64-bit version on Windows, add `-Px86_64`:

    fpc src\wdx_textfileinfo.pas @compile.cfg -Px86_64
