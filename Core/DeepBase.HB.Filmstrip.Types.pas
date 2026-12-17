{ ============================================================================
  DeepBase.HB.Filmstrip.Types - Director Story Filmstrip Pure Model

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic horizontal filmstrip model for WP2:
               item kinds/status, selection, scroll offset, viewport hit-test
               and keyboard navigation (Left/Right/Home/End). No VCL dependency,
               100% unit-testable (WO-20261213-038).
  Thread Safety: Main thread only.
  ============================================================================ }

unit DeepBase.HB.Filmstrip.Types;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Generics.Collections;

type
  /// <summary>镜头卡类型（图标由渲染层按 Kind 映射，本模型仅存语义）。</summary>
  THbFilmstripKind = (
    fkUiFrame,    // UI 界面帧
    fkGraphFrame, // 图谱帧
    fkFlowFrame,  // 流程帧
    fkDocFrame,   // 文档帧
    fkCustom      // 自定义
  );

  /// <summary>镜头卡状态。</summary>
  THbFilmstripStatus = (
    fsDraft,          // 草稿
    fsReviewing,      // 评审中
    fsConfirmed,      // 已确认
    fsBlindSpotAlert, // 盲区告警（强制红点徽标）
    fsChanged         // 已变更
  );

  /// <summary>
  /// 单张镜头卡（纯值类型）。Tag 为宿主回指针/索引（NativeInt），模型不解释。
  /// </summary>
  THbFilmstripItem = record
    Id: string;          // 稳定业务 Id
    ShotCode: string;    // 如 'S1'
    Title: string;
    Subtitle: string;
    Kind: THbFilmstripKind;
    Status: THbFilmstripStatus;
    BranchCount: Integer; // 分岔数（>0 时渲染层显示 'xN' 小胶囊）
    AlertCount: Integer;  // 盲区告警计数（>0 时渲染红点）
    Tag: NativeInt;
    class function Create(const AId, AShotCode, ATitle, ASubtitle: string;
      AKind: THbFilmstripKind = fkUiFrame; AStatus: THbFilmstripStatus = fsDraft;
      ABranchCount: Integer = 0; AAlertCount: Integer = 0;
      ATag: NativeInt = 0): THbFilmstripItem; static;
    class function Default: THbFilmstripItem; static;
    /// <summary>是否应显示盲区红点徽标：AlertCount>0 或 Status=fsBlindSpotAlert。</summary>
    function HasAlertBadge: Boolean;
  end;

  /// <summary>
  /// 胶片条纯模型：选中索引、滚动偏移（DIP）、可见视窗命中、键盘导航。
  /// 几何（卡宽/卡高/间距/视窗宽）以 DIP 计，由调用方按 PPI 换算为像素；
  /// 本模型只做 DIP 数学，保证 100%/150% DPI 下命中一致。
  /// </summary>
  THbFilmstripModel = class
  private
    FItems: TList<THbFilmstripItem>;
    FSelectedIndex: Integer;
    FScrollOffsetDip: Single;
    FCardWidthDip: Single;
    FCardGapDip: Single;
    FViewportDip: Single;
    function GetCount: Integer;
    function GetItem(AIndex: Integer): THbFilmstripItem;
    procedure SetItem(AIndex: Integer; const AValue: THbFilmstripItem);
    procedure ClampScroll;
  public
    constructor Create(ACardWidthDip: Single = 148.0; ACardGapDip: Single = 10.0);
    destructor Destroy; override;
    procedure Clear;
    procedure Add(const AItem: THbFilmstripItem);
    function Insert(AIndex: Integer; const AItem: THbFilmstripItem): Boolean;
    function RemoveAt(AIndex: Integer): Boolean;
    function IndexOfId(const AId: string): Integer;
    function SelectByIndex(AIndex: Integer): Boolean;
    function SelectById(const AId: string): Boolean;
    /// <summary>键盘导航：'left'/'right' 步进，'home'/'end' 首尾；返回选中是否变化。未知键返回 False。</summary>
    function NavigateKey(const AKey: string): Boolean;
    /// <summary>鼠标滚轮：ADelta 为正向上（偏移减小）、为负向下（偏移增大）；步长按卡片宽+距。</summary>
    procedure ScrollByWheel(ADelta: Integer);
    procedure SetViewportDip(AWidthDip: Single);
    /// <summary>总内容宽（DIP）：Count*CardWidth + (Count-1)*Gap，空时 0。</summary>
    function TotalWidthDip: Single;
    function CardLeftDip(AIndex: Integer): Single;
    /// <summary>命中测试：X（视窗内 DIP）→ 索引；间隙/空白返回 -1。</summary>
    function IndexAtDip(AXDip: Single): Integer;
    /// <summary>盲区徽标总数：AlertBadge 项数（非 AlertCount 累加）。</summary>
    function AlertBadgeCount: Integer;
    property Count: Integer read GetCount;
    property Items[AIndex: Integer]: THbFilmstripItem read GetItem write SetItem;
    property SelectedIndex: Integer read FSelectedIndex;
    property ScrollOffsetDip: Single read FScrollOffsetDip;
    property CardWidthDip: Single read FCardWidthDip write FCardWidthDip;
    property CardGapDip: Single read FCardGapDip write FCardGapDip;
    property ViewportDip: Single read FViewportDip;
  end;

