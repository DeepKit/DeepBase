{ ============================================================================
  DeepBase.HB.PageControl.Types - Modern Tab & PageControl Contract Types

  Version: 1.1 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Contracts for 4 styles of THbPageControl & THbPageViewHost:
               - tsUnderline (Industrial console minimal)
               - tsSegmented (Capsule pill switcher)
               - tsCard (Embossed card tabs)
               - tsChrome (Closable multi-tab IDE style)
               - Page view state snapshots & tab overflow management (US-02)
  ============================================================================ }

unit DeepBase.HB.PageControl.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  DeepBase.HB.Core;

type
  /// <summary>
  /// Modern tab visual styles.
  /// </summary>
  THbTabStyle = (
    tsUnderline,  // Text with bottom active indicator bar
    tsSegmented,  // Pill capsule inside sunken track
    tsCard,       // Embossed card style tabs
    tsChrome      // Browser/IDE style with 'x' close button
  );

  /// <summary>
  /// Tab header orientation.
  /// </summary>
  THbTabOrientation = (toTop, toBottom, toLeft, toRight);

  /// <summary>
  /// Ownership policy for hosted page content.
  /// poCallerOwned: Caller manages lifecycle. Host will not free the control.
  /// poHostOwned: Host owns and frees the control on removal.
  /// </summary>
  THbPageOwnership = (poCallerOwned, poHostOwned);

  /// <summary>
  /// Single tab item definition.
  /// </summary>
  THbTabItemData = record
    Id: string;
    Title: string;
    IconSvg: string;
    BadgeCount: Integer;
    IsClosable: Boolean;
    IsEnabled: Boolean;
    IsVisible: Boolean;
    AccentColor: TAlphaColor;
    Tag: NativeInt;
    class function Create(const AId, ATitle: string; ABadgeCount: Integer = 0;
      AClosable: Boolean = False): THbTabItemData; static;
  end;

  /// <summary>
  /// Per-page view state (scroll, filter, display state) for tab switching restoration.
  /// </summary>
  THbPageViewState = record
    TabId: string;
    ScrollY: Integer;
    FilterText: string;
    ExtraState: string;
    class function Create(const ATabId: string; AScrollY: Integer = 0;
      const AFilterText: string = ''): THbPageViewState; static;
  end;

  /// <summary>
  /// Snapshot of page view host state for US-05 persistence.
  /// </summary>
  THbPageViewStateSnapshot = record
    ActiveTabId: string;
    Pages: TArray<THbPageViewState>;
    function FindPage(const ATabId: string; out AState: THbPageViewState): Boolean;
    procedure SetPage(const AState: THbPageViewState);
  end;

  /// <summary>
  /// Event fired when an overflow tab item is selected.
  /// </summary>
  THbTabOverflowEvent = procedure(Sender: TObject; AOverflowIndex: Integer; const ATabId: string) of object;

  /// <summary>
  /// Exception raised on invalid page view host operations.
  /// </summary>
  EHbPageHostException = class(Exception);

implementation

{ THbTabItemData }

class function THbTabItemData.Create(const AId, ATitle: string; ABadgeCount: Integer;
  AClosable: Boolean): THbTabItemData;
begin
  Result := Default(THbTabItemData);
  Result.Id := AId;
  Result.Title := ATitle;
  Result.IconSvg := '';
  Result.BadgeCount := ABadgeCount;
  Result.IsClosable := AClosable;
  Result.IsEnabled := True;
  Result.IsVisible := True;
  Result.AccentColor := 0;
  Result.Tag := 0;
end;

{ THbPageViewState }

class function THbPageViewState.Create(const ATabId: string; AScrollY: Integer;
  const AFilterText: string): THbPageViewState;
begin
  Result.TabId := ATabId;
  Result.ScrollY := AScrollY;
  Result.FilterText := AFilterText;
  Result.ExtraState := '';
end;

{ THbPageViewStateSnapshot }

function THbPageViewStateSnapshot.FindPage(const ATabId: string; out AState: THbPageViewState): Boolean;
var
  P: THbPageViewState;
begin
  for P in Pages do
  begin
    if SameText(P.TabId, ATabId) then
    begin
      AState := P;
      Exit(True);
    end;
  end;
  Result := False;
end;

procedure THbPageViewStateSnapshot.SetPage(const AState: THbPageViewState);
var
  I: Integer;
begin
  for I := 0 to High(Pages) do
  begin
    if SameText(Pages[I].TabId, AState.TabId) then
    begin
      Pages[I] := AState;
      Exit;
    end;
  end;
  SetLength(Pages, Length(Pages) + 1);
  Pages[High(Pages)] := AState;
end;

end.
