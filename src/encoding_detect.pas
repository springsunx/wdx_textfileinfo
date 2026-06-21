{
  Text file encoding and line ending detection.

  Detects encoding from BOM or byte patterns:
    UTF-32 BE/LE, UTF-16 BE/LE (with BOM),
    UTF-8 (with BOM, or valid multi-byte sequences),
    ANSI (fallback).

  Detects line endings by scanning the first 64 KB:
    CRLF (Win), LF (Unix), CR (Mac), Mixed, or empty (no line endings).
}

unit encoding_detect;

interface

type
  TLineEnding = (
    leNone,    { no line-ending bytes found }
    leCRLF,    { Windows: \r\n }
    leLF,      { Unix / macOS: \n }
    leCR,      { old Mac: \r }
    leMixed    { more than one style present }
  );

{
  Detect the text encoding of a file by reading up to BufferSize bytes.
  Returns a human-readable encoding name (e.g. 'UTF-8 BOM', 'UTF-16 LE',
  'ASCII', 'ANSI').
}
function DetectEncoding(const filePath: String; bufferSize: Integer = 65536): String;

{
  Detect the dominant line-ending style in the first BufferSize bytes.
}
function DetectLineEnding(const filePath: String; bufferSize: Integer = 65536): TLineEnding;

{
  Convenience: detect both at once, reading the file only once.
  isText is True when the file appears to be a text file (not binary).
}
procedure DetectFileInfo(const filePath: String;
  out encName: String; out le: TLineEnding;
  out isText: Boolean; bufferSize: Integer = 65536);

{
  Human-readable name for a TLineEnding value.
}
function LineEndingName(le: TLineEnding): String;

{
  Count the total number of lines in a text file by reading the entire file.
  Returns 0 for empty files, otherwise lineBreaks + 1 (includes the trailing
  empty line when the file ends with a newline).
  Handles UTF-8, UTF-16 LE/BE, UTF-32 LE/BE (with BOM), and byte-oriented
  encodings (ASCII, ANSI, UTF-8 without BOM).
}
function DetectLineCount(const filePath: String): Integer;

implementation

uses
  SysUtils, Classes;

{ ---- helpers ---- }

function IsUtf8Bom(buf: PByte; len: Integer): Boolean;
begin
  Result := (len >= 3) and
            (buf[0] = $EF) and (buf[1] = $BB) and (buf[2] = $BF);
end;

function IsUtf16LEBom(buf: PByte; len: Integer): Boolean;
begin
  Result := (len >= 2) and (buf[0] = $FF) and (buf[1] = $FE);
end;

function IsUtf16BEBom(buf: PByte; len: Integer): Boolean;
begin
  Result := (len >= 2) and (buf[0] = $FE) and (buf[1] = $FF);
end;

function IsUtf32LEBom(buf: PByte; len: Integer): Boolean;
begin
  Result := (len >= 4) and
            (buf[0] = $FF) and (buf[1] = $FE) and
            (buf[2] = $00) and (buf[3] = $00);
end;

function IsUtf32BEBom(buf: PByte; len: Integer): Boolean;
begin
  Result := (len >= 4) and
            (buf[0] = $00) and (buf[1] = $00) and
            (buf[2] = $FE) and (buf[3] = $FF);
end;

{ Check whether the byte sequence [pos..len-1] is valid UTF-8.
  On return, pos is advanced past the codepoint. }
function IsValidUtf8Sequence(buf: PByte; len: Integer; var pos: Integer): Boolean;
var
  b, n: Integer;
  i: Integer;
begin
  b := buf[pos];
  if b <= $7F then
  begin
    Inc(pos);
    Exit(True);
  end;

  if (b and $E0) = $C0 then      n := 1
  else if (b and $F0) = $E0 then n := 2
  else if (b and $F8) = $F0 then n := 3
  else
    Exit(False);                 { invalid leading byte }

  Inc(pos);
  for i := 1 to n do
  begin
    if pos >= len then
      Exit(False);               { truncated }
    if (buf[pos] and $C0) <> $80 then
      Exit(False);               { not a continuation byte }
    Inc(pos);
  end;
  Result := True;
end;

{
  Test whether buf[0..len-1] looks like valid UTF-8 (without BOM).
  Requires at least some non-ASCII bytes that form valid multi-byte sequences.
}
function LooksLikeUtf8(buf: PByte; len: Integer): Boolean;
var
  pos: Integer;
  sawMultiByte: Boolean;
begin
  pos := 0;
  sawMultiByte := False;
  while pos < len do
  begin
    if buf[pos] <= $7F then
    begin
      Inc(pos);
      Continue;
    end;
    sawMultiByte := True;
    if not IsValidUtf8Sequence(buf, len, pos) then
      Exit(False);
  end;
  Result := sawMultiByte;        { must have at least one multi-byte char }
