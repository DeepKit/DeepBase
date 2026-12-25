{ ============================================================================
  DeepBase.HB.DiffBasket.Types - Pure-RTL Standalone Diff Review Basket Model

  Description: Zero-VCL, zero-FMX, zero-DB1, zero-HB.Core diff staging model:
               - 3 buckets: dbAdded / dbModified / dbProtectedConfirmed
               - Neutral dispositions: ddPending / ddAccept / ddReject / ddDefer /
                 ddNeedsRebase
               - Reuses TIcsProtectionMark, THbValidityGuard, and fail-closed
                 DeepBase.Gate.Verdict.TGateVerdict
  ============================================================================ }

unit DeepBase.HB.DiffBasket.Types;

interface

uses
  System.SysUtils,
  System.Generics.Collections,
  DeepBase.EHAI.Types,
  DeepBase.ICS.Protection,
  DeepBase.HB.Semantics.Types,
  DeepBase.Gate.Verdict;

type
  THbDiffBucket = (
    dbAdded,
    dbModified,
    dbProtectedConfirmed
  );

  THbDiffDisposition = (
    ddPending,
    ddAccept,
    ddReject,
    ddDefer,
    ddNeedsRebase
  );

  THbDiffBasketItem = record
    Id: string;
    TargetKey: string;
    TargetLabel: string;
    OldValue: string;
    NewValue: string;
    Reason: string;
    Bucket: THbDiffBucket;
    Disposition: THbDiffDisposition;
    Protection: TIcsProtectionMark;
    Validity: THbValidityGuard;
    NeedsRebase: Boolean;
    RebaseReason: string;
    OverrideReason: string;
    class function Create(const AId, ATargetKey, ATargetLabel, AOldValue,
      ANewValue, AReason: string; ABucket: THbDiffBucket;
      const AProtection: TIcsProtectionMark;
      const AValidity: THbValidityGuard): THbDiffBasketItem; static;
  end;

  THbDiffReviewBasketModel = class
  private
    FItems: TList<THbDiffBasketItem>;
    function IndexOfId(const AId: string): Integer;
  public
    constructor Create;
    destructor Destroy; override;

    procedure AddOrUpdateItem(const AItem: THbDiffBasketItem);
    procedure Clear;
    function Count: Integer;
    function BucketCount(ABucket: THbDiffBucket): Integer;
    function NeedsRebaseCount: Integer;
    function CountByDisposition(ADisposition: THbDiffDisposition): Integer;
    function TryGetItem(const AId: string; out AItem: THbDiffBasketItem): Boolean;
    function GetAllItems: TArray<THbDiffBasketItem>;
    function GetBucketItems(ABucket: THbDiffBucket): TArray<THbDiffBasketItem>;

    function ValidateFreshness(const ACurrentSessionId: string;
      ACurrentRevision: Int64; const ACurrentObservableHash: string;
      AMinRequestGen: Int64; const ANowUtc: TEhaiUtc): Integer;

    function TrySetDisposition(const AId: string;
      ADisposition: THbDiffDisposition;
      const AOverrideReason: string = '';
      AActorSource: TEhaiSource = esHuman): TGateVerdict;
  end;

function HbDiffBucketToLabel(ABucket: THbDiffBucket): string;
function HbDiffDispositionToLabel(ADisposition: THbDiffDisposition): string;

implementation

function HbDiffBucketToLabel(ABucket: THbDiffBucket): string;
begin
  case ABucket of
    dbAdded:              Result := '新增';
    dbModified:           Result := '修改';
    dbProtectedConfirmed: Result := '受保护已确认';
  else
    Result := '未分类';
  end;
end;

function HbDiffDispositionToLabel(ADisposition: THbDiffDisposition): string;
begin
  case ADisposition of
    ddPending:     Result := '待裁决';
    ddAccept:      Result := '已采纳';
    ddReject:      Result := '已拒绝';
    ddDefer:       Result := '暂缓';
    ddNeedsRebase: Result := '需重基';
  else
    Result := '未知';
  end;
end;

{ THbDiffBasketItem }

class function THbDiffBasketItem.Create(const AId, ATargetKey, ATargetLabel,
  AOldValue, ANewValue, AReason: string; ABucket: THbDiffBucket;
  const AProtection: TIcsProtectionMark;
  const AValidity: THbValidityGuard): THbDiffBasketItem;
begin
  Result := Default(THbDiffBasketItem);
  Result.Id := Trim(AId);
  Result.TargetKey := Trim(ATargetKey);
  Result.TargetLabel := ATargetLabel;
  Result.OldValue := AOldValue;
  Result.NewValue := ANewValue;
  Result.Reason := AReason;
  Result.Bucket := ABucket;
  Result.Disposition := ddPending;
  Result.Protection := AProtection;
  Result.Validity := AValidity;
  Result.NeedsRebase := False;
  Result.RebaseReason := '';
  Result.OverrideReason := '';
end;

{ THbDiffReviewBasketModel }

constructor THbDiffReviewBasketModel.Create;
begin
  inherited Create;
  FItems := TList<THbDiffBasketItem>.Create;
end;

destructor THbDiffReviewBasketModel.Destroy;
begin
  FItems.Free;
  inherited Destroy;
end;

function THbDiffReviewBasketModel.IndexOfId(const AId: string): Integer;
var
  I: Integer;
  LClean: string;