implementation

{ THbFilmstripItem }

class function THbFilmstripItem.Create(const AId, AShotCode, ATitle, ASubtitle: string;
  AKind: THbFilmstripKind; AStatus: THbFilmstripStatus;
  ABranchCount, AAlertCount: Integer; ATag: NativeInt): THbFilmstripItem;
begin
  Result.Id := AId;
  Result.ShotCode := AShotCode;
  Result.Title := ATitle;
  Result.Subtitle := ASubtitle;
  Result.Kind := AKind;
  Result.Status := AStatus;
  Result.BranchCount := Max(0, ABranchCount);
  Result.AlertCount := Max(0, AAlertCount);
  Result.Tag := ATag;
end;

class function THbFilmstripItem.Default: THbFilmstripItem;
begin
  Result := THbFilmstripItem.Create('', '', '', '', fkUiFrame, fsDraft, 0, 0, 0);
end;

function THbFilmstripItem.HasAlertBadge: Boolean;
begin
  Result := (AlertCount > 0) or (Status = fsBlindSpotAlert);
end;

{ THbFilmstripModel }

constructor THbFilmstripModel.Create(ACardWidthDip, ACardGapDip: Single);
begin
  inherited Create;
  FItems := TList<THbFilmstripItem>.Create;
  FSelectedIndex := -1;
  FScrollOffsetDip := 0.0;
  FCardWidthDip := Max(1.0, ACardWidthDip);
  FCardGapDip := Max(0.0, ACardGapDip);
  FViewportDip := 0.0;
end;

destructor THbFilmstripModel.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

procedure THbFilmstripModel.Clear;
begin
  FItems.Clear;
  FSelectedIndex := -1;
  FScrollOffsetDip := 0.0;
end;

procedure THbFilmstripModel.Add(const AItem: THbFilmstripItem);
begin
  FItems.Add(AItem);
  if FSelectedIndex < 0 then
    FSelectedIndex := 0;
end;

function THbFilmstripModel.Insert(AIndex: Integer; const AItem: THbFilmstripItem): Boolean;
begin
  Result := False;
  if (AIndex < 0) or (AIndex > FItems.Count) then Exit;
  FItems.Insert(AIndex, AItem);
  if FItems.Count = 1 then
    FSelectedIndex := 0
  else if AIndex <= FSelectedIndex then
    Inc(FSelectedIndex);
  Result := True;
end;

function THbFilmstripModel.RemoveAt(AIndex: Integer): Boolean;
begin
  Result := False;
  if (AIndex < 0) or (AIndex >= FItems.Count) then Exit;
  FItems.Delete(AIndex);
  if FItems.Count = 0 then
    FSelectedIndex := -1
  else if AIndex < FSelectedIndex then
    Dec(FSelectedIndex)
  else if (AIndex = FSelectedIndex) and (FSelectedIndex >= FItems.Count) then
    FSelectedIndex := FItems.Count - 1;
  ClampScroll;
  Result := True;
end;

