unit Test.DeepBase.FS.NamedPipe;

{ ============================================================================
  Test.DeepBase.FS.NamedPipe - L1-WP8C Overlapped Pipe & Handshake Tests
  ============================================================================ }

interface

uses
  DUnitX.TestFramework,
  System.SysUtils,
  System.Classes,
  System.JSON,
  System.SyncObjs,
  Winapi.Windows,
  DeepBase.FS.IndexContract,
  DeepBase.IPC.NamedPipe;

type
  [TestFixture]
  TTestDeepBaseFsNamedPipe = class
  public
    [Test] procedure Test_SddlStrings_ContainExactMaskAndMediumLabel;
    [Test] procedure Test_ScmVerifier_RejectsMissingStoppedTransitioningAndSpoofed;
    [Test] procedure Test_OverlappedPipe_RoundTripImpersonationAndFragmentedWrite;
    [Test] procedure Test_OverlappedPipe_RejectsZeroOversizeAndInvalidUtf8;
    [Test] procedure Test_OverlappedPipe_StopEventCancelsWaitAndRead;
  end;

function RunPipeInteropServerMode(const PipeName: string; DurationMs: Cardinal): Integer;

implementation

type
  TFakeScmVerifier = class(TInterfacedObject, IDbPipeScmVerifier)
  public
    ProbeQueue: TArray<TDbServiceProbe>;
    CallIdx: Integer;
    ImagePath: string;
    IsReparse: Boolean;
    function QueryService(const ServiceName: string): TDbServiceProbe;
    function QueryProcessImagePath(ProcessId: DWORD; out ImagePathOut: string;
      out Win32Error: DWORD): Boolean;
    function IsReparsePointPath(const Path: string): Boolean;
  end;

function TFakeScmVerifier.QueryService(const ServiceName: string): TDbServiceProbe;
begin
  if CallIdx <= High(ProbeQueue) then
  begin
    Result := ProbeQueue[CallIdx];
    Inc(CallIdx);
  end
  else if Length(ProbeQueue) > 0 then
    Result := ProbeQueue[High(ProbeQueue)]
  else
    Result := System.Default(TDbServiceProbe);
end;

function TFakeScmVerifier.QueryProcessImagePath(ProcessId: DWORD;
  out ImagePathOut: string; out Win32Error: DWORD): Boolean;
begin
  ImagePathOut := ImagePath;
  if ImagePath <> '' then
  begin
    Win32Error := ERROR_SUCCESS;
    Result := True;
  end
  else
  begin
    Win32Error := ERROR_FILE_NOT_FOUND;
    Result := False;
  end;
end;

function TFakeScmVerifier.IsReparsePointPath(const Path: string): Boolean;
begin
  Result := IsReparse;
end;

function UniquePipeName(const Prefix: string): string;
begin
  Result := '\\.\pipe\DeepBaseTest.' + Prefix + '.' +
    TGUID.NewGuid.ToString.Replace('{', '').Replace('}', '').Replace('-', '');
end;

type
  TPipeServerProc = reference to procedure(PipeHandle, StopEvent: THandle);

  TPipeServerThread = class(TThread)
  private
    FPipeName: string;
    FStopEvent: THandle;
    FReady: TEvent;
    FProc: TPipeServerProc;
  protected
    procedure Execute; override;
  public
    CreateOk: Boolean;
    CreateErr: DWORD;
    CreateMsg: string;
    constructor Create(const APipeName: string; AStopEvent: THandle;
      const AProc: TPipeServerProc);
    destructor Destroy; override;
    function WaitReady(TimeoutMs: Cardinal = 3000): Boolean;
  end;

constructor TPipeServerThread.Create(const APipeName: string;
  AStopEvent: THandle; const AProc: TPipeServerProc);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FPipeName := APipeName;
  FStopEvent := AStopEvent;
  FProc := AProc;
  FReady := TEvent.Create(nil, True, False, '');
end;

destructor TPipeServerThread.Destroy;
begin
  FReady.Free;
  inherited Destroy;
end;

function TPipeServerThread.WaitReady(TimeoutMs: Cardinal): Boolean;
begin
  Result := FReady.WaitFor(TimeoutMs) = wrSignaled;
end;