begin
  LClean := Trim(AId);
  for I := 0 to FItems.Count - 1 do
    if SameText(FItems[I].Id, LClean) then
      Exit(I);
  Result := -1;
end;

procedure THbDiffReviewBasketModel.AddOrUpdateItem(const AItem: THbDiffBasketItem);
var
  LIdx: Integer;
  LCopy: THbDiffBasketItem;
begin
  LCopy := AItem;
  LCopy.Id := Trim(LCopy.Id);
  if LCopy.Id = '' then
    raise EArgumentException.Create('THbDiffBasketItem.Id cannot be empty.');
  LIdx := IndexOfId(LCopy.Id);
  if LIdx >= 0 then
    FItems[LIdx] := LCopy
  else
    FItems.Add(LCopy);
end;

procedure THbDiffReviewBasketModel.Clear;
begin
  FItems.Clear;
end;

function THbDiffReviewBasketModel.Count: Integer;
begin
  Result := FItems.Count;
end;

function THbDiffReviewBasketModel.BucketCount(ABucket: THbDiffBucket): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Bucket = ABucket then
      Inc(Result);
end;

function THbDiffReviewBasketModel.NeedsRebaseCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].NeedsRebase then
      Inc(Result);
end;

function THbDiffReviewBasketModel.CountByDisposition(
  ADisposition: THbDiffDisposition): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if FItems[I].Disposition = ADisposition then
      Inc(Result);
end;

function THbDiffReviewBasketModel.TryGetItem(const AId: string;
  out AItem: THbDiffBasketItem): Boolean;
var
  LIdx: Integer;
begin
  LIdx := IndexOfId(AId);
  if LIdx >= 0 then
  begin
    AItem := FItems[LIdx];
    Exit(True);
  end;
  AItem := Default(THbDiffBasketItem);
  Result := False;
end;

function THbDiffReviewBasketModel.GetAllItems: TArray<THbDiffBasketItem>;
begin
  Result := FItems.ToArray;
end;

function THbDiffReviewBasketModel.GetBucketItems(
  ABucket: THbDiffBucket): TArray<THbDiffBasketItem>;
var
  LList: TList<THbDiffBasketItem>;
  I: Integer;
begin
  LList := TList<THbDiffBasketItem>.Create;
  try
    for I := 0 to FItems.Count - 1 do
      if FItems[I].Bucket = ABucket then
        LList.Add(FItems[I]);
    Result := LList.ToArray;
  finally
    LList.Free;
  end;
end;

function THbDiffReviewBasketModel.ValidateFreshness(
  const ACurrentSessionId: string; ACurrentRevision: Int64;
  const ACurrentObservableHash: string; AMinRequestGen: Int64;
  const ANowUtc: TEhaiUtc): Integer;
var
  I: Integer;
  LItem: THbDiffBasketItem;
  LVerdict: TGateVerdict;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
  begin
    LItem := FItems[I];
    // Fail-closed: malformed or blank validity guards must be marked stale, not skipped.
    LVerdict := LItem.Validity.ValidateAgainst(ACurrentSessionId,
      ACurrentRevision, ACurrentObservableHash, AMinRequestGen, ANowUtc);
    if not LVerdict.IsApproved then
    begin
      LItem.NeedsRebase := True;
      LItem.Disposition := ddNeedsRebase;
      LItem.RebaseReason := LVerdict.Reason;
      FItems[I] := LItem;
      Inc(Result);
    end
    else if LItem.NeedsRebase then
    begin
      LItem.NeedsRebase := False;
      LItem.RebaseReason := '';
      if LItem.Disposition = ddNeedsRebase then
        LItem.Disposition := ddPending;
      FItems[I] := LItem;
    end;
  end;
end;

function THbDiffReviewBasketModel.TrySetDisposition(const AId: string;
  ADisposition: THbDiffDisposition; const AOverrideReason: string;
  AActorSource: TEhaiSource): TGateVerdict;
var
  LIdx: Integer;
  LItem: THbDiffBasketItem;
  LCleanReason: string;
begin
  Result := Default(TGateVerdict);
  LIdx := IndexOfId(AId);
  if LIdx < 0 then
  begin
    Result := TGateVerdict.Rejected('DIFF_ITEM_NOT_FOUND');
    Exit;
  end;

  LItem := FItems[LIdx];
  LCleanReason := Trim(AOverrideReason);

  if ADisposition = ddAccept then
  begin
    if LItem.NeedsRebase then
    begin
      Result := TGateVerdict.Rejected('DIFF_NEEDS_REBASE');
      Exit;
    end;
    if (LItem.Protection.Level in [plHumanTouchedSoft, plPinnedBaselineHard]) and
       (AActorSource <> esHuman) then
    begin
      Result := TGateVerdict.Rejected('DIFF_PROTECTED_HUMAN_REQUIRED');
      Exit;
    end;
    if ((LItem.Bucket = dbProtectedConfirmed) or
        (LItem.Protection.Level = plPinnedBaselineHard)) and
       (LCleanReason = '') then
    begin
      Result := TGateVerdict.Rejected('DIFF_PROTECTED_REASON_REQUIRED');
      Exit;
    end;
  end;

  LItem.Disposition := ADisposition;
  if LCleanReason <> '' then
    LItem.OverrideReason := LCleanReason;
  FItems[LIdx] := LItem;
  Result := TGateVerdict.Approved('DIFF_DISPOSITION_UPDATED');
end;

end.
