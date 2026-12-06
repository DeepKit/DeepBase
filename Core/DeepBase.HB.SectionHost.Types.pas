{ ============================================================================
  DeepBase.HB.SectionHost.Types - Non-Visual Contracts for Section Content Host

  Version: 1.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Contracts for US-01 Section Host (THbSectionHost):
               - Section definitions and state (Collapsed, Expanded, Heights)
               - Non-ownership policies (soCallerOwned vs soHostOwned)
               - Section layout state snapshot for US-05 persistence
               - LifeCycle and layout notifications
  ============================================================================ }

unit DeepBase.HB.SectionHost.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Generics.Collections;

type
  /// <summary>
  /// Content ownership policy.
  /// soCallerOwned: Caller retains lifecycle control. The host only parents/unparents,
  ///   watches via FreeNotification, and will NEVER destroy the external content.
  /// soHostOwned: The host owns the content and destroys it on removal/destruction.
  /// </summary>
  THbSectionOwnership = (soCallerOwned, soHostOwned);

  /// <summary>
  /// Visual step state for wizard/workflow sections inside THbSectionHost.
  /// </summary>
  THbSectionStepState = (
    ssNormal,
    ssActive,
    ssCompleted,
    ssWarning
  );

  /// <summary>
  /// Section display definition and state.
  /// </summary>
  THbSectionDef = record
    Id: string;
    Title: string;
    Subtitle: string;
    StepBadge: string;
    SummaryText: string;
    StepState: THbSectionStepState;
    IsCollapsed: Boolean;
    IsCollapsible: Boolean;
    MinHeight: Integer;       // Minimum section height in DIP (default >= 28)
    DesiredHeight: Integer;   // Expanded content height in DIP
    IsVisible: Boolean;
    Tag: NativeInt;
    class function Create(const AId, ATitle: string; AMinHeight: Integer = 28): THbSectionDef; static;
  end;

  /// <summary>
  /// Serialisable section layout item for display state persistence.
  /// </summary>
  THbSectionStateItem = record
    SectionId: string;
    IsCollapsed: Boolean;
    Height: Integer;
  end;

  /// <summary>
  /// Complete layout snapshot of all sections in a host.
  /// </summary>
  THbSectionLayoutSnapshot = record
    SurfaceId: string;
    Items: TArray<THbSectionStateItem>;
    function FindItem(const ASectionId: string; out AItem: THbSectionStateItem): Boolean;
  end;

  /// <summary>
  /// Event fired when a section collapses or expands.
  /// </summary>
  THbSectionCollapseEvent = procedure(Sender: TObject; const ASectionId: string; ACollapsed: Boolean) of object;

  /// <summary>
  /// Event fired when section layout bounds change.
  /// </summary>
  THbSectionLayoutChangeEvent = procedure(Sender: TObject; const ASectionId: string; ANewHeight: Integer) of object;

  /// <summary>
  /// Exception raised on invalid section operations.
  /// </summary>
  EHbSectionHostException = class(Exception);

implementation

{ THbSectionDef }

class function THbSectionDef.Create(const AId, ATitle: string; AMinHeight: Integer): THbSectionDef;
begin
  Result := Default(THbSectionDef);
  Result.Id := AId;
  Result.Title := ATitle;
  Result.Subtitle := '';
  Result.StepBadge := '';
  Result.SummaryText := '';
  Result.StepState := ssNormal;
  Result.IsCollapsed := False;
  Result.IsCollapsible := True;
  if AMinHeight < 28 then
    Result.MinHeight := 28
  else
    Result.MinHeight := AMinHeight;
  Result.DesiredHeight := 200;
  Result.IsVisible := True;
  Result.Tag := 0;
end;

{ THbSectionLayoutSnapshot }

function THbSectionLayoutSnapshot.FindItem(const ASectionId: string; out AItem: THbSectionStateItem): Boolean;
var
  Item: THbSectionStateItem;
begin
  for Item in Items do
  begin
    if SameText(Item.SectionId, ASectionId) then
    begin
      AItem := Item;
      Exit(True);
    end;
  end;
  Result := False;
end;

end.
