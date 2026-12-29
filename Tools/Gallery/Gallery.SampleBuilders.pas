{ ============================================================================
  Gallery.SampleBuilders - Page-construction helpers for Gallery.MainForm
  Extracted verbatim to keep Gallery.MainForm.pas below the 2,000-line ceiling.
  ============================================================================ }

unit Gallery.SampleBuilders;

interface

uses
  Winapi.Windows,
  System.SysUtils,
  System.Classes,
  System.Math,
  System.Types,
  System.UITypes,
  Vcl.Graphics,
  Vcl.Controls,
  Vcl.Forms,
  Vcl.ExtCtrls,
  DeepBase.HB.Core,
  DeepBase.HB.DataState.Types,
  DeepBase.HB.VirtualList.Types,
  DeepBase.HB.Grid.Types,
  DeepBase.HB.Waterfall.Types,
  DeepBase.HB.Dialogs.Types,
  DeepBase.HB.Choice.Types,
  DeepBase.HB.CommandPalette.Types,
  DeepBase.HB.Gate.Types,
  DeepBase.HB.AI.Types,
  DeepBase.HB.Terminal.Types,
  DeepBase.HB.Voice.Types,
  DeepBase.VCL.HB.Theme,
  DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Cards,
  DeepBase.VCL.HB.Inputs,
  DeepBase.VCL.HB.Text,
  DeepBase.VCL.HB.Status,
  DeepBase.VCL.HB.Glass,
  DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.SectionHost,
  DeepBase.VCL.HB.Splitter,
  DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Grid,
  DeepBase.VCL.HB.Waterfall,
  DeepBase.VCL.HB.Dialogs,
  DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.CommandPalette,
  DeepBase.VCL.HB.Gate,
  DeepBase.VCL.HB.AI,
  DeepBase.VCL.HB.Terminal,
  DeepBase.VCL.HB.Voice;

