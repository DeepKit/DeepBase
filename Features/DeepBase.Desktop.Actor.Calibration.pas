unit DeepBase.Desktop.Actor.Calibration;

{ ============================================================================
  DeepBase.Desktop.Actor.Calibration - 现场校准存储(DELETE)、先验变换与快照V2
  约束：<= 600 行；零 Vcl/FMX/Browser/LLM 依赖；grlCommit/Destructive/WebDom 零放宽。
  ============================================================================ }

interface

uses
  System.SysUtils, System.Classes, System.Types, System.Math, System.IOUtils,
  System.DateUtils, System.JSON, Winapi.Windows,
  FireDAC.Comp.Client, FireDAC.Stan.Def, FireDAC.Stan.Param,
  FireDAC.Phys.SQLite, FireDAC.Phys.SQLiteDef,
  DeepBase.Crypto.Hash, DeepBase.Crypto.JCS, DeepBase.Desktop.Actor.Types,
  DeepBase.Desktop.Actor.Binding, DeepBase.Desktop.Actor.ProfileStore;

type
  TGuiAnchorCorner = (acTopLeft, acTopRight, acBottomLeft, acBottomRight);
  TGuiCalibrationLeaseMode = (clmLogonSession, clmShift12h);
  TGuiCalibrationLoadStatus = (clsNotFound, clsActive, clsRevokedOrExpired, clsErrorFailClosed);

  TGuiCalibrationLease = record
    DbInstanceGuid, LeaseId, ConsumerId, PublisherNs, SlotKey, ProfileKey, ProfileSha256, ControlKey: string;
    ScreenScopeKey, ScopeKey, LogonLuidHex, State, RowSha256: string;
    LeaseRev, ProfileGeneration: Int64;
    AnchorCorner: TGuiAnchorCorner;
    BaseClientW, BaseClientH, OffsetDx, OffsetDy, LayoutToleranceOverridePx: Integer;
    AllowSizeOrDpiRelax: Boolean;
    LeaseMode: TGuiCalibrationLeaseMode;
    ExpiresAtUtc: TDateTime;
  end;

  TEffectiveActionSnapshot = record
    ConsumerId, ActionId, PublisherNs, SlotKey, ProfileKey, ProfileSha256, ControlKey, MatchedOcrLabel: string;
    DbInstanceGuid, LeaseId, LeaseRowSha256, ScreenScopeKey, GuardSpecSha256, ReleaseBindingSha256: string;
    ActionMode, InputMethod, PayloadSha256, EnvHash, ScopeHashV2: string;
    ProfileGen, BindingGen, LeaseRev, TombstoneMaxRev: Int64;
    HasCalibrationLease: Boolean;
    GeometryOrigin: TGuiGeometryOrigin;
    ExpectedRectEffective: TGuiRectRel;
    ConfirmedLocatedRectPx, OuterWindowRectPx, ClientScreenRectPx, VisibleFrameRectPx: TRect;
    ConfirmedClickPointPx: TPoint;
    FrameRootHwnd, GeometryHwnd: HWND;
    MonitorDpiPct: Integer;
  end;

  TGuiCalibrationStore = class
  private
    FCalibrationDbPath, FConsumerDbPath: string;
    function OpenCalConn(AReadOnly: Boolean): TFDConnection;
    function LoadLeaseRow(LQ: TFDQuery; out ALease: TGuiCalibrationLease): Boolean;
    function TryLoadActiveLeaseCore(const AWhereCol, AWhereVal, ACurrentLogonLuidHex: string; ANowUtc: TDateTime;
      out ALease: TGuiCalibrationLease; out ATombstoneMaxRev: Int64; out AErr: string): TGuiCalibrationLoadStatus;
    function OpenConsumerReadOnly(out AErr: string): TFDConnection;
    function NewQuery(AConn: TFDConnection): TFDQuery;
  public
    class function DefaultCalibrationDbPath(const AConsumerId: string): string;
    constructor Create(const ACalibrationDbPath, AConsumerDbPath: string);
    procedure EnsureSchema;
    function GetDbInstanceGuid(out AGuid: string): Boolean;
    function TrySaveLease(var ALease: TGuiCalibrationLease; AExpectedRev: Int64;
      ANowUtc: TDateTime; out AErr: string): Boolean;
    procedure WriteRevocationTombstone(const ADbInstanceGuid, ALeaseId, AScopeKey: string;
      ARevokedUpToRev: Int64; const AReason: string; ANowUtc: TDateTime);
    function QueryTombstoneMaxRev(const ADbInstanceGuid, ALeaseId: string;
      out AMaxRevokedRev: Int64; out AErr: string): Boolean;
    function TryLoadActiveLease(const AScopeKey, ACurrentLogonLuidHex: string; ANowUtc: TDateTime;
      out ALease: TGuiCalibrationLease; out ATombstoneMaxRev: Int64; out AErr: string): TGuiCalibrationLoadStatus;
    function VerifySnapshotUnchanged(const ASnap: TEffectiveActionSnapshot;
      const ACurrentLogonLuidHex: string; ANowUtc: TDateTime; out AErr: string): Boolean;
    function TryLoadActiveLeaseById(const ALeaseId, ACurrentLogonLuidHex: string; ANowUtc: TDateTime;
      out ALease: TGuiCalibrationLease; out ATombstoneMaxRev: Int64; out AErr: string): TGuiCalibrationLoadStatus;
    property CalibrationDbPath: string read FCalibrationDbPath;
    property ConsumerDbPath: string read FConsumerDbPath;
  end;

function RecommendAnchorCorner(const AExpectedRel: TGuiRectRel; AClientW, AClientH: Integer): TGuiAnchorCorner;
function MakeCalibrationScopeKey(const AConsumerId, AProfileKey: string; AProfileGen: Int64;
  const AControlKey, AScreenScopeKey: string): string;
function MakeCalibrationScopeKeyEx(const AConsumerId, APublisherNs, ASlotKey, AProfileKey: string;
  AProfileGen: Int64; const AProfileSha256, AControlKey, AScreenScopeKey: string): string;
function ComputeLeaseRowSha256(const ALease: TGuiCalibrationLease): string;
function ComputeGuardSpecSha256(const AGuards: TArray<TGuiGuardRoiSpec>): string;
function ComputeScopeHashV2(const ASnap: TEffectiveActionSnapshot): string;
function FormatEhaiScopeSlotV2(const AScopeHashV2: string): string;
function IsControlCalibrationEligible(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; out AReason: string): Boolean;
function IsSizeOrDpiLeaseExemptionAllowed(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const ALease: TGuiCalibrationLease; AHasLease: Boolean): Boolean;
function ApplyCalibrationPrior(const AProfile: TGuiProfileBundle; const AControl: TGuiControlSpec;
  const ALease: TGuiCalibrationLease; ACurrentClientW, ACurrentClientH: Integer;
  out AEffectiveControl: TGuiControlSpec; out AOffX, AOffY: Integer; out AReason: string): TGuiGateVerdict;