procedure TPipeServerThread.Execute;
var
  hPipe: THandle;
  LErr: DWORD;
begin
  CreateOk := CreateSecureNamedPipeInstance(FPipeName, smSameUser, True, 4,
    65536, 65536, hPipe, CreateErr, CreateMsg);
  FReady.SetEvent;
  if CreateOk then
  begin
    try
      if WaitPipeClientConnected(hPipe, FStopEvent, 5000, LErr) then
        FProc(hPipe, FStopEvent);
    finally
      DisconnectNamedPipe(hPipe);
      CloseHandle(hPipe);
    end;
  end;
end;

procedure TTestDeepBaseFsNamedPipe.Test_SddlStrings_ContainExactMaskAndMediumLabel;
var
  LSvc, LUser, LData: string;
begin
  LSvc := BuildPipeSecurityDescriptorString(smService, '');
  Assert.IsTrue(LSvc.Contains('0x00100083'));
  Assert.IsTrue(LSvc.Contains('S:(ML;;NW;;;ME)'));
  Assert.IsTrue(LSvc.Contains(';;;IU)'));

  LUser := BuildPipeSecurityDescriptorString(smSameUser, 'S-1-5-21-1-2-3-1001');
  Assert.IsTrue(LUser.Contains('0x00100083'));
  Assert.IsTrue(LUser.Contains(';;;S-1-5-21-1-2-3-1001)'));
  Assert.IsTrue(LUser.Contains('S:(ML;;NW;;;ME)'));
  Assert.IsFalse(LUser.Contains(';;;IU)'));

  LData := BuildDataDirSecurityDescriptorString;
  Assert.IsTrue(LData.Contains(';;;SY)'));
  Assert.IsTrue(LData.Contains(';;;BA)'));
  Assert.IsFalse(LData.Contains(';;;BU)'));
  Assert.IsFalse(LData.Contains(';;;IU)'));
end;

procedure TTestDeepBaseFsNamedPipe.Test_ScmVerifier_RejectsMissingStoppedTransitioningAndSpoofed;
var
  LPipe: string;
  LStop: THandle;
  LFake: TFakeScmVerifier;
  LVer: IDbPipeScmVerifier;
  LOpts: TDbPipeConnectOptions;
  LRes: TDbPipeConnectResult;
  LProbeRun, LProbeSwap: TDbServiceProbe;
  LSrv: TPipeServerThread;