end;

{
  Test whether the buffer looks like it could be plain ASCII (all bytes < $80).
}
function IsAscii(buf: PByte; len: Integer): Boolean;
var
  i: Integer;
begin
  for i := 0 to len - 1 do
    if buf[i] >= $80 then
      Exit(False);
  Result := True;
end;

{ ---- binary detection ---- }

{ Scan buf[0..len-1] for null bytes ($00).
  Returns True if any null byte is found (strongly suggests binary). }
function HasNullBytes(buf: PByte; len: Integer): Boolean;
var
  i: Integer;
begin
  for i := 0 to len - 1 do
    if buf[i] = $00 then
      Exit(True);
  Result := False;
end;

{ ---- public ---- }

function DetectEncoding(const filePath: String; bufferSize: Integer): String;
var
  le: TLineEnding;
  isText: Boolean;
begin
  DetectFileInfo(filePath, Result, le, isText, bufferSize);
end;

function DetectLineEnding(const filePath: String; bufferSize: Integer): TLineEnding;
var
  encName: String;
  isText: Boolean;
begin
  DetectFileInfo(filePath, encName, Result, isText, bufferSize);
end;

procedure DetectFileInfo(const filePath: String;
  out encName: String; out le: TLineEnding;
  out isText: Boolean; bufferSize: Integer);
var
  f: TFileStream;
  buf: TBytes;
  bytesRead, len: Integer;

  { line-ending counters }
  cntCRLF, cntLF, cntCR: Integer;

  { BOM size to skip when scanning for line endings }
  bomSkip: Integer;

  procedure CountLineEndings(startIdx: Integer);
  var
    i: Integer;
  begin
    i := startIdx;
    while i < len do
    begin
      if buf[i] = $0A then        { LF }
      begin
        Inc(cntLF);
        Inc(i);
      end
      else if buf[i] = $0D then   { CR }
      begin
        Inc(i);
        if (i < len) and (buf[i] = $0A) then  { CRLF }
        begin
          Inc(cntCRLF);
          Inc(i);
        end
        else
          Inc(cntCR);              { bare CR }
      end
      else
        Inc(i);
    end;
  end;

  function DetermineLineEnding: TLineEnding;
  var
    styles: Integer;
  begin
    styles := 0;
    if cntCRLF > 0 then Inc(styles);
    if cntLF   > 0 then Inc(styles);
    if cntCR    > 0 then Inc(styles);

    if styles = 0 then
      Result := leNone
    else if styles > 1 then
      Result := leMixed
    else if cntCRLF > 0 then
      Result := leCRLF
    else if cntLF > 0 then
      Result := leLF
    else
      Result := leCR;
  end;

begin
  encName := '';
  le := leNone;
  isText := True;
  bomSkip := 0;
  cntCRLF := 0;
  cntLF := 0;
  cntCR := 0;

  if not FileExists(filePath) then
  begin
    encName := '';
    isText := False;
    Exit;
  end;

  try
    f := TFileStream.Create(filePath, fmOpenRead or fmShareDenyNone);
    try
      if bufferSize < 4 then
        bufferSize := 4;
      SetLength(buf, bufferSize);
      bytesRead := f.Read(buf[0], bufferSize);
      len := bytesRead;
    finally
      f.Free;
    end;
  except
    encName := '';
    Exit;
  end;

  if len = 0 then
  begin
    encName := 'Empty';
    le := leNone;
    Exit;
  end;

  { ---- encoding detection (BOM first, then heuristics) ---- }

  if IsUtf32BEBom(@buf[0], len) then
  begin
    encName := 'UTF-32 BE';
    bomSkip := 4;
  end
  else if IsUtf32LEBom(@buf[0], len) then
  begin
    encName := 'UTF-32 LE';
    bomSkip := 4;
  end
  else if IsUtf16BEBom(@buf[0], len) then
  begin
    encName := 'UTF-16 BE';
    bomSkip := 2;
  end
  else if IsUtf16LEBom(@buf[0], len) then
  begin
    { UTF-16 LE BOM — but also prefix of UTF-32 LE, already checked above }
    encName := 'UTF-16 LE';
    bomSkip := 2;
  end
  else if IsUtf8Bom(@buf[0], len) then
  begin
    encName := 'UTF-8 BOM';
    bomSkip := 3;
  end;

  { No BOM — use heuristics }
  if encName = '' then
  begin
    { Without a BOM, null bytes strongly indicate a binary file }
    if HasNullBytes(@buf[0], len) then
    begin
      encName := 'Binary';
      isText := False;
      Exit;
    end;

    if IsAscii(@buf[0], len) then
      encName := 'UTF-8'           { pure ASCII is valid UTF-8 }
    else if LooksLikeUtf8(@buf[0], len) then
      encName := 'UTF-8'
    else
      encName := 'ANSI';
  end;

  { ---- line-ending detection ---- }
  CountLineEndings(bomSkip);
  le := DetermineLineEnding;
