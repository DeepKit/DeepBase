unit DeepBase.VCL.HB.Fonts;

{*******************************************************************************
  WO-20261013-DA-UX-003 R5: 统一字号阶梯的唯一写入口。

  问题: 全项目 `Font.Size := 9/10/11/16/32` 逐处硬编码 —— 同一语义在不同面板
  出现两个值, 改字号要逐个找; 且像素字号不随 HB 主题 token 与 DPI 换算走,
  200% DPI 下文字压盖/截断就是这么来的 (UX-002 §6 附带发现)。

  设计: 语义角色 (英雄数字/标题/正文/辅助/表格数值) → token (SizeXL/SizeL/SizeM/SizeS)
  → 由 THbTheme.GetScaledDIP 统一做 DPI 换算。
  调用面只写 ApplyHbFontRole(Ctrl, frTitle)，不许再写 Font.Size := N。值的映射只有这里一份, 改字号只改这里。

  与 HB 自绘控件的分工: THbCustomControl 内部用 ScaleDIP(Tokens.Size*) 直接取
  像素; 本单元只服务 VCL 标准控件 (TLabel/TEdit/TMemo/TButton/TStringGrid 等),
  因为它们拿不到 token。两者同源, 不会出现两套口径。
*******************************************************************************}

interface

uses
  System.Classes, System.UITypes, Vcl.Graphics, Vcl.Controls;

type
  /// <summary>语义字号角色。不绑定具体像素 —— 像素由 token + DPI 决定。</summary>
  THbFontRole = (
    frDisplay,    // 英雄数字/大屏统计值 (SizeXL)
    frTitle,      // 页面/区块标题 (SizeL)
    frSubtitle,   // 区块副标题/强调正文 (SizeM)
    frBody,       // 正文/列表项 (SizeM)
    frAux,        // 辅助说明/次要信息 (SizeS)
    frNumeric     // 统计数字/表格数值 (SizeM)
  );

/// <summary>把 AFont 设为某个语义角色的字号与字体族。ABold 由调用面按需给,
/// 默认不加粗 —— 加粗是视觉强调, 属于调用面决策, 不塞进阶梯。</summary>
procedure SetHbFontRole(AFont: TFont; ARole: THbFontRole; ABold: Boolean = False);

/// <summary>把控件的 Font 设为某个语义角色的字号与字体族。控件的 Font 在
/// TControl 上是 protected, 故用同类伪装读取 (见 THackControl)。</summary>
procedure ApplyHbFontRole(AControl: TControl; ARole: THbFontRole = frBody;
  ABold: Boolean = False);

implementation

uses
  DeepBase.HB.Core, DeepBase.VCL.HB.Theme;

type
  /// <summary>只为访问 protected 的 Font。不加字段 —— 那是安全的类型伪装,
  /// 加了就不再是。与 DpiLayout 里 THackControl 同一手法。</summary>
  THackControl = class(TControl)
  public
    property Font;
  end;

function RoleToken(ARole: THbFontRole): Single;
var
  LTokens: THbTokens;
begin
  LTokens := THbTheme.Tokens;
  case ARole of
    frDisplay:       Result := LTokens.SizeXL;
    frTitle:         Result := LTokens.SizeL;
    frAux:           Result := LTokens.SizeS;
  else
    // frSubtitle / frBody / frNumeric 同为 SizeM —— 副标题只是 body 的
    // 另一种叫法 (强调由 ABold 决定), 不是更小的一档。分成两档会让
    // "同一语义两个值"重新出现在阶梯里。
    Result := LTokens.SizeM;
  end;
end;

procedure SetHbFontRole(AFont: TFont; ARole: THbFontRole; ABold: Boolean);
var
  LPx: Single;
begin
  if AFont = nil then
    Exit;
  // token 的语义是 DIP(px), TFont.Height 要的是像素高度的负值。
  // 走 THbTheme.GetScaledDIP 而不是 DoCreates —— 这是唯一换算点, 保证
  // 主题切换与 DPI 变化后全部调用面一起变。
  LPx := THbTheme.GetScaledDIP(RoleToken(ARole));
  AFont.Name := THbTheme.Tokens.FontFamily;
  AFont.Height := -Round(LPx);
  if ABold then
    AFont.Style := AFont.Style + [fsBold]
  else
    AFont.Style := AFont.Style - [fsBold];
end;

procedure ApplyHbFontRole(AControl: TControl; ARole: THbFontRole;
  ABold: Boolean);
var
  LFont: TFont;
begin
  if AControl = nil then
    Exit;
  LFont := THackControl(AControl).Font;
  if LFont = nil then
    Exit;
  SetHbFontRole(LFont, ARole, ABold);
end;
end.