begin
  LStop := CreateEventW(nil, True, False, nil);
  try
    LOpts := TDbPipeConnectOptions.DefaultService(UniquePipeName('scm_neg'));
    LFake := TFakeScmVerifier.Create;
    LVer := LFake;

    // 1. Service not installed
    SetLength(LFake.ProbeQueue, 1);
    LFake.ProbeQueue[0] := System.Default(TDbServiceProbe);
    LFake.ProbeQueue[0].ErrorReason := erServiceNotInstalled;
    LFake.CallIdx := 0;
    LRes := ConnectAndVerifyPipe(LOpts, LStop, LVer);
    Assert.IsFalse(LRes.Ok);
    Assert.AreEqual(erServiceNotInstalled, LRes.ErrorReason);

    // 2. Service stopped
    LFake.ProbeQueue[0].ErrorReason := erServiceStopped;
    LFake.CallIdx := 0;
    LRes := ConnectAndVerifyPipe(LOpts, LStop, LVer);
    Assert.IsFalse(LRes.Ok);
    Assert.AreEqual(erServiceStopped, LRes.ErrorReason);

    // 3. Service transitioning
    LFake.ProbeQueue[0].ErrorReason := erServiceTransitioning;
    LFake.CallIdx := 0;
    LRes := ConnectAndVerifyPipe(LOpts, LStop, LVer);
    Assert.IsFalse(LRes.Ok);
    Assert.AreEqual(erServiceTransitioning, LRes.ErrorReason);

    // 4. Live pipe with mismatched PID -> erUntrustedServer
    LPipe := UniquePipeName('scm_pid');
    LSrv := TPipeServerThread.Create(LPipe, LStop,
      procedure(HP, SE: THandle)
      begin
        WaitForSingleObject(SE, 500);
      end);
    LSrv.Start;
    try
      Assert.IsTrue(LSrv.WaitReady);
      Assert.IsTrue(LSrv.CreateOk, LSrv.CreateMsg);
      LOpts := TDbPipeConnectOptions.DefaultService(LPipe);
      LProbeRun := System.Default(TDbServiceProbe);
      LProbeRun.Ok := True;
      LProbeRun.ProcessId := GetCurrentProcessId;
      LProbeSwap := LProbeRun;
      LProbeSwap.ProcessId := GetCurrentProcessId + 9999;
      SetLength(LFake.ProbeQueue, 2);
      LFake.ProbeQueue[0] := LProbeRun;
      LFake.ProbeQueue[1] := LProbeSwap;
      LFake.ImagePath := LOpts.ExpectedImagePath;
      LFake.CallIdx := 0;
      LRes := ConnectAndVerifyPipe(LOpts, LStop, LVer);
      Assert.IsFalse(LRes.Ok);
      Assert.AreEqual(erUntrustedServer, LRes.ErrorReason);
    finally
      SetEvent(LStop);
      LSrv.WaitFor;
      LSrv.Free;
    end;

    // 5. Live pipe with matching PID but spoofed executable path -> erUntrustedServer
    ResetEvent(LStop);
    LPipe := UniquePipeName('scm_img');
    LSrv := TPipeServerThread.Create(LPipe, LStop,
      procedure(HP, SE: THandle)
      begin
        WaitForSingleObject(SE, 500);
      end);
    LSrv.Start;
    try
      Assert.IsTrue(LSrv.WaitReady);
      LOpts := TDbPipeConnectOptions.DefaultService(LPipe);
      LProbeRun := System.Default(TDbServiceProbe);
      LProbeRun.Ok := True;
      LProbeRun.ProcessId := GetCurrentProcessId;
      SetLength(LFake.ProbeQueue, 2);
      LFake.ProbeQueue[0] := LProbeRun;
      LFake.ProbeQueue[1] := LProbeRun;
      LFake.ImagePath := 'C:\Temp\evil_spoof.exe';
      LFake.IsReparse := False;
      LFake.CallIdx := 0;
      LRes := ConnectAndVerifyPipe(LOpts, LStop, LVer);
      Assert.IsFalse(LRes.Ok);
      Assert.AreEqual(erUntrustedServer, LRes.ErrorReason);
    finally
      SetEvent(LStop);
      LSrv.WaitFor;
      LSrv.Free;
    end;
  finally
    CloseHandle(LStop);
  end;
end;

procedure TTestDeepBaseFsNamedPipe.Test_OverlappedPipe_RoundTripImpersonationAndFragmentedWrite;
var
  LPipe, LSelfSid: string;
  LStop: THandle;
  LSrv: TPipeServerThread;
  LConn: TDbPipeConnectResult;
  LReq, LResp: TJSONObject;
  LFrame: TBytes;
  LErr: DWORD;
  LMsg: string;
  LHalf: Integer;
  LTokOk: Boolean;
  LTokCtx: string;
  LTokSid: string;
  LTokInt: DWORD;