function VerifyConfirmedPointTolerance(const ASnap: TEffectiveActionSnapshot;
  const ANewPointPx: TPoint; ALayoutTolerancePx: Integer): Boolean;
function GetNormalizedLogonLuidHex: string;

implementation

const
  SQL_CAL_SCHEMA =
    'CREATE TABLE IF NOT EXISTS gui_calibration_meta (singleton_id INTEGER PRIMARY KEY CHECK (singleton_id = 1), db_instance_guid TEXT NOT NULL, created_at_utc TEXT NOT NULL);' +
    'CREATE TABLE IF NOT EXISTS gui_calibration_leases (scope_key TEXT PRIMARY KEY, db_instance_guid TEXT NOT NULL, lease_id TEXT NOT NULL UNIQUE, lease_rev INTEGER NOT NULL CHECK (lease_rev > 0),' +
    'consumer_id TEXT NOT NULL, publisher_ns TEXT NOT NULL DEFAULT '''', slot_key TEXT NOT NULL DEFAULT '''', profile_key TEXT NOT NULL, profile_generation INTEGER NOT NULL, profile_sha256 TEXT NOT NULL DEFAULT '''', control_key TEXT NOT NULL, screen_scope_key TEXT NOT NULL, anchor_corner INTEGER NOT NULL,' +
    'base_client_w INTEGER NOT NULL, base_client_h INTEGER NOT NULL, offset_dx INTEGER NOT NULL, offset_dy INTEGER NOT NULL, layout_tolerance_override_px INTEGER NOT NULL DEFAULT 0,' +
    'allow_size_or_dpi_relax INTEGER NOT NULL DEFAULT 0 CHECK (allow_size_or_dpi_relax IN (0,1)), lease_mode INTEGER NOT NULL, logon_luid_hex TEXT NOT NULL, expires_at_utc TEXT NOT NULL,' +
    'state TEXT NOT NULL, row_sha256 TEXT NOT NULL, updated_at_utc TEXT NOT NULL);' +
    'CREATE UNIQUE INDEX IF NOT EXISTS idx_gui_cal_lease_id ON gui_calibration_leases(lease_id)';

function InvFmt: TFormatSettings;
begin
  Result := TFormatSettings.Create; Result.DateSeparator := '-'; Result.TimeSeparator := ':';
  Result.ShortDateFormat := 'yyyy-mm-dd'; Result.ShortTimeFormat := 'hh:nn:ss'; Result.DecimalSeparator := '.';
end;
function UtcToStr(AUtc: TDateTime): string;
begin Result := FormatDateTime('yyyy-mm-dd"T"hh:nn:ss', AUtc, InvFmt) + 'Z'; end;
function StrToUtc(const AText: string): TDateTime;
var S: string;
begin
  Result := 0; S := Trim(AText); if S = '' then Exit;
  if S.EndsWith('Z') then S := Copy(S, 1, Length(S) - 1);
  if not TryStrToDateTime(StringReplace(S, 'T', ' ', []), Result, InvFmt) then Result := 0;
end;
function SanitizeSegment(const AVal: string): string;
var I: Integer; C: Char;
begin
  Result := '';
  for I := 1 to Length(AVal) do begin C := AVal[I]; if CharInSet(C, ['a'..'z', 'A'..'Z', '0'..'9', '-', '_', '.']) then Result := Result + C else Result := Result + '_'; end;
  if Result = '' then Result := 'default';
end;
function RectInBounds(const AR: TGuiRectRel; AW, AH: Integer): Boolean;
begin Result := (AR.W > 0) and (AR.H > 0) and (AR.X >= 0) and (AR.Y >= 0) and (AR.X + AR.W <= AW) and (AR.Y + AR.H <= AH); end;

function RecommendAnchorCorner(const AExpectedRel: TGuiRectRel; AClientW, AClientH: Integer): TGuiAnchorCorner;
var LCx, LCy: Double; LDists: array[TGuiAnchorCorner] of Double; LC, LBest: TGuiAnchorCorner;
begin
  LCx := AExpectedRel.X + AExpectedRel.W / 2.0; LCy := AExpectedRel.Y + AExpectedRel.H / 2.0;
  LDists[acTopLeft] := Sqr(LCx) + Sqr(LCy);
  LDists[acTopRight] := Sqr(AClientW - LCx) + Sqr(LCy);
  LDists[acBottomLeft] := Sqr(LCx) + Sqr(AClientH - LCy);
  LDists[acBottomRight] := Sqr(AClientW - LCx) + Sqr(AClientH - LCy);
  LBest := acTopLeft;
  for LC := Succ(Low(TGuiAnchorCorner)) to High(TGuiAnchorCorner) do
    if LDists[LC] < LDists[LBest] then LBest := LC;
  Result := LBest;
end;

function MakeCalibrationScopeKeyEx(const AConsumerId, APublisherNs, ASlotKey, AProfileKey: string;
  AProfileGen: Int64; const AProfileSha256, AControlKey, AScreenScopeKey: string): string;
begin Result := EncodeCalibrationScopeJcs(AConsumerId, APublisherNs, ASlotKey, AProfileKey, AProfileGen, AProfileSha256, AControlKey, AScreenScopeKey); end;
function MakeCalibrationScopeKey(const AConsumerId, AProfileKey: string; AProfileGen: Int64;
  const AControlKey, AScreenScopeKey: string): string;
begin Result := EncodeCalibrationScopeJcs(AConsumerId, '', '', AProfileKey, AProfileGen, '', AControlKey, AScreenScopeKey); end;
function CanonicalLeaseScopeKey(const ALease: TGuiCalibrationLease): string;
begin Result := EncodeCalibrationScopeJcs(ALease.ConsumerId, ALease.PublisherNs, ALease.SlotKey, ALease.ProfileKey, ALease.ProfileGeneration, ALease.ProfileSha256, ALease.ControlKey, ALease.ScreenScopeKey); end;
function HasValidLeaseIdentity(const ALease: TGuiCalibrationLease): Boolean;
begin Result := (Trim(ALease.ConsumerId) <> '') and (Trim(ALease.ProfileKey) <> '') and (ALease.ProfileGeneration > 0) and (Trim(ALease.ControlKey) <> '') and (Trim(ALease.ScreenScopeKey) <> '') and (ALease.ScopeKey = CanonicalLeaseScopeKey(ALease)); end;
function ComputeLeaseRowSha256(const ALease: TGuiCalibrationLease): string;
var O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.AddPair('relax', TJSONBool.Create(ALease.AllowSizeOrDpiRelax)); O.AddPair('ac', TJSONNumber.Create(Ord(ALease.AnchorCorner)));
    O.AddPair('bh', TJSONNumber.Create(ALease.BaseClientH)); O.AddPair('bw', TJSONNumber.Create(ALease.BaseClientW));
    O.AddPair('cid', ALease.ConsumerId); O.AddPair('ck', ALease.ControlKey); O.AddPair('dg', ALease.DbInstanceGuid);
    O.AddPair('exp', UtcToStr(ALease.ExpiresAtUtc)); O.AddPair('tol', TJSONNumber.Create(ALease.LayoutToleranceOverridePx));
    O.AddPair('lid', ALease.LeaseId); O.AddPair('lm', TJSONNumber.Create(Ord(ALease.LeaseMode))); O.AddPair('rev', TJSONNumber.Create(ALease.LeaseRev));
    O.AddPair('luid', ALease.LogonLuidHex); O.AddPair('dx', TJSONNumber.Create(ALease.OffsetDx)); O.AddPair('dy', TJSONNumber.Create(ALease.OffsetDy));
    O.AddPair('pg', TJSONNumber.Create(ALease.ProfileGeneration)); O.AddPair('pk', ALease.ProfileKey); O.AddPair('psha', LowerCase(ALease.ProfileSha256));
    O.AddPair('pns', ALease.PublisherNs); O.AddPair('ssk', ALease.ScreenScopeKey); O.AddPair('sk', ALease.ScopeKey); O.AddPair('slt', ALease.SlotKey); O.AddPair('st', ALease.State);
    Result := ComputeJcsObjectSha256(O);
  finally O.Free; end;
end;
function ComputeGuardSpecSha256(const AGuards: TArray<TGuiGuardRoiSpec>): string;
begin Result := EncodeGuardSpecJcsSha256(AGuards); end;
function ComputeScopeHashV2(const ASnap: TEffectiveActionSnapshot): string;
var O: TJSONObject;
begin
  O := TJSONObject.Create;
  try
    O.AddPair('v', TJSONNumber.Create(2)); O.AddPair('aid', ASnap.ActionId); O.AddPair('am', ASnap.ActionMode); O.AddPair('bg', TJSONNumber.Create(ASnap.BindingGen));
    O.AddPair('cli', Format('%d,%d,%d,%d', [ASnap.ClientScreenRectPx.Left, ASnap.ClientScreenRectPx.Top, ASnap.ClientScreenRectPx.Right, ASnap.ClientScreenRectPx.Bottom]));
    O.AddPair('cid', ASnap.ConsumerId); O.AddPair('ck', ASnap.ControlKey); O.AddPair('dg', ASnap.DbInstanceGuid); O.AddPair('eh', ASnap.EnvHash);
    O.AddPair('exp', Format('%d,%d,%d,%d', [ASnap.ExpectedRectEffective.X, ASnap.ExpectedRectEffective.Y, ASnap.ExpectedRectEffective.W, ASnap.ExpectedRectEffective.H]));
    O.AddPair('fh', TJSONNumber.Create(Int64(NativeUInt(ASnap.FrameRootHwnd)))); O.AddPair('gh', TJSONNumber.Create(Int64(NativeUInt(ASnap.GeometryHwnd))));
    O.AddPair('go', GuiGeometryOriginToStr(ASnap.GeometryOrigin)); O.AddPair('gs', ASnap.GuardSpecSha256); O.AddPair('im', ASnap.InputMethod);
    O.AddPair('lid', ASnap.LeaseId); O.AddPair('lr', TJSONNumber.Create(ASnap.LeaseRev)); O.AddPair('ls', ASnap.LeaseRowSha256);
    O.AddPair('md', TJSONNumber.Create(ASnap.MonitorDpiPct)); O.AddPair('out', Format('%d,%d,%d,%d', [ASnap.OuterWindowRectPx.Left, ASnap.OuterWindowRectPx.Top, ASnap.OuterWindowRectPx.Right, ASnap.OuterWindowRectPx.Bottom]));
    O.AddPair('ps', ASnap.PayloadSha256); O.AddPair('pg', TJSONNumber.Create(ASnap.ProfileGen)); O.AddPair('pk', ASnap.ProfileKey);
    O.AddPair('psha', LowerCase(ASnap.ProfileSha256)); O.AddPair('pns', ASnap.PublisherNs); O.AddPair('rb', ASnap.ReleaseBindingSha256);
    O.AddPair('ss', ASnap.ScreenScopeKey); O.AddPair('sk', ASnap.SlotKey);
    O.AddPair('vis', Format('%d,%d,%d,%d', [ASnap.VisibleFrameRectPx.Left, ASnap.VisibleFrameRectPx.Top, ASnap.VisibleFrameRectPx.Right, ASnap.VisibleFrameRectPx.Bottom]));
    Result := ComputeJcsObjectSha256(O);
  finally O.Free; end;
end;

function FormatEhaiScopeSlotV2(const AScopeHashV2: string): string;
begin
  Result := 'gui_scope_v2:' + AScopeHashV2;
end;

function IsControlCalibrationEligible(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; out AReason: string): Boolean;
begin
  Result := False; AReason := '';
  if (AProfile.AbiMajor <> 1) or (AProfile.AbiMinor < 1) then begin AReason := 'abi < 1.1 forbidden'; Exit; end;
  if AProfile.GeometryOrigin = ggoUnknownLegacy then begin AReason := 'legacy geometry_origin'; Exit; end;
  if AControl.RiskLevel in [grlCommit, grlDestructive] then begin AReason := 'high risk control forbidden'; Exit; end;
  if AControl.LocatorKind = glkWebDom then begin AReason := 'web_dom excluded from coordinate calibration'; Exit; end;
  if not AControl.ExpectedRectRel.IsSet then begin AReason := 'empty expected_rect_rel'; Exit; end;
  Result := True;
end;

function IsSizeOrDpiLeaseExemptionAllowed(const AProfile: TGuiProfileBundle;
  const AControl: TGuiControlSpec; const ALease: TGuiCalibrationLease; AHasLease: Boolean): Boolean;
var LR: string;
begin
  Result := AHasLease and ALease.AllowSizeOrDpiRelax and (ALease.State = 'active')
    and IsControlCalibrationEligible(AProfile, AControl, LR);
end;

function DeepCopyControl(const ASrc: TGuiControlSpec): TGuiControlSpec;
var I: Integer;
begin
  Result := ASrc;
  Result.ExpectedLabels := Copy(ASrc.ExpectedLabels);
  Result.WebFramePath := Copy(ASrc.WebFramePath);
  Result.WebShadowHosts := Copy(ASrc.WebShadowHosts);
  SetLength(Result.GuardRois, Length(ASrc.GuardRois));
  for I := 0 to High(ASrc.GuardRois) do
  begin
    Result.GuardRois[I] := ASrc.GuardRois[I];
    Result.GuardRois[I].ExcludeRects := Copy(ASrc.GuardRois[I].ExcludeRects);
  end;
end;

function ApplyCalibrationPrior(const AProfile: TGuiProfileBundle; const AControl: TGuiControlSpec;
  const ALease: TGuiCalibrationLease; ACurrentClientW, ACurrentClientH: Integer;
  out AEffectiveControl: TGuiControlSpec; out AOffX, AOffY: Integer; out AReason: string): TGuiGateVerdict;
var LAnchorDx, LAnchorDy, LMaxX, LMaxY, I, J: Integer; LFollow: Boolean;
begin
  AEffectiveControl := DeepCopyControl(AControl); AOffX := 0; AOffY := 0; AReason := '';
  if not IsControlCalibrationEligible(AProfile, AControl, AReason) then Exit(gvCalibrationRejected);
  if (ALease.BaseClientW <= 0) or (ALease.BaseClientH <= 0) or (ACurrentClientW <= 0) or (ACurrentClientH <= 0) then
  begin AReason := 'invalid client dimensions'; Exit(gvCalibrationRejected); end;
  case ALease.AnchorCorner of
    acTopRight: begin LAnchorDx := ACurrentClientW - ALease.BaseClientW; LAnchorDy := 0; end;
    acBottomLeft: begin LAnchorDx := 0; LAnchorDy := ACurrentClientH - ALease.BaseClientH; end;
    acBottomRight: begin LAnchorDx := ACurrentClientW - ALease.BaseClientW; LAnchorDy := ACurrentClientH - ALease.BaseClientH; end;
  else begin LAnchorDx := 0; LAnchorDy := 0; end;
  end;
  AOffX := LAnchorDx + ALease.OffsetDx; AOffY := LAnchorDy + ALease.OffsetDy;
  LMaxX := Min(160, ALease.BaseClientW div 4); LMaxY := Min(160, ALease.BaseClientH div 4);
  if AProfile.MaxCalibrationShiftPx > 0 then
  begin LMaxX := Min(LMaxX, AProfile.MaxCalibrationShiftPx); LMaxY := Min(LMaxY, AProfile.MaxCalibrationShiftPx); end;
  if (Abs(AOffX) > LMaxX) or (Abs(AOffY) > LMaxY) then
  begin AReason := 'calibration total shift exceeds bound'; Exit(gvCalibrationRejected); end;
  Inc(AEffectiveControl.ExpectedRectRel.X, AOffX); Inc(AEffectiveControl.ExpectedRectRel.Y, AOffY);
  if not RectInBounds(AEffectiveControl.ExpectedRectRel, ACurrentClientW, ACurrentClientH) then
  begin AReason := 'calibrated expected rect out of bounds'; Exit(gvCalibrationRejected); end;
  // 删除 24px 启发式平移：仅显式 follow_control 平移，全部守卫项统一做越界校验。
  for I := 0 to High(AEffectiveControl.GuardRois) do
  begin
    LFollow := SameText(AEffectiveControl.GuardRois[I].AnchorMode, 'follow_control');
    if LFollow then begin Inc(AEffectiveControl.GuardRois[I].RectRel.X, AOffX); Inc(AEffectiveControl.GuardRois[I].RectRel.Y, AOffY); end;
    if not RectInBounds(AEffectiveControl.GuardRois[I].RectRel, ACurrentClientW, ACurrentClientH) then
    begin AReason := 'guard roi out of bounds'; Exit(gvCalibrationRejected); end;
    for J := 0 to High(AEffectiveControl.GuardRois[I].ExcludeRects) do
    begin
      if LFollow then begin Inc(AEffectiveControl.GuardRois[I].ExcludeRects[J].X, AOffX); Inc(AEffectiveControl.GuardRois[I].ExcludeRects[J].Y, AOffY); end;
      if not RectInBounds(AEffectiveControl.GuardRois[I].ExcludeRects[J], ACurrentClientW, ACurrentClientH) then
      begin AReason := 'guard exclude out of bounds'; Exit(gvCalibrationRejected); end;
    end;
  end;
  if ALease.LayoutToleranceOverridePx > 0 then
    AEffectiveControl.LayoutTolerancePx := ALease.LayoutToleranceOverridePx;
  Result := gvOk;
end;

function VerifyConfirmedPointTolerance(const ASnap: TEffectiveActionSnapshot; const ANewPointPx: TPoint; ALayoutTolerancePx: Integer): Boolean;
var LMaxManhattan: Integer;
begin LMaxManhattan := Min(2, Max(0, ALayoutTolerancePx)); Result := PtInRect(ASnap.ConfirmedLocatedRectPx, ANewPointPx) and ((Abs(ANewPointPx.X - ASnap.ConfirmedClickPointPx.X) + Abs(ANewPointPx.Y - ASnap.ConfirmedClickPointPx.Y)) <= LMaxManhattan); end;
function LuidToUInt64(const ALuid: TLuid): UInt64;
begin Result := (UInt64(Cardinal(ALuid.HighPart)) shl 32) or UInt64(ALuid.LowPart); end;

function ReadTokenAuthLuid(AToken: THandle; out ALuidVal: UInt64): Boolean;
var LStats: TTokenStatistics; LRet: DWORD;
begin
  LStats := Default(TTokenStatistics); LRet := 0; ALuidVal := 0;
  Result := GetTokenInformation(AToken, TokenStatistics, @LStats, SizeOf(LStats), LRet);
  if Result then ALuidVal := LuidToUInt64(LStats.AuthenticationId);
end;

function GetNormalizedLogonLuidHex: string;
var LTok: THandle; LSelf, LLinkedVal: UInt64; LLinked: TTokenLinkedToken; LRet: DWORD;
begin
  Result := ''; LSelf := 0;
  if not OpenProcessToken(GetCurrentProcess, TOKEN_QUERY, LTok) then Exit;
  try
    if not ReadTokenAuthLuid(LTok, LSelf) then Exit;
    LLinked := Default(TTokenLinkedToken); LRet := 0;
    if GetTokenInformation(LTok, TokenLinkedToken, @LLinked, SizeOf(LLinked), LRet) and (THandle(LLinked.LinkedToken) <> 0) then
    try
      if ReadTokenAuthLuid(THandle(LLinked.LinkedToken), LLinkedVal) and (LLinkedVal < LSelf) then LSelf := LLinkedVal;
    finally CloseHandle(THandle(LLinked.LinkedToken)); end;
    Result := LowerCase(IntToHex(Int64(LSelf), 16));
  finally CloseHandle(LTok); end;
end;

{ TGuiCalibrationStore }

class function TGuiCalibrationStore.DefaultCalibrationDbPath(const AConsumerId: string): string;
var LRoot: string;
begin
  LRoot := GetEnvironmentVariable('LOCALAPPDATA');
  if LRoot = '' then LRoot := TPath.GetCachePath;
  Result := TPath.Combine(TPath.Combine(TPath.Combine(LRoot, 'DeepBase'), SanitizeSegment(AConsumerId)), 'gui_calibration.db');
end;

constructor TGuiCalibrationStore.Create(const ACalibrationDbPath, AConsumerDbPath: string);
begin inherited Create; FCalibrationDbPath := ACalibrationDbPath; FConsumerDbPath := AConsumerDbPath; end;
function TGuiCalibrationStore.NewQuery(AConn: TFDConnection): TFDQuery;
begin Result := TFDQuery.Create(nil); Result.Connection := AConn; end;

function TGuiCalibrationStore.OpenCalConn(AReadOnly: Boolean): TFDConnection;
var LLink: TFDPhysSQLiteDriverLink; LQ: TFDQuery; LDir: string;
begin
  if AReadOnly and (not TFile.Exists(FCalibrationDbPath)) then Exit(nil);
  if not AReadOnly then
  begin
    LDir := ExtractFileDir(FCalibrationDbPath);
    if (LDir <> '') and (not TDirectory.Exists(LDir)) then TDirectory.CreateDirectory(LDir);
  end;
  Result := TFDConnection.Create(nil);
  try
    LLink := TFDPhysSQLiteDriverLink.Create(Result); LLink.DriverID := 'SQLite';
    Result.DriverName := 'SQLite'; Result.Params.Database := FCalibrationDbPath;
    Result.Params.Add('JournalMode=DELETE'); Result.Params.Add('LockingMode=Normal');
    Result.Params.Add('Synchronous=Full'); Result.Params.Add('BusyTimeout=1500');
    if AReadOnly then Result.Params.Add('OpenMode=ReadOnly') else Result.Params.Add('OpenMode=CreateUTF8');
    Result.Connected := True;
    if AReadOnly then
    begin
      LQ := NewQuery(Result);
      try LQ.SQL.Text := 'PRAGMA query_only=ON'; LQ.ExecSQL; finally LQ.Free; end;
    end;
  except Result.Free; raise; end;
end;

function TGuiCalibrationStore.OpenConsumerReadOnly(out AErr: string): TFDConnection;
var LLink: TFDPhysSQLiteDriverLink; LQ: TFDQuery; LF: THandle; LHdr: array[0..19] of Byte;
begin
  Result := nil; AErr := '';
  if (FConsumerDbPath = '') or (not TFile.Exists(FConsumerDbPath)) then
  begin AErr := 'CONSUMER_DB_MISSING'; Exit; end;
  try
    Result := TFDConnection.Create(nil);
    LLink := TFDPhysSQLiteDriverLink.Create(Result); LLink.DriverID := 'SQLite';
    Result.DriverName := 'SQLite'; Result.Params.Database := FConsumerDbPath;
    Result.Params.Add('LockingMode=Normal'); Result.Params.Add('Synchronous=Full');
    Result.Params.Add('BusyTimeout=1500'); Result.Params.Add('OpenMode=ReadOnly');
    LF := FileOpen(FConsumerDbPath, fmOpenRead or fmShareDenyNone);
    if LF <> THandle(-1) then
    try
      if (FileRead(LF, LHdr, 20) = 20) and (LHdr[18] = 2) then Result.Params.Add('JournalMode=WAL');
    finally FileClose(LF); end;
    Result.Connected := True;
    LQ := NewQuery(Result);
    try LQ.SQL.Text := 'PRAGMA query_only=ON'; LQ.ExecSQL; finally LQ.Free; end;
  except
    on E: Exception do begin FreeAndNil(Result); AErr := E.Message; end;
  end;
end;

procedure TGuiCalibrationStore.EnsureSchema;
var LC: TFDConnection; LQ: TFDQuery; LGuid: string;
begin
  LC := OpenCalConn(False);
  try
    LQ := NewQuery(LC);
    try
      LQ.SQL.Text := SQL_CAL_SCHEMA; LQ.ExecSQL;
      LQ.SQL.Text := 'SELECT db_instance_guid FROM gui_calibration_meta WHERE singleton_id=1'; LQ.Open;
      if LQ.Eof then
      begin
        LQ.Close; LGuid := LowerCase(TGUID.NewGuid.ToString);
        LQ.SQL.Text := 'INSERT INTO gui_calibration_meta(singleton_id, db_instance_guid, created_at_utc) VALUES(1,:g,:t)';
        LQ.ParamByName('g').AsString := LGuid; LQ.ParamByName('t').AsString := UtcToStr(TTimeZone.Local.ToUniversalTime(Now));
        LQ.ExecSQL;
      end;
    finally LQ.Free; end;
  finally LC.Free; end;
end;

function TGuiCalibrationStore.GetDbInstanceGuid(out AGuid: string): Boolean;
var LC: TFDConnection; LQ: TFDQuery;
begin
  Result := False; AGuid := ''; LC := OpenCalConn(True);
  if LC = nil then Exit;
  try
    LQ := NewQuery(LC);
    try
      LQ.SQL.Text := 'SELECT db_instance_guid FROM gui_calibration_meta WHERE singleton_id=1'; LQ.Open;
      if not LQ.Eof then begin AGuid := LQ.Fields[0].AsString; Result := AGuid <> ''; end;
    finally LQ.Free; end;
  finally LC.Free; end;
end;

function ValidateLeaseExpiry(const ALease: TGuiCalibrationLease; ANowUtc: TDateTime; AOnSave: Boolean; out AErr: string): Boolean;
begin
  AErr := ''; Result := False;
  if ALease.LeaseMode = clmShift12h then begin
    if not (ALease.ExpiresAtUtc > 0) then begin AErr := 'SHIFT_EXPIRY_REQUIRED'; Exit; end;
    if (AOnSave and (ALease.ExpiresAtUtc <= ANowUtc)) or ((not AOnSave) and (ANowUtc > ALease.ExpiresAtUtc)) then begin AErr := 'LEASE_EXPIRED'; Exit; end;
    if not (ALease.ExpiresAtUtc <= IncHour(ANowUtc, 12)) then begin AErr := 'SHIFT_EXPIRY_EXCEEDS_12H'; Exit; end;
  end else begin
    if Trim(ALease.LogonLuidHex) = '' then begin AErr := 'LOGON_LUID_REQUIRED'; Exit; end;
    if (ALease.ExpiresAtUtc > 0) and ((AOnSave and (ALease.ExpiresAtUtc <= ANowUtc)) or ((not AOnSave) and (ANowUtc > ALease.ExpiresAtUtc))) then begin AErr := 'LEASE_EXPIRED'; Exit; end;
  end;
  Result := True;
end;

function TGuiCalibrationStore.TrySaveLease(var ALease: TGuiCalibrationLease;
  AExpectedRev: Int64; ANowUtc: TDateTime; out AErr: string): Boolean;
var LC: TFDConnection; LQ: TFDQuery; LCurRev: Int64; LCurId, LCurGuid, LGuid: string; LInTx: Boolean;
begin
  Result := False; AErr := ''; LInTx := False;
  if not ValidateLeaseExpiry(ALease, ANowUtc, True, AErr) then Exit;
  if (ALease.LeaseId <> '') and (Trim(ALease.LeaseId) <> ALease.LeaseId) then begin AErr := 'LEASE_ID_INVALID'; Exit; end;
  if not HasValidLeaseIdentity(ALease) then begin AErr := 'SCOPE_KEY_MISMATCH'; Exit; end;
  LC := OpenCalConn(False);
  try
    LQ := NewQuery(LC);
    try
      LQ.SQL.Text := 'BEGIN IMMEDIATE'; LQ.ExecSQL; LInTx := True;
      LQ.SQL.Text := 'SELECT db_instance_guid FROM gui_calibration_meta WHERE singleton_id=1'; LQ.Open;
      if LQ.Eof or (Trim(LQ.Fields[0].AsString) = '') then begin AErr := 'CALIBRATION_META_MISSING'; Exit; end;
      LGuid := LQ.Fields[0].AsString; LQ.Close;
      if ((AExpectedRev > 0) or (ALease.DbInstanceGuid <> '')) and (ALease.DbInstanceGuid <> LGuid) then begin AErr := 'CAS_DB_INSTANCE_MISMATCH'; Exit; end;
      LQ.SQL.Text := 'SELECT db_instance_guid, lease_id, lease_rev FROM gui_calibration_leases WHERE scope_key=:sk';
      LQ.ParamByName('sk').AsString := ALease.ScopeKey; LQ.Open;
      if LQ.Eof then begin
        if AExpectedRev <> 0 then begin AErr := 'CAS_REV_CONFLICT'; Exit; end;
        LCurRev := 0; if ALease.LeaseId = '' then LCurId := LowerCase(TGUID.NewGuid.ToString) else LCurId := ALease.LeaseId;
      end else begin
        LCurGuid := LQ.FieldByName('db_instance_guid').AsString; LCurId := LQ.FieldByName('lease_id').AsString; LCurRev := LQ.FieldByName('lease_rev').AsLargeInt;
        if LCurGuid <> LGuid then begin AErr := 'CAS_DB_INSTANCE_MISMATCH'; Exit; end;
        if ((AExpectedRev > 0) or (ALease.LeaseId <> '')) and (ALease.LeaseId <> LCurId) then begin AErr := 'CAS_LEASE_ID_MISMATCH'; Exit; end;
        if LCurRev <> AExpectedRev then begin AErr := 'CAS_REV_CONFLICT'; Exit; end;
      end;
      LQ.Close; LQ.SQL.Text := 'SELECT 1 FROM gui_calibration_leases WHERE lease_id=:lid AND scope_key<>:sk';
      LQ.ParamByName('lid').AsString := LCurId; LQ.ParamByName('sk').AsString := ALease.ScopeKey; LQ.Open;
      if not LQ.Eof then begin AErr := 'CAS_LEASE_ID_CONFLICT'; Exit; end;
      LQ.Close; ALease.DbInstanceGuid := LGuid; ALease.LeaseId := LCurId; ALease.LeaseRev := LCurRev + 1;
      if ALease.State = '' then ALease.State := 'active'; ALease.RowSha256 := ComputeLeaseRowSha256(ALease);
      if LCurRev = 0 then
        LQ.SQL.Text := 'INSERT INTO gui_calibration_leases(scope_key,db_instance_guid,lease_id,lease_rev,consumer_id,' +
          'publisher_ns,slot_key,profile_key,profile_generation,profile_sha256,control_key,screen_scope_key,anchor_corner,base_client_w,base_client_h,' +
          'offset_dx,offset_dy,layout_tolerance_override_px,allow_size_or_dpi_relax,lease_mode,logon_luid_hex,' +
          'expires_at_utc,state,row_sha256,updated_at_utc) VALUES(:sk,:dg,:lid,:rev,:cid,:pns,:slt,:pk,:pg,:psha,:ck,:ssk,:ac,:bw,:bh,' +
          ':dx,:dy,:tol,:rel,:lm,:luid,:exp,:st,:sha,:upd)'
      else begin
        LQ.SQL.Text := 'UPDATE gui_calibration_leases SET db_instance_guid=:dg,lease_id=:lid,lease_rev=:rev,' +
          'consumer_id=:cid,publisher_ns=:pns,slot_key=:slt,profile_key=:pk,profile_generation=:pg,profile_sha256=:psha,control_key=:ck,screen_scope_key=:ssk,' +
          'anchor_corner=:ac,base_client_w=:bw,base_client_h=:bh,offset_dx=:dx,offset_dy=:dy,' +
          'layout_tolerance_override_px=:tol,allow_size_or_dpi_relax=:rel,lease_mode=:lm,logon_luid_hex=:luid,' +
          'expires_at_utc=:exp,state=:st,row_sha256=:sha,updated_at_utc=:upd WHERE scope_key=:sk AND db_instance_guid=:dg AND lease_id=:lid AND lease_rev=:exp_rev';
        LQ.ParamByName('exp_rev').AsLargeInt := AExpectedRev;
      end;
      LQ.ParamByName('sk').AsString := ALease.ScopeKey; LQ.ParamByName('dg').AsString := ALease.DbInstanceGuid; LQ.ParamByName('lid').AsString := ALease.LeaseId; LQ.ParamByName('rev').AsLargeInt := ALease.LeaseRev;
      LQ.ParamByName('cid').AsString := ALease.ConsumerId; LQ.ParamByName('pns').AsString := ALease.PublisherNs; LQ.ParamByName('slt').AsString := ALease.SlotKey;
      LQ.ParamByName('pk').AsString := ALease.ProfileKey; LQ.ParamByName('pg').AsLargeInt := ALease.ProfileGeneration; LQ.ParamByName('psha').AsString := LowerCase(ALease.ProfileSha256); LQ.ParamByName('ck').AsString := ALease.ControlKey;
      LQ.ParamByName('ssk').AsString := ALease.ScreenScopeKey; LQ.ParamByName('ac').AsInteger := Ord(ALease.AnchorCorner); LQ.ParamByName('bw').AsInteger := ALease.BaseClientW; LQ.ParamByName('bh').AsInteger := ALease.BaseClientH;
      LQ.ParamByName('dx').AsInteger := ALease.OffsetDx; LQ.ParamByName('dy').AsInteger := ALease.OffsetDy; LQ.ParamByName('tol').AsInteger := ALease.LayoutToleranceOverridePx; LQ.ParamByName('rel').AsInteger := Ord(ALease.AllowSizeOrDpiRelax);
      LQ.ParamByName('lm').AsInteger := Ord(ALease.LeaseMode); LQ.ParamByName('luid').AsString := ALease.LogonLuidHex; LQ.ParamByName('exp').AsString := UtcToStr(ALease.ExpiresAtUtc); LQ.ParamByName('st').AsString := ALease.State;
      LQ.ParamByName('sha').AsString := ALease.RowSha256; LQ.ParamByName('upd').AsString := UtcToStr(ANowUtc);
      LQ.ExecSQL; if (LCurRev > 0) and (LQ.RowsAffected <> 1) then begin AErr := 'CAS_REV_CONFLICT'; Exit; end;
      LQ.SQL.Text := 'COMMIT'; LQ.ExecSQL; LInTx := False; Result := True;
    finally if LInTx then try LQ.Close; LQ.SQL.Text := 'ROLLBACK'; LQ.ExecSQL; except end; LQ.Free; end;
  finally LC.Free; end;
end;

procedure TGuiCalibrationStore.WriteRevocationTombstone(const ADbInstanceGuid, ALeaseId, AScopeKey: string;
  ARevokedUpToRev: Int64; const AReason: string; ANowUtc: TDateTime);
var LC: TFDConnection; LLink: TFDPhysSQLiteDriverLink; LQ: TFDQuery;
begin
  LC := TFDConnection.Create(nil);
  try
    LLink := TFDPhysSQLiteDriverLink.Create(LC); LLink.DriverID := 'SQLite';
    LC.DriverName := 'SQLite'; LC.Params.Database := FConsumerDbPath;
    LC.Params.Add('OpenMode=CreateUTF8'); LC.Params.Add('JournalMode=WAL');
    LC.Params.Add('LockingMode=Normal'); LC.Params.Add('Synchronous=Full'); LC.Params.Add('BusyTimeout=1500');
    LC.Connected := True;
    LQ := NewQuery(LC);
    try
      LQ.SQL.Text := 'INSERT OR REPLACE INTO gui_calibration_revocations(db_instance_guid,lease_id,scope_key,' +
        'revoked_up_to_rev,reason,created_at_utc) VALUES(:dg,:lid,:sk,:rev,:r,:t)';
      LQ.ParamByName('dg').AsString := ADbInstanceGuid; LQ.ParamByName('lid').AsString := ALeaseId;
      LQ.ParamByName('sk').AsString := AScopeKey; LQ.ParamByName('rev').AsLargeInt := ARevokedUpToRev;
      LQ.ParamByName('r').AsString := AReason; LQ.ParamByName('t').AsString := UtcToStr(ANowUtc);
      LQ.ExecSQL;
    finally LQ.Free; end;
  finally LC.Free; end;
end;

function TGuiCalibrationStore.QueryTombstoneMaxRev(const ADbInstanceGuid, ALeaseId: string;
  out AMaxRevokedRev: Int64; out AErr: string): Boolean;
var LC: TFDConnection; LQ: TFDQuery;
begin
  Result := False; AMaxRevokedRev := -1; AErr := '';
  LC := OpenConsumerReadOnly(AErr);
  if LC = nil then Exit;
  try
    try
      LQ := NewQuery(LC);
      try
        LQ.SQL.Text := 'SELECT 1 FROM sqlite_master WHERE type=''table'' AND name=''gui_calibration_revocations''';
        LQ.Open; if LQ.Eof then begin AErr := 'REVOCATIONS_TABLE_MISSING'; Exit; end; LQ.Close;
        LQ.SQL.Text := 'SELECT COALESCE(MAX(revoked_up_to_rev), -1) FROM gui_calibration_revocations WHERE db_instance_guid=:dg AND lease_id=:lid';
        LQ.ParamByName('dg').AsString := ADbInstanceGuid; LQ.ParamByName('lid').AsString := ALeaseId;
        LQ.Open; AMaxRevokedRev := LQ.Fields[0].AsLargeInt; LQ.Close; Result := True;
      finally LQ.Free; end;
    except on E: Exception do AErr := E.Message; end;
  finally LC.Free; end;
