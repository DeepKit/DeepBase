{ ============================================================================
  DeepBase.VoiceInput.ModelFetcher - Streaming HTTP-Range Resumable Model Fetcher

  Gate 0:
  1. 复用检查：现有最近邻是 Features/DeepBase.Plugin.CloudSync.pas:TPluginCloudSyncClient
     （硬编码 CPluginCloudMaxZipBytes = 16 MB / CPluginCloudMaxUnzipBytes = 32 MB）。
  2. 不复用理由：SenseVoice 离线模型约 239 MB 且需搭配 onnxruntime.dll，严禁塞入
     TPluginCloudSyncClient 的 16 MB 内存压缩槽位；须提供独立流式断点续传下载器、
     流式 SHA-256 校验、原子重命名与 portable.flag 路径隔离。
  3. 落位：DeepBase/Features/DeepBase.VoiceInput.ModelFetcher.pas（无 VCL/FMX/FireDAC 依赖）。
  ============================================================================ }

unit DeepBase.VoiceInput.ModelFetcher;

interface

uses
  System.SysUtils,
  System.Classes,
  System.SyncObjs;

const
  MODEL_FETCH_DEFAULT_TIMEOUT_MS = 30000;
  MODEL_FETCH_MAX_RETRIES = 3;
  MODEL_HASH_CHUNK_BYTES = 65536;
  FILE_FLAG_OPEN_REPARSE_POINT_VAL = $00200000;

type
  TModelAssetSpec = record
    FileName: string;
    Url: string;
    ExpectedSha256: string;
    ExpectedBytes: Int64;
  end;

  TModelFetchProgress = record
    FileName: string;
    BytesDone: Int64;
    BytesTotal: Int64;
    Attempt: Integer;
    Stage: string;
  end;

  TModelFetchResult = record
    Success: Boolean;
    TargetDir: string;
    ErrorMessage: string;
    Aborted: Boolean;
    ResumedBytes: Int64;
    FilesVerified: Integer;
  end;

  TModelFetchProgressProc = reference to procedure(const AProgress: TModelFetchProgress);

  TModelRangeRequestFunc = reference to function(
    const AUrl: string;
    AStartByte: Int64;
    AOutStream: TStream;
    const AIsAborted: TFunc<Boolean>;
    const AOnBytes: TProc<Int64, Int64>;
    out AStatusCode: Integer;
    out ATotalBytes: Int64;
    out AError: string): Boolean;

  /// <summary>
  /// Independent streaming HTTP-Range resumable downloader for large shared assets
  /// (e.g. SenseVoice model.int8.onnx ~239 MB, tokens.txt, onnxruntime.dll).
  /// Never loads full model files into RAM and performs SHA-256 verification before
  /// atomically replacing target files.
  /// </summary>
  TDeepBaseSharedModelFetcher = class
  private
    FAbortFlag: Integer;
    FHttpTimeoutMs: Integer;
    FMaxRetries: Integer;
    FRangeTransport: TModelRangeRequestFunc;

    function IsAborted: Boolean;
    function DefaultRangeDownload(
      const AUrl: string;
      AStartByte: Int64;
      AOutStream: TStream;
      const AIsAborted: TFunc<Boolean>;
      const AOnBytes: TProc<Int64, Int64>;
      out AStatusCode: Integer;
      out ATotalBytes: Int64;
      out AError: string): Boolean;
    function FetchSingleAsset(
      const ATargetDir: string;
      const ASpec: TModelAssetSpec;
      const AOnProgress: TModelFetchProgressProc;
      var AResumedTotal: Int64;
      out AError: string): Boolean;
    procedure EmitProgress(const AOnProgress: TModelFetchProgressProc;
      const AFileName: string; ADone, ATotal: Int64; AAttempt: Integer;
      const AStage: string);
  public
    constructor Create(AHttpTimeoutMs: Integer = MODEL_FETCH_DEFAULT_TIMEOUT_MS;
      AMaxRetries: Integer = MODEL_FETCH_MAX_RETRIES);

    class function ResolveModelTargetDir(const AExeDir: string = '';
      const ACustomRoot: string = ''): string; static;
    class function IsSafeAssetFileName(const AFileName: string): Boolean; static;
    class function HasReparsePointOnPathOrAncestors(const APath: string): Boolean; static;
    class function IsAllowedDownloadUrl(const AUrl: string): Boolean; static;
    class function IsValidSha256Hex(const AHex: string): Boolean; static;
    class function ComputeFileSha256(const AFilePath: string): string; static;
    class function VerifyModelFile(const AFilePath, AExpectedSha256: string;
      AExpectedBytes: Int64 = 0): Boolean; static;
    class function IsAssetSetReady(const ATargetDir: string;
      const ASpecs: TArray<TModelAssetSpec>; out AMissingOrBad: string): Boolean; static;
    class function AtomicReplaceFile(const AStagingPath, ATargetPath: string;
      out AError: string): Boolean; static;

    function FetchAssets(const ATargetDir: string;
      const ASpecs: TArray<TModelAssetSpec>;
      const AOnProgress: TModelFetchProgressProc = nil): TModelFetchResult;
    procedure Abort;
    procedure ResetAbort;

    property HttpTimeoutMs: Integer read FHttpTimeoutMs write FHttpTimeoutMs;
    property MaxRetries: Integer read FMaxRetries write FMaxRetries;
    property RangeTransport: TModelRangeRequestFunc read FRangeTransport write FRangeTransport;
  end;