begin
  LStop := CreateEventW(nil, True, False, nil);
  LTokOk := False;
  LTokCtx := '';
  LTokSid := '';
  LTokInt := 0;
  LPipe := UniquePipeName('rt');
  LSrv := TPipeServerThread.Create(LPipe, LStop,
    procedure(HP, SE: THandle)
    var
      InObj, OutObj: TJSONObject;
      Tok: TDbCallerTokenInfo;
      Err2: DWORD;
      Msg2: string;
    begin
      if PipeReadJsonFrame(HP, DB_FS_INDEX_MAX_HELLO_BYTES, SE, 2000,
        MakeDeadlineTick(5000), InObj, Err2, Msg2) then
      begin
        try
          // Strictly after bounded hello frame: impersonate caller token.
          LTokOk := ImpersonateAndCaptureCallerToken(HP, Tok, Msg2);
          if LTokOk then
          begin
            try
              LTokCtx := Tok.ContextId;
              LTokSid := Tok.UserSid;
              LTokInt := Tok.IntegrityRid;
            finally
              Tok.Close;
            end;
          end;
          OutObj := TJSONObject.Create;
          try
            OutObj.AddPair('ok', TJSONBool.Create(LTokOk));
            OutObj.AddPair('echo', InObj.GetValue<string>('op'));
            PipeWriteJsonFrame(HP, OutObj, DB_FS_INDEX_MAX_FRAME_BYTES, SE,
              2000, MakeDeadlineTick(5000), Err2, Msg2);
            // Keep pipe alive until client finishes reading and closes or cancels.
            WaitForSingleObject(SE, 500);
          finally
            OutObj.Free;
          end;
        finally
          InObj.Free;
        end;
      end;
    end);
  LSrv.Start;
  try
    Assert.IsTrue(LSrv.WaitReady);
    Assert.IsTrue(LSrv.CreateOk, LSrv.CreateMsg);
    Assert.IsTrue(GetCurrentProcessUserSid(LSelfSid, LErr));
    LConn := ConnectAndVerifyPipe(TDbPipeConnectOptions.DefaultSameUser(LPipe), LStop);
    Assert.IsTrue(LConn.Ok, LConn.ErrorMessage);
    try
      LReq := TJSONObject.Create;
      try
        LReq.AddPair('op', 'hello');
        LReq.AddPair('note', 'fragmented-test');
        LFrame := EncodeFrameJson(LReq, DB_FS_INDEX_MAX_HELLO_BYTES);
      finally
        LReq.Free;
      end;
      // Split write across two calls to exercise byte-mode reassembly.
      LHalf := Length(LFrame) div 2;
      Assert.IsTrue(PipeWriteAllOverlapped(LConn.Handle, @LFrame[0], Cardinal(LHalf),
        LStop, 2000, MakeDeadlineTick(5000), LErr));
      Sleep(15);
      Assert.IsTrue(PipeWriteAllOverlapped(LConn.Handle, @LFrame[LHalf],
        Cardinal(Length(LFrame) - LHalf), LStop, 2000, MakeDeadlineTick(5000), LErr));

      Assert.IsTrue(PipeReadJsonFrame(LConn.Handle, DB_FS_INDEX_MAX_FRAME_BYTES,
        LStop, 2000, MakeDeadlineTick(5000), LResp, LErr, LMsg), LMsg);
      try
        Assert.IsTrue(LResp.GetValue<Boolean>('ok'));
        Assert.AreEqual('hello', LResp.GetValue<string>('echo'));
      finally
        LResp.Free;
      end;
    finally
      CloseHandle(LConn.Handle);
    end;
    SetEvent(LStop);
    LSrv.WaitFor;
    Assert.IsTrue(LTokOk, 'Post-hello impersonation capture must succeed');
    Assert.AreEqual(LSelfSid, LTokSid);
    Assert.IsTrue(LTokInt >= DB_SECURITY_MANDATORY_MEDIUM_RID);
    Assert.IsTrue(LTokCtx <> '');
  finally
    SetEvent(LStop);
    LSrv.WaitFor;
    LSrv.Free;
    CloseHandle(LStop);
  end;
end;

procedure TTestDeepBaseFsNamedPipe.Test_OverlappedPipe_RejectsZeroOversizeAndInvalidUtf8;
var
  LPipe: string;
  LStop: THandle;
  LDone: TEvent;
  LSrv: TPipeServerThread;
  LConn: TDbPipeConnectResult;
  LBadHdr: array[0..3] of Byte;
  LBigLen: Cardinal;
  LPayload: TBytes;
  LErr: DWORD;
  LMsg: string;
  LCaseResult: array[0..2] of Boolean;