procedure BuildGalleryPageControls(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
procedure BuildGalleryPageInputs(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
procedure BuildGalleryPageCards(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
procedure BuildGalleryPageData(AOwner: TComponent; LHost: TPanel; APpi: Integer;
  AOnStateBtnClick: TNotifyEvent; AOnGetCellText: THbGetCellTextEvent;
  out AVirtualList: THbVirtualList; out ADataGrid: THbDataGrid;
  out AGridRows: TArray<TArray<string>>);
procedure BuildGalleryPageWaterfall(AOwner: TComponent; LHost: TPanel; APpi: Integer);
procedure BuildGalleryPageShell(AOwner: TComponent; LHost: TPanel; APpi: Integer);
procedure BuildGalleryPageFlows(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
procedure BuildGalleryPageAiVoice(AOwner: TComponent; LBox: TScrollBox; APpi: Integer;
  AOnVoiceToggleClick: TNotifyEvent; out AVoiceWave: THbVoiceWaveform;
  out ALblFeedback: THbText);

implementation

function Dip(APpi, ADip: Integer): Integer; inline;
begin
  Result := MulDiv(ADip, Max(96, APpi), 96);
end;

procedure BuildGalleryPageControls(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
var
  LSec: THbSectionHeader;
  LBtn: THbButton;
  LDual: THbDualButton;
  LChip: THbChip;
  LBadge: THbBadge;
  LAv: THbAvatar;
  LRing: THbProgressRing;
  LSkel: THbSkeleton;
  LToast: THbToast;
  LTxt: THbText;
  LDot: THbStatusDot;
  LFlex: THbFlexPanel;
  LY: Integer;
begin
  LY := Dip(APpi, 12);
  LSec := THbSectionHeader.Create(AOwner);
  LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 960), Dip(APpi, 28));
  LSec.Title := 'THbButton · 5 种语义样式 + 矢量图标 + 胶囊态 + THbDualButton';
  LSec.Count := 6;
  Inc(LY, Dip(APpi, 38));

  LBtn := THbButton.Create(AOwner); LBtn.Parent := LBox; LBtn.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 124), Dip(APpi, 36));
  LBtn.Caption := '主操作'; LBtn.Kind := bkPrimary; LBtn.IconName := 'check';

  LBtn := THbButton.Create(AOwner); LBtn.Parent := LBox; LBtn.SetBounds(Dip(APpi, 156), LY, Dip(APpi, 124), Dip(APpi, 36));
  LBtn.Caption := '柔和按钮'; LBtn.Kind := bkSoft; LBtn.IconName := 'search';

  LBtn := THbButton.Create(AOwner); LBtn.Parent := LBox; LBtn.SetBounds(Dip(APpi, 292), LY, Dip(APpi, 124), Dip(APpi, 36));
  LBtn.Caption := '幽灵按钮'; LBtn.Kind := bkGhost; LBtn.IconName := 'settings';

  LBtn := THbButton.Create(AOwner); LBtn.Parent := LBox; LBtn.SetBounds(Dip(APpi, 428), LY, Dip(APpi, 124), Dip(APpi, 36));
  LBtn.Caption := '危险操作'; LBtn.Kind := bkDanger;

  LBtn := THbButton.Create(AOwner); LBtn.Parent := LBox; LBtn.SetBounds(Dip(APpi, 564), LY, Dip(APpi, 130), Dip(APpi, 36));
  LBtn.Caption := '胶囊主按钮'; LBtn.Kind := bkPrimary; LBtn.Pill := True;

  LDual := THbDualButton.Create(AOwner); LDual.Parent := LBox; LDual.SetBounds(Dip(APpi, 708), LY, Dip(APpi, 268), Dip(APpi, 36));
  LDual.CaptionFree := '开场白 · 免费'; LDual.CaptionPoints := 'AI 方案'; LDual.PointsCost := 5;
  Inc(LY, Dip(APpi, 52));

  LSec := THbSectionHeader.Create(AOwner);
  LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 960), Dip(APpi, 28));
  LSec.Title := 'THbChip / THbBadge / THbAvatar / THbStatusDot';
  LSec.Count := 14;
  Inc(LY, Dip(APpi, 38));

  LChip := THbChip.Create(AOwner); LChip.Parent := LBox; LChip.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 84), Dip(APpi, 30));
  LChip.Caption := '全部'; LChip.Selected := True;

  LChip := THbChip.Create(AOwner); LChip.Parent := LBox; LChip.SetBounds(Dip(APpi, 114), LY, Dip(APpi, 122), Dip(APpi, 30));
  LChip.Caption := '高价值客户'; LChip.Tone := ttBrand; LChip.Closable := True;

  LChip := THbChip.Create(AOwner); LChip.Parent := LBox; LChip.SetBounds(Dip(APpi, 246), LY, Dip(APpi, 94), Dip(APpi, 30));
  LChip.Caption := '已跟进'; LChip.Tone := DeepBase.VCL.HB.Controls.ttSuccess;

  LChip := THbChip.Create(AOwner); LChip.Parent := LBox; LChip.SetBounds(Dip(APpi, 350), LY, Dip(APpi, 94), Dip(APpi, 30));
  LChip.Caption := '待挽回'; LChip.Tone := DeepBase.VCL.HB.Controls.ttDanger;

  LBadge := THbBadge.Create(AOwner); LBadge.Parent := LBox; LBadge.SetBounds(Dip(APpi, 468), LY + Dip(APpi, 3), Dip(APpi, 86), Dip(APpi, 24));
  LBadge.Caption := '失联97天'; LBadge.Tone := btDanger;

  LBadge := THbBadge.Create(AOwner); LBadge.Parent := LBox; LBadge.SetBounds(Dip(APpi, 564), LY + Dip(APpi, 3), Dip(APpi, 78), Dip(APpi, 24));
  LBadge.Caption := 'VIP客户'; LBadge.Tone := btBrand;

  LBadge := THbBadge.Create(AOwner); LBadge.Parent := LBox; LBadge.SetBounds(Dip(APpi, 652), LY + Dip(APpi, 3), Dip(APpi, 82), Dip(APpi, 24));
  LBadge.Caption := '方形徽章'; LBadge.Shape := hpSquare; LBadge.Tone := btSuccess;

  LAv := THbAvatar.Create(AOwner); LAv.Parent := LBox; LAv.SetBounds(Dip(APpi, 756), LY - Dip(APpi, 2), Dip(APpi, 36), Dip(APpi, 36));
  LAv.Initials := '张'; LAv.Seed := '张'; LAv.StatusDot := sdOnline;

  LAv := THbAvatar.Create(AOwner); LAv.Parent := LBox; LAv.SetBounds(Dip(APpi, 804), LY - Dip(APpi, 2), Dip(APpi, 36), Dip(APpi, 36));
  LAv.Initials := '李'; LAv.Seed := '李'; LAv.Size := avsL; LAv.StatusDot := sdAway;

  LAv := THbAvatar.Create(AOwner); LAv.Parent := LBox; LAv.SetBounds(Dip(APpi, 852), LY - Dip(APpi, 2), Dip(APpi, 36), Dip(APpi, 36));
  LAv.Initials := '王'; LAv.Seed := '王'; LAv.Size := avsL; LAv.StatusDot := sdOffline;
  Inc(LY, Dip(APpi, 46));

  LDot := THbStatusDot.Create(AOwner); LDot.Parent := LBox; LDot.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 140), Dip(APpi, 24));
  LDot.Status := sdSuccess; LDot.Pulse := True; LDot.ShowLabel := True; LDot.Caption := '服务运行中 (呼吸)';

  LDot := THbStatusDot.Create(AOwner); LDot.Parent := LBox; LDot.SetBounds(Dip(APpi, 180), LY, Dip(APpi, 120), Dip(APpi, 24));
  LDot.Status := sdWarning; LDot.ShowLabel := True; LDot.Caption := '待审核队列';

  LDot := THbStatusDot.Create(AOwner); LDot.Parent := LBox; LDot.SetBounds(Dip(APpi, 316), LY, Dip(APpi, 120), Dip(APpi, 24));
  LDot.Status := sdDanger; LDot.ShowLabel := True; LDot.Caption := '门禁拦截';

  LDot := THbStatusDot.Create(AOwner); LDot.Parent := LBox; LDot.SetBounds(Dip(APpi, 452), LY, Dip(APpi, 120), Dip(APpi, 24));
  LDot.Status := sdMuted; LDot.ShowLabel := True; LDot.Caption := '已离线';
  Inc(LY, Dip(APpi, 40));

  LSec := THbSectionHeader.Create(AOwner);
  LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 960), Dip(APpi, 28));
  LSec.Title := 'THbProgressRing / THbSkeleton / THbToast / THbText / THbFlexPanel';
  LSec.Count := 8;
  Inc(LY, Dip(APpi, 38));

  LRing := THbProgressRing.Create(AOwner); LRing.Parent := LBox; LRing.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 68), Dip(APpi, 68));
  LRing.Percent := 78.0;

  LRing := THbProgressRing.Create(AOwner); LRing.Parent := LBox; LRing.SetBounds(Dip(APpi, 104), LY, Dip(APpi, 68), Dip(APpi, 68));
  LRing.Indeterminate := True;

  LSkel := THbSkeleton.Create(AOwner); LSkel.Parent := LBox; LSkel.SetBounds(Dip(APpi, 194), LY + Dip(APpi, 8), Dip(APpi, 240), Dip(APpi, 18));
  LSkel := THbSkeleton.Create(AOwner); LSkel.Parent := LBox; LSkel.SetBounds(Dip(APpi, 194), LY + Dip(APpi, 38), Dip(APpi, 170), Dip(APpi, 18));

  LToast := THbToast.Create(AOwner); LToast.Parent := LBox; LToast.SetBounds(Dip(APpi, 460), LY, Dip(APpi, 480), Dip(APpi, 36));
  LToast.Kind := tkSuccess; LToast.MessageText := 'THbToast (Success)：已通过合规检查并保存快照';

  LToast := THbToast.Create(AOwner); LToast.Parent := LBox; LToast.SetBounds(Dip(APpi, 460), LY + Dip(APpi, 44), Dip(APpi, 480), Dip(APpi, 36));
  LToast.Kind := tkWarning; LToast.MessageText := 'THbToast (Warning)：检测到新 DPI 档位，已自动缩放';
  Inc(LY, Dip(APpi, 96));

  LTxt := THbText.Create(AOwner); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 220), Dip(APpi, 26)); LTxt.Role := trHeading; LTxt.Caption := 'THbText · Heading';

  LTxt := THbText.Create(AOwner); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(Dip(APpi, 250), LY + Dip(APpi, 2), Dip(APpi, 200), Dip(APpi, 24)); LTxt.Role := trSubheading; LTxt.Caption := 'Subheading 副标题';

  LTxt := THbText.Create(AOwner); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(Dip(APpi, 460), LY + Dip(APpi, 2), Dip(APpi, 150), Dip(APpi, 24)); LTxt.Role := trSuccess; LTxt.Caption := 'Success 语义绿';

  LTxt := THbText.Create(AOwner); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(Dip(APpi, 620), LY + Dip(APpi, 2), Dip(APpi, 150), Dip(APpi, 24)); LTxt.Role := trWarning; LTxt.Caption := 'Warning 警示琥珀';

  LTxt := THbText.Create(AOwner); LTxt.Parent := LBox; LTxt.AutoSize := False;
  LTxt.SetBounds(Dip(APpi, 780), LY + Dip(APpi, 2), Dip(APpi, 150), Dip(APpi, 24)); LTxt.Role := trDanger; LTxt.Caption := 'Danger 危险红';
  Inc(LY, Dip(APpi, 40));

  LFlex := THbFlexPanel.Create(AOwner);
  LFlex.Parent := LBox;
  LFlex.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 54));
  for var K := 1 to 5 do
  begin
    LBtn := THbButton.Create(AOwner);
    LBtn.Parent := LFlex;
    LBtn.Caption := Format('Flex 子项 %d', [K]);
    LBtn.Width := Dip(APpi, 128);
    LBtn.Height := Dip(APpi, 34);
    if K = 1 then LBtn.Kind := bkPrimary else LBtn.Kind := bkSoft;
  end;
