{ ============================================================================
  DeepBase.ICS.Protection - Three-Level Protected Zone Mutation Gate

  Version: 1.0 (DEEPBASE-ICS-W3.5, Delphi 13.1 Win64 / Cross-Platform RTL)
  Description: Pure RTL fail-closed mutation gate separating:
               - plGeneratedZone (level 0): open for automated regeneration
               - plHumanTouchedSoft (level 1): direct human edits; non-human
                 requires verified grant + non-empty override reason
               - plPinnedBaselineHard (level 2): non-human strictly fail-closed
                 unless AVerifier confirms grant; forged GrantId rejected
  ============================================================================ }

unit DeepBase.ICS.Protection;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  DeepBase.EHAI.Types;

type
  TProtectionLevel = (
    plGeneratedZone = 0,
    plHumanTouchedSoft = 1,
    plPinnedBaselineHard = 2
  );

  TIcsProtectionGrant = record
    GrantId: TGUID;
    GrantedScopeId: string;
    OverrideReason: string;
    ExpiresAtUtc: TEhaiUtc;
    function IsWellFormedAt(const ATargetScope: string;
      const AEvalUtc: TEhaiUtc): Boolean;
  end;

  TIcsProtectionMark = record
    Level: TProtectionLevel;
    GrantId: TGUID;
    OverrideReason: string;
    class function Create(ALevel: TProtectionLevel; const AGrantId: TGUID;
      const AOverrideReason: string = ''): TIcsProtectionMark; static;
    class function Generated: TIcsProtectionMark; static;
    class function HumanTouchedSoft: TIcsProtectionMark; static;
    class function PinnedBaselineHard(const AOverrideReason: string = ''): TIcsProtectionMark; static;
  end;

  TIcsGrantVerifierFunc = reference to function(const AGrantId: TGUID;
    const ATargetScope: string; const AEvalUtc: TEhaiUtc): Boolean;

function EhaiCanMutateProtectedZone(const AMark: TIcsProtectionMark;
  AActorSource: TEhaiSource; const ATargetScope: string;
  const AEvalUtc: TEhaiUtc; const AVerifier: TIcsGrantVerifierFunc;
  out ARejectReason: string): Boolean;

implementation

function HasNonEmptyGuid(const AGuid: TGUID): Boolean;
begin
  Result := not IsEqualGUID(AGuid, TGUID.Empty);
end;

function VerifyNonHumanGrant(const AMark: TIcsProtectionMark;
  const ATargetScope: string; const AEvalUtc: TEhaiUtc;
  const AVerifier: TIcsGrantVerifierFunc;
  const ALevelLabel: string; out ARejectReason: string): Boolean;
var
  CleanScope: string;
  Verified: Boolean;
begin
  CleanScope := Trim(ATargetScope);
  if (CleanScope = '') or (Pos('*', CleanScope) > 0) then
  begin
    ARejectReason := ALevelLabel + ':INVALID_TARGET_SCOPE';
    Exit(False);
  end;
  if not HasNonEmptyGuid(AMark.GrantId) then
  begin
    ARejectReason := ALevelLabel + ':MISSING_GRANT_ID';
    Exit(False);
  end;
  if Trim(AMark.OverrideReason) = '' then
  begin
    ARejectReason := ALevelLabel + ':MISSING_OVERRIDE_REASON';
    Exit(False);
  end;
  if not Assigned(AVerifier) then
  begin
    ARejectReason := ALevelLabel + ':VERIFIER_REQUIRED';
    Exit(False);
  end;
  try
    Verified := AVerifier(AMark.GrantId, CleanScope, AEvalUtc);
  except
    ARejectReason := ALevelLabel + ':VERIFIER_ERROR';
    Exit(False);
  end;
  if not Verified then
  begin
    ARejectReason := ALevelLabel + ':GRANT_NOT_VERIFIED';
    Exit(False);
  end;
  ARejectReason := '';
  Result := True;
end;

{ TIcsProtectionGrant }

function TIcsProtectionGrant.IsWellFormedAt(const ATargetScope: string;
  const AEvalUtc: TEhaiUtc): Boolean;
var
  CleanGranted, CleanTarget: string;
begin
  CleanGranted := Trim(GrantedScopeId);
  CleanTarget := Trim(ATargetScope);
  if (not HasNonEmptyGuid(GrantId)) or (CleanGranted = '') or
     (CleanTarget = '') or (Pos('*', CleanGranted) > 0) or
     (Pos('*', CleanTarget) > 0) or (Trim(OverrideReason) = '') then
    Exit(False);
  if (not ExpiresAtUtc.IsSet) or (not AEvalUtc.IsSet) then
    Exit(False);
  Result := (CleanGranted = CleanTarget) and
            (AEvalUtc.CompareTo(ExpiresAtUtc) <= 0);
end;

{ TIcsProtectionMark }

class function TIcsProtectionMark.Create(ALevel: TProtectionLevel;
  const AGrantId: TGUID; const AOverrideReason: string): TIcsProtectionMark;
begin
  Result.Level := ALevel;
  Result.GrantId := AGrantId;
  Result.OverrideReason := Trim(AOverrideReason);
end;

class function TIcsProtectionMark.Generated: TIcsProtectionMark;
begin
  Result := Create(plGeneratedZone, TGUID.Empty, '');
end;

class function TIcsProtectionMark.HumanTouchedSoft: TIcsProtectionMark;
begin
  Result := Create(plHumanTouchedSoft, TGUID.Empty, '');
end;

class function TIcsProtectionMark.PinnedBaselineHard(
  const AOverrideReason: string): TIcsProtectionMark;
begin
  Result := Create(plPinnedBaselineHard, TGUID.Empty, AOverrideReason);
end;

function EhaiCanMutateProtectedZone(const AMark: TIcsProtectionMark;
  AActorSource: TEhaiSource; const ATargetScope: string;
  const AEvalUtc: TEhaiUtc; const AVerifier: TIcsGrantVerifierFunc;
  out ARejectReason: string): Boolean;
begin
  ARejectReason := '';
  case AMark.Level of
    plGeneratedZone:
      Result := True;

    plHumanTouchedSoft:
      begin
        if AActorSource = esHuman then
          Exit(True);
        Result := VerifyNonHumanGrant(AMark, ATargetScope, AEvalUtc, AVerifier,
          'SOFT_ZONE', ARejectReason);
      end;

    plPinnedBaselineHard:
      begin
        if AActorSource = esHuman then
        begin
          if Trim(AMark.OverrideReason) = '' then
          begin
            ARejectReason := 'HARD_ZONE:HUMAN_OVERRIDE_REASON_REQUIRED';
            Exit(False);
          end;
          Exit(True);
        end;
        Result := VerifyNonHumanGrant(AMark, ATargetScope, AEvalUtc, AVerifier,
          'HARD_ZONE', ARejectReason);
      end;
  else
    begin
      ARejectReason := 'UNKNOWN_PROTECTION_LEVEL';
      Result := False;
    end;
  end;
end;

end.