end;

function TGuiCalibrationStore.LoadLeaseRow(LQ: TFDQuery; out ALease: TGuiCalibrationLease): Boolean;
begin
  ALease := Default(TGuiCalibrationLease); Result := not LQ.Eof; if not Result then Exit;
  ALease.ScopeKey := LQ.FieldByName('scope_key').AsString; ALease.DbInstanceGuid := LQ.FieldByName('db_instance_guid').AsString;
  ALease.LeaseId := LQ.FieldByName('lease_id').AsString; ALease.LeaseRev := LQ.FieldByName('lease_rev').AsLargeInt;
  ALease.ConsumerId := LQ.FieldByName('consumer_id').AsString; ALease.ProfileKey := LQ.FieldByName('profile_key').AsString;
  if LQ.FindField('publisher_ns') <> nil then ALease.PublisherNs := LQ.FieldByName('publisher_ns').AsString;
  if LQ.FindField('slot_key') <> nil then ALease.SlotKey := LQ.FieldByName('slot_key').AsString;
  if LQ.FindField('profile_sha256') <> nil then ALease.ProfileSha256 := LQ.FieldByName('profile_sha256').AsString;
  ALease.ProfileGeneration := LQ.FieldByName('profile_generation').AsLargeInt; ALease.ControlKey := LQ.FieldByName('control_key').AsString;
  ALease.ScreenScopeKey := LQ.FieldByName('screen_scope_key').AsString; ALease.AnchorCorner := TGuiAnchorCorner(LQ.FieldByName('anchor_corner').AsInteger);
  ALease.BaseClientW := LQ.FieldByName('base_client_w').AsInteger; ALease.BaseClientH := LQ.FieldByName('base_client_h').AsInteger;
  ALease.OffsetDx := LQ.FieldByName('offset_dx').AsInteger; ALease.OffsetDy := LQ.FieldByName('offset_dy').AsInteger;
  ALease.LayoutToleranceOverridePx := LQ.FieldByName('layout_tolerance_override_px').AsInteger;
  ALease.AllowSizeOrDpiRelax := LQ.FieldByName('allow_size_or_dpi_relax').AsInteger <> 0;
  ALease.LeaseMode := TGuiCalibrationLeaseMode(LQ.FieldByName('lease_mode').AsInteger);
  ALease.LogonLuidHex := LQ.FieldByName('logon_luid_hex').AsString; ALease.ExpiresAtUtc := StrToUtc(LQ.FieldByName('expires_at_utc').AsString);
  ALease.State := LQ.FieldByName('state').AsString; ALease.RowSha256 := LQ.FieldByName('row_sha256').AsString;