end;

procedure BuildGalleryPageInputs(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
var
  LSec: THbSectionHeader;
  LEdt: THbEdit;
  LCmb: THbComboBox;
  LChk: THbCheckBox;
  LTog: THbToggleSwitch;
  LThemeSel: THbThemeSelector;
  LY: Integer;
begin
  LY := Dip(APpi, 16);
  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 28)); LSec.Title := 'THbEdit · 单行矢量输入框 & THbComboBox · 矢量下拉框';
  Inc(LY, Dip(APpi, 40));

  LEdt := THbEdit.Create(AOwner); LEdt.Parent := LBox; LEdt.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 300), Dip(APpi, 38));
  LEdt.PlaceholderText := '输入联系人称谓或关键词搜索...';

  LEdt := THbEdit.Create(AOwner); LEdt.Parent := LBox; LEdt.SetBounds(Dip(APpi, 340), LY, Dip(APpi, 300), Dip(APpi, 38));
  LEdt.Text := '已填写内容（支持焦点描边与高亮）';

  LCmb := THbComboBox.Create(AOwner); LCmb.Parent := LBox; LCmb.SetBounds(Dip(APpi, 660), LY, Dip(APpi, 280), Dip(APpi, 38));
  LCmb.PlaceholderText := '选择筛选条件';
  LCmb.Items.Add('全部活跃联系人');
  LCmb.Items.Add('近 7 天纪念日提醒');
  LCmb.Items.Add('高价值核心贵人');
  LCmb.ItemIndex := 0;
  Inc(LY, Dip(APpi, 58));

  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 28)); LSec.Title := 'THbCheckBox · 复选框 & THbToggleSwitch · 胶囊开关';
  Inc(LY, Dip(APpi, 40));

  LChk := THbCheckBox.Create(AOwner); LChk.Parent := LBox; LChk.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 245), Dip(APpi, 30));
  LChk.Caption := '已勾选：启用本地 DPAPI 加密'; LChk.Checked := True;

  LChk := THbCheckBox.Create(AOwner); LChk.Parent := LBox; LChk.SetBounds(Dip(APpi, 280), LY, Dip(APpi, 215), Dip(APpi, 30));
  LChk.Caption := '未勾选：静默后台校验'; LChk.Checked := False;

  LTog := THbToggleSwitch.Create(AOwner); LTog.Parent := LBox; LTog.SetBounds(Dip(APpi, 510), LY, Dip(APpi, 160), Dip(APpi, 30));
  LTog.Checked := True; LTog.OnText := '合规开启'; LTog.OffText := '已关闭';

  LTog := THbToggleSwitch.Create(AOwner); LTog.Parent := LBox; LTog.SetBounds(Dip(APpi, 686), LY, Dip(APpi, 160), Dip(APpi, 30));
  LTog.Checked := False; LTog.OnText := '自动备份'; LTog.OffText := '手动模式';
  Inc(LY, Dip(APpi, 56));

  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 28)); LSec.Title := 'THbThemeSelector · 内置主题色板选择器（点击实时切换全窗体主题）';
  Inc(LY, Dip(APpi, 40));

  LThemeSel := THbThemeSelector.Create(AOwner);
  LThemeSel.Parent := LBox;
  LThemeSel.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 340), Dip(APpi, 42));
