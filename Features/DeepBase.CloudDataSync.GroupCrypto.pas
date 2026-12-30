{ ============================================================================
  DeepBase.CloudDataSync.GroupCrypto - Two-Level Group Epoch Key Envelope

  Gate 0:
  1. 复用检查：直接复用 Features/DeepBase.AssetVault.CryptoSync.pas（Windows CNG
     AES-256-GCM 与 53 位 DKVK1: 恢复码，零自造密码算法）。
  2. 不复用理由：现有 CryptoSync 仅面向个人单把 K_vault，不含课题组两级信封
     （每块随机 DEK -> 子组世代 KEK -> 成员/双管理员离线恢复码封装）、离组换代
     免重传旧块、普通成员禁永删回收区及短时批量删改冻结保护。
  3. 落位：DeepBase/Features/DeepBase.CloudDataSync.GroupCrypto.pas（Layout Features/）。
  ============================================================================ }

unit DeepBase.CloudDataSync.GroupCrypto;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections,
  System.SyncObjs,
  System.JSON,
  System.DateUtils,
  System.NetEncoding,
  System.Hash,
  DeepBase.AssetVault.CryptoSync,
  DeepBase.CloudDataSync.Types;

type
  TCdsMemberRole = (cmrMember, cmrAdmin);

  TCdsDeleteStatus = (
    dsoMovedToTrash,
    dsoPending14DayUndo,
    dsoAwaitingSecondAdmin,
    dsoPermanentlyDeleted,
    dsoBlockedFrozen,
    dsoDenied
  );

  TCdsDeleteOutcome = record
    Status: TCdsDeleteStatus;
    ObjectKey: string;
    RequestId: string;
    UndoExpiresUtc: string;
    AlertMentor: Boolean;
    MessageZh: string;
    function ToJson: TJSONObject;
  end;

  TCdsGroupChunkEnvelope = record
    SubGroupId: string;
    ObjectKey: string;
    ChunkIndex: Integer;
    Epoch: Int64;
    WrappedDekB64: string;
    CipherPacket: TBytes;
    CipherSha256: string;
  end;

  TCdsRotateOutcome = record
    Ok: Boolean;
    SubGroupId: string;
    OldEpoch: Int64;
    NewEpoch: Int64;
    RevokedMemberId: string;
    ReencryptedChunkCount: Int64;
    ReuploadedBytes: Int64;
    HonestNoticeZh: string;
    EstimatedMigrationSpaceBytes: Int64;
    ErrorMessage: string;
    function ToJson: TJSONObject;
  end;

  TCdsMemberEntry = record
    MemberId: string;
    Role: TCdsMemberRole;
    Revoked: Boolean;
    WrapKey32: TBytes;
  end;

  TCdsAdminRecoveryEntry = record
    AdminId: string;
    CodeFingerprint: string;
    RecoveryKey32: TBytes;
  end;

  TCdsEpochKeyRecord = record
    Epoch: Int64;
    EpochKek32: TBytes;
    MemberWraps: TDictionary<string, string>; // MemberId -> Base64(AES-GCM(MemberKey, EpochKek))
    AdminWraps: TDictionary<string, string>;  // AdminId -> Base64(AES-GCM(RecoveryKey, EpochKek))
  end;

  TCdsPendingDeleteEntry = record
    RequestId: string;
    ObjectKey: string;
    RequestedBy: string;
    IsSingleAdminHold: Boolean;
    UndoExpiresUtc: TDateTime;
    Confirmed: Boolean;
    Cancelled: Boolean;
  end;

  TCdsSubGroupState = class
  public
    SubGroupId: string;
    CurrentEpoch: Int64;
    DeleteFrozen: Boolean;
    FreezeReasonZh: string;
    BurstDeleteWindowSec: Integer;
    BurstDeleteThreshold: Integer;
    Members: TDictionary<string, TCdsMemberEntry>;
    Admins: TList<TCdsAdminRecoveryEntry>;
    EpochMap: TDictionary<Int64, TCdsEpochKeyRecord>;
    TrashKeys: TDictionary<string, Boolean>;
    PendingDeletes: TDictionary<string, TCdsPendingDeleteEntry>;
    RecentDeleteTicks: TDictionary<string, TList<TDateTime>>;
    constructor Create(const ASubGroupId: string);
    destructor Destroy; override;
    function ActiveAdminCount: Integer;
  end;

  /// <summary>
  /// Two-level lab-group key envelope manager (zero homegrown crypto; pure CNG AES-256-GCM).
  /// Level 1: per-chunk random 32B DEK encrypts chunk bytes.
  /// Level 2: sub-group epoch KEK wraps each DEK; epoch KEK is wrapped per active member
  ///          and per admin offline DKVK1: recovery key (>= 2 required on init).
  /// </summary>
  TCdsGroupKeyManager = class
  private
    FLock: TCriticalSection;
    FGroups: TObjectDictionary<string, TCdsSubGroupState>;
    FDeleteReqSeq: Int64;
    function FindGroupLocked(const ASubGroupId: string; out AGroup: TCdsSubGroupState;
      out AError: string): Boolean;
    function BuildEpochRecordLocked(const ASubGroupId: string; AEpoch: Int64;
      const AEpochKek32: TBytes; AGroup: TCdsSubGroupState;
      out ARec: TCdsEpochKeyRecord; out AError: string): Boolean;
    function WrapKeyB64(const AWrappingKey32, ATargetKey32: TBytes;
      const AAadText: string; out AB64, AError: string): Boolean;
    function UnwrapKeyB64(const AWrappingKey32: TBytes; const AB64, AAadText: string;
      out ATargetKey32: TBytes; out AError: string): Boolean;
    function GetMemberEpochKekLocked(AGroup: TCdsSubGroupState;
      const AMemberId: string; AEpoch: Int64; out AEpochKek32: TBytes;
      out AError: string): Boolean;
    function CheckBurstDeleteLocked(AGroup: TCdsSubGroupState;
      const AActorId: string; ANowUtc: TDateTime): Boolean;
    procedure FreeEpochRecord(var ARec: TCdsEpochKeyRecord);
  public
    constructor Create;
    destructor Destroy; override;

    class function IsPinLikeNonRecoveryCode(const AInput: string): Boolean; static;
    class function ValidateRecoveryCodeIsolated(const ACode: string;
      out AKey32: TBytes; out AError: string): Boolean; static;

    function InitSubGroup(const ASubGroupId: string;
      const AAdminIds, AAdminRecoveryCodes: TArray<string>;
      const AMemberIds: TArray<string>;
      const AMemberWrapKeys: TArray<TBytes>;
      out AError: string;
      ABurstThreshold: Integer = CDS_BURST_DELETE_THRESHOLD): Boolean;

    function EncryptChunk(const ASubGroupId, AActorMemberId, AObjectKey: string;
      AChunkIndex: Integer; const APlaintext: TBytes;
      out AEnvelope: TCdsGroupChunkEnvelope; out AError: string): Boolean;

    function DecryptChunk(const AMemberId: string;
      const AEnvelope: TCdsGroupChunkEnvelope;
      out APlaintext: TBytes; out AError: string): Boolean;

    function RemoveMemberAndRotateEpoch(const ASubGroupId, AAdminId,
      ARevokedMemberId: string; AExistingHistoryBytes: Int64 = 0): TCdsRotateOutcome;

    function RequestDeleteObject(const ASubGroupId, AActorMemberId, AObjectKey: string;
      ANowUtc: TDateTime = 0): TCdsDeleteOutcome;

    function ConfirmPermanentDelete(const ASubGroupId, ASecondAdminId,
      ARequestId: string; ANowUtc: TDateTime = 0): TCdsDeleteOutcome;

    function CancelPendingDelete(const ASubGroupId, AAdminId,
      ARequestId: string): TCdsDeleteOutcome;

    function UnfreezeGroupDelete(const ASubGroupId, AAdminId: string;
      out AError: string): Boolean;

    function VerifyAdminRecoveryDrill(const ASubGroupId, AAdminId,
      ARecoveryCode: string; out AError: string): Boolean;

    function ExportAuditMetadataJson(const ASubGroupId: string): string;
    function GetCurrentEpoch(const ASubGroupId: string): Int64;
    function IsMemberRevoked(const ASubGroupId, AMemberId: string): Boolean;
    function IsInTrash(const ASubGroupId, AObjectKey: string): Boolean;
    function IsDeleteFrozen(const ASubGroupId: string): Boolean;
  end;

