{ ============================================================================
  DeepBase.ClipboardGuard - RAII Clipboard Protection
  Version: 0.7
  ============================================================================ }

unit DeepBase.ClipboardGuard;

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections, System.SyncObjs,
  Winapi.Windows, Winapi.ShlObj,
  DeepBase.Exceptions, DeepBase.Logging;

type
  IClipboardGuard = interface
    ['{E1F2A3B4-5C6D-4E8F-9A1B-2C3D4E5F6A7B}']
    procedure Save;
    procedure SetContent(const Text: string);
    procedure SetContentBytes(const Fmt: Integer; const Data: TBytes);
    procedure DoPaste;
    procedure Restore;
    function GetOriginalContent: string;
    function IsSaved: Boolean;
  end;

  TClipboardGuard = class(TObject, IClipboardGuard)
  private
    FOriginalData: TDictionary<Cardinal, TBytes>;
    FOriginalFormats: TArray<Cardinal>;
    FSaved: Boolean;
    FModified: Boolean;
    FRestored: Boolean;
    FRefCount: Integer;
    constructor CreateInternal(AAutoSave: Boolean);
    function TryOpenClipboard: Boolean;
    procedure RestoreInternal;
    function PreCheckMemory: Boolean;
    function SaveBackupToTemp: Boolean;
    function SaveBackupToPath(const APath: string): Boolean;
  protected
    function _AddRef: Integer; stdcall;
    function _Release: Integer; stdcall;
    function QueryInterface(const IID: TGUID; out Obj): HResult; stdcall;
  public
    constructor Create;
    class function CreateDeferred: TClipboardGuard; static;
    destructor Destroy; override;
    procedure Save;
    procedure SetContent(const Text: string);
    procedure SetContentBytes(const Fmt: Integer; const Data: TBytes);
    procedure DoPaste;
    procedure Restore;
    function GetOriginalContent: string;
    function IsSaved: Boolean;
  end;

function DecodeClipboardUnicodeText(const ABytes: TBytes): string;

implementation

constructor TClipboardGuard.CreateInternal(AAutoSave: Boolean);
begin
  inherited Create;
  FOriginalData := TDictionary<Cardinal, TBytes>.Create;
  FSaved := False;
  FModified := False;
  FRestored := False;
  if AAutoSave then
    Save;
end;

constructor TClipboardGuard.Create;
begin
  CreateInternal(True);
end;

class function TClipboardGuard.CreateDeferred: TClipboardGuard;
begin
  Result := TClipboardGuard.CreateInternal(False);
end;

destructor TClipboardGuard.Destroy;
begin
  // Only restore when content was actually modified and not already restored.
  if FSaved and FModified and (not FRestored) then
  begin
    var Restored := False;
    for var I := 1 to 5 do
    begin
      if TryOpenClipboard then
      begin
        try
          if PreCheckMemory then
          begin
            RestoreInternal;
            FRestored := True;
            FModified := False;
          end
          else
            Logger.Error('ClipboardGuard: insufficient memory for full restore', 'Clipboard');
          Restored := True;
          Break;
        finally
          CloseClipboard;
        end;
      end;
      Sleep(200);
    end;

    if not Restored then
    begin
      if not SaveBackupToTemp then
      begin
        var AppDataPath := GetEnvironmentVariable('APPDATA') +
          '\DeepBase\clipboard_backups\';
        ForceDirectories(AppDataPath);
        if not SaveBackupToPath(AppDataPath) then
          Logger.Fatal('ClipboardGuard: all restore paths failed', 'Clipboard');
      end;
    end;
  end;

  FOriginalData.Free;
  inherited;
end;

function TClipboardGuard._AddRef: Integer;
begin
  Result := TInterlocked.Increment(FRefCount);
end;

function TClipboardGuard._Release: Integer;
begin
  Result := TInterlocked.Decrement(FRefCount);
  if Result = 0 then Destroy;
end;

function TClipboardGuard.QueryInterface(const IID: TGUID; out Obj): HResult;
begin
  if GetInterface(IID, Obj) then
    Result := 0
  else
    Result := E_NOINTERFACE;
end;

function TClipboardGuard.TryOpenClipboard: Boolean;
begin
  Result := OpenClipboard(0);
end;