end;

procedure BuildGalleryPageCards(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
var
  LCard: THbCard;
  LStat: THbStatBig;
  LRow: THbListRow;
  LEmpty: THbEmptyState;
  LGlass: THbGlassPanel;
  LTxt: THbText;
  LY: Integer;
begin
  LY := Dip(APpi, 16);
  LCard := THbCard.Create(AOwner); LCard.Parent := LBox; LCard.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 450), Dip(APpi, 92));
  LCard.Kind := ckHero;
  LStat := THbStatBig.Create(AOwner); LStat.Parent := LCard; LStat.SetBounds(Dip(APpi, 18), Dip(APpi, 14), Dip(APpi, 240), Dip(APpi, 64));
  LStat.Value := '6,580'; LStat.Caption := '已建索核心联系人 (THbCard Hero)'; LStat.Emphasis := peHero;

  LCard := THbCard.Create(AOwner); LCard.Parent := LBox; LCard.SetBounds(Dip(APpi, 490), LY, Dip(APpi, 450), Dip(APpi, 92));
  LCard.Kind := ckSurface;
  LStat := THbStatBig.Create(AOwner); LStat.Parent := LCard; LStat.SetBounds(Dip(APpi, 18), Dip(APpi, 14), Dip(APpi, 200), Dip(APpi, 64));
  LStat.Value := '61'; LStat.Caption := '原生微信标签组';
  LStat := THbStatBig.Create(AOwner); LStat.Parent := LCard; LStat.SetBounds(Dip(APpi, 230), Dip(APpi, 14), Dip(APpi, 200), Dip(APpi, 64));
  LStat.Value := '100%'; LStat.Caption := 'BSK2 盲检对账一致'; LStat.Emphasis := peNormal;
  Inc(LY, Dip(APpi, 110));

  LRow := THbListRow.Create(AOwner); LRow.Parent := LBox; LRow.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 920), Dip(APpi, 60));
  LRow.AvatarSeed := '陈'; LRow.Title := '陈架构师'; LRow.Badge1Text := '核心贵人'; LRow.Badge1Tone := btBrand;
  LRow.ContextText := '上次致谢：2026-10-01 寄送明前龙井 · 纪念日 11-28';
  LRow.FreeButtonText := '看 30 秒小抄'; LRow.PointsButtonText := '破冰递笔'; LRow.PointsCost := 0;
  Inc(LY, Dip(APpi, 68));

  LRow := THbListRow.Create(AOwner); LRow.Parent := LBox; LRow.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 920), Dip(APpi, 60));
  LRow.AvatarSeed := '林'; LRow.Title := '林法务顾问'; LRow.Badge1Text := '已跟进'; LRow.Badge1Tone := btSuccess;
  LRow.ContextText := '合规合同条款逐字把关 · 数据隐私协议已确认';
  LRow.FreeButtonText := '查看记录'; LRow.PointsButtonText := '追记近况'; LRow.PointsCost := 2;
  LRow.Dimmed := True;
  Inc(LY, Dip(APpi, 78));

  LEmpty := THbEmptyState.Create(AOwner); LEmpty.Parent := LBox; LEmpty.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 450), Dip(APpi, 176));
  LEmpty.Glyph := '✓'; LEmpty.Title := 'THbEmptyState · 当前清单已清空';
  LEmpty.Hint := '所有待回访贵人都在健康联系节奏内，无需焦虑打扰';
  LEmpty.ActionCaption := '查看全部历史记录';

  LGlass := THbGlassPanel.Create(AOwner); LGlass.Parent := LBox; LGlass.SetBounds(Dip(APpi, 490), LY, Dip(APpi, 450), Dip(APpi, 176));
  LGlass.Acrylic := True; LGlass.DropShadow := True;
  LTxt := THbText.Create(AOwner); LTxt.Parent := LGlass; LTxt.AutoSize := False;
  LTxt.Role := trHeading; LTxt.Caption := 'THbGlassPanel · 柔光玻璃容器';
  LTxt.SetBounds(Dip(APpi, 20), Dip(APpi, 24), Dip(APpi, 400), Dip(APpi, 30));
  LTxt := THbText.Create(AOwner); LTxt.Parent := LGlass; LTxt.AutoSize := False;
  LTxt.Role := trMuted; LTxt.WordWrap := True;
  LTxt.Caption := '支持 Acrylic 透明层次、DropShadow 双层柔和阴影与 FadeIn/FadeOut 渐隐过渡，适合浮层卡片与详情抽屉。';
  LTxt.SetBounds(Dip(APpi, 20), Dip(APpi, 64), Dip(APpi, 400), Dip(APpi, 80));
end;

procedure BuildGalleryPageData(AOwner: TComponent; LHost: TPanel; APpi: Integer;
  AOnStateBtnClick: TNotifyEvent; AOnGetCellText: THbGetCellTextEvent;
  out AVirtualList: THbVirtualList; out ADataGrid: THbDataGrid;
  out AGridRows: TArray<TArray<string>>);
var
  LBar, LSplit: TPanel;
  LBtn: THbButton;
  LAct1, LAct2: THbVirtualListAction;
  I: Integer;