function THbFilmstripModel.IndexOfId(const AId: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Id = AId then Exit(I);
end;

function THbFilmstripModel.SelectByIndex(AIndex: Integer): Boolean;
begin
  Result := False;
  if (AIndex < 0) or (AIndex >= FItems.Count) then Exit;
  Result := (FSelectedIndex <> AIndex);
  FSelectedIndex := AIndex;
  // 选中项滚动入视窗（仅当已设视窗宽时调整偏移）
  if FViewportDip > 0 then
  begin
    var L := CardLeftDip(AIndex);
    var R := L + FCardWidthDip;
    if L < FScrollOffsetDip then
      FScrollOffsetDip := L
    else if R > FScrollOffsetDip + FViewportDip then
      FScrollOffsetDip := R - FViewportDip;
    ClampScroll;
  end;
end;

function THbFilmstripModel.SelectById(const AId: string): Boolean;
var
  Idx: Integer;
begin
  Idx := IndexOfId(AId);
  Result := SelectByIndex(Idx);
end;

function THbFilmstripModel.NavigateKey(const AKey: string): Boolean;
var
  K: string;
begin
  Result := False;
  if FItems.Count = 0 then Exit;
  K := LowerCase(AKey);
  if K = 'left' then
  begin
    if FSelectedIndex > 0 then Result := SelectByIndex(FSelectedIndex - 1);
  end
  else if K = 'right' then
  begin
    if FSelectedIndex < FItems.Count - 1 then Result := SelectByIndex(FSelectedIndex + 1);
  end
  else if K = 'home' then
    Result := SelectByIndex(0)
  else if K = 'end' then
    Result := SelectByIndex(FItems.Count - 1);
end;

procedure THbFilmstripModel.ScrollByWheel(ADelta: Integer);
begin
  if ADelta = 0 then Exit;
  // 滚轮一格前进一张卡；方向：正（向上）回退、负（向下）前进
  if ADelta > 0 then
    FScrollOffsetDip := FScrollOffsetDip - (FCardWidthDip + FCardGapDip)
  else
    FScrollOffsetDip := FScrollOffsetDip + (FCardWidthDip + FCardGapDip);
  ClampScroll;
end;

procedure THbFilmstripModel.SetViewportDip(AWidthDip: Single);
begin
  FViewportDip := Max(0.0, AWidthDip);
  ClampScroll;
end;

function THbFilmstripModel.TotalWidthDip: Single;
begin
  if FItems.Count = 0 then Exit(0.0);
  Result := FItems.Count * FCardWidthDip + (FItems.Count - 1) * FCardGapDip;
end;

function THbFilmstripModel.CardLeftDip(AIndex: Integer): Single;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then Exit(0.0);
  Result := AIndex * (FCardWidthDip + FCardGapDip);
end;

function THbFilmstripModel.IndexAtDip(AXDip: Single): Integer;
var
  ContentX, Step, IdxF: Single;
  Idx: Integer;
begin
  Result := -1;
  if FItems.Count = 0 then Exit;
  ContentX := AXDip + FScrollOffsetDip;
  if ContentX < 0 then Exit;
  Step := FCardWidthDip + FCardGapDip;
  IdxF := Floor(ContentX / Step);
  Idx := Trunc(IdxF);
  if (Idx < 0) or (Idx >= FItems.Count) then Exit;
  // 命中须落在卡面内（间隙不命中）
  if (ContentX - Idx * Step) >= FCardWidthDip then Exit;
  Result := Idx;
end;

function THbFilmstripModel.AlertBadgeCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].HasAlertBadge then Inc(Result);
end;

procedure THbFilmstripModel.ClampScroll;
var
  MaxOff: Single;
begin
  MaxOff := TotalWidthDip - FViewportDip;
  if MaxOff < 0 then MaxOff := 0.0;
  if FScrollOffsetDip < 0 then FScrollOffsetDip := 0.0;
  if FScrollOffsetDip > MaxOff then FScrollOffsetDip := MaxOff;
end;

function THbFilmstripModel.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function THbFilmstripModel.GetItem(AIndex: Integer): THbFilmstripItem;
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then
    Exit(THbFilmstripItem.Default);
  Result := FItems[AIndex];
end;

procedure THbFilmstripModel.SetItem(AIndex: Integer; const AValue: THbFilmstripItem);
begin
  if (AIndex < 0) or (AIndex >= FItems.Count) then Exit;
  FItems[AIndex] := AValue;
end;

end.
