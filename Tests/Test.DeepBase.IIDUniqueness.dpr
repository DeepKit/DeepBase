program Test.DeepBase.IIDUniqueness;

{$APPTYPE CONSOLE}

uses
  System.SysUtils,
  System.Classes,
  System.TypInfo,
  System.Rtti,
  System.Generics.Collections,
  DeepBase.Types,
  DeepBase.Interfaces,
  DeepBase.Services.Interfaces,
  DeepBase.Memory,
  DeepBase.RateLimiter,
  DeepBase.Serialization,
  DeepBase.WorkerQueue,
  DeepBase.Metrics,
  DeepBase.DataBinding;

type
  TMockLogger = class(TInterfacedObject, IDeepBaseLogger)
  public
    procedure Log(const Msg: string; Level: TLogLevel = llInfo; const Source: string = '');
    procedure Debug(const Msg: string; const Source: string = '');
    procedure Info(const Msg: string; const Source: string = '');
    procedure Warn(const Msg: string; const Source: string = '');
    procedure Error(const Msg: string; const Source: string = '');
    procedure Fatal(const Msg: string; const Source: string = '');
    procedure LogException(E: Exception; const Msg: string = ''; Level: TLogLevel = llError);
    function GetMinLevel: TLogLevel;
    procedure SetMinLevel(Value: TLogLevel);
  end;

  TMockPoolable = class(TInterfacedObject, IPoolable)
  public
    procedure Reset;
  end;

  TMockSerializer = class(TInterfacedObject, ISerializer)
  private
    FOptions: TSerializationOptions;
  public
    function Serialize(AObject: TObject): string;
    function SerializeToStream(AObject: TObject; AStream: TStream): Boolean;
    function Deserialize(const AData: string; AClass: TClass): TObject;
    function DeserializeFromStream(AStream: TStream; AClass: TClass): TObject;
    function GetOptions: TSerializationOptions;
    procedure SetOptions(const AOptions: TSerializationOptions);
  end;

  TMockSerValueConverter = class(TInterfacedObject, ISerializerValueConverter)
  public
    function CanConvert(ATypeInfo: PTypeInfo): Boolean;
    function Serialize(const AValue: TValue; AContext: TSerializationContext): TValue;
    function Deserialize(const AValue: TValue; ATargetType: PTypeInfo; AContext: TSerializationContext): TValue;
  end;

  TMockJobStorage = class(TInterfacedObject, IJobStorage)
  public
    procedure SaveJob(const AJob: TJob);
    procedure DeleteJob(const AJobId: TJobId);
    function LoadJob(const AJobId: TJobId): TJob;
    function LoadPendingJobs: TObjectList<TJob>;
    function LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>;
    procedure Clear;
  end;

procedure FailTest(const AMsg: string);
begin
  Writeln(ErrOutput, 'IID_UNIQUENESS_FAIL: ' + AMsg);
  Halt(1);
end;

procedure RequireTrue(ACond: Boolean; const AMsg: string);
begin
  if not ACond then
    FailTest(AMsg);
end;

{ TMockLogger }
procedure TMockLogger.Log(const Msg: string; Level: TLogLevel; const Source: string); begin end;
procedure TMockLogger.Debug(const Msg: string; const Source: string); begin end;
procedure TMockLogger.Info(const Msg: string; const Source: string); begin end;
procedure TMockLogger.Warn(const Msg: string; const Source: string); begin end;
procedure TMockLogger.Error(const Msg: string; const Source: string); begin end;
procedure TMockLogger.Fatal(const Msg: string; const Source: string); begin end;
procedure TMockLogger.LogException(E: Exception; const Msg: string; Level: TLogLevel); begin end;
function TMockLogger.GetMinLevel: TLogLevel; begin Result := llInfo; end;
procedure TMockLogger.SetMinLevel(Value: TLogLevel); begin end;

{ TMockPoolable }
procedure TMockPoolable.Reset; begin end;

{ TMockSerializer }
function TMockSerializer.Serialize(AObject: TObject): string; begin Result := ''; end;
function TMockSerializer.SerializeToStream(AObject: TObject; AStream: TStream): Boolean; begin Result := False; end;
function TMockSerializer.Deserialize(const AData: string; AClass: TClass): TObject; begin Result := nil; end;
function TMockSerializer.DeserializeFromStream(AStream: TStream; AClass: TClass): TObject; begin Result := nil; end;
function TMockSerializer.GetOptions: TSerializationOptions; begin Result := FOptions; end;
procedure TMockSerializer.SetOptions(const AOptions: TSerializationOptions); begin FOptions := AOptions; end;

{ TMockSerValueConverter }
function TMockSerValueConverter.CanConvert(ATypeInfo: PTypeInfo): Boolean; begin Result := False; end;
function TMockSerValueConverter.Serialize(const AValue: TValue; AContext: TSerializationContext): TValue; begin Result := TValue.Empty; end;
function TMockSerValueConverter.Deserialize(const AValue: TValue; ATargetType: PTypeInfo; AContext: TSerializationContext): TValue; begin Result := TValue.Empty; end;