implementation

uses
  System.StrUtils;

function Sha256BytesLower(const ABytes: TBytes): string;
var
  LH: THashSHA2;
begin
  LH := THashSHA2.Create(THashSHA2.TSHA2Version.SHA256);
  if Length(ABytes) > 0 then
    LH.Update(ABytes[0], Length(ABytes));
  Result := LowerCase(LH.HashAsString);
end;

function Sha256TextLower(const AText: string): string;
begin
  Result := Sha256BytesLower(TEncoding.UTF8.GetBytes(AText));
end;

function TCdsDeleteOutcome.ToJson: TJSONObject;
var
  LStatusStr: string;
begin
  case Status of
    dsoMovedToTrash:        LStatusStr := 'moved_to_trash';
    dsoPending14DayUndo:    LStatusStr := 'pending_14day_undo';
    dsoAwaitingSecondAdmin: LStatusStr := 'awaiting_second_admin';
    dsoPermanentlyDeleted:  LStatusStr := 'permanently_deleted';
    dsoBlockedFrozen:       LStatusStr := 'blocked_frozen';
  else
    LStatusStr := 'denied';
  end;
  Result := TJSONObject.Create;
  Result.AddPair('status', LStatusStr);
  Result.AddPair('object_key', ObjectKey);
  Result.AddPair('request_id', RequestId);
  Result.AddPair('undo_expires_utc', UndoExpiresUtc);
  Result.AddPair('alert_mentor', TJSONBool.Create(AlertMentor));
  Result.AddPair('message', MessageZh);
end;

function TCdsRotateOutcome.ToJson: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.AddPair('ok', TJSONBool.Create(Ok));
  Result.AddPair('subgroup_id', SubGroupId);
  Result.AddPair('old_epoch', TJSONNumber.Create(OldEpoch));
  Result.AddPair('new_epoch', TJSONNumber.Create(NewEpoch));
  Result.AddPair('revoked_member_id', RevokedMemberId);
  Result.AddPair('reencrypted_chunks', TJSONNumber.Create(ReencryptedChunkCount));
  Result.AddPair('reuploaded_bytes', TJSONNumber.Create(ReuploadedBytes));
  Result.AddPair('honest_notice', HonestNoticeZh);
  Result.AddPair('estimated_migration_space_bytes',
    TJSONNumber.Create(EstimatedMigrationSpaceBytes));
  Result.AddPair('error', ErrorMessage);
end;

{ TCdsSubGroupState }

constructor TCdsSubGroupState.Create(const ASubGroupId: string);
begin
  inherited Create;
  SubGroupId := ASubGroupId;
  CurrentEpoch := 0;
  DeleteFrozen := False;
  FreezeReasonZh := '';
  BurstDeleteWindowSec := CDS_BURST_DELETE_WINDOW_SEC;
  BurstDeleteThreshold := CDS_BURST_DELETE_THRESHOLD;
  Members := TDictionary<string, TCdsMemberEntry>.Create;
  Admins := TList<TCdsAdminRecoveryEntry>.Create;
  EpochMap := TDictionary<Int64, TCdsEpochKeyRecord>.Create;
  TrashKeys := TDictionary<string, Boolean>.Create;
  PendingDeletes := TDictionary<string, TCdsPendingDeleteEntry>.Create;
  RecentDeleteTicks := TDictionary<string, TList<TDateTime>>.Create;