begin
  LBar := TPanel.Create(AOwner);
  LBar.Parent := LHost;
  LBar.Align := alTop;
  LBar.Height := Dip(APpi, 46);
  LBar.BevelOuter := bvNone;
  LBar.ParentBackground := False;

  for I := 0 to 3 do
  begin
    LBtn := THbButton.Create(AOwner);
    LBtn.Parent := LBar;
    LBtn.Tag := I;
    LBtn.OnClick := AOnStateBtnClick;
    LBtn.SetBounds(Dip(APpi, 20 + I * 136), Dip(APpi, 6), Dip(APpi, 124), Dip(APpi, 32));
    case I of
      0: begin LBtn.Caption := '态1: 有数据'; LBtn.Kind := bkPrimary; end;
      1: begin LBtn.Caption := '态2: 验证为空'; LBtn.Kind := bkSoft; end;
      2: begin LBtn.Caption := '态3: 未加载'; LBtn.Kind := bkSoft; end;
      3: begin LBtn.Caption := '态4: 拉取失败'; LBtn.Kind := bkDanger; end;
    end;
  end;

  LSplit := TPanel.Create(AOwner);
  LSplit.Parent := LHost;
  LSplit.Align := alClient;
  LSplit.BevelOuter := bvNone;
  LSplit.ParentBackground := False;
  LSplit.Padding.SetBounds(Dip(APpi, 20), Dip(APpi, 8), Dip(APpi, 20), Dip(APpi, 16));

  AVirtualList := THbVirtualList.Create(AOwner);
  AVirtualList.Parent := LSplit;
  AVirtualList.Align := alLeft;
  AVirtualList.Width := Dip(APpi, 360);
  if THbTheme.CurrentDensity = hdCompact then
    AVirtualList.Density := ldCompact
  else
    AVirtualList.Density := ldComfort;
  LAct1.ActionKey := 'read';
  LAct1.Caption := '已读';
  LAct1.Tone := btBrand;
  LAct2.ActionKey := 'snooze';
  LAct2.Caption := '10m';
  LAct2.Tone := btNeutral;
  AVirtualList.SetDefaultItemActions([LAct1, LAct2]);
  AVirtualList.AddItem('vl-1', 'g1', '今日可走动', '赵总监 · 供应链华东仓扩建负责人', '正在筹备年底华东仓扩建项目二期评审会', '上次互动 3 天前', btBrand, '小抄就绪');
  AVirtualList.AddItem('vl-2', 'g1', '今日可走动', '陈架构师 · 天使引荐人', '11-28 重要纪念日临近 · 提前准备致谢问候', '已记致谢 2 次', btSuccess, '贵人');
  AVirtualList.AddItem('vl-3', 'g2', '近期新动态', '林法务顾问 · 隐私合规与企业授权', '协助梳理数据隐私协议与条款审计清单', '上次互动 8 天前', btNeutral, '温和');
  AVirtualList.AddItem('vl-4', 'g2', '近期新动态', '周总 · 渠道伙伴', '咨询企业版便携部署包离线激活流程', '上次互动 14 天前', btWarning, '待跟进');
  AVirtualList.AddItem('vl-5', 'g2', '近期新动态', '孙财务 · 大客户结算中心', '确认年度采购框架协议与电子签章排期', '上次互动 18 天前', btBrand, '跟进中');
  AVirtualList.AddItem('vl-6', 'g3', '长期维护', '吴研发 · 平台网关小组', '同步高分辨率多屏 DPI 适配回归结果', '上次互动 21 天前', btSuccess, '稳定');
  AVirtualList.AddItem('vl-7', 'g3', '长期维护', '刘采购 · 战略合作部', '计划一季度开展桌面端苹果质感外壳试点', '上次互动 26 天前', btNeutral, '关注');
  AVirtualList.AddItem('vl-8', 'g3', '长期维护', '郑顾问 · 行业生态委员会', '邀请参与开年智能化人机交互主题闭门沙龙', '上次互动 30 天前', btWarning, '待约见');
  AVirtualList.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(8), 'demo:virtual_list');

  SetLength(AGridRows, 8);
  AGridRows[0] := ['R-001', 'DeepAxis.exe r13', 'Win64 VCL', '200% HiDPI 通过'];
  AGridRows[1] := ['R-002', 'hj.exe r8', '合规商业版', '350/350 合规通过'];
  AGridRows[2] := ['R-003', 'BSK2 盲索引', 'Core / DB1', '6,580 联系人对账 0 差'];
  AGridRows[3] := ['R-004', 'T12 纯文本分类', 'TodayObservations', 'XML 误报清零'];
  AGridRows[4] := ['R-005', 'HjReleaseGate', 'Python 工具', 'PE/DPAPI 门禁通过'];
  AGridRows[5] := ['R-006', 'HjPortablePackager', 'Python 工具', 'ZIP 防篡改回验通过'];
  AGridRows[6] := ['R-007', 'TFireDACConfigStorage', 'DeepBase C1', '16,143 ops/s (4.4x)'];
  AGridRows[7] := ['R-008', 'ILLMRowSet', 'DeepBase B1', '零 Data.DB 耦合'];

  ADataGrid := THbDataGrid.Create(AOwner);
  ADataGrid.Parent := LSplit;
  ADataGrid.Align := alClient;
  ADataGrid.Margins.Left := Dip(APpi, 16);
  ADataGrid.AlignWithMargins := True;
  ADataGrid.FillColumnsToClientWidth := True;
  if THbTheme.CurrentDensity = hdCompact then
  begin
    ADataGrid.RowHeight := Dip(APpi, 30);
    ADataGrid.HeaderHeight := Dip(APpi, 32);
  end
  else
  begin
    ADataGrid.RowHeight := Dip(APpi, 38);
    ADataGrid.HeaderHeight := Dip(APpi, 38);
  end;
  ADataGrid.AddColumn('id', '编号', Dip(APpi, 82), gctText, taLeftJustify, 0.7);
  ADataGrid.AddColumn('mod', '模块 / 组件', Dip(APpi, 190), gctText, taLeftJustify, 1.5);
  ADataGrid.AddColumn('layer', '所属层', Dip(APpi, 128), gctText, taLeftJustify, 1.0);
  ADataGrid.AddColumn('status', '验收实测结论', Dip(APpi, 230), gctText, taLeftJustify, 1.8);
  ADataGrid.RowCount := Length(AGridRows);
  ADataGrid.OnGetCellText := AOnGetCellText;
  ADataGrid.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(Length(AGridRows)), 'demo:grid');