procedure TClipboardGuard.Save;
begin
  FModified := False;
  FRestored := False;
  if not TryOpenClipboard then
  begin
    FSaved := False;
    Logger.Warn('ClipboardGuard: cannot open clipboard for save', 'Clipboard');
    Exit;
  end;

  try
    FOriginalData.Clear;
    SetLength(FOriginalFormats, 0);

    var Fmt: Cardinal := 0;
    while True do
    begin
      Fmt := EnumClipboardFormats(Fmt);
      if Fmt = 0 then Break;

      SetLength(FOriginalFormats, Length(FOriginalFormats) + 1);
      FOriginalFormats[High(FOriginalFormats)] := Fmt;

      var hData := GetClipboardData(Fmt);
      if hData <> 0 then
      begin
        var pData := GlobalLock(hData);
        var DataSize := GlobalSize(hData);
        if DataSize > 0 then
        begin
          var Bytes: TBytes;
          SetLength(Bytes, DataSize);
          Move(pData^, Bytes[0], DataSize);
          FOriginalData.AddOrSetValue(Fmt, Bytes);
        end;
        GlobalUnlock(hData);
      end;
    end;

    FSaved := True;
  finally
    CloseClipboard;
  end;
end;

procedure TClipboardGuard.SetContent(const Text: string);
begin
  if not TryOpenClipboard then
  begin
    Logger.Warn('SetContent: clipboard busy, retrying', 'Clipboard');
    Sleep(50);
    if not TryOpenClipboard then
      raise EClipboardError.Create('Cannot open clipboard for SetContent');
  end;
  try
    FModified := True;
    FRestored := False;
    EmptyClipboard;
    var CharSize := (Length(Text) + 1) * SizeOf(Char);
    var hMem := GlobalAlloc(GMEM_MOVEABLE, CharSize);
    if hMem = 0 then
      raise EClipboardError.Create('GlobalAlloc failed for SetContent');
    var pMem := GlobalLock(hMem);
    if pMem = nil then
    begin
      GlobalFree(hMem);
      raise EClipboardError.Create('GlobalLock failed for SetContent');
    end;
    Move(PChar(Text)^, pMem^, CharSize);
    GlobalUnlock(hMem);
    if SetClipboardData(CF_UNICODETEXT, hMem) = 0 then
    begin
      GlobalFree(hMem);
      raise EClipboardError.Create('SetClipboardData failed for SetContent');
    end;
  finally
    CloseClipboard;
  end;
end;

procedure TClipboardGuard.SetContentBytes(const Fmt: Integer; const Data: TBytes);
begin
  if not TryOpenClipboard then
    raise EClipboardError.Create('Cannot open clipboard for SetContentBytes');
  try
    FModified := True;
    FRestored := False;
    EmptyClipboard;
    var DataLen := Length(Data);
    var hMem := GlobalAlloc(GMEM_MOVEABLE, DataLen);
    if hMem = 0 then
      raise EClipboardError.Create('GlobalAlloc failed for SetContentBytes');
    var pMem := GlobalLock(hMem);
    if pMem = nil then
    begin
      GlobalFree(hMem);
      raise EClipboardError.Create('GlobalLock failed for SetContentBytes');
    end;
    if DataLen > 0 then
      Move(Data[0], pMem^, DataLen);
    GlobalUnlock(hMem);
    if SetClipboardData(Fmt, hMem) = 0 then
    begin
      GlobalFree(hMem);
      raise EClipboardError.Create('SetClipboardData failed for SetContentBytes');
    end;
  finally
    CloseClipboard;
  end;
end;

procedure TClipboardGuard.DoPaste;
var
  Inputs: array[0..3] of TInput;
begin
  ZeroMemory(@Inputs[0], SizeOf(TInput));
  Inputs[0].Itype := INPUT_KEYBOARD;
  Inputs[0].ki.wVk := VK_CONTROL;
  Inputs[0].ki.wScan := MapVirtualKey(VK_CONTROL, 0);

  SendInput(1, Inputs[0], SizeOf(TInput));
  Sleep(5);

  ZeroMemory(@Inputs[1], SizeOf(TInput));
  Inputs[1].Itype := INPUT_KEYBOARD;
  Inputs[1].ki.wVk := Ord('V');
  Inputs[1].ki.wScan := MapVirtualKey(Ord('V'), 0);

  ZeroMemory(@Inputs[2], SizeOf(TInput));
  Inputs[2].Itype := INPUT_KEYBOARD;
  Inputs[2].ki.wVk := Ord('V');
  Inputs[2].ki.wScan := MapVirtualKey(Ord('V'), 0);
  Inputs[2].ki.dwFlags := KEYEVENTF_KEYUP;

  ZeroMemory(@Inputs[3], SizeOf(TInput));
  Inputs[3].Itype := INPUT_KEYBOARD;
  Inputs[3].ki.wVk := VK_CONTROL;
  Inputs[3].ki.wScan := MapVirtualKey(VK_CONTROL, 0);
  Inputs[3].ki.dwFlags := KEYEVENTF_KEYUP;

  SendInput(3, Inputs[1], SizeOf(TInput));