begin
  LStop := CreateEventW(nil, True, False, nil);
  LDone := TEvent.Create(nil, True, False, '');
  LCaseResult[0] := True;
  LCaseResult[1] := True;
  LCaseResult[2] := True;
  LPipe := UniquePipeName('bad');
  LSrv := TPipeServerThread.Create(LPipe, LStop,
    procedure(HP, SE: THandle)
    var
      P: TBytes;
      E: DWORD;
      M: string;
    begin
      LCaseResult[0] := PipeReadFrame(HP, DB_FS_INDEX_MAX_FRAME_BYTES, SE, 2000,
        MakeDeadlineTick(5000), P, E, M);
      LCaseResult[1] := PipeReadFrame(HP, DB_FS_INDEX_MAX_FRAME_BYTES, SE, 2000,
        MakeDeadlineTick(5000), P, E, M);
      LCaseResult[2] := PipeReadFrame(HP, DB_FS_INDEX_MAX_FRAME_BYTES, SE, 2000,
        MakeDeadlineTick(5000), P, E, M);
      LDone.SetEvent;
    end);
  LSrv.Start;
  try
    Assert.IsTrue(LSrv.WaitReady);
    LConn := ConnectAndVerifyPipe(TDbPipeConnectOptions.DefaultSameUser(LPipe), LStop);
    Assert.IsTrue(LConn.Ok, LConn.ErrorMessage);
    try
      // 1. Zero-length header
      LBadHdr[0] := 0; LBadHdr[1] := 0; LBadHdr[2] := 0; LBadHdr[3] := 0;
      Assert.IsTrue(PipeWriteAllOverlapped(LConn.Handle, @LBadHdr[0], 4, LStop, 2000, 0, LErr));
      // 2. Oversize header (256 KiB + 1)
      LBigLen := DB_FS_INDEX_MAX_FRAME_BYTES + 1;
      LBadHdr[0] := Byte(LBigLen and $FF);
      LBadHdr[1] := Byte((LBigLen shr 8) and $FF);
      LBadHdr[2] := Byte((LBigLen shr 16) and $FF);
      LBadHdr[3] := Byte((LBigLen shr 24) and $FF);
      Assert.IsTrue(PipeWriteAllOverlapped(LConn.Handle, @LBadHdr[0], 4, LStop, 2000, 0, LErr));
      // 3. Invalid UTF-8 payload (2 bytes: $C0 $AF)
      SetLength(LPayload, 6);
      LPayload[0] := 2; LPayload[1] := 0; LPayload[2] := 0; LPayload[3] := 0;
      LPayload[4] := $C0; LPayload[5] := $AF;
      Assert.IsTrue(PipeWriteAllOverlapped(LConn.Handle, @LPayload[0], 6, LStop, 2000, 0, LErr));
    finally
      CloseHandle(LConn.Handle);
    end;
    Assert.IsTrue(LDone.WaitFor(5000) = wrSignaled, 'Server did not finish reading bad frames');
    SetEvent(LStop);
    LSrv.WaitFor;
    Assert.IsFalse(LCaseResult[0], 'Zero-length frame must be rejected');
    Assert.IsFalse(LCaseResult[1], 'Oversize frame must be rejected');
    Assert.IsFalse(LCaseResult[2], 'Invalid UTF-8 frame must be rejected');
    LMsg := '';
  finally
    SetEvent(LStop);
    LSrv.WaitFor;
    LSrv.Free;
    LDone.Free;
    CloseHandle(LStop);
  end;
  Assert.AreEqual('', LMsg);
end;

procedure TTestDeepBaseFsNamedPipe.Test_OverlappedPipe_StopEventCancelsWaitAndRead;
var
  LPipe: string;
  LStop: THandle;
  hPipe: THandle;
  LErr: DWORD;
  LMsg: string;
  LStart: UInt64;
  LOk: Boolean;
begin
  LStop := CreateEventW(nil, True, False, nil);
  LPipe := UniquePipeName('cancel');
  try
    Assert.IsTrue(CreateSecureNamedPipeInstance(LPipe, smSameUser, True, 2,
      4096, 4096, hPipe, LErr, LMsg), LMsg);
    try
      TThread.CreateAnonymousThread(
        procedure
        begin
          Sleep(60);
          SetEvent(LStop);
        end).Start;
      LStart := GetTickCount64;
      LOk := WaitPipeClientConnected(hPipe, LStop, 5000, LErr);
      Assert.IsFalse(LOk);
      Assert.IsTrue((GetTickCount64 - LStart) < 1500, 'StopEvent must cancel wait promptly');
      Assert.AreEqual(DWORD(995), LErr);
    finally
      CloseHandle(hPipe);
    end;
  finally
    CloseHandle(LStop);
  end;
end;

function RunPipeInteropServerMode(const PipeName: string; DurationMs: Cardinal): Integer;
var
  LStop: THandle;
  hPipe: THandle;
  LErr: DWORD;
  LMsg: string;
  LReq, LResp, LBegin, LBatch, LEnd: TJSONObject;
  LArr: TJSONArray;
  LItem: TJSONObject;
  LOp, LReqId, LB64: string;
  LTok: TDbCallerTokenInfo;
  LDeadline: UInt64;
