{
  Text file encoding & line-ending WDX plugin for Total Commander.

  Provides three content fields:
    - File Encoding: detects text encoding (UTF-8, UTF-16, ASCII, ANSI, …)
    - Line Ending: detects line-ending style (CRLF, LF, CR, Mixed)
    - Line Count: counts total lines in the text file
}

library wdx_textfileinfo;

{$INCLUDE calling.inc}

uses
  wdxplugin,
  encoding_detect,
  sysutils
  {$IFDEF WINDOWS}
  , windows
  {$ENDIF}
  ;


procedure ContentGetDetectString(
  detectString: PAnsiChar; maxLen: Integer); dcpcall;
begin
  // Detect all files
  StrPLCopy(detectString, 'EXT="*"', maxLen - 1);
end;


const
  // Field indices
  FT_ENCODING   = 0;
  FT_LINEENDING = 1;
  FT_LINECOUNT  = 2;

  FIELD_NAMES: array [0..2] of String = (
    'File Encoding',
    'Line Ending',
    'Line Count'
  );


function ContentGetSupportedField(
  fieldIndex: Integer;
  fieldName: PAnsiChar;
  units: PAnsiChar;
  maxLen: Integer): Integer; dcpcall;
begin
  StrPCopy(units, EmptyStr);

  if (fieldIndex < 0) or (fieldIndex > High(FIELD_NAMES)) then
    exit(FT_NOMOREFIELDS);

  StrPLCopy(fieldName, FIELD_NAMES[fieldIndex], maxLen - 1);

  if fieldIndex = FT_LINECOUNT then
    result := FT_NUMERIC_32
  else
    result := FT_STRING;
end;


// Write a string value to the field output buffer.
// On Windows, returns FT_STRINGW (UTF-16); on other platforms, FT_STRING.
function PutValue(
  const str: String; fieldValue: PByte; maxLen: Integer): Integer;
begin
  if str = '' then
    exit(FT_FIELDEMPTY);

  {$IFDEF WINDOWS}
  StrPLCopy(
    PWideChar(fieldValue),
    UTF8Decode(str),
    (maxLen - 1) div SizeOf(WideChar));
  result := FT_STRINGW;
  {$ELSE}
  StrPLCopy(PAnsiChar(fieldValue), str, maxLen - 1);
  result := FT_STRING;
  {$ENDIF}
end;


function ContentGetValue(
  fileName: PAnsiChar;
  fieldIndex,
  unitIndex: Integer;
  fieldValue: PByte;
  maxLen,
  flags: Integer): Integer; dcpcall;
var
  encName: String;
  le: TLineEnding;
  isText: Boolean;
  ws: UnicodeString;
  filePath: String;
  len: Integer;
begin
  if (fieldIndex < 0) or (fieldIndex > High(FIELD_NAMES)) then
    exit(FT_NOSUCHFIELD);

  {$IFDEF WINDOWS}
  len := MultiByteToWideChar(CP_ACP, 0, fileName, -1, NIL, 0);
  if len <= 1 then
    exit(FT_FIELDEMPTY);
  SetLength(ws, len - 1);
  MultiByteToWideChar(CP_ACP, 0, fileName, -1, PWideChar(ws), len);
  filePath := UTF8Encode(ws);
  {$ELSE}
  filePath := String(fileName);
  {$ENDIF}

  if filePath = '' then
    exit(FT_FIELDEMPTY);

  DetectFileInfo(filePath, encName, le, isText);

  if not isText then
    exit(FT_FIELDEMPTY);

  case fieldIndex of
    FT_ENCODING:
      result := PutValue(encName, fieldValue, maxLen);
    FT_LINEENDING:
      result := PutValue(LineEndingName(le), fieldValue, maxLen);
    FT_LINECOUNT:
    begin
      PInteger(fieldValue)^ := DetectLineCount(filePath);
      result := FT_NUMERIC_32;
    end;
  else
    result := FT_NOSUCHFIELD;
  end;
end;


function ContentGetValueW(
  fileName: PWideChar;
  fieldIndex,
  unitIndex: Integer;
  fieldValue: PByte;
  maxLen,
  flags: Integer): Integer; dcpcall;
var
  encName: String;
  le: TLineEnding;
  isText: Boolean;
  filePath: String;
begin
  if (fieldIndex < 0) or (fieldIndex > High(FIELD_NAMES)) then
    exit(FT_NOSUCHFIELD);

  filePath := UTF8Encode(UnicodeString(fileName));
  if filePath = '' then
    exit(FT_FIELDEMPTY);

  DetectFileInfo(filePath, encName, le, isText);

  if not isText then
    exit(FT_FIELDEMPTY);

  case fieldIndex of
    FT_ENCODING:
      result := PutValue(encName, fieldValue, maxLen);
    FT_LINEENDING:
      result := PutValue(LineEndingName(le), fieldValue, maxLen);
    FT_LINECOUNT:
    begin
      PInteger(fieldValue)^ := DetectLineCount(filePath);
      result := FT_NUMERIC_32;
    end;
  else
    result := FT_NOSUCHFIELD;
  end;
end;


exports
  ContentGetDetectString,
  ContentGetSupportedField,
  ContentGetValue,
  ContentGetValueW;


end.