end;

procedure BuildGalleryPageWaterfall(AOwner: TComponent; LHost: TPanel; APpi: Integer);
var
  LWF: THbFacetWaterfall;
begin
  LHost.Padding.SetBounds(Dip(APpi, 20), Dip(APpi, 8), Dip(APpi, 20), Dip(APpi, 16));
  LWF := THbFacetWaterfall.Create(AOwner);
  LWF.Parent := LHost;
  LWF.Align := alClient;
  LWF.FacetWidth := 148;
  LWF.InspectorWidth := 220;
  LWF.AddFacet('start', '起步步骤', 3);
  LWF.AddFacet('today', '今日重点', 2);
  LWF.AddFacet('audit', '合规审计', 1);

  LWF.AddCard('wf-1', 'start', '起步步骤', '1. 接入本地只读微信库',
    '安全建立临时快照并验证机主身份', '零侵入写入、全过程只读校验、支持 WAL 隔离副本。',
    '“先核验机主，再读入联系人。”', wisCompleted, btSuccess, '', 0);
  LWF.AddCard('wf-2', 'start', '起步步骤', '2. 生成 BSK2 密钥化盲索引',
    '6,580 联系人全字段秒级检索，重启后零掉失', '基于 Windows CNG BCryptGenRandom 生成随机主密钥。',
    '“密文检索与明文逐 ID 对账 100% 一致。”', wisActive, btBrand, '', 0);
  LWF.AddCard('wf-3', 'start', '起步步骤', '3. 本地 DPAPI 加密备份',
    '一键生成可校验的多版本加密快照', '恢复前自动留底，支持 --verify-backup 无窗验真。',
    '', wisNormal, btNeutral, '', 0);

  LWF.AddCard('wf-4', 'today', '今日重点', '陈架构师 · 纪念日临近',
    '11-28 重要节点，建议温和问候', '受助情境：杭州创业低谷期引荐投资人。', '', wisActive, btBrand, '', 0);
  LWF.AddCard('wf-5', 'today', '今日重点', '赵总监 · 华东仓扩建跟进',
    '近 7 天有互动，备好 30 秒小抄', '破冰递笔仅就位至剪贴板，最后一下由本人亲手发出。', '', wisNormal, btSuccess, '', 0);

  LWF.AddCard('wf-6', 'audit', '合规审计', 'V1–V6 六项否决线全绿',
    '零外发、零红点、零评分、零微信 Hook', '已由 HjReleaseGate.py 与 350 条合规单测双跑验证。', '', wisCompleted, btSuccess, '', 0);

  LWF.DataState := THbDataState.CreateHasData(THbQualifiedCount.Exact(6), 'gallery:waterfall');
  LWF.FocusFacet('start');
  LWF.SetCardDetailExpanded('wf-2', True);
end;

procedure BuildGalleryPageShell(AOwner: TComponent; LHost: TPanel; APpi: Integer);
var
  LLeft, LRight, LSec1Body, LSec2Body: TPanel;
  LTabs: THbPageControl;
  LSplit: THbSplitter;
  LSecHost: THbSectionHost;
  LSum1, LSum2, LSum3: THbSummaryBar;
  LTxt: THbText;
