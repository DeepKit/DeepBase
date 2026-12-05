{ ============================================================================
  DeepBase.HB.Theme.Parser - JSON Design Token Parser & Theme Inheritance

  Description: Parses JSON theme descriptors and diff-inherits token groups
               into THbThemeDefinition records without depending on THbTheme.
  ============================================================================ }

unit DeepBase.HB.Theme.Parser;

{$WARN IMPLICIT_STRING_CAST OFF}

interface

uses
  System.SysUtils,
  System.UITypes,
  System.JSON,
  DeepBase.HB.Theme.Types;

type
  THbInheritResolverFunc = reference to function(const AThemeId: string; out ADef: THbThemeDefinition): Boolean;

  /// <summary>
  /// Pure parser transforming HB JSON theme definitions into typed THbTokens records.
  /// </summary>
  THbThemeJsonParser = record
  public
    class function ParseColor(const AHex: string; ADefault: TAlphaColor = TAlphaColors.Null): TAlphaColor; static;
    class procedure ParseTokensFromJson(AObj: TJSONObject; var ATokens: THbTokens); static;
    class function ParseThemeFromJson(const AJson: string; const AResolveInherit: THbInheritResolverFunc;
      out ADef: THbThemeDefinition): Boolean; static;
  end;

implementation

class function THbThemeJsonParser.ParseColor(const AHex: string; ADefault: TAlphaColor): TAlphaColor;
var
  S: string;
  R, G, B, A: Byte;
  Val: UInt32;
begin
  S := Trim(AHex);
  if S.StartsWith('#') then
    S := S.Substring(1);

  if Length(S) = 6 then
  begin
    if TryStrToUInt('$' + S, Val) then
    begin
      R := Byte((Val shr 16) and $FF);
      G := Byte((Val shr 8) and $FF);
      B := Byte(Val and $FF);
      A := $FF;
      Exit((A shl 24) or (R shl 16) or (G shl 8) or B);
    end;
  end
  else if Length(S) = 8 then
  begin
    if TryStrToUInt('$' + S, Val) then
    begin
      A := Byte((Val shr 24) and $FF);
      R := Byte((Val shr 16) and $FF);
      G := Byte((Val shr 8) and $FF);
      B := Byte(Val and $FF);
      Exit((A shl 24) or (R shl 16) or (G shl 8) or B);
    end;
  end;

  Result := ADefault;
end;

class procedure THbThemeJsonParser.ParseTokensFromJson(AObj: TJSONObject; var ATokens: THbTokens);
var
  Val: TJSONValue;
  SubObj: TJSONObject;