end;

destructor TCdsSubGroupState.Destroy;
var
  LEp: TCdsEpochKeyRecord;
  LList: TList<TDateTime>;
  LAdm: TCdsAdminRecoveryEntry;
  LMem: TCdsMemberEntry;
begin
  for LList in RecentDeleteTicks.Values do
    LList.Free;
  RecentDeleteTicks.Free;
  for LEp in EpochMap.Values do
  begin
    if Length(LEp.EpochKek32) > 0 then
      FillChar(LEp.EpochKek32[0], Length(LEp.EpochKek32), 0);
    LEp.MemberWraps.Free;
    LEp.AdminWraps.Free;
  end;
  EpochMap.Free;
  for LAdm in Admins do
    if Length(LAdm.RecoveryKey32) > 0 then
      FillChar(LAdm.RecoveryKey32[0], Length(LAdm.RecoveryKey32), 0);
  Admins.Free;
  for LMem in Members.Values do
    if Length(LMem.WrapKey32) > 0 then
      FillChar(LMem.WrapKey32[0], Length(LMem.WrapKey32), 0);
  Members.Free;
  PendingDeletes.Free;
  TrashKeys.Free;
  inherited Destroy;
end;

function TCdsSubGroupState.ActiveAdminCount: Integer;
var
  LMem: TCdsMemberEntry;
begin
  Result := 0;
  for LMem in Members.Values do
    if (LMem.Role = cmrAdmin) and (not LMem.Revoked) then
      Inc(Result);
end;

{ TCdsGroupKeyManager }

constructor TCdsGroupKeyManager.Create;
begin
  inherited Create;
  FLock := TCriticalSection.Create;
  FGroups := TObjectDictionary<string, TCdsSubGroupState>.Create([doOwnsValues]);
end;

destructor TCdsGroupKeyManager.Destroy;
begin
  FGroups.Free;
  FLock.Free;
  inherited Destroy;
end;

class function TCdsGroupKeyManager.IsPinLikeNonRecoveryCode(
  const AInput: string): Boolean;
var
  LTrim: string;
  C: Char;
  LAllDigits: Boolean;
begin
  LTrim := Trim(AInput);
  if LTrim = '' then
    Exit(True);
  if UpperCase(LTrim).StartsWith(VAULT_RECOVERY_PREFIX) then
    Exit(False);
  if Length(LTrim) <= 8 then
  begin
    LAllDigits := True;
    for C in LTrim do
      if not ((C >= '0') and (C <= '9')) then
      begin
        LAllDigits := False;
        Break;
      end;
    if LAllDigits then
      Exit(True);
  end;
  Result := True; // Anything without DKVK1: prefix cannot act as recovery code
end;

class function TCdsGroupKeyManager.ValidateRecoveryCodeIsolated(
  const ACode: string; out AKey32: TBytes; out AError: string): Boolean;
begin
  AKey32 := nil;
  AError := '';
  if IsPinLikeNonRecoveryCode(ACode) then
  begin
    AError := '通行证 4 位查单口令严格与解密恢复码隔离，请输入 53 位 DKVK1: 离线恢复码';
    Exit(False);
  end;
  Result := VaultDecodeRecoveryCode(ACode, AKey32, AError);
end;

procedure TCdsGroupKeyManager.FreeEpochRecord(var ARec: TCdsEpochKeyRecord);
begin
  if Length(ARec.EpochKek32) > 0 then
    FillChar(ARec.EpochKek32[0], Length(ARec.EpochKek32), 0);
  ARec.EpochKek32 := nil;
  FreeAndNil(ARec.MemberWraps);
  FreeAndNil(ARec.AdminWraps);
end;

function TCdsGroupKeyManager.FindGroupLocked(const ASubGroupId: string;
  out AGroup: TCdsSubGroupState; out AError: string): Boolean;
begin
  AGroup := nil;
  AError := '';
  if not FGroups.TryGetValue(LowerCase(Trim(ASubGroupId)), AGroup) then
  begin
    AError := '未找到指定权限子组，拒绝跨组访问';
    Exit(False);
  end;
  Result := True;
end;

function TCdsGroupKeyManager.WrapKeyB64(const AWrappingKey32, ATargetKey32: TBytes;
  const AAadText: string; out AB64, AError: string): Boolean;
var
  LAad, LCipher: TBytes;
begin
  AB64 := '';
  LAad := TEncoding.UTF8.GetBytes(AAadText);
  Result := VaultAes256GcmEncrypt(AWrappingKey32, ATargetKey32, LAad, LCipher, AError);
  if Result then
    AB64 := TNetEncoding.Base64.EncodeBytesToString(LCipher);
end;

function TCdsGroupKeyManager.UnwrapKeyB64(const AWrappingKey32: TBytes;
  const AB64, AAadText: string; out ATargetKey32: TBytes; out AError: string): Boolean;
var
  LAad, LCipher: TBytes;
begin
  ATargetKey32 := nil;
  if AB64 = '' then
  begin
    AError := '缺少密钥封装信封';
    Exit(False);
  end;
  try
    LCipher := TNetEncoding.Base64.DecodeStringToBytes(AB64);
  except
    AError := '密钥封装信封编码损坏';
    Exit(False);
  end;
  LAad := TEncoding.UTF8.GetBytes(AAadText);
  Result := VaultAes256GcmDecrypt(AWrappingKey32, LCipher, LAad, ATargetKey32, AError);
  if Result and (Length(ATargetKey32) <> VAULT_KEY_BYTES) then
  begin
    ATargetKey32 := nil;
    AError := '解封后的密钥长度异常';
    Result := False;
  end;
