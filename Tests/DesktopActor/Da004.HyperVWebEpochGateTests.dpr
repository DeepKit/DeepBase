program Da004.HyperVWebEpochGateTests;
{ WO-20261218-DA-004: Hyper-V isolated live Microsoft Edge CDP gate (H08..H14).
  MUST execute ONLY inside HyperVTester pool VM (deepbase.desktopactor.da004.gate.v1).
  NEVER run directly on the host desktop!

  Covers:
  - H08: Controlled input (React-style value tracker) real Input.insertText +
         readback enabling disabled Submit button + IME compositionstart pause.
  - H09: Open ShadowRoot + nested same-origin iframe recursive elementFromPoint
         hit-test, clipping, and live overlay shield -> gvDomElementOccluded.
  - H10: CSS transform: scale(0.75) iframe/button -> Fail-Closed gvDomElementOccluded.
  - H11: history.pushState / popstate SPA route change invalidates old @ref.
  - H12: Async Portal [role="listbox"] dropdown via wdakSelectOption + readback.
  - H13: Real cross-origin iframe (separate loopback port) -> @f1 read-only +
         gvHumanHandoffRequired with TIcsResumeAnchor (zero clicks).
  - H14: HTML <dialog>.showModal() top-layer inertness (background occluded, 0 clicks)
         + same-origin child iframe internal navigation (/h14-f1 -> /h14-f2)
         invalidating old @ref -> gvDomEpochStale. }

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.JSON,
  System.SyncObjs,
  System.Diagnostics,
  System.IOUtils,
  System.Net.HttpClient,
  Winapi.Windows,
  Winapi.Messages,
  Winapi.ActiveX,
  Winapi.WebView2,
  Winapi.Winsock2,
  IdContext,
  IdCustomHTTPServer,
  IdHTTPServer,
  DeepBase.EHAI.Types,
  DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.WebSnapshot,
  DeepBase.Browser.Types,
  DeepBase.Browser.CDP,
  DeepBase.Desktop.Actor.Bridge.Cdp;

var
  GChecks: Integer = 0;
  GFails: Integer = 0;
  GOutLog: TStringList = nil;
  GOutFile: string = '';
  GDoneFile: string = '';
  GInSession: Boolean = False;
  GWriteOutFile: Boolean = True;
  GOriginAPort: Integer = 0;
  GOriginBPort: Integer = 0;

procedure LogOut(const AMsg: string);
begin
  Writeln(AMsg);
  if (GOutLog <> nil) and GWriteOutFile and (GOutFile <> '') then
  begin
    GOutLog.Add(AMsg);
    try
      GOutLog.SaveToFile(GOutFile, TEncoding.UTF8);
    except
    end;
  end;
end;

procedure Check(ACond: Boolean; const AMsg: string);
begin
  Inc(GChecks);
  if ACond then
    LogOut('  [PASS] ' + AMsg)
  else
  begin
    Inc(GFails);
    LogOut('  [FAIL] ' + AMsg);
  end;
end;

procedure FailSetup(const AMsg: string);
begin
  LogOut('SETUP FAIL: ' + AMsg);
  if GDoneFile <> '' then
  try
    TFile.WriteAllText(GDoneFile, '90', TEncoding.ASCII);
  except
  end;
  Halt(90);
end;

{ ---------------- Local HTTP Loopback Fixtures (Origin A & B) ---------------- }

type
  TFixtureHandler = class
  public
    procedure OnOriginARequest(AContext: TIdContext;
      ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
    procedure OnOriginBRequest(AContext: TIdContext;
      ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
  end;

procedure ServeHtml(AResp: TIdHTTPResponseInfo; const AHtml: string);
begin
  AResp.ResponseNo := 200;
  AResp.ContentType := 'text/html; charset=utf-8';
  AResp.ContentText := AHtml;
end;

procedure TFixtureHandler.OnOriginARequest(AContext: TIdContext;
  ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
var
  LDoc: string;
begin
  LDoc := ARequestInfo.Document;
  if LDoc = '/h08' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H08</title></head><body>' +
      '<input id="inp" type="text" placeholder="Type code" aria-label="Prompt Input" />' +
      '<button id="sendBtn" disabled>Send</button>' +
      '<script>' +
      'var inp=document.getElementById("inp"), btn=document.getElementById("sendBtn");' +
      'var internalVal="";' +
      'inp.addEventListener("input",function(e){internalVal=inp.value;btn.disabled=(internalVal!=="hello-da004");});' +
      'window.__sendClicks=0;btn.addEventListener("click",function(){window.__sendClicks++;});' +
      '</script></body></html>')
  else if LDoc = '/h09' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H09</title>' +
      '<style>body{margin:0;padding:10px}#shield{display:none;position:fixed;inset:0;background:rgba(0,0,0,0.2);z-index:9999}</style></head><body>' +
      '<div id="host"></div>' +
      '<iframe id="innerF" src="/h09-frame" style="width:400px;height:140px;border:2px solid #333;padding:6px"></iframe>' +
      '<div id="shield"></div>' +
      '<script>' +
      'var h=document.getElementById("host");var sr=h.attachShadow({mode:"open"});' +
      'var b=document.createElement("button");b.textContent="ShadowAction";' +
      'window.__shadowClicks=0;b.onclick=function(){window.__shadowClicks++;};sr.appendChild(b);' +
      'window.toggleShield=function(on){document.getElementById("shield").style.display=on?"block":"none";};' +
      '</script></body></html>')
  else if LDoc = '/h09-frame' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><body style="margin:8px"><button id="inBtn">FrameAction</button>' +
      '<script>window.__frameClicks=0;document.getElementById("inBtn").onclick=function(){window.__frameClicks++;};</script></body></html>')
  else if LDoc = '/h10' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H10</title></head><body>' +
      '<div style="transform:scale(0.75);transform-origin:0 0;padding:10px">' +
      '<button id="scaledBtn">ScaledPay</button></div>' +
      '<script>window.__scaledClicks=0;document.getElementById("scaledBtn").onclick=function(){window.__scaledClicks++;};</script></body></html>')
  else if (LDoc = '/h11') or (LDoc = '/h11/step2') then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H11</title></head><body>' +
      '<button id="routeBtn">RouteAction</button>' +
      '<script>window.__routeClicks=0;document.getElementById("routeBtn").onclick=function(){window.__routeClicks++;};' +
      'window.doPush=function(){history.pushState({step:2},"","/h11/step2");};' +
      'window.doBack=function(){history.back();};</script></body></html>')
  else if LDoc = '/h12' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H12</title></head><body>' +
      '<button id="combo" role="combobox" aria-haspopup="listbox" aria-label="Plan">SelectPlan</button>' +
      '<script>' +
      'var c=document.getElementById("combo");' +
      'c.addEventListener("click",function(){' +
      '  if(document.getElementById("lb"))return;' +
      '  setTimeout(function(){' +
      '    var lb=document.createElement("div");lb.id="lb";lb.setAttribute("role","listbox");' +
      '    ["Alpha","Beta"].forEach(function(txt){' +
      '      var o=document.createElement("div");o.setAttribute("role","option");o.textContent=txt;' +
      '      o.style.padding="8px";o.style.cursor="pointer";' +
      '      o.onclick=function(){c.textContent=txt;lb.remove();};lb.appendChild(o);' +
      '    });document.body.appendChild(lb);' +
      '  },120);' +
      '});</script></body></html>')
  else if LDoc = '/h13' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H13</title></head><body>' +
      '<button id="normalBtn">Proceed</button>' +
      '<iframe id="xFrame" title="Verify" src="http://127.0.0.1:' + IntToStr(GOriginBPort) +
      '/turnstile-pay" style="width:320px;height:120px"></iframe>' +
      '<script>window.__normalClicks=0;document.getElementById("normalBtn").onclick=function(){window.__normalClicks++;};</script></body></html>')
  else if LDoc = '/h14' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><head><title>H14</title></head><body>' +
      '<button id="bgBtn">BackgroundAction</button>' +
      '<dialog id="dlg"><button id="dlgBtn">ModalClose</button></dialog>' +
      '<iframe id="navF" src="/h14-f1" style="width:360px;height:100px"></iframe>' +
      '<script>' +
      'window.__bgClicks=0;document.getElementById("bgBtn").onclick=function(){window.__bgClicks++;};' +
      'window.openModal=function(){document.getElementById("dlg").showModal();};' +
      'window.closeModal=function(){document.getElementById("dlg").close();};' +
      'window.navChild=function(){document.getElementById("navF").contentWindow.location.href="/h14-f2";};' +
      '</script></body></html>')
  else if LDoc = '/h14-f1' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><body><button id="f1Btn">StepOneBtn</button>' +
      '<script>window.__f1Clicks=0;document.getElementById("f1Btn").onclick=function(){window.__f1Clicks++;};</script></body></html>')
  else if LDoc = '/h14-f2' then
    ServeHtml(AResponseInfo,
      '<!doctype html><html><body><button id="f2Btn">StepTwoBtn</button></body></html>')
  else
    ServeHtml(AResponseInfo, '<!doctype html><html><body>ok</body></html>');