begin
  Result := 0;
  LStop := CreateEventW(nil, True, False, nil);
  LDeadline := MakeDeadlineTick(DurationMs);
  try
    if not CreateSecureNamedPipeInstance(PipeName, smSameUser, True, 4,
      65536, 65536, hPipe, LErr, LMsg) then
    begin
      Writeln(ErrOutput, LMsg);
      Result := 2;
    end
    else
    begin
      try
        Writeln('READY');
        Flush(Output);
        if WaitPipeClientConnected(hPipe, LStop, DurationMs, LErr) then
        begin
          while GetTickCount64 < LDeadline do
          begin
            if not PipeReadJsonFrame(hPipe, DB_FS_INDEX_MAX_FRAME_BYTES, LStop,
              3000, LDeadline, LReq, LErr, LMsg) then
              Break;
            try
              LReq.TryGetValue<string>('op', LOp);
              LReq.TryGetValue<string>('req_id', LReqId);
              if LOp = 'hello' then
              begin
                if not ImpersonateAndCaptureCallerToken(hPipe, LTok, LMsg) then
                  Break;
                try
                  LResp := TJSONObject.Create;
                  try
                    LResp.AddPair('ok', TJSONBool.Create(True));
                    LResp.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
                    LResp.AddPair('backend', 'index_service');
                    LResp.AddPair('vis_ctx_id', LTok.ContextId);
                    LResp.AddPair('epoch_guid', 'interop-epoch-1');
                    PipeWriteJsonFrame(hPipe, LResp, DB_FS_INDEX_MAX_FRAME_BYTES,
                      LStop, 3000, LDeadline, LErr, LMsg);
                  finally
                    LResp.Free;
                  end;
                finally
                  LTok.Close;
                end;
              end
              else if LOp = 'search' then
              begin
                LBegin := TJSONObject.Create;
                LBegin.AddPair('frame', 'begin');
                LBegin.AddPair('req_id', LReqId);
                LBegin.AddPair('proto_ver', TJSONNumber.Create(DB_FS_INDEX_PROTO_VERSION));
                try
                  PipeWriteJsonFrame(hPipe, LBegin, DB_FS_INDEX_MAX_FRAME_BYTES,
                    LStop, 3000, LDeadline, LErr, LMsg);
                finally
                  LBegin.Free;
                end;
                LBatch := TJSONObject.Create;
                LBatch.AddPair('frame', 'batch');
                LBatch.AddPair('seq', TJSONNumber.Create(1));
                LArr := TJSONArray.Create;
                LItem := TJSONObject.Create;
                LB64 := EncodeUtf16LeBase64('lone_' + Char($D800) + '_x');
                LItem.AddPair('name_encoding', 'utf16le_b64');
                LItem.AddPair('path_utf16_b64', LB64);
                LArr.AddElement(LItem);
                LBatch.AddPair('items', LArr);
                try
                  PipeWriteJsonFrame(hPipe, LBatch, DB_FS_INDEX_MAX_FRAME_BYTES,
                    LStop, 3000, LDeadline, LErr, LMsg);
                finally
                  LBatch.Free;
                end;
                LEnd := TJSONObject.Create;
                LEnd.AddPair('frame', 'end');
                LEnd.AddPair('ok', TJSONBool.Create(True));
                LEnd.AddPair('has_more', TJSONBool.Create(False));
                LEnd.AddPair('truncated_by_budget', TJSONBool.Create(False));
                LEnd.AddPair('safe_for_reconcile', TJSONBool.Create(True));
                try
                  PipeWriteJsonFrame(hPipe, LEnd, DB_FS_INDEX_MAX_FRAME_BYTES,
                    LStop, 3000, LDeadline, LErr, LMsg);
                finally
                  LEnd.Free;
                end;
              end;
            finally
              LReq.Free;
            end;
          end;
        end;
      finally
        DisconnectNamedPipe(hPipe);
        CloseHandle(hPipe);
      end;
    end;
  finally
    CloseHandle(LStop);
  end;
end;

end.