end;

function TCdsGroupKeyManager.BuildEpochRecordLocked(const ASubGroupId: string;
  AEpoch: Int64; const AEpochKek32: TBytes; AGroup: TCdsSubGroupState;
  out ARec: TCdsEpochKeyRecord; out AError: string): Boolean;
var
  LMem: TCdsMemberEntry;
  LAdm: TCdsAdminRecoveryEntry;
  LB64: string;
begin
  Result := False;
  AError := '';
  ARec.Epoch := AEpoch;
  SetLength(ARec.EpochKek32, Length(AEpochKek32));
  if Length(AEpochKek32) > 0 then
    Move(AEpochKek32[0], ARec.EpochKek32[0], Length(AEpochKek32));
  ARec.MemberWraps := TDictionary<string, string>.Create;
  ARec.AdminWraps := TDictionary<string, string>.Create;
  try
    for LMem in AGroup.Members.Values do
    begin
      if LMem.Revoked then
        Continue;
      if not WrapKeyB64(LMem.WrapKey32, AEpochKek32,
        Format('epoch-mem|%s|%d|%s', [ASubGroupId, AEpoch, LMem.MemberId]),
        LB64, AError) then
      begin
        FreeEpochRecord(ARec);
        Exit;
      end;
      ARec.MemberWraps.AddOrSetValue(LMem.MemberId, LB64);
    end;
    for LAdm in AGroup.Admins do
    begin
      if not WrapKeyB64(LAdm.RecoveryKey32, AEpochKek32,
        Format('epoch-adm|%s|%d|%s', [ASubGroupId, AEpoch, LAdm.AdminId]),
        LB64, AError) then
      begin
        FreeEpochRecord(ARec);
        Exit;
      end;
      ARec.AdminWraps.AddOrSetValue(LAdm.AdminId, LB64);
    end;
    Result := True;
  except
    on E: Exception do
    begin
      AError := E.Message;
      FreeEpochRecord(ARec);
    end;
  end;
end;

function TCdsGroupKeyManager.GetMemberEpochKekLocked(AGroup: TCdsSubGroupState;
  const AMemberId: string; AEpoch: Int64; out AEpochKek32: TBytes;
  out AError: string): Boolean;
var
  LMem: TCdsMemberEntry;
  LEp: TCdsEpochKeyRecord;
  LB64: string;
begin
  Result := False;
  AEpochKek32 := nil;
  AError := '';
  if not AGroup.Members.TryGetValue(LowerCase(Trim(AMemberId)), LMem) then
  begin
    AError := '无权访问该权限子组';
    Exit;
  end;
  if not AGroup.EpochMap.TryGetValue(AEpoch, LEp) then
  begin
    AError := Format('未找到分组世代 %d 的密钥信封', [AEpoch]);
    Exit;
  end;
  if not LEp.MemberWraps.TryGetValue(LMem.MemberId, LB64) then
  begin
    AError := '该成员无权读取此世代的新加密资料（可能已离组撤权）';
    Exit;
  end;
  Result := UnwrapKeyB64(LMem.WrapKey32, LB64,
    Format('epoch-mem|%s|%d|%s', [AGroup.SubGroupId, AEpoch, LMem.MemberId]),
    AEpochKek32, AError);
end;

function TCdsGroupKeyManager.CheckBurstDeleteLocked(AGroup: TCdsSubGroupState;
  const AActorId: string; ANowUtc: TDateTime): Boolean;
var
  LKey: string;
  LList: TList<TDateTime>;
  I: Integer;
begin
  Result := False;
  LKey := LowerCase(Trim(AActorId));
  if not AGroup.RecentDeleteTicks.TryGetValue(LKey, LList) then
  begin
    LList := TList<TDateTime>.Create;
    AGroup.RecentDeleteTicks.Add(LKey, LList);
  end;
  for I := LList.Count - 1 downto 0 do
    if SecondsBetween(ANowUtc, LList[I]) > AGroup.BurstDeleteWindowSec then
      LList.Delete(I);
  LList.Add(ANowUtc);
  if LList.Count >= AGroup.BurstDeleteThreshold then
  begin
    AGroup.DeleteFrozen := True;
    AGroup.FreezeReasonZh := Format(
      '检测到成员 %s 在 %d 秒内连续删除 %d 次，已自动冻结删除操作并告警管理员。',
      [AActorId, AGroup.BurstDeleteWindowSec, LList.Count]);
    Result := True;
  end;
end;

function TCdsGroupKeyManager.InitSubGroup(const ASubGroupId: string;
  const AAdminIds, AAdminRecoveryCodes, AMemberIds: TArray<string>;
  const AMemberWrapKeys: TArray<TBytes>; out AError: string;
  ABurstThreshold: Integer): Boolean;
var
  LGroup: TCdsSubGroupState;
  LSeenFingerprints: TDictionary<string, Boolean>;
  LAdmKey, LEpochKek: TBytes;
  LAdmEntry: TCdsAdminRecoveryEntry;
  LMemEntry: TCdsMemberEntry;
  LEpRec: TCdsEpochKeyRecord;
  LId, LFp, LNormGroup: string;
  I, J: Integer;
  LIsAdmin: Boolean;
