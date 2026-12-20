{ ============================================================================
  DeepBase.ICS.Dependency - Three-Valued Dependency Slice Gate

  Version: 1.0 (DEEPBASE-ICS-W3.5, Delphi 13.1 Win64 / Cross-Platform RTL)
  Description: Pure RTL evaluator enforcing three-valued verification
               (vrTrue, vrFalse, vrUnknown) over typed dependency slices:
               - dcExecutionCritical: vrFalse or vrUnknown -> dgvHardBlocked
               - dcCandidateEvidence: vrFalse or vrUnknown -> soft demote only
  ============================================================================ }

unit DeepBase.ICS.Dependency;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils;

type
  TIcsVerifyResult = (
    vrTrue,
    vrFalse,
    vrUnknown
  );

  TIcsDependencyClass = (
    dcExecutionCritical,
    dcCandidateEvidence
  );

  TIcsDependencySlice = record
    DependencyId: string;
    DepClass: TIcsDependencyClass;
    Verify: TIcsVerifyResult;
    Reason: string;
    class function Create(const ADependencyId: string;
      ADepClass: TIcsDependencyClass; AVerify: TIcsVerifyResult;
      const AReason: string = ''): TIcsDependencySlice; static;
  end;

  TIcsDependencyGateVerdict = (
    dgvProceed,
    dgvProceedWithSoftDemote,
    dgvHardBlocked
  );

  TIcsDependencyEvaluation = record
    Verdict: TIcsDependencyGateVerdict;
    BlockingIds: TArray<string>;
    DemotedReasons: TArray<string>;
  end;

function EvaluateDependencySlices(
  const ASlices: array of TIcsDependencySlice): TIcsDependencyEvaluation;

implementation

function VerifyResultToToken(AResult: TIcsVerifyResult): string;
begin
  case AResult of
    vrTrue:    Result := 'TRUE';
    vrFalse:   Result := 'FALSE';
    vrUnknown: Result := 'UNKNOWN';
  else
    Result := 'INVALID';
  end;
end;

class function TIcsDependencySlice.Create(const ADependencyId: string;
  ADepClass: TIcsDependencyClass; AVerify: TIcsVerifyResult;
  const AReason: string): TIcsDependencySlice;
begin
  Result.DependencyId := Trim(ADependencyId);
  Result.DepClass := ADepClass;
  Result.Verify := AVerify;
  Result.Reason := Trim(AReason);
end;

function EvaluateDependencySlices(
  const ASlices: array of TIcsDependencySlice): TIcsDependencyEvaluation;
var
  I, BlockCount, DemoteCount: Integer;
  Slice: TIcsDependencySlice;
  IdLabel, ReasonLabel: string;
begin
  Result := Default(TIcsDependencyEvaluation);
  SetLength(Result.BlockingIds, 0);
  SetLength(Result.DemotedReasons, 0);
  BlockCount := 0;
  DemoteCount := 0;

  for I := Low(ASlices) to High(ASlices) do
  begin
    Slice := ASlices[I];
    if Slice.Verify = vrTrue then
      Continue;

    IdLabel := Trim(Slice.DependencyId);
    if IdLabel = '' then
      IdLabel := Format('slice#%d', [I]);

    case Slice.DepClass of
      dcExecutionCritical:
        begin
          Inc(BlockCount);
          SetLength(Result.BlockingIds, BlockCount);
          Result.BlockingIds[BlockCount - 1] := IdLabel;
        end;

      dcCandidateEvidence:
        begin
          ReasonLabel := Trim(Slice.Reason);
          if ReasonLabel = '' then
            ReasonLabel := VerifyResultToToken(Slice.Verify);
          Inc(DemoteCount);
          SetLength(Result.DemotedReasons, DemoteCount);
          Result.DemotedReasons[DemoteCount - 1] :=
            Format('%s: %s', [IdLabel, ReasonLabel]);
        end;
    else
      begin
        // Fail closed on unknown dependency class enum values.
        Inc(BlockCount);
        SetLength(Result.BlockingIds, BlockCount);
        Result.BlockingIds[BlockCount - 1] := IdLabel;
      end;
    end;
  end;

  if BlockCount > 0 then
    Result.Verdict := dgvHardBlocked
  else if DemoteCount > 0 then
    Result.Verdict := dgvProceedWithSoftDemote
  else
    Result.Verdict := dgvProceed;
end;

end.