implementation

uses
  Winapi.Windows,
  System.IOUtils,
  System.Hash,
  System.Math,
  System.Net.HttpClient,
  System.Net.URLClient,
  DeepBase.VoiceInput.Engine;

type
  TOwnedHandleStream = class(THandleStream)
  public
    destructor Destroy; override;
  end;

  TAbortableReceiveHelper = class
  private
    FIsAborted: TFunc<Boolean>;
    FBaseOffset: Int64;
    FOnBytes: TProc<Int64, Int64>;
    FTotalKnown: Int64;
    procedure HandleReceiveData(const Sender: TObject; AContentLength, AReadCount: Int64;
      var AAbort: Boolean);
  end;

destructor TOwnedHandleStream.Destroy;
var
  LH: THandle;
begin
  LH := Handle;
  inherited Destroy;
  if (LH <> 0) and (LH <> INVALID_HANDLE_VALUE) then
    CloseHandle(LH);
end;

procedure TAbortableReceiveHelper.HandleReceiveData(const Sender: TObject;
  AContentLength, AReadCount: Int64; var AAbort: Boolean);
var
  LTotal: Int64;
begin
  if Assigned(FIsAborted) and FIsAborted() then
  begin
    AAbort := True;
    Exit;
  end;
  if FTotalKnown > 0 then
    LTotal := FTotalKnown
  else if AContentLength > 0 then
    LTotal := FBaseOffset + AContentLength
  else
    LTotal := 0;
  if Assigned(FOnBytes) then
    FOnBytes(FBaseOffset + AReadCount, LTotal);
end;

function ParseContentRangeTotal(const AHeader: string): Int64;
var
  LSlash: Integer;
  LSuffix: string;
begin
  Result := 0;
  LSlash := LastDelimiter('/', AHeader);
  if LSlash <= 0 then
    Exit;
  LSuffix := Trim(Copy(AHeader, LSlash + 1, MaxInt));
  if (LSuffix <> '') and (LSuffix <> '*') then
    Result := StrToInt64Def(LSuffix, 0);
end;

{ TDeepBaseSharedModelFetcher }

constructor TDeepBaseSharedModelFetcher.Create(AHttpTimeoutMs, AMaxRetries: Integer);
begin
  inherited Create;
  FAbortFlag := 0;
  FHttpTimeoutMs := Max(1000, AHttpTimeoutMs);
  FMaxRetries := Max(1, AMaxRetries);
end;

function TDeepBaseSharedModelFetcher.IsAborted: Boolean;
begin
  Result := TInterlocked.CompareExchange(FAbortFlag, 0, 0) <> 0;
end;

procedure TDeepBaseSharedModelFetcher.Abort;
begin
  TInterlocked.Exchange(FAbortFlag, 1);
end;

procedure TDeepBaseSharedModelFetcher.ResetAbort;
begin
  TInterlocked.Exchange(FAbortFlag, 0);
end;