begin
  LHost.Padding.SetBounds(Dip(APpi, 20), Dip(APpi, 8), Dip(APpi, 20), Dip(APpi, 16));

  LTabs := THbPageControl.Create(AOwner);
  LTabs.Parent := LHost;
  LTabs.Align := alTop;
  LTabs.Height := Dip(APpi, 42);
  LTabs.AddTab('t1', '今日工作台', 4, False);
  LTabs.AddTab('t2', '30秒记忆小抄', 12, False);
  LTabs.AddTab('t3', '恩情贵人簿', 2, True);
  LTabs.AddTab('t4', '合规审计日志', 0, True);
  LTabs.ActiveTabIndex := 0;

  LLeft := TPanel.Create(AOwner);
  LLeft.Parent := LHost;
  LLeft.Align := alLeft;
  LLeft.Width := Dip(APpi, 440);
  LLeft.BevelOuter := bvNone;
  LLeft.ParentBackground := False;
  LLeft.Padding.Top := Dip(APpi, 12);

  LSecHost := THbSectionHost.Create(AOwner);
  LSecHost.Parent := LLeft;
  LSecHost.Align := alClient;
  LSecHost.AddSection('sec_a', '可折叠分区 A · 布局与状态持久化', 32, 180);
  LSecHost.AddSection('sec_b', '可折叠分区 B · PerMonitorV2 缩放信息', 32, 160);

  LSec1Body := TPanel.Create(AOwner); LSec1Body.BevelOuter := bvNone; LSec1Body.ParentBackground := False;
  LTxt := THbText.Create(AOwner); LTxt.Parent := LSec1Body; LTxt.AutoSize := False; LTxt.WordWrap := True;
  LSec1Body.Padding.SetBounds(Dip(APpi, 12), Dip(APpi, 10), Dip(APpi, 12), Dip(APpi, 10)); LTxt.Align := alClient;
  LTxt.Caption := '点击标题栏可平滑折叠/展开。THbSectionHost 支持与 THbDisplayStateManager 联动，自动跨进程记忆展开高度。';
  LSecHost.AttachContent('sec_a', LSec1Body);

  LSec2Body := TPanel.Create(AOwner); LSec2Body.BevelOuter := bvNone; LSec2Body.ParentBackground := False;
  LTxt := THbText.Create(AOwner); LTxt.Parent := LSec2Body; LTxt.AutoSize := False; LTxt.WordWrap := True;
  LSec2Body.Padding.SetBounds(Dip(APpi, 12), Dip(APpi, 10), Dip(APpi, 12), Dip(APpi, 10)); LTxt.Align := alClient;
  LTxt.Caption := Format('当前窗体 CurrentPPI = %d (%d%% 缩放)。拖动中间的 THbSplitter 可实时调整左右分栏比例。',
    [APpi, Round(APpi * 100 / 96)]);
  LSecHost.AttachContent('sec_b', LSec2Body);

  LSplit := THbSplitter.Create(AOwner);
  LSplit.Parent := LHost;
  LSplit.Align := alLeft;
  LSplit.TargetControl := LLeft;

  LRight := TPanel.Create(AOwner);
  LRight.Parent := LHost;
  LRight.Align := alClient;
  LRight.BevelOuter := bvNone;
  LRight.ParentBackground := False;
  LRight.Padding.SetBounds(Dip(APpi, 16), Dip(APpi, 12), Dip(APpi, 8), Dip(APpi, 8));

  LSum1 := THbSummaryBar.Create(AOwner); LSum1.Parent := LRight; LSum1.Align := alTop;
  LSum1.CollapsedSize := 54; LSum1.ExpandedSize := 112; LSum1.Height := Dip(APpi, 54);
  LSum1.StepIndex := 1; LSum1.Title := '步骤一：契约冻结与只读基线检查';
  LSum1.SummaryText := '已锁定允许写路径与保护测试集'; LSum1.StatusText := '已完成';
  LSum1.StatusTone := btSuccess; LSum1.State := DeepBase.HB.Dialogs.Types.ssCompleted;
  LSum1.Margins.Bottom := Dip(APpi, 8); LSum1.AlignWithMargins := True;

  LSum2 := THbSummaryBar.Create(AOwner); LSum2.Parent := LRight; LSum2.Align := alTop;
  LSum2.CollapsedSize := 54; LSum2.ExpandedSize := 112; LSum2.Height := Dip(APpi, 54);
  LSum2.StepIndex := 2; LSum2.Title := '步骤二：SPW 独立沙盒与反事实门禁';
  LSum2.SummaryText := '双跑一致、静态边界与复杂度检查进行中';
  LSum2.State := ssActive; LSum2.StatusText := '进行中'; LSum2.StatusTone := btBrand;
  LSum2.Margins.Bottom := Dip(APpi, 8); LSum2.AlignWithMargins := True;

  LSum3 := THbSummaryBar.Create(AOwner); LSum3.Parent := LRight; LSum3.Align := alTop;
  LSum3.CollapsedSize := 54; LSum3.ExpandedSize := 112; LSum3.Height := Dip(APpi, 54);
  LSum3.StepIndex := 3; LSum3.Title := '步骤三：异族模型复核与精确提交';
  LSum3.SummaryText := '待前序门禁通过后自动触发'; LSum3.StatusText := '等待中';
  LSum3.StatusTone := btNeutral; LSum3.State := ssPending;
end;

procedure BuildGalleryPageFlows(AOwner: TComponent; LBox: TScrollBox; APpi: Integer);
var
  LChoice: THbChoiceDeck;
  LPal: THbCommandPalette;
  LGate: THbGatePanel;
  LSec: THbSectionHeader;
  LY: Integer;
begin
  LY := Dip(APpi, 12);
  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 28)); LSec.Title := 'THbChoiceDeck · 0-9 数字键快选决策卡 & THbCommandPalette · 命令面板';
  Inc(LY, Dip(APpi, 36));

  LChoice := THbChoiceDeck.Create(AOwner);
  LChoice.Parent := LBox;
  LChoice.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 460), Dip(APpi, 434));
  LChoice.ContextTitle := '破冰语气快选（支持点击或按 1-4）';
  LChoice.StepInfo := '第 2 / 3 步';
  LChoice.SetOptions(['自然家常 · 温和寒暄', '克制得体 · 商务问候', '温暖关切 · 纪念日致谢', '简明直达 · 分享线索'], 1);

  LPal := THbCommandPalette.Create(AOwner);
  LPal.Parent := LBox;
  LPal.SetBounds(Dip(APpi, 500), LY, Dip(APpi, 460), Dip(APpi, 434));
  LPal.AddCommand('cmd.cue', '打开 30 秒记忆小抄搜索', '导航', 'Ctrl+Shift+M', 'search');
  LPal.AddCommand('cmd.patron', '切换至恩情贵人簿', '导航', 'Ctrl+2', 'star');
  LPal.AddCommand('cmd.backup', '立即执行 DPAPI 加密本地备份', '数据', 'Ctrl+B', 'shield');
  LPal.AddCommand('cmd.gate', '运行 V1–V6 合规门禁自检', '合规', 'F7', 'check');
  LPal.AddCommand('cmd.theme', '切换亮色/暗色主题', '外观', 'Ctrl+T', 'sun');
  LPal.ShowPalette;
  Inc(LY, Dip(APpi, 452));

  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 28)); LSec.Title := 'THbGatePanel · 编译器风格合规与工程门禁面板';
  Inc(LY, Dip(APpi, 36));

  LGate := THbGatePanel.Create(AOwner);
  LGate.Parent := LBox;
  LGate.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 240));
  LGate.AddRule('V1-SEND', '零自动外发守卫通过', sePass, '全仓不含自动发送消息分支，最终由本人亲手发出。');
  LGate.AddRule('V6-ISOLATE', '商业版零微信 Hook 隔离通过', sePass, 'PE 二进制扫描零禁用词命中。');
  LGate.AddRule('DPI-02', '检测到历史窗体高度偏小', seWarning, '建议在 200% DPI 下钳制到显示器工作区。', '调用 Monitor.WorkareaRect 钳制');
  LGate.AddRule('DEBT-T13', '示例：互动指标快照滞后（模拟拦截项）', seError, 'Data.db 仍为旧快照，需触发一次增量重采。', '运行增量重采并复核 rows_outbound_gt0 > 0');