end;

function TGuiCalibrationStore.TryLoadActiveLeaseCore(const AWhereCol, AWhereVal, ACurrentLogonLuidHex: string;
  ANowUtc: TDateTime; out ALease: TGuiCalibrationLease; out ATombstoneMaxRev: Int64; out AErr: string): TGuiCalibrationLoadStatus;
var LC: TFDConnection; LQ: TFDQuery; LMetaGuid: string;
begin
  ALease := Default(TGuiCalibrationLease); ATombstoneMaxRev := -1; AErr := '';
  if not TFile.Exists(FCalibrationDbPath) then Exit(clsNotFound);
  try
    LC := OpenCalConn(True);
    try
      LQ := NewQuery(LC);
      try
        LQ.SQL.Text := 'SELECT db_instance_guid FROM gui_calibration_meta WHERE singleton_id=1'; LQ.Open;
        if LQ.Eof then begin AErr := 'CALIBRATION_META_MISSING'; Exit(clsErrorFailClosed); end;
        LMetaGuid := LQ.Fields[0].AsString; LQ.Close;
        LQ.SQL.Text := 'SELECT * FROM gui_calibration_leases WHERE ' + AWhereCol + '=:v';
        LQ.ParamByName('v').AsString := AWhereVal; LQ.Open;
        if not LoadLeaseRow(LQ, ALease) then Exit(clsNotFound);
        LQ.Next; if not LQ.Eof then begin AErr := 'LEASE_ID_DUPLICATE'; Exit(clsErrorFailClosed); end;
        LQ.Close;
        if AWhereCol <> 'lease_id' then begin
          LQ.SQL.Text := 'SELECT COUNT(*) FROM gui_calibration_leases WHERE lease_id=:lid'; LQ.ParamByName('lid').AsString := ALease.LeaseId; LQ.Open;
          if LQ.Fields[0].AsInteger <> 1 then begin AErr := 'LEASE_ID_DUPLICATE'; Exit(clsErrorFailClosed); end; LQ.Close;
        end;
      finally LQ.Free; end;
    finally LC.Free; end;
  except on E: Exception do begin AErr := E.Message; Exit(clsErrorFailClosed); end; end;
  if (ALease.DbInstanceGuid <> LMetaGuid) or (Trim(ALease.LeaseId) = '') or (not HasValidLeaseIdentity(ALease)) or ((AWhereCol = 'scope_key') and (ALease.ScopeKey <> AWhereVal)) or (ALease.RowSha256 <> ComputeLeaseRowSha256(ALease)) then begin AErr := 'LEASE_INTEGRITY_MISMATCH'; Exit(clsErrorFailClosed); end;
  if ALease.State <> 'active' then begin AErr := 'LEASE_NOT_ACTIVE'; Exit(clsRevokedOrExpired); end;
  if (ALease.LeaseMode = clmLogonSession) and (not SameText(ALease.LogonLuidHex, ACurrentLogonLuidHex)) then begin AErr := 'LOGON_LUID_MISMATCH'; Exit(clsRevokedOrExpired); end;
  if not ValidateLeaseExpiry(ALease, ANowUtc, False, AErr) then Exit(clsRevokedOrExpired);
  if not QueryTombstoneMaxRev(ALease.DbInstanceGuid, ALease.LeaseId, ATombstoneMaxRev, AErr) then Exit(clsRevokedOrExpired);
  if ALease.LeaseRev <= ATombstoneMaxRev then begin AErr := 'LEASE_REVOKED_BY_TOMBSTONE'; Exit(clsRevokedOrExpired); end;
  Result := clsActive;