class function TDeepBaseSharedModelFetcher.ResolveModelTargetDir(const AExeDir,
  ACustomRoot: string): string;
begin
  Result := TVoiceInputEngine.ResolveSharedModelDir(AExeDir, ACustomRoot);
end;

class function TDeepBaseSharedModelFetcher.IsSafeAssetFileName(
  const AFileName: string): Boolean;
const
  RESERVED_NAMES: array[0..21] of string = (
    'CON', 'PRN', 'AUX', 'NUL',
    'COM1', 'COM2', 'COM3', 'COM4', 'COM5', 'COM6', 'COM7', 'COM8', 'COM9',
    'LPT1', 'LPT2', 'LPT3', 'LPT4', 'LPT5', 'LPT6', 'LPT7', 'LPT8', 'LPT9'
  );
var
  LStem: string;
  LDotIdx, I: Integer;
  C: Char;
begin
  Result := False;
  if (AFileName = '') or (Length(AFileName) > 128) then
    Exit;
  if AFileName <> Trim(AFileName) then
    Exit;
  if (AFileName[Length(AFileName)] = '.') or (AFileName[Length(AFileName)] = ' ') then
    Exit;
  if (AFileName = '.') or (AFileName = '..') or (Pos('..', AFileName) > 0) then
    Exit;
  if (Pos('\', AFileName) > 0) or (Pos('/', AFileName) > 0) or (Pos(':', AFileName) > 0) then
    Exit;
  if not SameText(ExtractFileName(AFileName), AFileName) then
    Exit;
  for C in AFileName do
    if Ord(C) < 32 then
      Exit;
  // Reject Windows reserved device names (including foo.ext variants like NUL.txt.onnx)
  LDotIdx := Pos('.', AFileName);
  if LDotIdx > 0 then
    LStem := UpperCase(Copy(AFileName, 1, LDotIdx - 1))
  else
    LStem := UpperCase(AFileName);
  if LStem = '' then
    Exit;
  for I := Low(RESERVED_NAMES) to High(RESERVED_NAMES) do
    if LStem = RESERVED_NAMES[I] then
      Exit;
  Result := True;
end;

class function TDeepBaseSharedModelFetcher.HasReparsePointOnPathOrAncestors(
  const APath: string): Boolean;
var
  LCur, LParent: string;
  LAttrs: DWORD;
begin
  Result := False;
  if Trim(APath) = '' then
    Exit(False);
  try
    LCur := ExcludeTrailingPathDelimiter(TPath.GetFullPath(APath));
  except
    Exit(True); // Fail-closed on unresolvable path
  end;
  while LCur <> '' do
  begin
    LAttrs := GetFileAttributesW(PChar(LCur));
    if (LAttrs <> INVALID_FILE_ATTRIBUTES) and
       ((LAttrs and FILE_ATTRIBUTE_REPARSE_POINT) <> 0) then
      Exit(True);
    LParent := ExcludeTrailingPathDelimiter(ExtractFileDir(LCur));
    if (LParent = '') or SameText(LParent, LCur) then
      Break;
    LCur := LParent;
  end;
end;

class function TDeepBaseSharedModelFetcher.IsAllowedDownloadUrl(const AUrl: string): Boolean;
var
  LTrimmed: string;
  LUri: TURI;
  LHost: string;
begin
  Result := False;
  LTrimmed := Trim(AUrl);
  if LTrimmed = '' then
    Exit;
  try
    LUri := TURI.Create(LTrimmed);
  except
    Exit;
  end;
  if SameText(LUri.Scheme, 'https') then
    Exit(Trim(LUri.Host) <> '');
  if SameText(LUri.Scheme, 'http') then
  begin
    LHost := LowerCase(Trim(LUri.Host));
    Exit((LHost = '127.0.0.1') or (LHost = 'localhost') or (LHost = '[::1]'));
  end;
end;

class function TDeepBaseSharedModelFetcher.IsValidSha256Hex(const AHex: string): Boolean;
var
  S: string;
  C: Char;
begin
  S := LowerCase(Trim(AHex));
  if Length(S) <> 64 then
    Exit(False);
  for C in S do
    if not (((C >= '0') and (C <= '9')) or ((C >= 'a') and (C <= 'f'))) then
      Exit(False);
  Result := True;
end;

class function TDeepBaseSharedModelFetcher.ComputeFileSha256(const AFilePath: string): string;
var
  LStream: TFileStream;
  LHash: THashSHA2;
  LBuf: TBytes;
  LRead: Integer;
begin
  Result := '';
  if (Trim(AFilePath) = '') or (not TFile.Exists(AFilePath)) then
    Exit;
  LHash := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  LStream := TFileStream.Create(AFilePath, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(LBuf, MODEL_HASH_CHUNK_BYTES);
    repeat
      LRead := LStream.Read(LBuf[0], Length(LBuf));
      if LRead > 0 then
        LHash.Update(LBuf, LRead);
    until LRead = 0;
  finally
    LStream.Free;
  end;
  Result := LowerCase(LHash.HashAsString);
end;

class function TDeepBaseSharedModelFetcher.VerifyModelFile(const AFilePath,
  AExpectedSha256: string; AExpectedBytes: Int64): Boolean;
var
  LActualSize: Int64;
  LActualSha: string;
begin
  Result := False;
  if (Trim(AFilePath) = '') or (not TFile.Exists(AFilePath)) then
    Exit;
  if not IsValidSha256Hex(AExpectedSha256) then
    Exit;
  try
    LActualSize := TFile.GetSize(AFilePath);
  except
    Exit(False);
  end;
  if LActualSize <= 0 then
    Exit;
  if (AExpectedBytes > 0) and (LActualSize <> AExpectedBytes) then
    Exit;
  LActualSha := ComputeFileSha256(AFilePath);
  Result := SameText(LActualSha, Trim(AExpectedSha256));
end;

class function TDeepBaseSharedModelFetcher.IsAssetSetReady(const ATargetDir: string;
  const ASpecs: TArray<TModelAssetSpec>; out AMissingOrBad: string): Boolean;
var
  I: Integer;
  LPath: string;
begin
  AMissingOrBad := '';
  if Length(ASpecs) = 0 then
  begin
    AMissingOrBad := '未声明任何模型资产';
    Exit(False);
  end;
  for I := 0 to High(ASpecs) do
  begin
    if not IsSafeAssetFileName(ASpecs[I].FileName) then
    begin
      AMissingOrBad := '非法资产文件名：' + ASpecs[I].FileName;
      Exit(False);
    end;
    LPath := TPath.Combine(ATargetDir, ASpecs[I].FileName);
    if not VerifyModelFile(LPath, ASpecs[I].ExpectedSha256, ASpecs[I].ExpectedBytes) then
    begin
      AMissingOrBad := ASpecs[I].FileName;
      Exit(False);
    end;
  end;
  Result := True;
end;

class function TDeepBaseSharedModelFetcher.AtomicReplaceFile(
  const AStagingPath, ATargetPath: string; out AError: string): Boolean;
var
  LBackupPath, LDir: string;
begin
  Result := False;
  AError := '';
  if not TFile.Exists(AStagingPath) then
  begin
    AError := '临时文件不存在：' + AStagingPath;
    Exit;
  end;
  LDir := ExtractFileDir(ATargetPath);
  if LDir <> '' then
    ForceDirectories(LDir);

  LBackupPath := ATargetPath + '.bak';
  if HasReparsePointOnPathOrAncestors(AStagingPath) or
     HasReparsePointOnPathOrAncestors(ATargetPath) or
     HasReparsePointOnPathOrAncestors(LBackupPath) then
  begin
    AError := '检测到符号链接/目录联接重解析点，已拒绝落盘替换';
    Exit;
  end;
  try
    if TFile.Exists(LBackupPath) then
      TFile.Delete(LBackupPath);
    if TFile.Exists(ATargetPath) then
      TFile.Move(ATargetPath, LBackupPath);
    try
      TFile.Move(AStagingPath, ATargetPath);
    except
      on E: Exception do
      begin
        if TFile.Exists(LBackupPath) and (not TFile.Exists(ATargetPath)) then
          TFile.Move(LBackupPath, ATargetPath);
        AError := '原子落盘失败：' + E.Message;
        Exit;
      end;
    end;
    if TFile.Exists(LBackupPath) then
    try
      TFile.Delete(LBackupPath);
    except
    end;
    Result := True;
  except
    on E: Exception do
      AError := '替换模型文件失败：' + E.Message;
  end;
end;

function TDeepBaseSharedModelFetcher.DefaultRangeDownload(
  const AUrl: string;
  AStartByte: Int64;
  AOutStream: TStream;
  const AIsAborted: TFunc<Boolean>;
  const AOnBytes: TProc<Int64, Int64>;
  out AStatusCode: Integer;
  out ATotalBytes: Int64;
  out AError: string): Boolean;
var
  LClient: THTTPClient;
  LHelper: TAbortableReceiveHelper;
  LHeaders: TNetHeaders;
  LResp: IHTTPResponse;
begin
  Result := False;
  AStatusCode := 0;
  ATotalBytes := 0;
  AError := '';
  LClient := THTTPClient.Create;
  LHelper := TAbortableReceiveHelper.Create;
  try
    LClient.ConnectionTimeout := FHttpTimeoutMs;
    LClient.ResponseTimeout := FHttpTimeoutMs;
    LHelper.FIsAborted := AIsAborted;
    LHelper.FBaseOffset := AStartByte;
    LHelper.FOnBytes := AOnBytes;
    LClient.OnReceiveData := LHelper.HandleReceiveData;

    LHeaders := nil;
    if AStartByte > 0 then
    begin
      SetLength(LHeaders, 1);
      LHeaders[0] := TNameValuePair.Create('Range', Format('bytes=%d-', [AStartByte]));
    end;

    try
      LResp := LClient.Get(AUrl, AOutStream, LHeaders);
      AStatusCode := LResp.StatusCode;
      if AStatusCode = 206 then
      begin
        ATotalBytes := ParseContentRangeTotal(LResp.HeaderValue['Content-Range']);
        Result := True;
      end
      else if AStatusCode = 200 then
      begin
        ATotalBytes := LResp.ContentLength;
        Result := True;
      end
      else if AStatusCode = 416 then
      begin
        ATotalBytes := ParseContentRangeTotal(LResp.HeaderValue['Content-Range']);
        Result := True;
      end
      else
        AError := Format('下载返回异常状态码 %d', [AStatusCode]);
    except
      on E: Exception do
        AError := E.Message;
    end;
  finally
    LHelper.Free;
    LClient.Free;
  end;
end;

procedure TDeepBaseSharedModelFetcher.EmitProgress(
  const AOnProgress: TModelFetchProgressProc; const AFileName: string;
  ADone, ATotal: Int64; AAttempt: Integer; const AStage: string);
var
  LP: TModelFetchProgress;
begin
  if not Assigned(AOnProgress) then
    Exit;
  LP.FileName := AFileName;
  LP.BytesDone := ADone;
  LP.BytesTotal := ATotal;
  LP.Attempt := AAttempt;
  LP.Stage := AStage;
  AOnProgress(LP);
end;

function TDeepBaseSharedModelFetcher.FetchSingleAsset(
  const ATargetDir: string;
  const ASpec: TModelAssetSpec;
  const AOnProgress: TModelFetchProgressProc;
  var AResumedTotal: Int64;
  out AError: string): Boolean;
var
  LTargetPath, LPartPath, LStagePath, LLastErr: string;
  LAttempt, LStatus: Integer;
  LStartOffset, LTotalBytes: Int64;
  LPartHandle: THandle;
  LPartInfo: TByHandleFileInformation;
  LDisp: DWORD;
  LStream: TStream;
  LTransport: TModelRangeRequestFunc;
  LOk, LNeedRestart: Boolean;
begin
  Result := False;
  AError := '';
  if not IsSafeAssetFileName(ASpec.FileName) then
  begin
    AError := '非法文件名：' + ASpec.FileName;
    Exit;
  end;
  if not IsAllowedDownloadUrl(ASpec.Url) then
  begin
    AError := '不安全的下载地址（仅允许 HTTPS）';
    Exit;
  end;
  if not IsValidSha256Hex(ASpec.ExpectedSha256) then
  begin
    AError := '缺少有效的 SHA-256 校验值：' + ASpec.FileName;
    Exit;
  end;

  LTargetPath := TPath.Combine(ATargetDir, ASpec.FileName);
  if VerifyModelFile(LTargetPath, ASpec.ExpectedSha256, ASpec.ExpectedBytes) then
  begin
    EmitProgress(AOnProgress, ASpec.FileName, ASpec.ExpectedBytes, ASpec.ExpectedBytes, 0, 'cached');
    Exit(True);
  end;

  LPartPath := LTargetPath + '.part';
  LStagePath := LTargetPath + '.verified';
  if HasReparsePointOnPathOrAncestors(LTargetPath) or
     HasReparsePointOnPathOrAncestors(LPartPath) or
     HasReparsePointOnPathOrAncestors(LStagePath) then
  begin
    AError := '检测到重解析点（符号链接或目录联接），拒绝读写模型文件：' + ASpec.FileName;
    Exit(False);
  end;
  LTransport := FRangeTransport;
  if not Assigned(LTransport) then
    LTransport := DefaultRangeDownload;

  LLastErr := '';
  for LAttempt := 1 to FMaxRetries do
  begin
    if IsAborted then
    begin
      AError := '用户已取消模型下载';
      Exit(False);
    end;

    if HasReparsePointOnPathOrAncestors(LTargetPath) or
       HasReparsePointOnPathOrAncestors(LPartPath) or
       HasReparsePointOnPathOrAncestors(LStagePath) then
    begin
      AError := '检测到重解析点（符号链接或目录联接），拒绝读写模型文件：' + ASpec.FileName;
      Exit(False);
    end;

    LStartOffset := 0;
    if TFile.Exists(LPartPath) then
    begin
      try
        LStartOffset := TFile.GetSize(LPartPath);
      except
        LStartOffset := 0;
      end;
      if (ASpec.ExpectedBytes > 0) and (LStartOffset > ASpec.ExpectedBytes) then
      begin
        TFile.Delete(LPartPath);
        LStartOffset := 0;
      end;
    end;

    // Fast path: existing .part already matches full asset hash.
    if (LStartOffset > 0) and
       VerifyModelFile(LPartPath, ASpec.ExpectedSha256, ASpec.ExpectedBytes) then
    begin
      Inc(AResumedTotal, LStartOffset);
      if TFile.Exists(LStagePath) then
        TFile.Delete(LStagePath);
      TFile.Move(LPartPath, LStagePath);
      Exit(AtomicReplaceFile(LStagePath, LTargetPath, AError));
    end;

    if LStartOffset > 0 then
      Inc(AResumedTotal, LStartOffset);

    EmitProgress(AOnProgress, ASpec.FileName, LStartOffset, ASpec.ExpectedBytes, LAttempt, 'downloading');

    LNeedRestart := False;
    LStatus := 0;
    LTotalBytes := 0;
    if LStartOffset > 0 then
      LDisp := OPEN_EXISTING
    else
      LDisp := CREATE_ALWAYS;
    LPartHandle := CreateFileW(
      PChar(LPartPath),
      GENERIC_READ or GENERIC_WRITE,
      FILE_SHARE_READ,
      nil,
      LDisp,
      FILE_ATTRIBUTE_NORMAL or FILE_FLAG_OPEN_REPARSE_POINT_VAL,
      0);
    if LPartHandle = INVALID_HANDLE_VALUE then
    begin
      AError := Format('无法安全打开临时模型文件（err=%d）：%s', [GetLastError, ASpec.FileName]);
      Exit(False);
    end;
    if (not GetFileInformationByHandle(LPartHandle, LPartInfo)) or
       ((LPartInfo.dwFileAttributes and (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT)) <> 0) then
    begin
      CloseHandle(LPartHandle);
      AError := '检测到临时模型文件为目录或重解析点，拒绝写入：' + ASpec.FileName;
      Exit(False);
    end;
    LStream := TOwnedHandleStream.Create(LPartHandle);
    try
      if LStartOffset > 0 then
        LStream.Seek(0, soEnd);
      LOk := LTransport(
        ASpec.Url,
        LStartOffset,
        LStream,
        function: Boolean
        begin
          Result := IsAborted;
        end,
        procedure(ADone, ATotal: Int64)
        var
          LEffTotal: Int64;
        begin
          if ATotal > 0 then
            LEffTotal := ATotal
          else
            LEffTotal := ASpec.ExpectedBytes;
          EmitProgress(AOnProgress, ASpec.FileName, ADone, LEffTotal, LAttempt, 'downloading');
        end,
        LStatus,
        LTotalBytes,
        LLastErr);

      // Server ignored Range header and sent full 200 body: rewrite from byte 0.
      if LOk and (LStartOffset > 0) and (LStatus = 200) then
      begin
        LNeedRestart := True;
        LLastErr := '服务端未支持续传，将从头重新下载';
      end
      else if LOk and (LStatus = 416) then
      begin
        if (ASpec.ExpectedBytes > 0) and (LStartOffset = ASpec.ExpectedBytes) then
          LLastErr := ''
        else
        begin
          LNeedRestart := True;
          LLastErr := '续传偏移超出范围，重置重试';
        end;
      end;
    finally
      LStream.Free;
    end;

    if IsAborted then
    begin
      AError := '用户已取消模型下载';
      Exit(False);
    end;

    if LNeedRestart then
    begin
      try
        if TFile.Exists(LPartPath) then
          TFile.Delete(LPartPath);
      except
      end;
      Continue;
    end;

    if LOk then
    begin
      EmitProgress(AOnProgress, ASpec.FileName, ASpec.ExpectedBytes, ASpec.ExpectedBytes, LAttempt, 'verifying');
      if VerifyModelFile(LPartPath, ASpec.ExpectedSha256, ASpec.ExpectedBytes) then
      begin
        if TFile.Exists(LStagePath) then
          TFile.Delete(LStagePath);
        TFile.Move(LPartPath, LStagePath);
        if AtomicReplaceFile(LStagePath, LTargetPath, AError) then
        begin
          EmitProgress(AOnProgress, ASpec.FileName, ASpec.ExpectedBytes, ASpec.ExpectedBytes, LAttempt, 'ready');
          Exit(True);
        end;
        Exit(False);
      end
      else
      begin
        // Corrupted download must be deleted immediately so retry starts clean.
        try
          if TFile.Exists(LPartPath) then
            TFile.Delete(LPartPath);
        except
        end;
        LLastErr := '模型校验失败（哈希或体积不匹配）：' + ASpec.FileName;
      end;
    end;
  end;

  if LLastErr = '' then
    LLastErr := '模型下载失败：' + ASpec.FileName;
  AError := LLastErr;
end;

function TDeepBaseSharedModelFetcher.FetchAssets(const ATargetDir: string;
  const ASpecs: TArray<TModelAssetSpec>;
  const AOnProgress: TModelFetchProgressProc): TModelFetchResult;
var
  LDir, LErr: string;
  I: Integer;
begin
  Result := Default(TModelFetchResult);
  LDir := Trim(ATargetDir);
  if LDir = '' then
    LDir := ResolveModelTargetDir;
  Result.TargetDir := LDir;

  if Length(ASpecs) = 0 then
  begin
    Result.ErrorMessage := '未指定需要下载的模型文件';
    Exit;
  end;

  if HasReparsePointOnPathOrAncestors(LDir) then
  begin
    Result.ErrorMessage := '模型目录路径包含符号链接或目录联接重解析点，已拒绝';
    Exit;
  end;

  try
    ForceDirectories(LDir);
  except
    on E: Exception do
    begin
      Result.ErrorMessage := '无法创建模型缓存目录：' + E.Message;
      Exit;
    end;
  end;
  if HasReparsePointOnPathOrAncestors(LDir) then
  begin
    Result.ErrorMessage := '模型目录路径创建后检测到重解析点，已拒绝';
    Exit;
  end;

  for I := 0 to High(ASpecs) do
  begin
    if IsAborted then
    begin
      Result.Aborted := True;
      Result.ErrorMessage := '用户已取消模型下载';
      Exit;
    end;
    if not FetchSingleAsset(LDir, ASpecs[I], AOnProgress, Result.ResumedBytes, LErr) then
    begin
      Result.Aborted := IsAborted;
      Result.ErrorMessage := LErr;
      Exit;
    end;
    Inc(Result.FilesVerified);
  end;

  Result.Success := True;
end;

end.