begin
  if not Assigned(AObj) then Exit;

  // Surface
  Val := AObj.Values['surface'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['surface'] <> nil then
      ATokens.Surface := ParseColor(SubObj.Values['surface'].Value, ATokens.Surface);
    if SubObj.Values['surfaceAlt'] <> nil then
      ATokens.SurfaceAlt := ParseColor(SubObj.Values['surfaceAlt'].Value, ATokens.SurfaceAlt);
    if SubObj.Values['border'] <> nil then
      ATokens.Border := ParseColor(SubObj.Values['border'].Value, ATokens.Border);
    if SubObj.Values['soft'] <> nil then
      ATokens.Soft := ParseColor(SubObj.Values['soft'].Value, ATokens.Soft);
    if SubObj.Values['sunken'] <> nil then
      ATokens.Sunken := ParseColor(SubObj.Values['sunken'].Value, ATokens.Sunken);
    if SubObj.Values['elevation1'] <> nil then
      ATokens.Elevation1 := ParseColor(SubObj.Values['elevation1'].Value, ATokens.Elevation1);
    if SubObj.Values['elevation2'] <> nil then
      ATokens.Elevation2 := ParseColor(SubObj.Values['elevation2'].Value, ATokens.Elevation2);
    if SubObj.Values['elevation3'] <> nil then
      ATokens.Elevation3 := ParseColor(SubObj.Values['elevation3'].Value, ATokens.Elevation3);
    if SubObj.Values['surfaceQuiet'] <> nil then
      ATokens.SurfaceQuiet := ParseColor(SubObj.Values['surfaceQuiet'].Value, ATokens.SurfaceQuiet)
    else
      // Derive quiet surface from active theme surface so dark themes never inherit light default white.
      ATokens.SurfaceQuiet := ATokens.Surface;
  end;

  // Ink
  Val := AObj.Values['ink'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['ink'] <> nil then
      ATokens.Ink := ParseColor(SubObj.Values['ink'].Value, ATokens.Ink);
    if SubObj.Values['inkMuted'] <> nil then
      ATokens.InkMuted := ParseColor(SubObj.Values['inkMuted'].Value, ATokens.InkMuted);
    if SubObj.Values['fontScale'] is TJSONNumber then
      ATokens.FontScale := TJSONNumber(SubObj.Values['fontScale']).AsDouble;
  end;

  // Brand
  Val := AObj.Values['brand'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['primary'] <> nil then
      ATokens.Primary := ParseColor(SubObj.Values['primary'].Value, ATokens.Primary);
    if SubObj.Values['primaryHover'] <> nil then
      ATokens.PrimaryHover := ParseColor(SubObj.Values['primaryHover'].Value, ATokens.PrimaryHover);
    if SubObj.Values['primaryPressed'] <> nil then
      ATokens.PrimaryPressed := ParseColor(SubObj.Values['primaryPressed'].Value, ATokens.PrimaryPressed);
    if SubObj.Values['onPrimary'] <> nil then
      ATokens.OnPrimary := ParseColor(SubObj.Values['onPrimary'].Value, ATokens.OnPrimary);
    if SubObj.Values['heroGradFrom'] <> nil then
      ATokens.HeroGradFrom := ParseColor(SubObj.Values['heroGradFrom'].Value, ATokens.HeroGradFrom);
    if SubObj.Values['heroGradTo'] <> nil then
      ATokens.HeroGradTo := ParseColor(SubObj.Values['heroGradTo'].Value, ATokens.HeroGradTo);
    if SubObj.Values['focusRing'] <> nil then
      ATokens.FocusRing := ParseColor(SubObj.Values['focusRing'].Value, ATokens.FocusRing);
  end;

  // Status
  Val := AObj.Values['status'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['success'] <> nil then
      ATokens.Success := ParseColor(SubObj.Values['success'].Value, ATokens.Success);
    if SubObj.Values['successSoft'] <> nil then
      ATokens.SuccessSoft := ParseColor(SubObj.Values['successSoft'].Value, ATokens.SuccessSoft);
    if SubObj.Values['warning'] <> nil then
      ATokens.Warning := ParseColor(SubObj.Values['warning'].Value, ATokens.Warning);
    if SubObj.Values['warningSoft'] <> nil then
      ATokens.WarningSoft := ParseColor(SubObj.Values['warningSoft'].Value, ATokens.WarningSoft);
    if SubObj.Values['danger'] <> nil then
      ATokens.Danger := ParseColor(SubObj.Values['danger'].Value, ATokens.Danger);
    if SubObj.Values['dangerSoft'] <> nil then
      ATokens.DangerSoft := ParseColor(SubObj.Values['dangerSoft'].Value, ATokens.DangerSoft);
    if SubObj.Values['info'] <> nil then
      ATokens.Info := ParseColor(SubObj.Values['info'].Value, ATokens.Info);
    if SubObj.Values['infoSoft'] <> nil then
      ATokens.InfoSoft := ParseColor(SubObj.Values['infoSoft'].Value, ATokens.InfoSoft);
    if SubObj.Values['change'] <> nil then
      ATokens.Change := ParseColor(SubObj.Values['change'].Value, ATokens.Change);
    if SubObj.Values['changeSoft'] <> nil then
      ATokens.ChangeSoft := ParseColor(SubObj.Values['changeSoft'].Value, ATokens.ChangeSoft);
    if SubObj.Values['notice'] <> nil then
      ATokens.Notice := ParseColor(SubObj.Values['notice'].Value, ATokens.Notice);
    if SubObj.Values['noticeSoft'] <> nil then
      ATokens.NoticeSoft := ParseColor(SubObj.Values['noticeSoft'].Value, ATokens.NoticeSoft);
    if SubObj.Values['unresolved'] <> nil then
      ATokens.Unresolved := ParseColor(SubObj.Values['unresolved'].Value, ATokens.Unresolved);
    if SubObj.Values['unresolvedSoft'] <> nil then
      ATokens.UnresolvedSoft := ParseColor(SubObj.Values['unresolvedSoft'].Value, ATokens.UnresolvedSoft);
  end;

  // Choice
  Val := AObj.Values['choice'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['option'] <> nil then
      ATokens.ChoiceOption := ParseColor(SubObj.Values['option'].Value, ATokens.ChoiceOption);
    if SubObj.Values['regenerate'] <> nil then
      ATokens.ChoiceRegenerate := ParseColor(SubObj.Values['regenerate'].Value, ATokens.ChoiceRegenerate);
    if SubObj.Values['input'] <> nil then
      ATokens.ChoiceInput := ParseColor(SubObj.Values['input'].Value, ATokens.ChoiceInput);
    if SubObj.Values['back'] <> nil then
      ATokens.ChoiceBack := ParseColor(SubObj.Values['back'].Value, ATokens.ChoiceBack);
    if SubObj.Values['recommended'] <> nil then
      ATokens.ChoiceRecommended := ParseColor(SubObj.Values['recommended'].Value, ATokens.ChoiceRecommended);
  end;

  // Level / Depth Group
  Val := AObj.Values['level'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['level0'] <> nil then
      ATokens.Level0 := ParseColor(SubObj.Values['level0'].Value, ATokens.Level0);
    if SubObj.Values['level1'] <> nil then
      ATokens.Level1 := ParseColor(SubObj.Values['level1'].Value, ATokens.Level1);
    if SubObj.Values['level2'] <> nil then
      ATokens.Level2 := ParseColor(SubObj.Values['level2'].Value, ATokens.Level2);
    if SubObj.Values['level3'] <> nil then
      ATokens.Level3 := ParseColor(SubObj.Values['level3'].Value, ATokens.Level3);
    if SubObj.Values['level4'] <> nil then
      ATokens.Level4 := ParseColor(SubObj.Values['level4'].Value, ATokens.Level4);
    if SubObj.Values['level5'] <> nil then
      ATokens.Level5 := ParseColor(SubObj.Values['level5'].Value, ATokens.Level5);
  end;

  // Shape
  Val := AObj.Values['shape'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['radiusS'] is TJSONNumber then
      ATokens.RadiusS := TJSONNumber(SubObj.Values['radiusS']).AsDouble;
    if SubObj.Values['radiusM'] is TJSONNumber then
      ATokens.RadiusM := TJSONNumber(SubObj.Values['radiusM']).AsDouble;
    if SubObj.Values['radiusL'] is TJSONNumber then
      ATokens.RadiusL := TJSONNumber(SubObj.Values['radiusL']).AsDouble;
    if SubObj.Values['pillRatio'] is TJSONNumber then
      ATokens.PillRatio := TJSONNumber(SubObj.Values['pillRatio']).AsDouble
    else if SubObj.Values['pill'] is TJSONNumber then
      ATokens.PillRatio := TJSONNumber(SubObj.Values['pill']).AsDouble;
    if SubObj.Values['borderWidth'] is TJSONNumber then
      ATokens.BorderWidth := TJSONNumber(SubObj.Values['borderWidth']).AsDouble;
  end;

  // Typography
  Val := AObj.Values['typography'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['fontFamily'] <> nil then
    begin
      var FontCandidate := Trim(SubObj.Values['fontFamily'].Value);
      if (FontCandidate <> '') and HbSystemFontExists(FontCandidate) then
        ATokens.FontFamily := FontCandidate
      else
        ATokens.FontFamily := HbGetDefaultFontFamily;
    end;
    if SubObj.Values['weightBold'] is TJSONNumber then
      ATokens.WeightBold := TJSONNumber(SubObj.Values['weightBold']).AsInt;
    if SubObj.Values['sizeXS'] is TJSONNumber then
      ATokens.SizeXS := TJSONNumber(SubObj.Values['sizeXS']).AsDouble;
    if SubObj.Values['sizeS'] is TJSONNumber then
      ATokens.SizeS := TJSONNumber(SubObj.Values['sizeS']).AsDouble;
    if SubObj.Values['sizeM'] is TJSONNumber then
      ATokens.SizeM := TJSONNumber(SubObj.Values['sizeM']).AsDouble;
    if SubObj.Values['sizeL'] is TJSONNumber then
      ATokens.SizeL := TJSONNumber(SubObj.Values['sizeL']).AsDouble;
    if SubObj.Values['sizeXL'] is TJSONNumber then
      ATokens.SizeXL := TJSONNumber(SubObj.Values['sizeXL']).AsDouble;
    if SubObj.Values['sizeXXL'] is TJSONNumber then
      ATokens.SizeXXL := TJSONNumber(SubObj.Values['sizeXXL']).AsDouble;
  end;

  // Space
  Val := AObj.Values['space'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['spaceXS'] is TJSONNumber then
      ATokens.SpaceXS := TJSONNumber(SubObj.Values['spaceXS']).AsDouble
    else if SubObj.Values['xs'] is TJSONNumber then
      ATokens.SpaceXS := TJSONNumber(SubObj.Values['xs']).AsDouble;

    if SubObj.Values['spaceS'] is TJSONNumber then
      ATokens.SpaceS := TJSONNumber(SubObj.Values['spaceS']).AsDouble
    else if SubObj.Values['s'] is TJSONNumber then
      ATokens.SpaceS := TJSONNumber(SubObj.Values['s']).AsDouble;

    if SubObj.Values['spaceM'] is TJSONNumber then
      ATokens.SpaceM := TJSONNumber(SubObj.Values['spaceM']).AsDouble
    else if SubObj.Values['m'] is TJSONNumber then
      ATokens.SpaceM := TJSONNumber(SubObj.Values['m']).AsDouble;

    if SubObj.Values['spaceL'] is TJSONNumber then
      ATokens.SpaceL := TJSONNumber(SubObj.Values['spaceL']).AsDouble
    else if SubObj.Values['l'] is TJSONNumber then
      ATokens.SpaceL := TJSONNumber(SubObj.Values['l']).AsDouble;

    if SubObj.Values['spaceXL'] is TJSONNumber then
      ATokens.SpaceXL := TJSONNumber(SubObj.Values['spaceXL']).AsDouble
    else if SubObj.Values['xl'] is TJSONNumber then
      ATokens.SpaceXL := TJSONNumber(SubObj.Values['xl']).AsDouble;
  end;

  // Motion
  Val := AObj.Values['motion'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['durFast'] is TJSONNumber then
      ATokens.DurFast := TJSONNumber(SubObj.Values['durFast']).AsInt
    else if SubObj.Values['fast'] is TJSONNumber then
      ATokens.DurFast := TJSONNumber(SubObj.Values['fast']).AsInt;

    if SubObj.Values['durNorm'] is TJSONNumber then
      ATokens.DurNorm := TJSONNumber(SubObj.Values['durNorm']).AsInt
    else if SubObj.Values['normal'] is TJSONNumber then
      ATokens.DurNorm := TJSONNumber(SubObj.Values['normal']).AsInt;

    if SubObj.Values['durSlow'] is TJSONNumber then
      ATokens.DurSlow := TJSONNumber(SubObj.Values['durSlow']).AsInt
    else if SubObj.Values['slow'] is TJSONNumber then
      ATokens.DurSlow := TJSONNumber(SubObj.Values['slow']).AsInt;

    if SubObj.Values['easeMode'] <> nil then
    begin
      var EaseStr := SubObj.Values['easeMode'].Value;
      if SameText(EaseStr, 'Linear') then ATokens.EaseMode := emLinear
      else if SameText(EaseStr, 'EaseIn') then ATokens.EaseMode := emEaseIn
      else if SameText(EaseStr, 'EaseOut') then ATokens.EaseMode := emEaseOut
      else if SameText(EaseStr, 'EaseInOut') then ATokens.EaseMode := emEaseInOut;
    end;
  end;

  // Density
  Val := AObj.Values['density'];
  if Val is TJSONObject then
  begin
    SubObj := TJSONObject(Val);
    if SubObj.Values['rowHeightScale'] is TJSONNumber then
      ATokens.RowHeightScale := TJSONNumber(SubObj.Values['rowHeightScale']).AsDouble;
    if SubObj.Values['spaceScale'] is TJSONNumber then
      ATokens.SpaceScale := TJSONNumber(SubObj.Values['spaceScale']).AsDouble;
    if SubObj.Values['padScale'] is TJSONNumber then
      ATokens.PadScale := TJSONNumber(SubObj.Values['padScale']).AsDouble;
    if SubObj.Values['controlHeightScale'] is TJSONNumber then
      ATokens.ControlHeightScale := TJSONNumber(SubObj.Values['controlHeightScale']).AsDouble;
  end;
end;

class function THbThemeJsonParser.ParseThemeFromJson(const AJson: string;
  const AResolveInherit: THbInheritResolverFunc; out ADef: THbThemeDefinition): Boolean;
var
  JsonVal: TJSONValue;
  Obj, MetaObj: TJSONObject;
  ParentDef: THbThemeDefinition;
  InheritsId: string;
begin
  Result := False;
  ADef := Default(THbThemeDefinition);
  JsonVal := TJSONObject.ParseJSONValue(AJson);
  if not (JsonVal is TJSONObject) then
  begin
    JsonVal.Free;
    Exit;
  end;

  Obj := TJSONObject(JsonVal);
  try
    if Obj.Values['meta'] is TJSONObject then
    begin
      MetaObj := TJSONObject(Obj.Values['meta']);
      ADef.Meta.Id := MetaObj.GetValue<string>('id', Obj.GetValue<string>('id', ''));
      ADef.Meta.Name := MetaObj.GetValue<string>('name', ADef.Meta.Id);
      ADef.Meta.NameEn := MetaObj.GetValue<string>('nameEn', ADef.Meta.Name);
      ADef.Meta.Description := MetaObj.GetValue<string>('description', '');
      ADef.Meta.InheritsId := MetaObj.GetValue<string>('inherits', '');
      ADef.Meta.IsDark := MetaObj.GetValue<Boolean>('isDark', False);
    end
    else
    begin
      MetaObj := nil;
      ADef.Meta.Id := Obj.GetValue<string>('id', '');
      ADef.Meta.Name := Obj.GetValue<string>('name', ADef.Meta.Id);
      ADef.Meta.NameEn := Obj.GetValue<string>('nameEn', ADef.Meta.Name);
      ADef.Meta.Description := Obj.GetValue<string>('description', '');
      ADef.Meta.InheritsId := Obj.GetValue<string>('inherits', '');
      ADef.Meta.IsDark := Obj.GetValue<Boolean>('isDark', False);
    end;

    ADef.Meta.DefaultDensity := hdComfortable;
    if Obj.Values['density'] is TJSONObject then
    begin
      var DenVal := TJSONObject(Obj.Values['density']).Values['default'];
      if DenVal is TJSONString then
      begin
        var DenStr := DenVal.Value;
        if SameText(DenStr, 'Compact') or SameText(DenStr, 'hdCompact') then
          ADef.Meta.DefaultDensity := hdCompact
        else if SameText(DenStr, 'Comfortable') or SameText(DenStr, 'hdComfortable') or SameText(DenStr, 'Cozy') then
          ADef.Meta.DefaultDensity := hdComfortable;
      end;
    end;
    if (MetaObj <> nil) and (MetaObj.Values['defaultDensity'] is TJSONString) then
    begin
      var DenStr := MetaObj.Values['defaultDensity'].Value;
      if SameText(DenStr, 'Compact') or SameText(DenStr, 'hdCompact') then
        ADef.Meta.DefaultDensity := hdCompact;
    end;

    if ADef.Meta.Id = '' then
      Exit(False);

    ADef.RawJson := AJson;

    // 1. Initialize tokens: from parent if inherits is set, otherwise default
    InheritsId := ADef.Meta.InheritsId;
    if (InheritsId <> '') and Assigned(AResolveInherit) and AResolveInherit(InheritsId, ParentDef) then
      ADef.Tokens := ParentDef.Tokens
    else
      ADef.Tokens := THbTokens.DefaultIOSLight;

    // 2. Parse overrides
    ParseTokensFromJson(Obj, ADef.Tokens);
    Result := True;
  finally
    Obj.Free;
  end;
end;

end.