end;

procedure TFixtureHandler.OnOriginBRequest(AContext: TIdContext;
  ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
begin
  ServeHtml(AResponseInfo,
    '<!doctype html><html><body><div class="cf-turnstile">Check</div><button id="xPay">CrossPay</button></body></html>');
end;

{ ---------------- Minimal Blocking RFC 6455 Winsock2 WS Client ---------------- }

type
  TEdgeCdpBrowserSession = class(TInterfacedObject, IBrowserSession, IBrowserAutomationSession)
  private
    FLock: TCriticalSection;
    FSock: TSocket;
    FNextId: Integer;
    FReady: Boolean;
    FCurrentUrl: string;
    FLastError: string;

    function RecvExact(ABuf: PByte; ALen: Integer): Boolean;
    function SendAll(ABuf: PByte; ALen: Integer): Boolean;
    function SendWsText(const AText: string): Boolean;
    function RecvWsText(out AText: string): Boolean;
    function RecvRawHttpHeader(out AHeader: AnsiString): Boolean;
  public
    constructor Create(const AWsUrl: string);
    destructor Destroy; override;
    function IsReady: Boolean;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function Navigate(const AUrl: string; ATimeoutMs: Integer; out AError: string): Boolean;
    function ExecuteScript(const AScript: string; out AError: string): Boolean;
    function EvaluateScript(const AScript: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string;
      ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes; out AError: string): Boolean;
    function GetSessionId: TBrowserSessionId;
    function GetState: TBrowserSessionState;
    function AsAutomationSession: IBrowserAutomationSession;
  end;

procedure ParseWsUrl(const AUrl: string; out AHost: string; out APort: Word; out APath: string);
var
  LRest, LHostPort: string;
  LSlash, LColon: Integer;
begin
  LRest := AUrl;
  if LRest.StartsWith('ws://', True) then
    Delete(LRest, 1, 5);
  LSlash := Pos('/', LRest);
  if LSlash > 0 then
  begin
    LHostPort := Copy(LRest, 1, LSlash - 1);
    APath := Copy(LRest, LSlash, MaxInt);
  end
  else
  begin
    LHostPort := LRest;
    APath := '/';
  end;
  LColon := Pos(':', LHostPort);
  if LColon > 0 then
  begin
    AHost := Copy(LHostPort, 1, LColon - 1);
    APort := Word(StrToIntDef(Copy(LHostPort, LColon + 1, MaxInt), 80));
  end
  else
  begin
    AHost := LHostPort;
    APort := 80;
  end;
end;

constructor TEdgeCdpBrowserSession.Create(const AWsUrl: string);
var
  LHost, LPath: string;
  LPort: Word;
  LAddr: TSockAddrIn;
  LTimeout: Cardinal;
  LReq, LResp: AnsiString;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FSock := INVALID_SOCKET;
  ParseWsUrl(AWsUrl, LHost, LPort, LPath);
  FSock := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if FSock = INVALID_SOCKET then
  begin
    FLastError := 'socket() failed';
    Exit;
  end;
  LTimeout := 10000;
  setsockopt(FSock, SOL_SOCKET, SO_RCVTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));
  setsockopt(FSock, SOL_SOCKET, SO_SNDTIMEO, PAnsiChar(@LTimeout), SizeOf(LTimeout));
  FillChar(LAddr, SizeOf(LAddr), 0);
  LAddr.sin_family := AF_INET;
  LAddr.sin_port := htons(LPort);
  LAddr.sin_addr.S_addr := inet_addr(PAnsiChar(AnsiString(LHost)));
  if connect(FSock, TSockAddr(LAddr), SizeOf(LAddr)) <> 0 then
  begin
    FLastError := 'connect() failed to ' + AWsUrl;
    closesocket(FSock);
    FSock := INVALID_SOCKET;
    Exit;
  end;
  LReq := AnsiString(
    'GET ' + LPath + ' HTTP/1.1'#13#10 +
    'Host: ' + LHost + ':' + IntToStr(LPort) + #13#10 +
    'Upgrade: websocket'#13#10 +
    'Connection: Upgrade'#13#10 +
    'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ=='#13#10 +
    'Sec-WebSocket-Version: 13'#13#10#13#10);
  if (not SendAll(PByte(PAnsiChar(LReq)), Length(LReq))) or
     (not RecvRawHttpHeader(LResp)) or
     (Pos(AnsiString(' 101 '), LResp) = 0) then
  begin
    FLastError := 'WebSocket handshake failed: ' + string(LResp);
    closesocket(FSock);
    FSock := INVALID_SOCKET;
    Exit;
  end;
  FReady := True;
end;

destructor TEdgeCdpBrowserSession.Destroy;
begin
  if FSock <> INVALID_SOCKET then
    closesocket(FSock);
  FLock.Free;
  inherited Destroy;
end;

function TEdgeCdpBrowserSession.SendAll(ABuf: PByte; ALen: Integer): Boolean;
var
  LSent, LN: Integer;
begin
  LSent := 0;
  while LSent < ALen do
  begin
    LN := send(FSock, (ABuf + LSent)^, ALen - LSent, 0);
    if LN <= 0 then
      Exit(False);
    Inc(LSent, LN);
  end;
  Result := True;
end;

function TEdgeCdpBrowserSession.RecvExact(ABuf: PByte; ALen: Integer): Boolean;
var
  LGot, LN: Integer;
begin
  LGot := 0;
  while LGot < ALen do
  begin
    LN := recv(FSock, (ABuf + LGot)^, ALen - LGot, 0);
    if LN <= 0 then
      Exit(False);
    Inc(LGot, LN);
  end;
  Result := True;
end;

function TEdgeCdpBrowserSession.RecvRawHttpHeader(out AHeader: AnsiString): Boolean;
var
  LB: Byte;
begin
  AHeader := '';
  while Length(AHeader) < 8192 do
  begin
    if not RecvExact(@LB, 1) then
      Exit(False);
    AHeader := AHeader + AnsiChar(LB);
    if (Length(AHeader) >= 4) and
       (Copy(AHeader, Length(AHeader) - 3, 4) = #13#10#13#10) then
      Exit(True);
  end;
  Result := False;
end;

function TEdgeCdpBrowserSession.SendWsText(const AText: string): Boolean;
var
  LPayload, LFrame: TBytes;
  LLen, LPos, I: Integer;
  LMask: array[0..3] of Byte;
begin
  LPayload := TEncoding.UTF8.GetBytes(AText);
  LLen := Length(LPayload);
  LMask[0] := $37; LMask[1] := $FA; LMask[2] := $21; LMask[3] := $3D;
  if LLen <= 125 then
  begin
    SetLength(LFrame, 2 + 4 + LLen);
    LFrame[0] := $81;
    LFrame[1] := $80 or Byte(LLen);
    LPos := 2;
  end
  else if LLen <= 65535 then
  begin
    SetLength(LFrame, 4 + 4 + LLen);
    LFrame[0] := $81;
    LFrame[1] := $80 or 126;
    LFrame[2] := Byte((LLen shr 8) and $FF);
    LFrame[3] := Byte(LLen and $FF);
    LPos := 4;
  end
  else
  begin
    SetLength(LFrame, 10 + 4 + LLen);
    LFrame[0] := $81;
    LFrame[1] := $80 or 127;
    for I := 0 to 7 do
      LFrame[9 - I] := Byte((UInt64(LLen) shr (I * 8)) and $FF);
    LPos := 10;
  end;
  Move(LMask[0], LFrame[LPos], 4);
  Inc(LPos, 4);
  for I := 0 to LLen - 1 do
    LFrame[LPos + I] := LPayload[I] xor LMask[I and 3];
  Result := SendAll(@LFrame[0], Length(LFrame));
end;

function TEdgeCdpBrowserSession.RecvWsText(out AText: string): Boolean;
var
  LHdr: array[0..1] of Byte;
  LExt2: array[0..1] of Byte;
  LExt8: array[0..7] of Byte;
  LFin: Boolean;
  LOpcode: Byte;
  LMasked: Boolean;
  LMask: array[0..3] of Byte;
  LPktLen: UInt64;
  LPkt, LAccum: TBytes;
  LPong: array[0..5] of Byte;
  I, LOld: Integer;
begin
  AText := '';
  LAccum := nil;
  while True do
  begin
    if not RecvExact(@LHdr[0], 2) then
      Exit(False);
    LFin := (LHdr[0] and $80) <> 0;
    LOpcode := LHdr[0] and $0F;
    LMasked := (LHdr[1] and $80) <> 0;
    LPktLen := LHdr[1] and $7F;
    if LPktLen = 126 then
    begin
      if not RecvExact(@LExt2[0], 2) then Exit(False);
      LPktLen := (UInt64(LExt2[0]) shl 8) or LExt2[1];
    end
    else if LPktLen = 127 then
    begin
      if not RecvExact(@LExt8[0], 8) then Exit(False);
      LPktLen := 0;
      for I := 0 to 7 do
        LPktLen := (LPktLen shl 8) or LExt8[I];
    end;
    if LMasked then
      if not RecvExact(@LMask[0], 4) then Exit(False);
    SetLength(LPkt, LPktLen);
    if LPktLen > 0 then
    begin
      if not RecvExact(@LPkt[0], Integer(LPktLen)) then Exit(False);
      if LMasked then
        for I := 0 to High(LPkt) do
          LPkt[I] := LPkt[I] xor LMask[I and 3];
    end;
    if LOpcode = 8 then
      Exit(False);
    if LOpcode = 9 then
    begin
      LPong[0] := $8A; LPong[1] := $80;
      LPong[2] := 0; LPong[3] := 0; LPong[4] := 0; LPong[5] := 0;
      SendAll(@LPong[0], 6);
      Continue;
    end;
    if (LOpcode = 1) or (LOpcode = 0) then
    begin
      if LPktLen > 0 then
      begin
        LOld := Length(LAccum);
        SetLength(LAccum, LOld + Integer(LPktLen));
        Move(LPkt[0], LAccum[LOld], Integer(LPktLen));
      end;
      if LFin then
      begin
        AText := TEncoding.UTF8.GetString(LAccum);
        Exit(True);
      end;
    end;
  end;
end;

function TEdgeCdpBrowserSession.IsReady: Boolean; begin Result := FReady; end;
function TEdgeCdpBrowserSession.GetCurrentUrl: string; begin Result := FCurrentUrl; end;
function TEdgeCdpBrowserSession.GetLastError: string; begin Result := FLastError; end;
function TEdgeCdpBrowserSession.GetSessionId: TBrowserSessionId; begin Result := 'edge-da004'; end;
function TEdgeCdpBrowserSession.GetState: TBrowserSessionState;
begin if FReady then Result := bssReady else Result := bssDisposed; end;
function TEdgeCdpBrowserSession.AsAutomationSession: IBrowserAutomationSession;
begin Result := Self; end;
function TEdgeCdpBrowserSession.CaptureScreenshot(out AImage: TBytes; out AError: string): Boolean;
begin AImage := nil; AError := ''; Result := False; end;

function TEdgeCdpBrowserSession.CallDevToolsProtocol(const AMethod, AParams: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
var
  LId, LGotId: Integer;
  LMsgObj: TJSONObject;
  LParamsVal, LRespVal: TJSONValue;
  LRaw: string;
  LP: TJSONValue;
  LTimer: TStopwatch;
begin
  AJsonResult := '';
  AError := '';
  if not FReady then
  begin
    AError := 'cdp socket not ready';
    Exit(False);
  end;
  FLock.Enter;
  try
    Inc(FNextId);
    LId := FNextId;
    LMsgObj := TJSONObject.Create;
    try
      LMsgObj.AddPair('id', TJSONNumber.Create(LId));
      LMsgObj.AddPair('method', AMethod);
      LParamsVal := TJSONObject.ParseJSONValue(AParams, True, False);
      if LParamsVal <> nil then
        LMsgObj.AddPair('params', LParamsVal)
      else
        LMsgObj.AddPair('params', TJSONObject.Create);
      if not SendWsText(LMsgObj.ToJSON) then
      begin
        AError := 'SendWsText failed for ' + AMethod;
        Exit(False);
      end;
    finally
      LMsgObj.Free;
    end;

    LTimer := TStopwatch.StartNew;
    while LTimer.ElapsedMilliseconds < ATimeoutMs do
    begin
      if not RecvWsText(LRaw) then
      begin
        AError := 'RecvWsText failed for ' + AMethod;
        Exit(False);
      end;
      LRespVal := TJSONObject.ParseJSONValue(LRaw, True, False);
      if LRespVal is TJSONObject then
      try
        LP := TJSONObject(LRespVal).GetValue('id');
        if (LP is TJSONNumber) and TryStrToInt(TJSONNumber(LP).Value, LGotId) and
           (LGotId = LId) then
        begin
          if TJSONObject(LRespVal).GetValue('error') <> nil then
          begin
            AJsonResult := LRaw;
            AError := TJSONObject(LRespVal).GetValue('error').ToJSON;
            Exit(False);
          end;
          LP := TJSONObject(LRespVal).GetValue('result');
          if LP <> nil then
            AJsonResult := LP.ToJSON
          else
            AJsonResult := '{}';
          Exit(True);
        end;
      finally
        LRespVal.Free;
      end
      else
        LRespVal.Free;
    end;
    AError := 'CDP timeout waiting for ' + AMethod;
    Result := False;
  finally
    FLock.Leave;
  end;
end;

function TEdgeCdpBrowserSession.ExecuteScript(const AScript: string; out AError: string): Boolean;
var
  LRes: string;
  LP: TJSONObject;
begin
  LP := TJSONObject.Create;
  try
    LP.AddPair('expression', AScript);
    LP.AddPair('returnByValue', TJSONBool.Create(True));
    Result := CallDevToolsProtocol('Runtime.evaluate', LP.ToJSON, 10000, LRes, AError);
  finally
    LP.Free;
  end;
end;

function TEdgeCdpBrowserSession.EvaluateScript(const AScript: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
var
  LParams: TJSONObject;
  LRaw: string;
  LRoot, LRes, LVal: TJSONValue;
begin
  AJsonResult := '';
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('expression', AScript);
    LParams.AddPair('returnByValue', TJSONBool.Create(True));
    if not CallDevToolsProtocol('Runtime.evaluate', LParams.ToJSON, ATimeoutMs, LRaw, AError) then
      Exit(False);
  finally
    LParams.Free;
  end;
  LRoot := TJSONObject.ParseJSONValue(LRaw, True, False);
  if LRoot is TJSONObject then
  try
    LRes := TJSONObject(LRoot).GetValue('result');
    if LRes is TJSONObject then
    begin
      LVal := TJSONObject(LRes).GetValue('value');
      if LVal <> nil then
      begin
        AJsonResult := LVal.ToJSON;
        Exit(True);
      end;
    end;
  finally
    LRoot.Free;
  end
  else
    LRoot.Free;
  AJsonResult := LRaw;
  Result := True;
end;

function TEdgeCdpBrowserSession.Navigate(const AUrl: string;
  ATimeoutMs: Integer; out AError: string): Boolean;
var
  LParams: TJSONObject;
  LRes, LVal: string;
  LTimer: TStopwatch;
begin
  FCurrentUrl := AUrl;
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('url', AUrl);
    if not CallDevToolsProtocol('Page.navigate', LParams.ToJSON, ATimeoutMs, LRes, AError) then
      Exit(False);
  finally
    LParams.Free;
  end;
  LTimer := TStopwatch.StartNew;
  while LTimer.ElapsedMilliseconds < ATimeoutMs do
  begin
    if EvaluateScript('document.readyState', 3000, LVal, AError) and
       (Pos('complete', LVal) > 0) then
    begin
      Sleep(250);
      Exit(True);
    end;
    Sleep(100);
  end;
  AError := 'Navigate timeout waiting for readyState=complete: ' + AUrl;
  Result := False;
end;

{ ---------------- WebView2 STA Host (Evergreen Runtime) ---------------- }

const
  WM_DA004_WV2_CDP = WM_APP + 10;
  WM_DA004_WV2_STOP = WM_APP + 99;

type
  TCreateCoreWebView2EnvironmentWithOptionsFn = function(
    browserExecutableFolder: PWideChar;
    userDataFolder: PWideChar;
    const environmentOptions: IUnknown;
    const environmentCreatedHandler: ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler
  ): HResult; stdcall;

  TWv2CdpCall = class(TInterfacedObject)
  public
    Method: string;
    ParamsJson: string;
    DoneEvent: TEvent;
    Succeeded: Boolean;
    ResultJson: string;
    ErrorMsg: string;
    constructor Create(const AMethod, AParamsJson: string);
    destructor Destroy; override;
  end;

  TWebView2HostThread = class;

  TWv2EnvHandler = class(TInterfacedObject, ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler)
  private
    FOwner: TWebView2HostThread;
  public
    constructor Create(AOwner: TWebView2HostThread);
    function Invoke(errorCode: HResult; const AEnv: ICoreWebView2Environment): HResult; stdcall;
  end;

  TWv2CtrlHandler = class(TInterfacedObject, ICoreWebView2CreateCoreWebView2ControllerCompletedHandler)
  private
    FOwner: TWebView2HostThread;
  public
    constructor Create(AOwner: TWebView2HostThread);
    function Invoke(errorCode: HResult; const ACtrl: ICoreWebView2Controller): HResult; stdcall;
  end;

  TWv2CdpHandler = class(TInterfacedObject, ICoreWebView2CallDevToolsProtocolMethodCompletedHandler)
  private
    FCall: TWv2CdpCall;
    FCallRef: IInterface;
  public
    constructor Create(ACall: TWv2CdpCall);
    function Invoke(errorCode: HResult; AResult: PWideChar): HResult; stdcall;
  end;

  TWebView2HostThread = class(TThread)
  private
    FLoaderPath: string;
    FUserDataDir: string;
    FLoaderLib: HMODULE;
    FHwnd: HWND;
    FEnv: ICoreWebView2Environment;
    FController: ICoreWebView2Controller;
    FWebView: ICoreWebView2;
    FReadyEvent: TEvent;
    FReady: Boolean;
    FInitError: string;
    procedure HandleCdpMessage(ACall: TWv2CdpCall);
    procedure HandleStopMessage;
  protected
    procedure Execute; override;
  public
    constructor Create(const ALoaderPath, AUserDataDir: string);
    destructor Destroy; override;
    function WaitReady(ATimeoutMs: Cardinal; out AErr: string): Boolean;
    property Hwnd: HWND read FHwnd;
    property Ready: Boolean read FReady;
  end;

  TWebView2CdpBrowserSession = class(TInterfacedObject, IBrowserSession, IBrowserAutomationSession)
  private
    FHost: TWebView2HostThread;
    FLock: TCriticalSection;
    FCurrentUrl: string;
    FLastError: string;
    FReady: Boolean;
    FUserDataDir: string;
  public
    constructor Create(const ALoaderPath: string);
    destructor Destroy; override;
    function IsReady: Boolean;
    function Navigate(const AUrl: string; ATimeoutMs: Integer; out AError: string): Boolean;
    function ExecuteScript(const AScript: string; out AError: string): Boolean;
    function EvaluateScript(const AScript: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CallDevToolsProtocol(const AMethod, AParams: string; ATimeoutMs: Integer;
      out AJsonResult, AError: string): Boolean;
    function CaptureScreenshot(out AImage: TBytes; out AError: string): Boolean;
    function GetCurrentUrl: string;
    function GetLastError: string;
    function GetSessionId: TBrowserSessionId;
    function GetState: TBrowserSessionState;
    function AsAutomationSession: IBrowserAutomationSession;
  end;

var
  GActiveWv2Host: TWebView2HostThread = nil;

function Wv2HostWndProc(Ahwnd: HWND; AuMsg: UINT; AwParam: WPARAM; AlParam: LPARAM): LRESULT; stdcall;
begin
  if (AuMsg = WM_DA004_WV2_CDP) and (GActiveWv2Host <> nil) and (AlParam <> 0) then
  begin
    GActiveWv2Host.HandleCdpMessage(TWv2CdpCall(AlParam));
    Exit(0);
  end;
  if (AuMsg = WM_DA004_WV2_STOP) and (GActiveWv2Host <> nil) then
  begin
    GActiveWv2Host.HandleStopMessage;
    Exit(0);
  end;
  Result := DefWindowProcW(Ahwnd, AuMsg, AwParam, AlParam);
end;

constructor TWv2CdpCall.Create(const AMethod, AParamsJson: string);
begin
  inherited Create;
  Method := AMethod;
  ParamsJson := AParamsJson;
  DoneEvent := TEvent.Create(nil, True, False, '');
end;

destructor TWv2CdpCall.Destroy;
begin
  DoneEvent.Free;
  inherited Destroy;
end;

constructor TWv2EnvHandler.Create(AOwner: TWebView2HostThread);
begin
  inherited Create;
  FOwner := AOwner;
end;

function TWv2EnvHandler.Invoke(errorCode: HResult; const AEnv: ICoreWebView2Environment): HResult; stdcall;
var
  LHr: HResult;
begin
  Result := S_OK;
  if Failed(errorCode) or (AEnv = nil) then
  begin
    FOwner.FInitError := Format('CreateCoreWebView2EnvironmentWithOptions failed hr=0x%.8x', [Cardinal(errorCode)]);
    FOwner.FReadyEvent.SetEvent;
    Exit;
  end;
  FOwner.FEnv := AEnv;
  LHr := AEnv.CreateCoreWebView2Controller(FOwner.FHwnd, TWv2CtrlHandler.Create(FOwner));
  if Failed(LHr) then
  begin
    FOwner.FInitError := Format('CreateCoreWebView2Controller failed hr=0x%.8x', [Cardinal(LHr)]);
    FOwner.FReadyEvent.SetEvent;
  end;
end;

constructor TWv2CtrlHandler.Create(AOwner: TWebView2HostThread);
begin
  inherited Create;
  FOwner := AOwner;
end;

function TWv2CtrlHandler.Invoke(errorCode: HResult; const ACtrl: ICoreWebView2Controller): HResult; stdcall;
var
  LBounds: Winapi.WebView2.tagRECT;
  LHr: HResult;
begin
  Result := S_OK;
  if Failed(errorCode) or (ACtrl = nil) then
  begin
    FOwner.FInitError := Format('CreateCoreWebView2Controller callback failed hr=0x%.8x', [Cardinal(errorCode)]);
    FOwner.FReadyEvent.SetEvent;
    Exit;
  end;
  FOwner.FController := ACtrl;
  LHr := ACtrl.Get_CoreWebView2(FOwner.FWebView);
  if Failed(LHr) or (FOwner.FWebView = nil) then
  begin
    FOwner.FInitError := Format('Get_CoreWebView2 failed hr=0x%.8x', [Cardinal(LHr)]);
    FOwner.FReadyEvent.SetEvent;
    Exit;
  end;
  LBounds.left := 0;
  LBounds.top := 0;
  LBounds.right := 1280;
  LBounds.bottom := 860;
  ACtrl.Set_Bounds(LBounds);
  ACtrl.Set_IsVisible(1);
  FOwner.FWebView.Navigate('about:blank');
  FOwner.FReady := True;
  FOwner.FReadyEvent.SetEvent;
end;

constructor TWv2CdpHandler.Create(ACall: TWv2CdpCall);
begin
  inherited Create;
  FCall := ACall;
  FCallRef := ACall;
end;

function TWv2CdpHandler.Invoke(errorCode: HResult; AResult: PWideChar): HResult; stdcall;
begin
  Result := S_OK;
  FCall.Succeeded := Succeeded(errorCode);
  if AResult <> nil then
    FCall.ResultJson := string(AResult)
  else
    FCall.ResultJson := '{}';
  if not FCall.Succeeded then
    FCall.ErrorMsg := Format('CDP HRESULT 0x%.8x %s', [Cardinal(errorCode), FCall.ResultJson]);
  FCall.DoneEvent.SetEvent;
end;

constructor TWebView2HostThread.Create(const ALoaderPath, AUserDataDir: string);
begin
  inherited Create(False);
  FLoaderPath := ALoaderPath;
  FUserDataDir := AUserDataDir;
  FReadyEvent := TEvent.Create(nil, True, False, '');
end;

destructor TWebView2HostThread.Destroy;
begin
  if FHwnd <> 0 then
    PostMessageW(FHwnd, WM_DA004_WV2_STOP, 0, 0);
  WaitFor;
  FReadyEvent.Free;
  inherited Destroy;
end;

function TWebView2HostThread.WaitReady(ATimeoutMs: Cardinal; out AErr: string): Boolean;
begin
  if FReadyEvent.WaitFor(ATimeoutMs) <> wrSignaled then
  begin
    AErr := 'WebView2 init timed out';
    Exit(False);
  end;
  AErr := FInitError;
  Result := FReady;
end;

procedure TWebView2HostThread.HandleCdpMessage(ACall: TWv2CdpCall);
var
  LHr: HResult;
  LParams: string;
begin
  if FWebView = nil then
  begin
    ACall.Succeeded := False;
    ACall.ErrorMsg := 'WebView2 not ready';
    ACall.DoneEvent.SetEvent;
    Exit;
  end;
  LParams := ACall.ParamsJson;
  if LParams = '' then
    LParams := '{}';
  LHr := FWebView.CallDevToolsProtocolMethod(PWideChar(ACall.Method), PWideChar(LParams),
    TWv2CdpHandler.Create(ACall));
  if Failed(LHr) then
  begin
    ACall.Succeeded := False;
    ACall.ErrorMsg := Format('CallDevToolsProtocolMethod failed hr=0x%.8x', [Cardinal(LHr)]);
    ACall.DoneEvent.SetEvent;
  end;
end;

procedure TWebView2HostThread.HandleStopMessage;
begin
  if FController <> nil then
    FController.Close;
  FWebView := nil;
  FController := nil;
  FEnv := nil;
  if FHwnd <> 0 then
  begin
    DestroyWindow(FHwnd);
    FHwnd := 0;
  end;
  PostQuitMessage(0);
end;

procedure TWebView2HostThread.Execute;
var
  LClass: TWndClassW;
  LRect: TRect;
  LMsg: TMsg;
  LCreateFn: TCreateCoreWebView2EnvironmentWithOptionsFn;
  LHr: HResult;
begin
  CoInitializeEx(nil, COINIT_APARTMENTTHREADED);
  GActiveWv2Host := Self;
  try
    FLoaderLib := LoadLibraryW(PWideChar(FLoaderPath));
    if FLoaderLib = 0 then
    begin
      FInitError := Format('LoadLibraryW WebView2Loader.dll failed err=%d path=%s',
        [GetLastError, FLoaderPath]);
      FReadyEvent.SetEvent;
      Exit;
    end;
    @LCreateFn := GetProcAddress(FLoaderLib, 'CreateCoreWebView2EnvironmentWithOptions');
    if not Assigned(LCreateFn) then
    begin
      FInitError := 'CreateCoreWebView2EnvironmentWithOptions export missing';
      FReadyEvent.SetEvent;
      Exit;
    end;

    FillChar(LClass, SizeOf(LClass), 0);
    LClass.lpfnWndProc := @Wv2HostWndProc;
    LClass.hInstance := HInstance;
    LClass.lpszClassName := 'TDa004Wv2HostWnd';
    RegisterClassW(LClass);

    LRect := TRect.Create(0, 0, 1280, 860);
    AdjustWindowRectEx(LRect, WS_OVERLAPPEDWINDOW, False, 0);
    FHwnd := CreateWindowExW(0, 'TDa004Wv2HostWnd', 'DA004 WebView2 Gate Host',
      WS_OVERLAPPEDWINDOW, 20, 20, LRect.Width, LRect.Height, 0, 0, HInstance, nil);
    if FHwnd = 0 then
    begin
      FInitError := Format('CreateWindowExW failed err=%d', [GetLastError]);
      FReadyEvent.SetEvent;
      Exit;
    end;
    ShowWindow(FHwnd, SW_SHOW);
    UpdateWindow(FHwnd);

    LHr := LCreateFn(nil, PWideChar(FUserDataDir), nil, TWv2EnvHandler.Create(Self));
    if Failed(LHr) then
    begin
      FInitError := Format('CreateCoreWebView2EnvironmentWithOptions call failed hr=0x%.8x',
        [Cardinal(LHr)]);
      FReadyEvent.SetEvent;
      Exit;
    end;

    while GetMessageW(LMsg, 0, 0, 0) do
    begin
      TranslateMessage(LMsg);
      DispatchMessageW(LMsg);
    end;
  finally
    FWebView := nil;
    FController := nil;
    FEnv := nil;
    if FHwnd <> 0 then
    begin
      DestroyWindow(FHwnd);
      FHwnd := 0;
    end;
    GActiveWv2Host := nil;
    if FLoaderLib <> 0 then
    begin
      FreeLibrary(FLoaderLib);
      FLoaderLib := 0;
    end;
    CoUninitialize;
  end;
end;

constructor TWebView2CdpBrowserSession.Create(const ALoaderPath: string);
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FUserDataDir := TPath.Combine(TPath.GetTempPath, 'da004-wv2-' + IntToStr(GetCurrentProcessId));
  TDirectory.CreateDirectory(FUserDataDir);
  FHost := TWebView2HostThread.Create(ALoaderPath, FUserDataDir);
  FReady := FHost.WaitReady(30000, FLastError);
end;

destructor TWebView2CdpBrowserSession.Destroy;
begin
  FHost.Free;
  FLock.Free;
  inherited Destroy;
end;

function TWebView2CdpBrowserSession.IsReady: Boolean; begin Result := FReady; end;
function TWebView2CdpBrowserSession.GetCurrentUrl: string; begin Result := FCurrentUrl; end;
function TWebView2CdpBrowserSession.GetLastError: string; begin Result := FLastError; end;
function TWebView2CdpBrowserSession.GetSessionId: TBrowserSessionId; begin Result := 'wv2-da004'; end;
function TWebView2CdpBrowserSession.GetState: TBrowserSessionState;
begin if FReady then Result := bssReady else Result := bssDisposed; end;
function TWebView2CdpBrowserSession.AsAutomationSession: IBrowserAutomationSession;
begin Result := Self; end;
function TWebView2CdpBrowserSession.CaptureScreenshot(out AImage: TBytes; out AError: string): Boolean;
begin AImage := nil; AError := ''; Result := False; end;

function TWebView2CdpBrowserSession.CallDevToolsProtocol(const AMethod, AParams: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
var
  LCall: TWv2CdpCall;
  LRef: IInterface;
begin
  AJsonResult := '';
  AError := '';
  if (not FReady) or (FHost = nil) or (FHost.Hwnd = 0) then
  begin
    AError := 'WebView2 host not ready';
    Exit(False);
  end;
  FLock.Enter;
  try
    LCall := TWv2CdpCall.Create(AMethod, AParams);
    LRef := LCall;
    SendMessageW(FHost.Hwnd, WM_DA004_WV2_CDP, 0, LPARAM(LCall));
    if LCall.DoneEvent.WaitFor(ATimeoutMs) <> wrSignaled then
    begin
      AError := 'WebView2 CDP timeout waiting for ' + AMethod;
      Exit(False);
    end;
    AJsonResult := LCall.ResultJson;
    if not LCall.Succeeded then
    begin
      AError := LCall.ErrorMsg;
      Exit(False);
    end;
    Result := True;
    LRef := nil;
  finally
    FLock.Leave;
  end;
end;

function TWebView2CdpBrowserSession.ExecuteScript(const AScript: string; out AError: string): Boolean;
var
  LRes: string;
  LP: TJSONObject;
begin
  LP := TJSONObject.Create;
  try
    LP.AddPair('expression', AScript);
    LP.AddPair('returnByValue', TJSONBool.Create(True));
    Result := CallDevToolsProtocol('Runtime.evaluate', LP.ToJSON, 10000, LRes, AError);
  finally
    LP.Free;
  end;
end;

function TWebView2CdpBrowserSession.EvaluateScript(const AScript: string;
  ATimeoutMs: Integer; out AJsonResult, AError: string): Boolean;
var
  LParams: TJSONObject;
  LRaw: string;
  LRoot, LRes, LVal: TJSONValue;
begin
  AJsonResult := '';
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('expression', AScript);
    LParams.AddPair('returnByValue', TJSONBool.Create(True));
    if not CallDevToolsProtocol('Runtime.evaluate', LParams.ToJSON, ATimeoutMs, LRaw, AError) then
      Exit(False);
  finally
    LParams.Free;
  end;
  LRoot := TJSONObject.ParseJSONValue(LRaw, True, False);
  if LRoot is TJSONObject then
  try
    LRes := TJSONObject(LRoot).GetValue('result');
    if LRes is TJSONObject then
    begin
      LVal := TJSONObject(LRes).GetValue('value');
      if LVal <> nil then
      begin
        AJsonResult := LVal.ToJSON;
        Exit(True);
      end;
    end;
  finally
    LRoot.Free;
  end
  else
    LRoot.Free;
  AJsonResult := LRaw;
  Result := True;
end;

function TWebView2CdpBrowserSession.Navigate(const AUrl: string;
  ATimeoutMs: Integer; out AError: string): Boolean;
var
  LParams: TJSONObject;
  LRes, LVal: string;
  LTimer: TStopwatch;
begin
  FCurrentUrl := AUrl;
  LParams := TJSONObject.Create;
  try
    LParams.AddPair('url', AUrl);
    if not CallDevToolsProtocol('Page.navigate', LParams.ToJSON, ATimeoutMs, LRes, AError) then
      Exit(False);
  finally
    LParams.Free;
  end;
  LTimer := TStopwatch.StartNew;
  while LTimer.ElapsedMilliseconds < ATimeoutMs do
  begin
    if EvaluateScript('document.readyState', 3000, LVal, AError) and
       (Pos('complete', LVal) > 0) then
    begin
      Sleep(250);
      Exit(True);
    end;
    Sleep(100);
  end;
  AError := 'Navigate timeout waiting for readyState=complete: ' + AUrl;
  Result := False;
end;

{ ---------------- Session 0 -> Interactive Session 1 Trampoline ---------------- }

type
  TWtsSessionInfoW = record
    SessionId: DWORD;
    pWinStationName: PWideChar;
    State: DWORD;
  end;
  PTWtsSessionInfoW = ^TWtsSessionInfoW;

function WTSEnumerateSessionsW(hServer: THandle; Reserved: DWORD; Version: DWORD;
  var ppSessionInfo: Pointer; var pCount: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSEnumerateSessionsW';
function WTSFreeMemory(pMemory: Pointer): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSFreeMemory';
function WTSQuerySessionInformationW(hServer: THandle; SessionId: DWORD;
  InfoClass: DWORD; var ppBuffer: PWideChar; var pBytesReturned: DWORD): BOOL; stdcall;
  external 'wtsapi32.dll' name 'WTSQuerySessionInformationW';
function CryptBinaryToStringW(pbBinary: PByte; cbBinary: DWORD; dwFlags: DWORD;
  pszString: PWideChar; var pcchString: DWORD): BOOL; stdcall;
  external 'crypt32.dll' name 'CryptBinaryToStringW';

function CurrentProcessSessionId: DWORD;
begin
  Result := 0;
  ProcessIdToSessionId(GetCurrentProcessId, Result);
end;

function FindInteractiveSessionId: Integer;
var
  LCount: DWORD;
  LPtr: Pointer;
  LI: DWORD;
  LInfo: TWtsSessionInfoW;
begin
  Result := -1;
  LCount := 0;
  LPtr := nil;
  if WTSEnumerateSessionsW(0, 0, 1, LPtr, LCount) and (LCount > 0) then
  begin
    for LI := 0 to LCount - 1 do
    begin
      LInfo := PTWtsSessionInfoW(NativeUInt(LPtr) +
        NativeUInt(LI) * NativeUInt(SizeOf(TWtsSessionInfoW)))^;
      if (LInfo.State = 0) and (LInfo.SessionId <> 0) then
        Result := Integer(LInfo.SessionId);
    end;
    WTSFreeMemory(LPtr);
  end;
end;

function GetSessionUserName(ASessionId: DWORD): string;
var
  LBuf: PWideChar;
  LBytes: DWORD;
begin
  Result := '';
  LBuf := nil;
  LBytes := 0;
  if WTSQuerySessionInformationW(0, ASessionId, 5, LBuf, LBytes) then
  begin
    Result := string(LBuf);
    WTSFreeMemory(LBuf);
  end;
end;

function EncodeUtf16Base64(const AStr: string): string;
var
  LBytes: TBytes;
  LLen: DWORD;
  LBuf: PWideChar;
begin
  LBytes := TEncoding.Unicode.GetBytes(AStr);
  LLen := 0;
  CryptBinaryToStringW(PByte(LBytes), DWORD(Length(LBytes)), 1, nil, LLen);
  GetMem(LBuf, (LLen + 1) * SizeOf(WideChar));
  try
    if CryptBinaryToStringW(PByte(LBytes), DWORD(Length(LBytes)), 1, LBuf, LLen) then
      Result := StringReplace(StringReplace(string(LBuf), #13, '', [rfReplaceAll]),
        #10, '', [rfReplaceAll])
    else
      Result := '';
  finally
    FreeMem(LBuf);
  end;
end;

function RunCmdAndWait(const ACmdLine, AWorkDir: string; ATimeoutMs: Cardinal): DWORD;
var
  LSi: TStartupInfoW;
  LPi: TProcessInformation;
  LCmd: string;
  LWait: DWORD;
begin
  Result := Cardinal(-1);
  FillChar(LSi, SizeOf(LSi), 0);
  LSi.cb := SizeOf(LSi);
  FillChar(LPi, SizeOf(LPi), 0);
  LCmd := ACmdLine;
  UniqueString(LCmd);
  if not CreateProcessW(nil, PWideChar(LCmd), nil, nil, False, CREATE_NO_WINDOW,
      nil, PWideChar(AWorkDir), LSi, LPi) then
    Exit;
  LWait := WaitForSingleObject(LPi.hProcess, ATimeoutMs);
  if LWait = WAIT_OBJECT_0 then
    GetExitCodeProcess(LPi.hProcess, Result)
  else
    TerminateProcess(LPi.hProcess, 124);
  CloseHandle(LPi.hProcess);
  CloseHandle(LPi.hThread);
end;

function RelaunchInInteractiveSession: Integer;
var
  LBinDir, LSelfExe, LOutPath, LDonePath, LUser, LScript, LEnc, LCmd, LArgStr: string;
  LSess: Integer;
  LPsExit: DWORD;
  LWatch: TStopwatch;
  LDoneText: string;
begin
  LBinDir := ExtractFilePath(ParamStr(0));
  LSelfExe := ParamStr(0);
  LOutPath := LBinDir + 'hgate-da004-out.txt';
  LDonePath := LBinDir + 'hgate-da004-done.txt';
  if FileExists(LOutPath) then TFile.Delete(LOutPath);
  if FileExists(LDonePath) then TFile.Delete(LDonePath);

  LSess := FindInteractiveSessionId;
  if LSess < 0 then
    FailSetup('no active interactive desktop session found from session 0');
  LUser := GetSessionUserName(DWORD(LSess));
  if LUser = '' then
    FailSetup('interactive session user empty for session ' + IntToStr(LSess));

  LArgStr := Format('--in-session --out-file "%s" --done-file "%s"',
    [LOutPath, LDonePath]);
  LScript :=
    '$ErrorActionPreference="Stop";' +
    '$act=New-ScheduledTaskAction -Execute ''' + LSelfExe + ''' -Argument ''' +
      StringReplace(LArgStr, '''', '''''', [rfReplaceAll]) +
      ''' -WorkingDirectory ''' + ExcludeTrailingPathDelimiter(LBinDir) + ''';' +
    '$pr=New-ScheduledTaskPrincipal -UserId ''' + LUser + ''' -LogonType Interactive -RunLevel Highest;' +
    '$tr=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30);' +
    'Register-ScheduledTask -TaskName "Da004HyperVGate" -Action $act -Principal $pr -Trigger $tr -Force | Out-Null;' +
    'Start-ScheduledTask -TaskName "Da004HyperVGate";';
  LEnc := EncodeUtf16Base64(LScript);
  LCmd := 'powershell.exe -NoProfile -ExecutionPolicy Bypass -EncodedCommand ' + LEnc;
  LPsExit := RunCmdAndWait(LCmd, LBinDir, 60000);
  if LPsExit <> 0 then
    FailSetup('interactive scheduled task launch failed psExit=' + IntToStr(LPsExit));

  LWatch := TStopwatch.StartNew;
  while (not FileExists(LDonePath)) and (LWatch.ElapsedMilliseconds < 240000) do
    Sleep(1000);

  if FileExists(LOutPath) then
    Writeln(TFile.ReadAllText(LOutPath, TEncoding.UTF8));

  RunCmdAndWait('powershell.exe -NoProfile -Command "Unregister-ScheduledTask -TaskName ''Da004HyperVGate'' -Confirm:$false -ErrorAction SilentlyContinue"',
    LBinDir, 15000);

  if not FileExists(LDonePath) then
    FailSetup('interactive gate child timed out waiting for ' + LDonePath);
  LDoneText := Trim(TFile.ReadAllText(LDonePath, TEncoding.ASCII));
  Result := StrToIntDef(LDoneText, 95);
end;

procedure ParseArgs;
var
  LIdx: Integer;
  LArg: string;
begin
  LIdx := 1;
  while LIdx <= ParamCount do
  begin
    LArg := ParamStr(LIdx);
    if SameText(LArg, '--in-session') then
      GInSession := True
    else if SameText(LArg, '--out-file') and (LIdx < ParamCount) then
    begin
      GOutFile := ParamStr(LIdx + 1);
      Inc(LIdx);
    end
    else if SameText(LArg, '--done-file') and (LIdx < ParamCount) then
    begin
      GDoneFile := ParamStr(LIdx + 1);
      Inc(LIdx);
    end;
    Inc(LIdx);
  end;
  if GOutFile = '' then
    GOutFile := ExtractFilePath(ParamStr(0)) + 'hgate-da004-out.txt';
end;

{ ---------------- Helpers: Free Port, Edge Launch, Eval ---------------- }

function PickFreePort: Integer;
var
  LS: TSocket;
  LAddr: TSockAddrIn;
  LLen: Integer;
begin
  LS := socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if LS = INVALID_SOCKET then
    FailSetup('PickFreePort socket failed');
  try
    FillChar(LAddr, SizeOf(LAddr), 0);
    LAddr.sin_family := AF_INET;
    LAddr.sin_addr.S_addr := inet_addr('127.0.0.1');
    LAddr.sin_port := 0;
    if bind(LS, TSockAddr(LAddr), SizeOf(LAddr)) <> 0 then
      FailSetup('PickFreePort bind failed');
    LLen := SizeOf(LAddr);
    if getsockname(LS, TSockAddr(LAddr), LLen) <> 0 then
      FailSetup('PickFreePort getsockname failed');
    Result := ntohs(LAddr.sin_port);
  finally
    closesocket(LS);
  end;
end;

function FindEdgeExe: string;
const
  CANDIDATES: array[0..3] of string = (
    'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
    'C:\Program Files\Microsoft\Edge\Application\msedge.exe',
    'C:\Program Files\Google\Chrome\Application\chrome.exe',
    'C:\Program Files (x86)\Google\Chrome\Application\chrome.exe'
  );
var
  S, LDir, LSub, LCand: string;
begin
  for S in CANDIDATES do
    if TFile.Exists(S) then
      Exit(S);
  LDir := 'C:\Program Files (x86)\Microsoft\EdgeCore';
  if TDirectory.Exists(LDir) then
    for LSub in TDirectory.GetDirectories(LDir) do
    begin
      LCand := TPath.Combine(LSub, 'msedge.exe');
      if TFile.Exists(LCand) then
        Exit(LCand);
    end;
  Result := '';
end;

function WaitForCdpWsUrl(ACdpPort: Integer; ATimeoutMs: Integer): string;
var
  LHttp: THTTPClient;
  LResp: IHTTPResponse;
  LVal: TJSONValue;
  LArr: TJSONArray;
  LItem: TJSONObject;
  LTimer: TStopwatch;
  I: Integer;
begin
  Result := '';
  LHttp := THTTPClient.Create;
  try
    LHttp.ConnectionTimeout := 2000;
    LHttp.ResponseTimeout := 2000;
    LTimer := TStopwatch.StartNew;
    while LTimer.ElapsedMilliseconds < ATimeoutMs do
    begin
      try
        LResp := LHttp.Get('http://127.0.0.1:' + IntToStr(ACdpPort) + '/json/list');
        if (LResp.StatusCode = 200) then
        begin
          LVal := TJSONObject.ParseJSONValue(LResp.ContentAsString(TEncoding.UTF8), True, False);
          if LVal is TJSONArray then
          try
            LArr := TJSONArray(LVal);
            for I := 0 to LArr.Count - 1 do
              if LArr.Items[I] is TJSONObject then
              begin
                LItem := TJSONObject(LArr.Items[I]);
                if (LItem.GetValue<string>('type', '') = 'page') and
                   (LItem.GetValue<string>('webSocketDebuggerUrl', '') <> '') then
                  Exit(LItem.GetValue<string>('webSocketDebuggerUrl', ''));
              end;
          finally
            LVal.Free;
          end
          else
            LVal.Free;
        end;
      except
      end;
      Sleep(200);
    end;
  finally
    LHttp.Free;
  end;
end;

function FindRefByLabel(const ASnap: TWebDomCompactSnapshot; const ASubstr: string;
  out ARef: TWebDomRefEntry): Boolean;
var
  R: TWebDomRefEntry;
begin
  for R in ASnap.Refs do
    if Pos(ASubstr, R.LabelText) > 0 then
    begin
      ARef := R;
      Exit(True);
    end;
  ARef := Default(TWebDomRefEntry);
  Result := False;
end;

function EvalJsStr(const ASess: IBrowserAutomationSession; const AExpr: string): string;
var
  LRaw, LErr: string;
begin
  Result := '';
  if ASess.EvaluateScript(AExpr, 5000, LRaw, LErr) then
    Result := LRaw;
end;

function MakeReq(const AId: string; const ASnap: TWebDomCompactSnapshot;
  const ARef: TWebDomRefEntry; AKind: TWebDomActionKind;
  const AText: string = ''; const AOptText: string = ''): TWebDomRefActionRequest;
begin
  Result := Default(TWebDomRefActionRequest);
  Result.ActionId := AId;
  Result.RefId := ARef.RefId;
  Result.ActionKind := AKind;
  Result.TextValue := AText;
  Result.OptionText := AOptText;
  Result.OptionIndex := -1;
  Result.ExpectedEpoch := ASnap.Epoch;
  Result.ExpectedAnchorFingerprint := ARef.AnchorFingerprint;
  Result.ExpectedFrameDocumentToken := ARef.FrameDocumentToken;
  Result.CallerRiskHint := grlRead;
end;

procedure RunGateSuite(const ASess: IBrowserSession; const ABaseA: string);
var
  LStrat: TCDPStrategy;
  LExec: IWebDomSnapshotExecutor;
  LEngine: TWebDomRefActionEngine;
  LSnap: TWebDomCompactSnapshot;
  LRef, LRef2: TWebDomRefEntry;
  LRec: TWebDomRefActionReceipt;
  LErr: string;
  LCaps: TWebDomCapabilities;
begin
  LStrat := TCDPStrategy.Create(ASess);
  try
    // H08: controlled input + Input.insertText + readback + IME pause
    LogOut('H08 controlled input + Input.insertText + IME pause');
    Check(ASess.Navigate(ABaseA + '/h08', 10000, LErr), 'H08 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      LCaps := LExec.QueryCapabilities;
      Check([wdcEvaluateScript, wdcCdpRuntimeDom, wdcCdpTrustedInput] <= LCaps,
        'H08 real Edge CDP capabilities detected');
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr), 'H08 capture snapshot (' + LErr + ')');
      Check(FindRefByLabel(LSnap, 'Prompt Input', LRef), 'H08 located Prompt Input ref');
      LRec := LEngine.Execute(MakeReq('h08-in', LSnap, LRef, wdakInputText, 'hello-da004'));
      Check((LRec.Verdict = gvOk) and (LRec.ReadbackValue = 'hello-da004'),
        'H08 Input.insertText verified readback=hello-da004 (' + GuiGateVerdictToStr(LRec.Verdict) + ' ' + LRec.Message + ')');
      Check(EvalJsStr(ASess, 'String(!document.getElementById("sendBtn").disabled)') = '"true"',
        'H08 controlled input enabled Send button');

      // Trigger IME compositionstart -> next input paused fail-closed
      ASess.ExecuteScript('window.dispatchEvent(new CompositionEvent("compositionstart"));', LErr);
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and FindRefByLabel(LSnap, 'Prompt Input', LRef),
        'H08 recapture during IME');
      LRec := LEngine.Execute(MakeReq('h08-ime', LSnap, LRef, wdakInputText, 'blocked'));
      Check(LRec.Verdict = gvHumanHandoffRequired,
        'H08 IME compositionstart pauses text injection (' + GuiGateVerdictToStr(LRec.Verdict) + ')');
      ASess.ExecuteScript('window.dispatchEvent(new CompositionEvent("compositionend"));', LErr);
    finally
      LEngine.Free;
    end;

    // H09: open ShadowRoot + nested same-origin iframe + overlay shield
    LogOut('H09 open ShadowRoot + same-origin iframe + overlay shield');
    Check(ASess.Navigate(ABaseA + '/h09', 10000, LErr), 'H09 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr), 'H09 capture (' + LErr + ')');
      Check(FindRefByLabel(LSnap, 'ShadowAction', LRef) and (not LRef.IsOccluded),
        'H09 open ShadowRoot button visible and unoccluded');
      LRec := LEngine.Execute(MakeReq('h09-sh', LSnap, LRef, wdakClick));
      Check((LRec.Verdict = gvOk) and (EvalJsStr(ASess, 'String(window.__shadowClicks)') = '"1"'),
        'H09 clicked ShadowRoot button (' + GuiGateVerdictToStr(LRec.Verdict) + ')');

      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and
        FindRefByLabel(LSnap, 'FrameAction', LRef2) and (not LRef2.IsOccluded),
        'H09 same-origin iframe button located unoccluded');
      LRec := LEngine.Execute(MakeReq('h09-fr', LSnap, LRef2, wdakClick));
      Check((LRec.Verdict = gvOk) and
        (EvalJsStr(ASess, 'String(document.getElementById("innerF").contentWindow.__frameClicks)') = '"1"'),
        'H09 clicked same-origin iframe button (' + GuiGateVerdictToStr(LRec.Verdict) + ')');

      // Show overlay shield -> occluded, 0 extra clicks
      ASess.ExecuteScript('window.toggleShield(true);', LErr);
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and
        FindRefByLabel(LSnap, 'FrameAction', LRef2) and LRef2.IsOccluded,
        'H09 overlay shield marks iframe button occluded');
      LRec := LEngine.Execute(MakeReq('h09-occ', LSnap, LRef2, wdakClick));
      Check((LRec.Verdict = gvDomElementOccluded) and
        (EvalJsStr(ASess, 'String(document.getElementById("innerF").contentWindow.__frameClicks)') = '"1"'),
        'H09 occluded click blocked (0 extra clicks)');
    finally
      LEngine.Free;
    end;

    // H10: CSS transform: scale(0.75) -> Fail-Closed gvDomElementOccluded
    LogOut('H10 CSS transform scale rejected fail-closed');
    Check(ASess.Navigate(ABaseA + '/h10', 10000, LErr), 'H10 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and
        FindRefByLabel(LSnap, 'ScaledPay', LRef) and LRef.IsOccluded,
        'H10 scaled button flagged IsOccluded');
      LRec := LEngine.Execute(MakeReq('h10-sc', LSnap, LRef, wdakClick));
      Check((LRec.Verdict = gvDomElementOccluded) and
        (EvalJsStr(ASess, 'String(window.__scaledClicks)') = '"0"'),
        'H10 scaled button blocked gvDomElementOccluded (0 clicks)');
    finally
      LEngine.Free;
    end;

    // H11: history.pushState invalidates old @ref
    LogOut('H11 history.pushState SPA route switch');
    Check(ASess.Navigate(ABaseA + '/h11', 10000, LErr), 'H11 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and FindRefByLabel(LSnap, 'RouteAction', LRef),
        'H11 initial ref captured');
      ASess.ExecuteScript('window.doPush();', LErr);
      LRec := LEngine.Execute(MakeReq('h11-old', LSnap, LRef, wdakClick));
      Check((LRec.Verdict = gvDomEpochStale) and
        (EvalJsStr(ASess, 'String(window.__routeClicks)') = '"0"'),
        'H11 stale ref after pushState rejected gvDomEpochStale (0 clicks)');
    finally
      LEngine.Free;
    end;

    // H12: Async Portal [role="listbox"] via wdakSelectOption
    LogOut('H12 async Portal listbox wdakSelectOption');
    Check(ASess.Navigate(ABaseA + '/h12', 10000, LErr), 'H12 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and FindRefByLabel(LSnap, 'Plan', LRef),
        'H12 combobox trigger located');
      LRec := LEngine.Execute(MakeReq('h12-sel', LSnap, LRef, wdakSelectOption, '', 'Beta'));
      Check((LRec.Verdict = gvOk) and (Pos('Beta', LRec.ReadbackValue) > 0),
        'H12 Portal option Beta selected & readback verified (' + GuiGateVerdictToStr(LRec.Verdict) + ' ' + LRec.ReadbackValue + ')');
      Check(LRec.AfterEpoch.DomEpoch > LSnap.Epoch.DomEpoch,
        'H12 DomEpoch incremented after Portal selection');
    finally
      LEngine.Free;
    end;

    // H13: Real cross-origin iframe (Origin B) -> @f1 read-only + handoff
    LogOut('H13 cross-origin iframe @f1 + CAPTCHA handoff');
    Check(ASess.Navigate(ABaseA + '/h13', 10000, LErr), 'H13 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr), 'H13 capture (' + LErr + ')');
      Check(LSnap.TryFindRef('@f1', LRef) and LRef.IsCrossOriginFrame,
        'H13 cross-origin iframe reported as read-only @f1');
      LRec := LEngine.Execute(MakeReq('h13-xf', LSnap, LRef, wdakClick));
      Check((LRec.Verdict = gvHumanHandoffRequired) and LRec.HasResumeAnchor,
        'H13 @f1 click blocked gvHumanHandoffRequired with resume anchor');
      Check(FindRefByLabel(LSnap, 'Proceed', LRef2), 'H13 located Proceed button');
      LRec := LEngine.Execute(MakeReq('h13-n', LSnap, LRef2, wdakClick));
      Check((LRec.Verdict = gvHumanHandoffRequired) and
        (EvalJsStr(ASess, 'String(window.__normalClicks)') = '"0"'),
        'H13 Turnstile iframe halts page action with 0 clicks');
    finally
      LEngine.Free;
    end;

    // H14: Top-Layer <dialog>.showModal() + same-origin child iframe navigation
    LogOut('H14 Top-Layer dialog modal + iframe navigation');
    Check(ASess.Navigate(ABaseA + '/h14', 10000, LErr), 'H14 navigate (' + LErr + ')');
    LExec := TCdpWebDomExecutor.Create(LStrat);
    LEngine := TWebDomRefActionEngine.Create(LExec);
    try
      ASess.ExecuteScript('window.openModal();', LErr);
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and
        FindRefByLabel(LSnap, 'BackgroundAction', LRef) and LRef.IsOccluded,
        'H14 showModal marks background button occluded');
      LRec := LEngine.Execute(MakeReq('h14-bg', LSnap, LRef, wdakClick));
      Check((LRec.Verdict = gvDomElementOccluded) and
        (EvalJsStr(ASess, 'String(window.__bgClicks)') = '"0"'),
        'H14 background button blocked under showModal (0 clicks)');

      ASess.ExecuteScript('window.closeModal();', LErr);
      Sleep(150);
      Check(LEngine.CaptureSnapshot(True, LSnap, LErr) and
        FindRefByLabel(LSnap, 'StepOneBtn', LRef2),
        'H14 captured same-origin iframe StepOneBtn ref');
      ASess.ExecuteScript('window.navChild();', LErr);
      Sleep(350);
      LRec := LEngine.Execute(MakeReq('h14-nav', LSnap, LRef2, wdakClick));
      Check(LRec.Verdict = gvDomEpochStale,
        'H14 child iframe navigation invalidates old ref gvDomEpochStale (' + GuiGateVerdictToStr(LRec.Verdict) + ')');
    finally
      LEngine.Free;
    end;
  finally
    LStrat.Free;
  end;
end;

var
  GHandler: TFixtureHandler;
  GServerA, GServerB: TIdHTTPServer;
  GEdgeExe, GWv2Loader, GWsUrl, GUserData, GCmdLine: string;
  GCdpPort: Integer;
  GSi: TStartupInfo;
  GPi: TProcessInformation;
  GSess: IBrowserSession;
  GWsa: TWSAData;
  GTimer: TStopwatch;
begin
  GOutLog := TStringList.Create;
  GHandler := TFixtureHandler.Create;
  GServerA := TIdHTTPServer.Create(nil);
  GServerB := TIdHTTPServer.Create(nil);
  FillChar(GPi, SizeOf(GPi), 0);
  GTimer := TStopwatch.StartNew;
  try
    try
      ParseArgs;
      if (not GInSession) and (CurrentProcessSessionId = 0) then
      begin
        GWriteOutFile := False;
        ExitCode := RelaunchInInteractiveSession;
        Exit;
      end;
      if GInSession then
        ShowWindow(GetConsoleWindow, SW_HIDE);

      if WSAStartup($0202, GWsa) <> 0 then
        FailSetup('WSAStartup failed');
      try
        GServerA.OnCommandGet := GHandler.OnOriginARequest;
        GServerA.Bindings.Add.SetBinding('127.0.0.1', 0);
        GServerA.Active := True;
        GOriginAPort := GServerA.Bindings[0].Port;

        GServerB.OnCommandGet := GHandler.OnOriginBRequest;
        GServerB.Bindings.Add.SetBinding('127.0.0.1', 0);
        GServerB.Active := True;
        GOriginBPort := GServerB.Bindings[0].Port;

        GWv2Loader := ExtractFilePath(ParamStr(0)) + 'WebView2Loader.dll';
        if TFile.Exists(GWv2Loader) then
        begin
          LogOut('RUNTIME WebView2 loader=' + GWv2Loader);
          GSess := TWebView2CdpBrowserSession.Create(GWv2Loader);
          if not GSess.IsReady then
          begin
            LogOut('WARN WebView2 init failed, trying standalone browser: ' + GSess.GetLastError);
            GSess := nil;
          end;
        end;

        if GSess = nil then
        begin
          GEdgeExe := FindEdgeExe;
          if GEdgeExe = '' then
            FailSetup('neither WebView2 runtime nor standalone msedge.exe/chrome.exe available inside guest VM');
          LogOut('RUNTIME Browser=' + GEdgeExe);

          GCdpPort := PickFreePort;
          GUserData := TPath.Combine(TPath.GetTempPath, 'da004-edge-' + IntToStr(GetCurrentProcessId));
          TDirectory.CreateDirectory(GUserData);

          FillChar(GSi, SizeOf(GSi), 0);
          GSi.cb := SizeOf(GSi);
          GCmdLine := Format(
            '"%s" --headless=new --disable-gpu --remote-debugging-port=%d ' +
            '--remote-allow-origins=* --user-data-dir="%s" --no-first-run ' +
            '--no-default-browser-check --disable-popup-blocking --window-size=1280,900 ' +
            '"http://127.0.0.1:%d/h08"',
            [GEdgeExe, GCdpPort, GUserData, GOriginAPort]);
          UniqueString(GCmdLine);
          if not CreateProcessW(nil, PChar(GCmdLine), nil, nil, False, 0, nil, nil, GSi, GPi) then
            FailSetup('CreateProcessW browser failed err=' + IntToStr(GetLastError));

          GWsUrl := WaitForCdpWsUrl(GCdpPort, 20000);
          if GWsUrl = '' then
            FailSetup('CDP endpoint did not come up on port ' + IntToStr(GCdpPort));

          GSess := TEdgeCdpBrowserSession.Create(GWsUrl);
          if not GSess.IsReady then
            FailSetup('WebSocket CDP connect failed: ' + GSess.GetLastError);
        end;

        RunGateSuite(GSess, 'http://127.0.0.1:' + IntToStr(GOriginAPort));
        GSess := nil;
        LogOut(Format('RESULT checks=%d fails=%d elapsed_sec=%.1f',
          [GChecks, GFails, GTimer.ElapsedMilliseconds / 1000.0]));
        if GFails = 0 then
          LogOut(Format('DA004 HyperV web-epoch gate: PASS %d/%d', [GChecks, GChecks]))
        else
          LogOut(Format('DA004 HyperV web-epoch gate: FAIL %d/%d', [GFails, GChecks]));
        ExitCode := GFails;
      finally
        GSess := nil;
        if GPi.hProcess <> 0 then
        begin
          TerminateProcess(GPi.hProcess, 0);
          WaitForSingleObject(GPi.hProcess, 5000);
          CloseHandle(GPi.hProcess);
        end;
        if GPi.hThread <> 0 then
          CloseHandle(GPi.hThread);
        WSACleanup;
      end;
    except
      on E: Exception do
      begin
        LogOut('FATAL ' + E.ClassName + ': ' + E.Message);
        ExitCode := 99;
      end;
    end;
  finally
    if GDoneFile <> '' then
    try
      TFile.WriteAllText(GDoneFile, IntToStr(ExitCode), TEncoding.ASCII);
    except
    end;
    GServerA.Free;
    GServerB.Free;
    GHandler.Free;
    GOutLog.Free;
  end;
end.