{ TMockJobStorage }
procedure TMockJobStorage.SaveJob(const AJob: TJob); begin end;
procedure TMockJobStorage.DeleteJob(const AJobId: TJobId); begin end;
function TMockJobStorage.LoadJob(const AJobId: TJobId): TJob; begin Result := nil; end;
function TMockJobStorage.LoadPendingJobs: TObjectList<TJob>; begin Result := nil; end;
function TMockJobStorage.LoadJobsByStatus(AStatus: TJobStatus): TObjectList<TJob>; begin Result := nil; end;
procedure TMockJobStorage.Clear; begin end;

var
  LObj, MObj, SObj, CObj, WObj: IInterface;
  Guids: array[0..16] of TGUID;
  Names: array[0..16] of string;
  I, J: Integer;
begin
  LObj := TMockLogger.Create;
  RequireTrue(Supports(LObj, IDeepBaseLogger), 'LObj must support IDeepBaseLogger');
  RequireTrue(not Supports(LObj, IEncodingService), 'Counterfactual failed: LObj must not support IEncodingService');

  MObj := TMockPoolable.Create;
  RequireTrue(Supports(MObj, IPoolable), 'MObj must support IPoolable');
  RequireTrue(not Supports(MObj, IRateLimiter), 'Counterfactual failed: MObj must not support IRateLimiter');

  SObj := TMockSerializer.Create;
  RequireTrue(Supports(SObj, ISerializer), 'SObj must support ISerializer');
  RequireTrue(not Supports(SObj, IMetric), 'Counterfactual failed: SObj must not support IMetric');

  CObj := TMockSerValueConverter.Create;
  RequireTrue(Supports(CObj, ISerializerValueConverter), 'CObj must support ISerializerValueConverter');
  RequireTrue(not Supports(CObj, DeepBase.DataBinding.IValueConverter), 'Counterfactual failed: CObj must not support DeepBase.DataBinding.IValueConverter');

  WObj := TMockJobStorage.Create;
  RequireTrue(Supports(WObj, IJobStorage), 'WObj must support IJobStorage');
  RequireTrue(not Supports(WObj, ISerializerValueConverter), 'Counterfactual failed: WObj must not support ISerializerValueConverter');

  Guids[0]  := GetTypeData(TypeInfo(IDeepBaseLogger))^.Guid;          Names[0]  := 'IDeepBaseLogger';
  Guids[1]  := GetTypeData(TypeInfo(IEncodingService))^.Guid;         Names[1]  := 'IEncodingService';
  Guids[2]  := GetTypeData(TypeInfo(IDeepBaseI18n))^.Guid;            Names[2]  := 'IDeepBaseI18n';
  Guids[3]  := GetTypeData(TypeInfo(IPasswordService))^.Guid;         Names[3]  := 'IPasswordService';
  Guids[4]  := GetTypeData(TypeInfo(IDeepBaseMRU))^.Guid;             Names[4]  := 'IDeepBaseMRU';
  Guids[5]  := GetTypeData(TypeInfo(IRandomService))^.Guid;           Names[5]  := 'IRandomService';
  Guids[6]  := GetTypeData(TypeInfo(IDeepBaseManager))^.Guid;         Names[6]  := 'IDeepBaseManager';
  Guids[7]  := GetTypeData(TypeInfo(ICryptoService))^.Guid;           Names[7]  := 'ICryptoService';
  Guids[8]  := GetTypeData(TypeInfo(DeepBase.DataBinding.IValueConverter))^.Guid; Names[8] := 'DataBinding.IValueConverter';
  Guids[9]  := GetTypeData(TypeInfo(IHashService))^.Guid;             Names[9]  := 'IHashService';
  Guids[10] := GetTypeData(TypeInfo(IPoolable))^.Guid;                Names[10] := 'IPoolable';
  Guids[11] := GetTypeData(TypeInfo(IRateLimiter))^.Guid;             Names[11] := 'IRateLimiter';
  Guids[12] := GetTypeData(TypeInfo(IMetric))^.Guid;                  Names[12] := 'IMetric';
  Guids[13] := GetTypeData(TypeInfo(ISerializer))^.Guid;              Names[13] := 'ISerializer';
  Guids[14] := GetTypeData(TypeInfo(ISerializerValueConverter))^.Guid;Names[14] := 'ISerializerValueConverter';
  Guids[15] := GetTypeData(TypeInfo(IJobStorage))^.Guid;              Names[15] := 'IJobStorage';
  Guids[16] := GetTypeData(TypeInfo(DeepBase.Metrics.IScopedTimer))^.Guid; Names[16] := 'Metrics.IScopedTimer';

  for I := Low(Guids) to High(Guids) do
  begin
    RequireTrue(not IsEqualGUID(Guids[I], TGUID.Empty), 'Empty GUID for ' + Names[I]);
    for J := I + 1 to High(Guids) do
      RequireTrue(not IsEqualGUID(Guids[I], Guids[J]),
        Format('GUID collision between %s and %s', [Names[I], Names[J]]));
  end;

  Writeln('IID_UNIQUENESS_PASS (5 counterfactual Supports pairs + 17/17 distinct runtime GUIDs)');
end.