end;

function TGuiCalibrationStore.TryLoadActiveLease(const AScopeKey, ACurrentLogonLuidHex: string; ANowUtc: TDateTime;
  out ALease: TGuiCalibrationLease; out ATombstoneMaxRev: Int64; out AErr: string): TGuiCalibrationLoadStatus;
begin Result := TryLoadActiveLeaseCore('scope_key', AScopeKey, ACurrentLogonLuidHex, ANowUtc, ALease, ATombstoneMaxRev, AErr); end;
function TGuiCalibrationStore.TryLoadActiveLeaseById(const ALeaseId, ACurrentLogonLuidHex: string; ANowUtc: TDateTime;
  out ALease: TGuiCalibrationLease; out ATombstoneMaxRev: Int64; out AErr: string): TGuiCalibrationLoadStatus;
begin Result := TryLoadActiveLeaseCore('lease_id', ALeaseId, ACurrentLogonLuidHex, ANowUtc, ALease, ATombstoneMaxRev, AErr); end;
function TGuiCalibrationStore.VerifySnapshotUnchanged(const ASnap: TEffectiveActionSnapshot;
  const ACurrentLogonLuidHex: string; ANowUtc: TDateTime; out AErr: string): Boolean;
var LCur: TGuiCalibrationLease; LTomb: Int64; LStatus: TGuiCalibrationLoadStatus;
begin
  Result := False; AErr := ''; if not ASnap.HasCalibrationLease then Exit(True);
  LStatus := TryLoadActiveLeaseById(ASnap.LeaseId, ACurrentLogonLuidHex, ANowUtc, LCur, LTomb, AErr);
  if LStatus <> clsActive then begin if AErr = '' then AErr := 'LEASE_NO_LONGER_ACTIVE'; Exit; end;
  Result := (LCur.DbInstanceGuid = ASnap.DbInstanceGuid) and (LCur.LeaseId = ASnap.LeaseId) and (LCur.LeaseRev = ASnap.LeaseRev) and (LCur.RowSha256 = ASnap.LeaseRowSha256) and (LTomb = ASnap.TombstoneMaxRev);
  if not Result then AErr := 'CALIBRATION_CONTEXT_CHANGED';
end;

end.
