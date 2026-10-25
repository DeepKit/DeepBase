{ ============================================================================
  DeepBase.HB.VirtualList.Types - Core Types for Virtual Review & Candidate Queue
  
  Version: 2.0 (Delphi 13.1 on Win64 / Cross-Platform RTL)
  Description: Framework-agnostic type definitions for high-performance virtual
               list, public row slots, configurable actions, density DIP modes,
               WCAG status shapes, batch operations, and summary popups.
  ============================================================================ }

unit DeepBase.HB.VirtualList.Types;

interface

uses
  System.SysUtils,
  System.Classes,
  System.Types,
  System.Generics.Collections,
  DeepBase.HB.Core;

type
  /// <summary>
  /// DIP density presets for virtual list rows (US-03: 28, 36, 72 DIP).
  /// </summary>
  THbListDensity = (
    ldCompact,   // 28 DIP: compact data-dense list
    ldStandard,  // 36 DIP: standard navigation / table list
    ldComfort    // 72 DIP: detailed review card list
  );

  /// <summary>
  /// Geometric status indicator shapes for color-blind distinction (WCAG non-color contrast).
  /// </summary>
  THbStatusShape = (
    ssNone,
    ssCircle,
    ssSquare,
    ssTriangle,
    ssDiamond
  );

  /// <summary>
  /// Action button descriptor for virtual list item row or batch bar.
  /// </summary>
  THbVirtualListAction = record
    ActionKey: string;
    Caption: string;
    Tone: THbBadgeTone;
    Shortcut: string;
    class function Create(const AKey, ACaption: string; ATone: THbBadgeTone = btBrand;
      const AShortcut: string = ''): THbVirtualListAction; static;
  end;

  /// <summary>
  /// Single item representing a candidate / record in virtual list.
  /// Supports configurable row slots, status shapes, and item actions.
  /// </summary>
  THbVirtualListItem = record
    Id: string;
    GroupKey: string;
    GroupTitle: string;
    StatusTone: THbBadgeTone;
    StatusShape: THbStatusShape;
    StatusText: string;
    Title: string;
    SummaryLine1: string;
    SummaryLine2: string;
    Tags: TArray<string>;
    TimestampStr: string;
    IsSelected: Boolean;
    IsPinned: Boolean;
    Payload: string;
    Actions: TArray<THbVirtualListAction>;
  end;

  /// <summary>
  /// Group bucket in virtual list.
  /// </summary>
  THbVirtualListGroup = record
    GroupKey: string;
    GroupTitle: string;
    ItemCount: Integer;
    IsCollapsed: Boolean;
  end;

  /// <summary>
  /// Event fired when an item action button is triggered.
  /// </summary>
  THbVirtualListItemActionEvent = procedure(Sender: TObject; const AItemId, AActionKey: string) of object;

  /// <summary>
  /// Event fired when a batch action is triggered from the batch action bar.
  /// </summary>
  THbVirtualBatchActionEvent = procedure(Sender: TObject; const AActionKey: string;
    const ASelectedIds: TArray<string>) of object;

  /// <summary>
  /// Event fired when selection changes in virtual list.
  /// </summary>
  THbVirtualListSelectionEvent = procedure(Sender: TObject; const ASelectedIds: TArray<string>) of object;

  /// <summary>
  /// Event fired to retrieve an item on demand for virtual callback data sources.
  /// </summary>
  THbVirtualListGetItemEvent = procedure(Sender: TObject; AIndex: Integer; out AItem: THbVirtualListItem) of object;

  /// <summary>
  /// Event fired to allow custom drawing within a row slot.
  /// </summary>
  THbDrawRowSlotEvent = procedure(Sender: TObject; const AItem: THbVirtualListItem;
    AIndex: Integer; const ARect: TRect; ASelected, AFocused: Boolean) of object;

  /// <summary>
  /// Event fired to retrieve summary popup text when hovering for 400ms.
  /// </summary>
  THbGetSummaryPopupTextEvent = procedure(Sender: TObject; const AItem: THbVirtualListItem;
    out APopupText: string) of object;

  /// <summary>
  /// Raised when a bulk item replacement cannot be committed: an empty or duplicated
  /// Item.Id, a mismatched Begin/End pair, a ClearItems inside a transaction, or a
  /// replacement against a virtual callback data source. The list, its selection, focus
  /// and scroll position are left exactly as they were before the call.
  /// </summary>
  EHbVirtualListReplaceException = class(Exception);

  /// <summary>
  /// Scope token paired with THbVirtualList.BeginReplaceItems. Releasing the last
  /// reference ends the transaction, so a forgotten EndReplaceItems cannot leave the
  /// list permanently in staging mode.
  /// </summary>
  IHbVirtualListReplaceScope = interface
    ['{7A3E5C21-9B4D-4E6F-8A1C-2D3E4F5A6B7C}']
  end;

implementation

{ THbVirtualListAction }

class function THbVirtualListAction.Create(const AKey, ACaption: string;
  ATone: THbBadgeTone; const AShortcut: string): THbVirtualListAction;
begin
  Result.ActionKey := AKey;
  Result.Caption := ACaption;
  Result.Tone := ATone;
  Result.Shortcut := AShortcut;
end;

end.