end;

procedure BuildGalleryPageAiVoice(AOwner: TComponent; LBox: TScrollBox; APpi: Integer;
  AOnVoiceToggleClick: TNotifyEvent; out AVoiceWave: THbVoiceWaveform;
  out ALblFeedback: THbText);
var
  LSec: THbSectionHeader;
  LAI: THbAIConsole;
  LKV1, LKV2: THbKeyValRow;
  LStream: THbStreamBlock;
  LBtnRec: THbButton;
  LVCard: THbVoiceFieldCard;
  LVItem: THbVoiceFieldItem;
  LY: Integer;
begin
  LY := Dip(APpi, 6);
  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 26)); LSec.Title := 'THbAIConsole · 思考链 + 结构化 Diff 提案交互台';
  Inc(LY, Dip(APpi, 30));

  LAI := THbAIConsole.Create(AOwner);
  LAI.Parent := LBox;
  LAI.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 328));
  LAI.TokenCount := 1842;
  LAI.AddThoughtStep('已读取本地 30 秒记忆小抄与近 30 天客观互动摘要', '零原始聊天正文外发，仅保留结构化要点。', 142, 3);
  LAI.AddThoughtStep('生成温和开场白草稿，通过 V1/V2 语气自检', '零感叹号、零催办词汇。', 218, 2);
  LAI.AddDiffProposal('prop-1', 'recent_concern', '最近关心事项', '筹备仓储方案', '年底华东仓扩建（12月初定址）', '依据刚刚记录的跟进纪要补全客观时间节点');
  Inc(LY, Dip(APpi, 336));

  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 26)); LSec.Title := 'THbKeyValRow (脱敏与复制) & THbStreamBlock (流式思考折叠)';
  Inc(LY, Dip(APpi, 30));

  LKV1 := THbKeyValRow.Create(AOwner); LKV1.Parent := LBox; LKV1.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 455), Dip(APpi, 38));
  LKV1.KeyText := '当前发布指纹'; LKV1.ValueText := 'sha256:20dbcb4b...047e17a8'; LKV1.IsMonospace := True;
  LKV1.BadgeText := '已签名'; LKV1.BadgeTone := btSuccess; LKV1.CanCopy := True;

  LKV2 := THbKeyValRow.Create(AOwner); LKV2.Parent := LBox; LKV2.SetBounds(Dip(APpi, 495), LY, Dip(APpi, 465), Dip(APpi, 38));
  LKV2.KeyText := 'DPAPI 保护密钥'; LKV2.ValueText := 'dpapi:v1:local-machine-secret-token';
  LKV2.IsMasked := True; LKV2.BadgeText := '本机加密'; LKV2.BadgeTone := btBrand;
  Inc(LY, Dip(APpi, 44));

  LStream := THbStreamBlock.Create(AOwner); LStream.Parent := LBox; LStream.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 96));
  LStream.Stage := DeepBase.HB.Terminal.Types.ssCompleted;
  LStream.ThoughtDurationSec := 1.4;
  LStream.ThoughtText := '已核对 32 个 VCL HB 单元接口与 200% HiDPI 缩放比例，无二次缩放冲突。';
  LStream.ContentText := 'THbStreamBlock 输出示例：支持流式输出阶段切换（Thinking / Committed / Completed / Error）与点击折叠思考过程。';
  Inc(LY, Dip(APpi, 104));

  LSec := THbSectionHeader.Create(AOwner); LSec.Parent := LBox;
  LSec.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 940), Dip(APpi, 26)); LSec.Title := 'THbVoiceWaveform (声波录制) & THbVoiceFieldCard (语音抽取确认卡)';
  Inc(LY, Dip(APpi, 30));

  AVoiceWave := THbVoiceWaveform.Create(AOwner);
  AVoiceWave.Parent := LBox;
  AVoiceWave.SetBounds(Dip(APpi, 20), LY, Dip(APpi, 340), Dip(APpi, 104));
  AVoiceWave.DurationSec := 18;

  LBtnRec := THbButton.Create(AOwner);
  LBtnRec.Parent := LBox;
  LBtnRec.SetBounds(Dip(APpi, 374), LY + Dip(APpi, 32), Dip(APpi, 116), Dip(APpi, 36));
  LBtnRec.Caption := '演示声波';
  LBtnRec.Kind := bkSoft;
  LBtnRec.OnClick := AOnVoiceToggleClick;

  LVCard := THbVoiceFieldCard.Create(AOwner);
  LVCard.Parent := LBox;
  LVCard.SetBounds(Dip(APpi, 506), LY, Dip(APpi, 454), Dip(APpi, 128));
  LVItem := Default(THbVoiceFieldItem);
  LVItem.FieldKey := 'milestone';
  LVItem.FieldLabel := '重要纪念日（语音抽取）';
  LVItem.OldValue := '未记录';
  LVItem.ExtractedValue := '11-28 杭州创业周年';
  LVItem.CurrentValue := '11-28 杭州创业周年';
  LVItem.OriginalQuote := '“下周四 11 月 28 号是陈老师帮我们牵线满三周年，记得寄盒茶。”';
  LVItem.Confidence := 0.94;
  LVItem.IsLowConfidence := False;
  LVItem.Status := vfsPending;
  LVCard.Item := LVItem;

  ALblFeedback := THbText.Create(AOwner);
  ALblFeedback.Parent := LBox;
  ALblFeedback.AutoSize := False;
  ALblFeedback.Role := trMuted;
  ALblFeedback.Caption := '提示：点击“演示声波”可切换动态波形动画，点击语音卡可直接就地编辑或确认。';
  ALblFeedback.SetBounds(Dip(APpi, 20), LY + Dip(APpi, 114), Dip(APpi, 470), Dip(APpi, 24));
end;

end.