begin
  Result := False;
  AError := '';
  LNormGroup := LowerCase(Trim(ASubGroupId));
  if LNormGroup = '' then
  begin
    AError := '权限子组标识不能为空';
    Exit;
  end;
  if (Length(AAdminIds) < 2) or (Length(AAdminRecoveryCodes) <> Length(AAdminIds)) then
  begin
    AError := '课题组管理员恢复密钥必须由至少两位负责人分别离线保管（至少 2 组独立恢复码）';
    Exit;
  end;
  if Length(AMemberIds) <> Length(AMemberWrapKeys) then
  begin
    AError := '成员列表与封装密钥数量不一致';
    Exit;
  end;

  LGroup := TCdsSubGroupState.Create(LNormGroup);
  if ABurstThreshold > 0 then
    LGroup.BurstDeleteThreshold := ABurstThreshold;
  LSeenFingerprints := TDictionary<string, Boolean>.Create;
  try
    for I := 0 to High(AAdminIds) do
    begin
      LId := LowerCase(Trim(AAdminIds[I]));
      if LId = '' then
      begin
        AError := '管理员标识不能为空';
        LGroup.Free;
        Exit;
      end;
      if not ValidateRecoveryCodeIsolated(AAdminRecoveryCodes[I], LAdmKey, AError) then
      begin
        LGroup.Free;
        Exit;
      end;
      LFp := Sha256BytesLower(LAdmKey);
      if LSeenFingerprints.ContainsKey(LFp) then
      begin
        AError := '两位管理员不能共用同一份离线恢复码';
        LGroup.Free;
        Exit;
      end;
      LSeenFingerprints.Add(LFp, True);
      LAdmEntry.AdminId := LId;
      LAdmEntry.CodeFingerprint := Copy(LFp, 1, 16);
      LAdmEntry.RecoveryKey32 := LAdmKey;
      LGroup.Admins.Add(LAdmEntry);
    end;

    for I := 0 to High(AMemberIds) do
    begin
      LId := LowerCase(Trim(AMemberIds[I]));
      if (LId = '') or (Length(AMemberWrapKeys[I]) <> VAULT_KEY_BYTES) then
      begin
        AError := '成员标识或 32 字节成员封装密钥非法';
        LGroup.Free;
        Exit;
      end;
      LIsAdmin := False;
      for J := 0 to High(AAdminIds) do
        if SameText(LId, Trim(AAdminIds[J])) then
        begin
          LIsAdmin := True;
          Break;
        end;
      LMemEntry.MemberId := LId;
      if LIsAdmin then
        LMemEntry.Role := cmrAdmin
      else
        LMemEntry.Role := cmrMember;
      LMemEntry.Revoked := False;
      SetLength(LMemEntry.WrapKey32, VAULT_KEY_BYTES);
      Move(AMemberWrapKeys[I][0], LMemEntry.WrapKey32[0], VAULT_KEY_BYTES);
      LGroup.Members.AddOrSetValue(LId, LMemEntry);
    end;

    if not VaultGenerateKey32(LEpochKek, AError) then
    begin
      LGroup.Free;
      Exit;
    end;
    try
      if not BuildEpochRecordLocked(LNormGroup, 1, LEpochKek, LGroup, LEpRec, AError) then
      begin
        LGroup.Free;
        Exit;
      end;
    finally
      FillChar(LEpochKek[0], Length(LEpochKek), 0);
    end;
    LGroup.EpochMap.Add(1, LEpRec);
    LGroup.CurrentEpoch := 1;

    FLock.Enter;
    try
      FGroups.AddOrSetValue(LNormGroup, LGroup);
    finally
      FLock.Leave;
    end;
    Result := True;
  finally
    LSeenFingerprints.Free;
  end;
end;

