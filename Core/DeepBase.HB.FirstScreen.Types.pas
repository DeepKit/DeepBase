{ ============================================================================
  DeepBase.HB.FirstScreen.Types - Pure Data Models for 15-Second First Screen

  Gate 0:
  1. 复用检查：现有最近邻是 Core/DeepBase.HB.GuidedFlow.Types.pas（多步向导步骤），
     不含首屏两级分类示例菜单、AI 帮写副标声明、三行预演卡或百宝箱目录契约。
  2. 不复用理由：15 秒极洁首屏的数据结构需被 VCL 组件、便携包 JSON 与 DUnitX
     无界面单测共用，故置于纯 RTL Core 单元。
  3. 落位：DeepBase/Core/DeepBase.HB.FirstScreen.Types.pas（登记入 DeepBaseCore.dpk）。
  ============================================================================ }

unit DeepBase.HB.FirstScreen.Types;

interface

uses
  System.SysUtils,
  System.JSON,
  System.Generics.Collections;

type
  THbExamplePresetItem = record
    Category: string;
    Title: string;
    PayloadText: string;
    PreviewLine1: string;
    PreviewLine2: string;
    PreviewLine3: string;
  end;

  THbPreviewCardData = record
    Line1WillDo: string;
    Line2WhereSaved: string;
    Line3UndoSafe: string;
  end;

  THbPartnerRecommendation = record
    AppId: string;
    DisplayName: string;
    OneLineBenefit: string;
    DownloadUrl: string;
    IsInstalled: Boolean;
  end;

  THbTreasureCatalogItem = record
    AppId: string;
    DisplayName: string;
    TagLine: string;
    Category: string;
    DownloadUrl: string;
    ExeHint: string;
    IsInstalled: Boolean;
  end;

function BuiltInTreasureCatalog: TArray<THbTreasureCatalogItem>;
function ParseTreasureCatalogJson(const AJson: string;
  out AItems: TArray<THbTreasureCatalogItem>): Boolean;
function BuildAiHelperPrompt(const AUserIntent: string;
  AIncludeOptInContext: Boolean; const AOptInSnippet: string): string;

implementation

function BuiltInTreasureCatalog: TArray<THbTreasureCatalogItem>;
begin
  SetLength(Result, 5);
  Result[0].AppId := 'duerun';
  Result[0].DisplayName := 'DueRun 准点办';
  Result[0].TagLine := '把每天重复检查与定时提醒变成点一下就能跑的流程';
  Result[0].Category := '定时与办公';
  Result[0].DownloadUrl := 'https://deepkit.top/download/duerun';
  Result[0].ExeHint := 'DueRun.exe';

  Result[1].AppId := 'printemo';
  Result[1].DisplayName := 'PrintEmo 打印易';
  Result[1].TagLine := '面单与票据一键精准排版，省掉反复试打废纸';
  Result[1].Category := '办公打印';
  Result[1].DownloadUrl := 'https://deepkit.top/download/printemo';
  Result[1].ExeHint := 'PrintEmo.exe';

  Result[2].AppId := 'deepprism';
  Result[2].DisplayName := 'DeepPrism 深比';
  Result[2].TagLine := '多模型同题盲测比稿，一眼看清谁答得更稳';
  Result[2].Category := '写作与AI';
  Result[2].DownloadUrl := 'https://deepkit.top/download/deepprism';
  Result[2].ExeHint := 'DeepPrism.exe';

  Result[3].AppId := 'deepwebgw';
  Result[3].DisplayName := 'deepWebGW 轮渡';
  Result[3].TagLine := '本地统一模型通道管理，不用来回复制多套密钥';
  Result[3].Category := '网络与通道';
  Result[3].DownloadUrl := 'https://deepkit.top/download/deepwebgw';
  Result[3].ExeHint := 'deepWebGW.exe';

  Result[4].AppId := 'huanjin';
  Result[4].DisplayName := '唤金';
  Result[4].TagLine := '把零散灵感与日常任务收拢在一张温暖清单里';
  Result[4].Category := '效率与清单';
  Result[4].DownloadUrl := 'https://deepkit.top/download/huanjin';
  Result[4].ExeHint := 'HuanJin.exe';
end;

function ParseTreasureCatalogJson(const AJson: string;
  out AItems: TArray<THbTreasureCatalogItem>): Boolean;
var
  LVal: TJSONValue;
  LArr: TJSONArray;
  LObj: TJSONObject;
  I: Integer;
  It: THbTreasureCatalogItem;
begin
  Result := False;
  SetLength(AItems, 0);
  if Trim(AJson) = '' then Exit;
  LVal := TJSONObject.ParseJSONValue(AJson);
  if not (LVal is TJSONObject) then
  begin
    LVal.Free;
    Exit;
  end;
  try
    if not TJSONObject(LVal).TryGetValue<TJSONArray>('items', LArr) then Exit;
    for I := 0 to LArr.Count - 1 do
    begin
      if not (LArr.Items[I] is TJSONObject) then Continue;
      LObj := TJSONObject(LArr.Items[I]);
      It := Default(THbTreasureCatalogItem);
      LObj.TryGetValue<string>('app_id', It.AppId);
      LObj.TryGetValue<string>('display_name', It.DisplayName);
      LObj.TryGetValue<string>('tag_line', It.TagLine);
      LObj.TryGetValue<string>('category', It.Category);
      LObj.TryGetValue<string>('download_url', It.DownloadUrl);
      LObj.TryGetValue<string>('exe_hint', It.ExeHint);
      if (It.AppId <> '') and (It.DisplayName <> '') then
        AItems := AItems + [It];
    end;
    Result := Length(AItems) > 0;
  finally
    LVal.Free;
  end;
end;

function BuildAiHelperPrompt(const AUserIntent: string;
  AIncludeOptInContext: Boolean; const AOptInSnippet: string): string;
begin
  Result := '请帮我把下面这个需求整理成简洁、可直接执行的步骤清单（不含隐私信息）：'#13#10 +
            Trim(AUserIntent);
  if AIncludeOptInContext and (Trim(AOptInSnippet) <> '') then
    Result := Result + #13#10#13#10'补充背景（我已手动勾选附带）：'#13#10 + Trim(AOptInSnippet);
end;

end.