end;

function LineEndingName(le: TLineEnding): String;
begin
  case le of
    leNone:   Result := '';
    leCRLF:   Result := 'CRLF (Win)';
    leLF:     Result := 'LF (Unix)';
    leCR:     Result := 'CR (Mac)';
    leMixed:  Result := 'Mixed';
  else
    Result := '';
  end;
end;

function DetectLineCount(const filePath: String): Integer;
type
  TEncKind = (ekByte, ekUtf16LE, ekUtf16BE, ekUtf32LE, ekUtf32BE);
var
  f: TFileStream;
  buf: TBytes;
  bytesRead, len, i, bomSkip, cs: Integer;
  lineBreaks: Integer;
  ek: TEncKind;

  function CheckLF(pos: Integer): Boolean;
  begin
    case ek of
      ekByte:    Result := (pos < len) and (buf[pos] = $0A);
      ekUtf16LE: Result := (pos + 1 < len) and (buf[pos] = $0A) and (buf[pos+1] = $00);
      ekUtf16BE: Result := (pos + 1 < len) and (buf[pos] = $00) and (buf[pos+1] = $0A);
      ekUtf32LE: Result := (pos + 3 < len) and (buf[pos] = $0A) and
                           (buf[pos+1] = $00) and (buf[pos+2] = $00) and (buf[pos+3] = $00);
      ekUtf32BE: Result := (pos + 3 < len) and (buf[pos] = $00) and
                           (buf[pos+1] = $00) and (buf[pos+2] = $00) and (buf[pos+3] = $0A);
    end;
  end;

  function CheckCR(pos: Integer): Boolean;
  begin
    case ek of
      ekByte:    Result := (pos < len) and (buf[pos] = $0D);
      ekUtf16LE: Result := (pos + 1 < len) and (buf[pos] = $0D) and (buf[pos+1] = $00);
      ekUtf16BE: Result := (pos + 1 < len) and (buf[pos] = $00) and (buf[pos+1] = $0D);
      ekUtf32LE: Result := (pos + 3 < len) and (buf[pos] = $0D) and
                           (buf[pos+1] = $00) and (buf[pos+2] = $00) and (buf[pos+3] = $00);
      ekUtf32BE: Result := (pos + 3 < len) and (buf[pos] = $00) and
                           (buf[pos+1] = $00) and (buf[pos+2] = $00) and (buf[pos+3] = $0D);
    end;
  end;

begin
  Result := 0;
  if not FileExists(filePath) then
    Exit;

  try
    f := TFileStream.Create(filePath, fmOpenRead or fmShareDenyNone);
    try
      len := f.Size;
      if len = 0 then
        Exit;
      SetLength(buf, len);
      bytesRead := f.Read(buf[0], len);
      len := bytesRead;
    finally
      f.Free;
    end;
  except
    Exit;
  end;

  if len = 0 then
    Exit;

  { Detect BOM to determine encoding kind }
  ek := ekByte;
  bomSkip := 0;

  if IsUtf32BEBom(@buf[0], len) then
  begin
    ek := ekUtf32BE;
    bomSkip := 4;
  end
  else if IsUtf32LEBom(@buf[0], len) then
  begin
    ek := ekUtf32LE;
    bomSkip := 4;
  end
  else if IsUtf16BEBom(@buf[0], len) then
  begin
    ek := ekUtf16BE;
    bomSkip := 2;
  end
  else if IsUtf16LEBom(@buf[0], len) then
  begin
    ek := ekUtf16LE;
    bomSkip := 2;
  end
  else if IsUtf8Bom(@buf[0], len) then
    bomSkip := 3;

  cs := 1;
  if ek in [ekUtf16LE, ekUtf16BE] then
    cs := 2
  else if ek in [ekUtf32LE, ekUtf32BE] then
    cs := 4;

  { Scan for line endings }
  lineBreaks := 0;
  i := bomSkip;

  while i + cs - 1 < len do
  begin
    if CheckCR(i) then
    begin
      Inc(lineBreaks);
      Inc(i, cs);
      if CheckLF(i) then          { CRLF counts as one line break }
        Inc(i, cs);
    end
    else if CheckLF(i) then
    begin
      Inc(lineBreaks);
      Inc(i, cs);
    end
    else
      Inc(i, cs);
  end;

  Result := lineBreaks + 1;
end;

end.