function TCdsGroupKeyManager.EncryptChunk(const ASubGroupId, AActorMemberId,
  AObjectKey: string; AChunkIndex: Integer; const APlaintext: TBytes;
  out AEnvelope: TCdsGroupChunkEnvelope; out AError: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LMem: TCdsMemberEntry;
  LEpochKek, LDek, LChunkAad: TBytes;
  LNormMem, LWrappedDek: string;
begin
  Result := False;
  AEnvelope := Default(TCdsGroupChunkEnvelope);
  AError := '';
  LNormMem := LowerCase(Trim(AActorMemberId));

  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, AError) then
      Exit;
    if not LGroup.Members.TryGetValue(LNormMem, LMem) then
    begin
      AError := '当前成员无权写入此权限子组';
      Exit;
    end;
    if LMem.Revoked then
    begin
      AError := '该成员席位已离组撤权，已拒绝继续上传新资料';
      Exit;
    end;
    if not GetMemberEpochKekLocked(LGroup, LNormMem, LGroup.CurrentEpoch,
      LEpochKek, AError) then
      Exit;
    try
      // Level 1: fresh random 32B DEK encrypts chunk data directly.
      if not VaultGenerateKey32(LDek, AError) then
        Exit;
      try
        LChunkAad := TEncoding.UTF8.GetBytes(
          Format('chunk|%s|%s|%d|%d', [LGroup.SubGroupId, AObjectKey, AChunkIndex,
            LGroup.CurrentEpoch]));
        if not VaultAes256GcmEncrypt(LDek, APlaintext, LChunkAad,
          AEnvelope.CipherPacket, AError) then
          Exit;
        // Level 2: wrap chunk DEK with sub-group current epoch KEK (O(1) per chunk!).
        if not WrapKeyB64(LEpochKek, LDek,
          Format('dek|%s|%s|%d|%d', [LGroup.SubGroupId, AObjectKey, AChunkIndex,
            LGroup.CurrentEpoch]), LWrappedDek, AError) then
          Exit;
      finally
        FillChar(LDek[0], Length(LDek), 0);
      end;
      AEnvelope.SubGroupId := LGroup.SubGroupId;
      AEnvelope.ObjectKey := AObjectKey;
      AEnvelope.ChunkIndex := AChunkIndex;
      AEnvelope.Epoch := LGroup.CurrentEpoch;
      AEnvelope.WrappedDekB64 := LWrappedDek;
      AEnvelope.CipherSha256 := Sha256BytesLower(AEnvelope.CipherPacket);
      Result := True;
    finally
      FillChar(LEpochKek[0], Length(LEpochKek), 0);
    end;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.DecryptChunk(const AMemberId: string;
  const AEnvelope: TCdsGroupChunkEnvelope; out APlaintext: TBytes;
  out AError: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LEpochKek, LDek, LChunkAad: TBytes;
  LGotSha: string;
begin
  Result := False;
  APlaintext := nil;
  AError := '';
  LGotSha := Sha256BytesLower(AEnvelope.CipherPacket);
  if (AEnvelope.CipherSha256 <> '') and (not SameText(LGotSha, AEnvelope.CipherSha256)) then
  begin
    AError := '密文块校验哈希不匹配，已丢弃';
    Exit;
  end;

  FLock.Enter;
  try
    if not FindGroupLocked(AEnvelope.SubGroupId, LGroup, AError) then
      Exit;
    if not GetMemberEpochKekLocked(LGroup, AMemberId, AEnvelope.Epoch,
      LEpochKek, AError) then
      Exit;
    try
      if not UnwrapKeyB64(LEpochKek, AEnvelope.WrappedDekB64,
        Format('dek|%s|%s|%d|%d', [LGroup.SubGroupId, AEnvelope.ObjectKey,
          AEnvelope.ChunkIndex, AEnvelope.Epoch]), LDek, AError) then
        Exit;
      try
        LChunkAad := TEncoding.UTF8.GetBytes(
          Format('chunk|%s|%s|%d|%d', [LGroup.SubGroupId, AEnvelope.ObjectKey,
            AEnvelope.ChunkIndex, AEnvelope.Epoch]));
        Result := VaultAes256GcmDecrypt(LDek, AEnvelope.CipherPacket, LChunkAad,
          APlaintext, AError);
      finally
        FillChar(LDek[0], Length(LDek), 0);
      end;
    finally
      FillChar(LEpochKek[0], Length(LEpochKek), 0);
    end;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.RemoveMemberAndRotateEpoch(const ASubGroupId,
  AAdminId, ARevokedMemberId: string;
  AExistingHistoryBytes: Int64): TCdsRotateOutcome;
var
  LGroup: TCdsSubGroupState;
  LAdmin, LTarget: TCdsMemberEntry;
  LNewKek: TBytes;
  LNewEpoch: Int64;
  LEpRec: TCdsEpochKeyRecord;
  LNormAdm, LNormTarget: string;
begin
  Result := Default(TCdsRotateOutcome);
  Result.SubGroupId := LowerCase(Trim(ASubGroupId));
  Result.RevokedMemberId := LowerCase(Trim(ARevokedMemberId));
  Result.ReencryptedChunkCount := 0;
  Result.ReuploadedBytes := 0;
  Result.HonestNoticeZh := CDS_GROUP_REVOCATION_NOTICE_ZH;
  if AExistingHistoryBytes > 0 then
    Result.EstimatedMigrationSpaceBytes := AExistingHistoryBytes;

  LNormAdm := LowerCase(Trim(AAdminId));
  LNormTarget := LowerCase(Trim(ARevokedMemberId));
  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, Result.ErrorMessage) then
      Exit;
    if (not LGroup.Members.TryGetValue(LNormAdm, LAdmin)) or
       (LAdmin.Role <> cmrAdmin) or LAdmin.Revoked then
    begin
      Result.ErrorMessage := '仅在组管理员可执行成员离组与世代密钥轮换';
      Exit;
    end;
    if not LGroup.Members.TryGetValue(LNormTarget, LTarget) then
    begin
      Result.ErrorMessage := '未找到待移除的成员席位';
      Exit;
    end;
    if (LTarget.Role = cmrAdmin) and (not LTarget.Revoked) and (LGroup.ActiveAdminCount <= 1) then
    begin
      Result.ErrorMessage := '不可移除课题组最后一位在组管理员';
      Exit;
    end;
    LTarget.Revoked := True;
    LGroup.Members.AddOrSetValue(LNormTarget, LTarget);

    Result.OldEpoch := LGroup.CurrentEpoch;
    LNewEpoch := LGroup.CurrentEpoch + 1;
    if not VaultGenerateKey32(LNewKek, Result.ErrorMessage) then
      Exit;
    try
      // Only active members + admin offline recovery keys receive the new epoch KEK.
      // Old chunks stay encrypted under prior epochs (ZERO re-encrypt / ZERO re-upload!).
      if not BuildEpochRecordLocked(LGroup.SubGroupId, LNewEpoch, LNewKek,
        LGroup, LEpRec, Result.ErrorMessage) then
        Exit;
    finally
      FillChar(LNewKek[0], Length(LNewKek), 0);
    end;
    LGroup.EpochMap.Add(LNewEpoch, LEpRec);
    LGroup.CurrentEpoch := LNewEpoch;
    Result.NewEpoch := LNewEpoch;
    Result.Ok := True;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.RequestDeleteObject(const ASubGroupId,
  AActorMemberId, AObjectKey: string; ANowUtc: TDateTime): TCdsDeleteOutcome;
var
  LGroup: TCdsSubGroupState;
  LActor: TCdsMemberEntry;
  LPend: TCdsPendingDeleteEntry;
  LNow: TDateTime;
  LNormActor: string;
