{ ============================================================================
  DeepBase.ICS.EventRecord - Monotonic Clock & Loss-Structured Regret Record

  Version: 1.0 (DEEPBASE-ICS-W3.5, Delphi 13.1 Win64 / Cross-Platform RTL)
  Description: Pure RTL event record separating audit UTC from monotonic order:
               - TIcsOptionalInt64 distinguishes unrecorded from explicit 0
               - TIcsMonotonicMark uses TThread.GetTickCount64 per clock domain
               - TryComputeRecoveryLatency rejects domain mismatch & rollback
  ============================================================================ }

unit DeepBase.ICS.EventRecord;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  DeepBase.EHAI.Types,
  DeepBase.ICS.OutputFrame,
  DeepBase.ICS.Provenance;

type
  TIcsOptionalInt64 = record
    HasValue: Boolean;
    Value: Int64;
    class function None: TIcsOptionalInt64; static;
    class function Some(AValue: Int64): TIcsOptionalInt64; static;
    function IsZero: Boolean;
    function SameAs(const AOther: TIcsOptionalInt64): Boolean;
  end;

  TIcsMonotonicMark = record
    Tick64: UInt64;
    DomainId: string;
    class function Create(ATick64: UInt64;
      const ADomainId: string): TIcsMonotonicMark; static;
    class function Capture(const ADomainId: string): TIcsMonotonicMark; static;
    function IsValid: Boolean;
  end;

  TIcsRegretPhase = (
    irpPreCommit,
    irpInBuffer,
    irpPostDispatchReversible,
    irpPostDispatchOutcomeUnknown
  );

  TIcsRegretSnapshot = record
    Phase: TIcsRegretPhase;
    LostHumanTouchedCount: TIcsOptionalInt64;
    RecoveryLatencyMs: TIcsOptionalInt64;
    class function Create(APhase: TIcsRegretPhase;
      const ALostHumanTouchedCount,
      ARecoveryLatencyMs: TIcsOptionalInt64): TIcsRegretSnapshot; static;
  end;

  TIcsEventRecordV1 = record
    EventId: string;
    AuditUtc: TEhaiUtc; // Audit display ONLY; never used for event ordering.
    MonotonicSeq: UInt64;
    FrameId: TIcsOutputFrameId;
    Provenance: TIcsProvenanceTag;
    Regret: TIcsRegretSnapshot;
    ExceptionEvidence: string;
    class function Create(const AEventId: string; const AAuditUtc: TEhaiUtc;
      AMonotonicSeq: UInt64; const AFrameId: TIcsOutputFrameId;
      const AProvenance: TIcsProvenanceTag;
      const ARegret: TIcsRegretSnapshot;
      const AExceptionEvidence: string = ''): TIcsEventRecordV1; static;
    function CompareOrder(const AOther: TIcsEventRecordV1): Integer;
  end;

function TryComputeRecoveryLatency(const AStart, AEnd: TIcsMonotonicMark;
  out ALatency: TIcsOptionalInt64): Boolean;

implementation

uses
  System.Classes;

{ TIcsOptionalInt64 }

class function TIcsOptionalInt64.None: TIcsOptionalInt64;
begin
  Result.HasValue := False;
  Result.Value := 0;
end;

class function TIcsOptionalInt64.Some(AValue: Int64): TIcsOptionalInt64;
begin
  Result.HasValue := True;
  Result.Value := AValue;
end;

function TIcsOptionalInt64.IsZero: Boolean;
begin
  Result := HasValue and (Value = 0);
end;

function TIcsOptionalInt64.SameAs(const AOther: TIcsOptionalInt64): Boolean;
begin
  Result := (HasValue = AOther.HasValue) and
            ((not HasValue) or (Value = AOther.Value));
end;

{ TIcsMonotonicMark }

class function TIcsMonotonicMark.Create(ATick64: UInt64;
  const ADomainId: string): TIcsMonotonicMark;
begin
  Result.Tick64 := ATick64;
  Result.DomainId := Trim(ADomainId);
end;

class function TIcsMonotonicMark.Capture(
  const ADomainId: string): TIcsMonotonicMark;
begin
  Result.Tick64 := TThread.GetTickCount64;
  Result.DomainId := Trim(ADomainId);
end;

function TIcsMonotonicMark.IsValid: Boolean;
begin
  Result := Trim(DomainId) <> '';
end;

{ TIcsRegretSnapshot }

class function TIcsRegretSnapshot.Create(APhase: TIcsRegretPhase;
  const ALostHumanTouchedCount,
  ARecoveryLatencyMs: TIcsOptionalInt64): TIcsRegretSnapshot;
begin
  Result.Phase := APhase;
  Result.LostHumanTouchedCount := ALostHumanTouchedCount;
  Result.RecoveryLatencyMs := ARecoveryLatencyMs;
end;

{ TIcsEventRecordV1 }

class function TIcsEventRecordV1.Create(const AEventId: string;
  const AAuditUtc: TEhaiUtc; AMonotonicSeq: UInt64;
  const AFrameId: TIcsOutputFrameId; const AProvenance: TIcsProvenanceTag;
  const ARegret: TIcsRegretSnapshot;
  const AExceptionEvidence: string): TIcsEventRecordV1;
begin
  Result.EventId := Trim(AEventId);
  Result.AuditUtc := AAuditUtc;
  Result.MonotonicSeq := AMonotonicSeq;
  Result.FrameId := AFrameId;
  Result.Provenance := AProvenance;
  Result.Regret := ARegret;
  Result.ExceptionEvidence := AExceptionEvidence;
end;

function TIcsEventRecordV1.CompareOrder(
  const AOther: TIcsEventRecordV1): Integer;
begin
  if MonotonicSeq < AOther.MonotonicSeq then
    Result := -1
  else if MonotonicSeq > AOther.MonotonicSeq then
    Result := 1
  else
    Result := 0;
end;

function TryComputeRecoveryLatency(const AStart, AEnd: TIcsMonotonicMark;
  out ALatency: TIcsOptionalInt64): Boolean;
var
  Delta: UInt64;
begin
  ALatency := TIcsOptionalInt64.None;
  if (not AStart.IsValid) or (not AEnd.IsValid) then
    Exit(False);
  if Trim(AStart.DomainId) <> Trim(AEnd.DomainId) then
    Exit(False);
  if AEnd.Tick64 < AStart.Tick64 then
    Exit(False);
  Delta := AEnd.Tick64 - AStart.Tick64;
  if Delta > UInt64(High(Int64)) then
    Exit(False);
  ALatency := TIcsOptionalInt64.Some(Int64(Delta));
  Result := True;
end;

end.