end;

procedure TClipboardGuard.Restore;
begin
  if (not FSaved) or (not FModified) or FRestored then Exit;
  if not TryOpenClipboard then
  begin
    Sleep(50);
    if not TryOpenClipboard then
      raise EClipboardError.Create('Cannot open clipboard for Restore');
  end;
  try
    RestoreInternal;
    FRestored := True;
    FModified := False;
  finally
    CloseClipboard;
  end;
end;

procedure TClipboardGuard.RestoreInternal;
begin
  // Always clear pasted content even when the original clipboard was empty.
  EmptyClipboard;
  if Length(FOriginalFormats) = 0 then Exit;
  for var Fmt in FOriginalFormats do
  begin
    if not FOriginalData.ContainsKey(Fmt) then Continue;
    var Bytes := FOriginalData[Fmt];
    if Length(Bytes) = 0 then Continue;
    var hMem := GlobalAlloc(GMEM_MOVEABLE, Length(Bytes));
    if hMem = 0 then Continue;
    var pMem := GlobalLock(hMem);
    if pMem = nil then
    begin
      GlobalFree(hMem);
      Continue;
    end;
    Move(Bytes[0], pMem^, Length(Bytes));
    GlobalUnlock(hMem);
    if SetClipboardData(Fmt, hMem) = 0 then
      GlobalFree(hMem);
  end;
end;

function TClipboardGuard.PreCheckMemory: Boolean;
begin
  var TotalBytes: Int64 := 0;
  for var Fmt in FOriginalFormats do
    if FOriginalData.ContainsKey(Fmt) then
      Inc(TotalBytes, Length(FOriginalData[Fmt]));

  var MemStatus: TMemoryStatusEx;
  MemStatus.dwLength := SizeOf(MemStatus);
  GlobalMemoryStatusEx(MemStatus);
  Result := MemStatus.ullAvailPhys > UInt64(TotalBytes) * 2;
end;

function TClipboardGuard.SaveBackupToTemp: Boolean;
begin
  var TempPath := GetEnvironmentVariable('TEMP') + '\DeepBase\';
  ForceDirectories(TempPath);
  Result := SaveBackupToPath(TempPath);
end;

function TClipboardGuard.SaveBackupToPath(const APath: string): Boolean;
begin
  Result := False;
  try
    var FilePath := APath + Format('clipboard_backup_%s.bin',
      [FormatDateTime('yyyymmdd_hhnnss', Now)]);
    var Stream := TFileStream.Create(FilePath, fmCreate);
    try
      var FmtCount := Length(FOriginalFormats);
      Stream.Write(FmtCount, SizeOf(FmtCount));
      for var Fmt in FOriginalFormats do
      begin
        Stream.Write(Fmt, SizeOf(Fmt));
        var Bytes: TBytes;
        if FOriginalData.TryGetValue(Fmt, Bytes) then
        begin
          var Len := Length(Bytes);
          Stream.Write(Len, SizeOf(Len));
          if Len > 0 then
            Stream.Write(Bytes[0], Len);
        end
        else
        begin
          var Len: Integer := 0;
          Stream.Write(Len, SizeOf(Len));
        end;
      end;
      Result := True;
    finally
      Stream.Free;
    end;
    Logger.InfoFmt('ClipboardGuard: backup saved to %s', [FilePath], 'Clipboard');
  except
    on E: Exception do
      Logger.ErrorFmt('SaveBackupToPath failed: %s', [E.Message], 'Clipboard');
  end;
end;

function DecodeClipboardUnicodeText(const ABytes: TBytes): string;
var
  LChars: Integer;
  LPtr: PWideChar;
  I: Integer;
begin
  Result := '';
  if Length(ABytes) < SizeOf(WideChar) then
    Exit;
  LChars := Length(ABytes) div SizeOf(WideChar);
  LPtr := PWideChar(@ABytes[0]);
  for I := 0 to LChars - 1 do
    if LPtr[I] = #0 then
    begin
      LChars := I;
      Break;
    end;
  if LChars > 0 then
    SetString(Result, LPtr, LChars);
end;

function TClipboardGuard.GetOriginalContent: string;
var
  LBytes: TBytes;
begin
  Result := '';
  if not FOriginalData.TryGetValue(CF_UNICODETEXT, LBytes) then
    Exit;
  Result := DecodeClipboardUnicodeText(LBytes);
end;

function TClipboardGuard.IsSaved: Boolean;
begin
  Result := FSaved;
end;

end.