begin
  Result := Default(TCdsDeleteOutcome);
  Result.ObjectKey := AObjectKey;
  if ANowUtc <= 0 then
    LNow := TTimeZone.Local.ToUniversalTime(Now)
  else
    LNow := ANowUtc;
  LNormActor := LowerCase(Trim(AActorMemberId));

  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, Result.MessageZh) then
    begin
      Result.Status := dsoDenied;
      Exit;
    end;
    if (not LGroup.Members.TryGetValue(LNormActor, LActor)) or LActor.Revoked then
    begin
      Result.Status := dsoDenied;
      Result.MessageZh := '当前成员无权操作或已离组撤权';
      Exit;
    end;
    if LGroup.DeleteFrozen then
    begin
      Result.Status := dsoBlockedFrozen;
      Result.AlertMentor := True;
      Result.MessageZh := LGroup.FreezeReasonZh;
      Exit;
    end;
    if CheckBurstDeleteLocked(LGroup, LNormActor, LNow) then
    begin
      Result.Status := dsoBlockedFrozen;
      Result.AlertMentor := True;
      Result.MessageZh := LGroup.FreezeReasonZh;
      Exit;
    end;

    // Ordinary member has NO permanent delete right: always move to billable trash.
    if LActor.Role <> cmrAdmin then
    begin
      LGroup.TrashKeys.AddOrSetValue(AObjectKey, True);
      Result.Status := dsoMovedToTrash;
      Result.MessageZh := '普通成员无永久删除权限，资料已移入回收区（继续计入空间配额）。';
      Exit;
    end;

    Inc(FDeleteReqSeq);
    LPend := Default(TCdsPendingDeleteEntry);
    LPend.RequestId := 'del_' + Copy(Sha256TextLower(
      ASubGroupId + '|' + AObjectKey + '|' + IntToStr(FDeleteReqSeq) + '|' +
      FormatDateTime('yyyymmddhhnnsszzz', LNow)), 1, 16);
    LPend.ObjectKey := AObjectKey;
    LPend.RequestedBy := LNormActor;
    LGroup.TrashKeys.AddOrSetValue(AObjectKey, True);
    Result.RequestId := LPend.RequestId;

    if LGroup.ActiveAdminCount >= 2 then
    begin
      LPend.IsSingleAdminHold := False;
      LGroup.PendingDeletes.AddOrSetValue(LPend.RequestId, LPend);
      Result.Status := dsoAwaitingSecondAdmin;
      Result.MessageZh := '永久删除已提交，须由另一位在组管理员二次确认后方可执行；资料暂存于回收区。';
    end
    else
    begin
      LPend.IsSingleAdminHold := True;
      LPend.UndoExpiresUtc := IncDay(LNow, CDS_SINGLE_ADMIN_UNDO_DAYS);
      LGroup.PendingDeletes.AddOrSetValue(LPend.RequestId, LPend);
      Result.Status := dsoPending14DayUndo;
      Result.UndoExpiresUtc := DateToISO8601(LPend.UndoExpiresUtc, True);
      Result.MessageZh := Format(
        '单管理员课题组强制执行 %d 天撤销期，期限前可随时撤销；期满后方可执行永久删除。',
        [CDS_SINGLE_ADMIN_UNDO_DAYS]);
    end;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.ConfirmPermanentDelete(const ASubGroupId,
  ASecondAdminId, ARequestId: string; ANowUtc: TDateTime): TCdsDeleteOutcome;
var
  LGroup: TCdsSubGroupState;
  LAdmin: TCdsMemberEntry;
  LPend: TCdsPendingDeleteEntry;
  LNow: TDateTime;
  LNormAdm: string;
begin
  Result := Default(TCdsDeleteOutcome);
  Result.RequestId := ARequestId;
  if ANowUtc <= 0 then
    LNow := TTimeZone.Local.ToUniversalTime(Now)
  else
    LNow := ANowUtc;
  LNormAdm := LowerCase(Trim(ASecondAdminId));

  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, Result.MessageZh) then
    begin
      Result.Status := dsoDenied;
      Exit;
    end;
    if LGroup.DeleteFrozen then
    begin
      Result.Status := dsoBlockedFrozen;
      Result.AlertMentor := True;
      Result.MessageZh := LGroup.FreezeReasonZh;
      Exit;
    end;
    if (not LGroup.Members.TryGetValue(LNormAdm, LAdmin)) or
       (LAdmin.Role <> cmrAdmin) or LAdmin.Revoked then
    begin
      Result.Status := dsoDenied;
      Result.MessageZh := '仅在组管理员可确认永久删除';
      Exit;
    end;
    if not LGroup.PendingDeletes.TryGetValue(ARequestId, LPend) then
    begin
      Result.Status := dsoDenied;
      Result.MessageZh := '未找到对应的待删请求';
      Exit;
    end;
    Result.ObjectKey := LPend.ObjectKey;
    if LPend.Cancelled then
    begin
      Result.Status := dsoDenied;
      Result.MessageZh := '该删除请求已被撤销';
      Exit;
    end;
    if LPend.IsSingleAdminHold then
    begin
      if LNow < LPend.UndoExpiresUtc then
      begin
        Result.Status := dsoPending14DayUndo;
        Result.UndoExpiresUtc := DateToISO8601(LPend.UndoExpiresUtc, True);
        Result.MessageZh := '尚未满 14 天撤销期，已阻止提前永久删除。';
        Exit;
      end;
    end
    else
    begin
      if SameText(LPend.RequestedBy, LNormAdm) then
      begin
        Result.Status := dsoAwaitingSecondAdmin;
        Result.MessageZh := '双管理员确认禁止同一位管理员重复自批，请由另一位管理员确认。';
        Exit;
      end;
    end;

    LPend.Confirmed := True;
    LGroup.PendingDeletes.AddOrSetValue(ARequestId, LPend);
    LGroup.TrashKeys.Remove(LPend.ObjectKey);
    Result.Status := dsoPermanentlyDeleted;
    Result.MessageZh := '已完成审批并永久删除目标资料；每日独立保护恢复快照仍按规则保留。';
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.CancelPendingDelete(const ASubGroupId, AAdminId,
  ARequestId: string): TCdsDeleteOutcome;
var
  LGroup: TCdsSubGroupState;
  LAdmin: TCdsMemberEntry;
  LPend: TCdsPendingDeleteEntry;
begin
  Result := Default(TCdsDeleteOutcome);
  Result.RequestId := ARequestId;
  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, Result.MessageZh) then
    begin
      Result.Status := dsoDenied;
      Exit;
    end;
    if (not LGroup.Members.TryGetValue(LowerCase(Trim(AAdminId)), LAdmin)) or
       (LAdmin.Role <> cmrAdmin) or LAdmin.Revoked then
    begin
      Result.Status := dsoDenied;
      Result.MessageZh := '仅在组管理员可撤销待删请求';
      Exit;
    end;
    if not LGroup.PendingDeletes.TryGetValue(ARequestId, LPend) then
    begin
      Result.Status := dsoDenied;
      Result.MessageZh := '未找到对应的待删请求';
      Exit;
    end;
    LPend.Cancelled := True;
    LGroup.PendingDeletes.AddOrSetValue(ARequestId, LPend);
    LGroup.TrashKeys.Remove(LPend.ObjectKey);
    Result.ObjectKey := LPend.ObjectKey;
    Result.Status := dsoDenied;
    Result.MessageZh := '已撤销永久删除，资料恢复为正常可见状态。';
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.UnfreezeGroupDelete(const ASubGroupId, AAdminId: string;
  out AError: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LAdmin: TCdsMemberEntry;
begin
  Result := False;
  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, AError) then
      Exit;
    if (not LGroup.Members.TryGetValue(LowerCase(Trim(AAdminId)), LAdmin)) or
       (LAdmin.Role <> cmrAdmin) or LAdmin.Revoked then
    begin
      AError := '仅在组管理员可解除批量删改冻结';
      Exit;
    end;
    LGroup.DeleteFrozen := False;
    LGroup.FreezeReasonZh := '';
    Result := True;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.VerifyAdminRecoveryDrill(const ASubGroupId,
  AAdminId, ARecoveryCode: string; out AError: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LKey32, LUnwrapped: TBytes;
  LEp: TCdsEpochKeyRecord;
  LB64, LNormAdm: string;
begin
  Result := False;
  AError := '';
  if not ValidateRecoveryCodeIsolated(ARecoveryCode, LKey32, AError) then
    Exit;
  LNormAdm := LowerCase(Trim(AAdminId));
  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, AError) then
      Exit;
    if not LGroup.EpochMap.TryGetValue(LGroup.CurrentEpoch, LEp) then
    begin
      AError := '未找到当前分组世代信封';
      Exit;
    end;
    if not LEp.AdminWraps.TryGetValue(LNormAdm, LB64) then
    begin
      AError := '该管理员未在当前子组离线恢复名单中';
      Exit;
    end;
    Result := UnwrapKeyB64(LKey32, LB64,
      Format('epoch-adm|%s|%d|%s', [LGroup.SubGroupId, LGroup.CurrentEpoch, LNormAdm]),
      LUnwrapped, AError);
    if Result and (Length(LUnwrapped) > 0) then
      FillChar(LUnwrapped[0], Length(LUnwrapped), 0);
  finally
    FillChar(LKey32[0], Length(LKey32), 0);
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.ExportAuditMetadataJson(
  const ASubGroupId: string): string;
var
  LGroup: TCdsSubGroupState;
  LObj: TJSONObject;
  LArr: TJSONArray;
  LAdm: TCdsAdminRecoveryEntry;
  LErr: string;
begin
  Result := '{}';
  FLock.Enter;
  try
    if not FindGroupLocked(ASubGroupId, LGroup, LErr) then
      Exit;
    LObj := TJSONObject.Create;
    try
      LObj.AddPair('subgroup_id', LGroup.SubGroupId);
      LObj.AddPair('current_epoch', TJSONNumber.Create(LGroup.CurrentEpoch));
      LObj.AddPair('delete_frozen', TJSONBool.Create(LGroup.DeleteFrozen));
      LObj.AddPair('active_admin_count', TJSONNumber.Create(LGroup.ActiveAdminCount));
      LObj.AddPair('trash_count', TJSONNumber.Create(LGroup.TrashKeys.Count));
      LArr := TJSONArray.Create;
      for LAdm in LGroup.Admins do
        LArr.Add(LAdm.AdminId + ':' + LAdm.CodeFingerprint);
      LObj.AddPair('admin_recovery_fingerprints', LArr);
      LObj.AddPair('honest_notice', CDS_GROUP_REVOCATION_NOTICE_ZH);
      Result := LObj.ToJSON;
    finally
      LObj.Free;
    end;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.GetCurrentEpoch(const ASubGroupId: string): Int64;
var
  LGroup: TCdsSubGroupState;
  LErr: string;
begin
  Result := 0;
  FLock.Enter;
  try
    if FindGroupLocked(ASubGroupId, LGroup, LErr) then
      Result := LGroup.CurrentEpoch;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.IsMemberRevoked(const ASubGroupId,
  AMemberId: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LMem: TCdsMemberEntry;
  LErr: string;
begin
  Result := True;
  FLock.Enter;
  try
    if FindGroupLocked(ASubGroupId, LGroup, LErr) and
       LGroup.Members.TryGetValue(LowerCase(Trim(AMemberId)), LMem) then
      Result := LMem.Revoked;
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.IsInTrash(const ASubGroupId,
  AObjectKey: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LErr: string;
begin
  Result := False;
  FLock.Enter;
  try
    if FindGroupLocked(ASubGroupId, LGroup, LErr) then
      Result := LGroup.TrashKeys.ContainsKey(AObjectKey);
  finally
    FLock.Leave;
  end;
end;

function TCdsGroupKeyManager.IsDeleteFrozen(const ASubGroupId: string): Boolean;
var
  LGroup: TCdsSubGroupState;
  LErr: string;
begin
  Result := False;
  FLock.Enter;
  try
    if FindGroupLocked(ASubGroupId, LGroup, LErr) then
      Result := LGroup.DeleteFrozen;
  finally
    FLock.Leave;
  end;
end;

end.
