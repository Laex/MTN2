unit uDualPanelTabs;

{ Dual Panel Tab Manager: helper routines for managing Panel Tabs (Left/Right)
  and Workspace Tabs. Extracted from uDualPanelWindow.pas to isolate tab state
  manipulation and tab hit-testing.

  Includes:
    - TDualPanelTabManager - class methods for tab lifecycle (create/close/reorder/navigate)
    - Tab caption formatting helpers (WorkspaceTabCaption, PanelTabCaption, ...)
    - Hit-testing for workspace and panel tabs (HitWorkspaceTabAtCol, HitPanelTabAtCol)
    - PaintTabCloseMark - draws the 'x' glyph in a TTerminalGrid cell
}

interface

uses
  System.SysUtils, System.Classes, System.UITypes, System.Math,
  uDualPanelTypes, uThemeTypes, uTerminalTypes, uVfsTypes, uCharWidth;

const
  /// <summary>Close-button character inside tab captions (ASCII 'x').</summary>
  cTabCloseChar = 'x';
  /// <summary>The button after the last panel tab that adds a new one.</summary>
  cPanelTabPlus = '[+]';
  /// <summary>Shortest workspace tab title once the tab bar runs out of room.</summary>
  cMinWorkspaceTabTitle = 3;

type
  TPanelNavigationFocus = (pnfActivate, pnfPreserve);

procedure StoreNavigatedPanel(var AState: TDualPanelState; ASide: TPanelSide;
  const APanel: TPanelState; AFocus: TPanelNavigationFocus);

{ --- Caption helpers ------------------------------------------------------- }

/// <summary>Format workspace tab caption with optional close mark.
/// Example: '[Home]' or '[Home x]'.</summary>
function WorkspaceTabCaption(const ATitle: string; AShowClose: Boolean): string;

/// <summary>AText cut to AMaxCols cells with a trailing ellipsis; unchanged
/// when it fits or AMaxCols is 0 (no limit).</summary>
function WorkspaceTabTitleFit(const ATitle: string; AMaxCols: Integer): string;

/// <summary>Format panel tab caption with optional close mark.
/// Example: '[ home ]' or '[ home x ]'.</summary>
function PanelTabTitle(const Tab: TTab; MaxCols: Integer): string;
function PanelTabCaption(const ATitle: string; AShowClose: Boolean): string;

/// <summary>First column right of the workspace tabs and the gap after them,
/// with every title cut to AMaxTitle cells (0 - not cut).</summary>
function WorkspaceTabsEndCol(const AWorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
  AMaxTitle: Integer = 0): Integer;

/// <summary>The longest title, in cells, that lets the tabs end by ARoom
/// columns: 0 when whole titles fit, cMinWorkspaceTabTitle when even the
/// shortest cut does not (the tabs then run past ARoom).</summary>
function WorkspaceTabsMaxTitle(const AWorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
  ARoom: Integer): Integer;

/// <summary>Column index of the close mark within a tab caption string.
/// Returns -1 when AShowClose is False.</summary>
function TabCaptionCloseCol(ATabLeft: Integer; const ACap: string;
  AShowClose: Boolean; APanelStyle: Boolean): Integer;

/// <summary>Render the tab close mark character into AGrid at (ACol, ARow).</summary>
procedure PaintTabCloseMark(const AGrid: TTerminalGrid; ACol, ARow: Integer;
  AFg, ABg: TAlphaColor);

/// <summary>First column of the panel tab bar (after the left frame, and after
/// the sort letter when that sits on the tab row).</summary>
function PanelTabHeadX(const ABounds: TRectI): Integer;

/// <summary>Right edge tabs must stop drawing before (reserves a margin at
/// the panel's top-right corner) and the per-tab caption length budget for
/// APanel's tab bar inside ABounds - shared by drawing (DrawPanel) and
/// hit-testing (HitPanelTabAtCol) so a click always lands on what's
/// on screen, including the close mark, even once captions are
/// dynamically truncated (see VfsUriDirTabTitle).</summary>
procedure ComputePanelTabLayout(const APanel: TPanelState; const ABounds: TRectI;
  out ATabsRight, ATabMaxLen: Integer);

/// <summary>Column of the [+] button after the last panel tab, -1 when the
/// tabs fill the row and it does not fit.</summary>
function PanelTabPlusCol(const APanel: TPanelState; const ABounds: TRectI): Integer;

{ --- Hit-testing ----------------------------------------------------------- }

/// <summary>Find which workspace tab (if any) a column click falls on.
/// AWorkspaceTabs - the full workspace tab array.
/// AShowClose - whether close marks are visible.
/// Returns True when hit; sets AIndex and AIsClose.</summary>
function HitWorkspaceTabAtCol(const AWorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
  ACol: Integer; out AIndex: Integer; out AIsClose: Boolean;
  AMaxTitle: Integer = 0): Boolean;

/// <summary>True when column ACol on the tab row is the panel's [+] button.</summary>
function HitPanelPlusAtCol(const APanel: TPanelState; const ABounds: TRectI;
  ACol: Integer): Boolean;

/// <summary>Find which panel tab (if any) a column click within ABounds falls on.
/// ABounds - outer frame rect of the panel.
/// Returns True when hit; sets AIndex and AIsClose.</summary>
function HitPanelTabAtCol(const APanel: TPanelState; const ABounds: TRectI;
  ACol: Integer; out AIndex: Integer; out AIsClose: Boolean): Boolean;

{ --- Tab lifecycle --------------------------------------------------------- }

type
  TCloseWorkspaceKind = (cwkNone, cwkDocument, cwkTerminal, cwkPanels);
  TCloseWorkspaceIndexProc = procedure(AIndex: Integer) of object;

  TDualPanelEmbeddedHost = record
    CloseDocument: TCloseWorkspaceIndexProc;
    CloseTerminal: TCloseWorkspaceIndexProc;
    RemoveWorkspace: TCloseWorkspaceIndexProc;
  end;

  TDualPanelTabManager = class
  public
    class function CreateDefaultTab(AId: Cardinal; const ATitle, AURI: string): TTab;
    class function FindTabById(const ATabs: TArray<TTab>; AId: Cardinal): Integer;
    class function AddTab(var ATabs: TArray<TTab>; var ANextId: Cardinal;
      const ATitle, AURI: string): Integer;
    class function CloseTab(var ATabs: TArray<TTab>; var AActiveIndex: Integer;
      AIndexToClose: Integer): Boolean;
    class procedure NavigateTab(var ATab: TTab; const AURI: string;
      AAddToHistory: Boolean = True);
    class function CanGoBack(const ATab: TTab): Boolean;
    class function CanGoForward(const ATab: TTab): Boolean;
    class procedure GoBack(var ATab: TTab);
    class procedure GoForward(var ATab: TTab);
    /// <summary>Move tab AFrom -> ATo; updates AActiveIndex.</summary>
    class function ReorderTab(var ATabs: TArray<TTab>; var AActiveIndex: Integer;
      AFrom, ATo: Integer): Boolean;
    /// <summary>Move workspace tab AFrom -> ATo; updates AActiveIndex.</summary>
    class function ReorderWorkspace(var ATabs: TArray<TDualPanelWorkspaceTab>;
      var AActiveIndex: Integer; AFrom, ATo: Integer): Boolean;
    class function PanelsWorkspaceCount(
      const ATabs: TArray<TDualPanelWorkspaceTab>): Integer;
    class function FindFirstPanelsWorkspaceIndex(
      const ATabs: TArray<TDualPanelWorkspaceTab>): Integer;
    class function FindWorkspaceIndexById(
      const ATabs: TArray<TDualPanelWorkspaceTab>; AId: Cardinal): Integer;
    class function CanClosePanelsWorkspace(
      const ATabs: TArray<TDualPanelWorkspaceTab>): Boolean;
    class function NextWorkspaceIndex(AActive, ACount: Integer): Integer;
    class function PrevWorkspaceIndex(AActive, ACount: Integer): Integer;
    class function ActiveIndexAfterRemove(AActive, ARemoved, ANewCount,
      AReturnIdx: Integer): Integer;
    class function RemoveWorkspaceAt(var ATabs: TArray<TDualPanelWorkspaceTab>;
      AIndex: Integer): Boolean;
    class function ClonePanelsWorkspaceFrom(const ASrc: TDualPanelWorkspaceTab;
      var ANextId: Cardinal; AExistingCount: Integer): TDualPanelWorkspaceTab;
    class function FindDocumentWorkspaceIndex(
      const ATabs: TArray<TDualPanelWorkspaceTab>; const AURI: string;
      AViewOnly: Boolean): Integer;
    class function FindWorkspaceIndexByKindAndId(
      const ATabs: TArray<TDualPanelWorkspaceTab>; AKind: TWorkspaceKind;
      AId: Cardinal): Integer;
    class function WorkspaceInsertIndex(AActive, ACount: Integer): Integer;
    class function InsertWorkspaceAfterActive(
      var ATabs: TArray<TDualPanelWorkspaceTab>; var AActive: Integer;
      const AWs: TDualPanelWorkspaceTab): Integer;
    class function MakeEmbeddedWorkspaceTab(AId: Cardinal; const ATitle: string;
      AKind: TWorkspaceKind; AOriginId: Cardinal): TDualPanelWorkspaceTab;
    class function EmbeddedDocumentTitle(const AEditorCaption,
      AFallback: string): string;
    class function ClassifyCloseWorkspace(AIndex: Integer;
      const ATabs: TArray<TDualPanelWorkspaceTab>): TCloseWorkspaceKind;
    class procedure DispatchCloseWorkspace(const AHost: TDualPanelEmbeddedHost;
      AKind: TCloseWorkspaceKind; AIndex: Integer);
    class function ExportPanelsSession(
      const AState: TDualPanelWindowState): TDualPanelWindowState;
    class function FilterImportedSession(
      const AState: TDualPanelWindowState): TDualPanelWindowState;
    /// <summary>Local folders of the restored panel tabs that are missing or
    /// unreachable are replaced by the nearest existing parent, or by the first
    /// available drive root when no parent is left. Network folders are opened
    /// by the asynchronous panel reader. Search results and disabled
    /// plugin tabs return to the preceding folder.</summary>
    class procedure ReplaceUnavailableFolders(var AState: TDualPanelWindowState;
      const ADisabled: TFunc<string, Boolean> = nil);
    class function NextIdAfterSession(const AState: TDualPanelWindowState): Cardinal;
    class procedure RestoreBothVisibleIfHidden(var AWs: TDualPanelWorkspaceTab);
  end;

implementation

uses
  uStrings, uPlatformPaths, uDisplaySettings;

procedure StoreNavigatedPanel(var AState: TDualPanelState; ASide: TPanelSide;
  const APanel: TPanelState; AFocus: TPanelNavigationFocus);
begin
  if ASide = psLeft then
    AState.LeftPanel := APanel
  else
    AState.RightPanel := APanel;
  if AFocus = pnfActivate then
    AState.ActiveSide := ASide;
end;

{ =========================================================================
  Caption helpers
  ========================================================================= }

function WorkspaceTabCaption(const ATitle: string; AShowClose: Boolean): string;
begin
  if AShowClose then
    Result := '[' + ATitle + ' ' + cTabCloseChar + ']'
  else
    Result := '[' + ATitle + ']';
end;

function WorkspaceTabTitleFit(const ATitle: string; AMaxCols: Integer): string;
begin
  if (AMaxCols <= 0) or (TextDisplayWidth(ATitle) <= AMaxCols) then
    Exit(ATitle);
  if AMaxCols = 1 then
    Exit(#$2026);
  Result := Copy(ATitle, 1, TextFitChars(ATitle, AMaxCols - 1)) + #$2026;
end;

function WorkspaceTabsEndCol(const AWorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
  AMaxTitle: Integer): Integer;
var
  Tab: TDualPanelWorkspaceTab;
  ShowClose: Boolean;
begin
  ShowClose := Length(AWorkspaceTabs) > 1;
  Result := 0;
  for Tab in AWorkspaceTabs do
    Inc(Result, TextDisplayWidth(
      WorkspaceTabCaption(WorkspaceTabTitleFit(Tab.Title, AMaxTitle), ShowClose)) + 1);
end;

function WorkspaceTabsMaxTitle(const AWorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
  ARoom: Integer): Integer;
var
  Tab: TDualPanelWorkspaceTab;
  Longest, Len: Integer;
begin
  if WorkspaceTabsEndCol(AWorkspaceTabs) <= ARoom then
    Exit(0);
  Longest := 0;
  for Tab in AWorkspaceTabs do
    Longest := Max(Longest, TextDisplayWidth(Tab.Title));
  for Len := Longest - 1 downto cMinWorkspaceTabTitle do
    if WorkspaceTabsEndCol(AWorkspaceTabs, Len) <= ARoom then
      Exit(Len);
  Result := cMinWorkspaceTabTitle;
end;

function PanelTabTitle(const Tab: TTab; MaxCols: Integer): string;
var
  Prefix, Name: string;
begin
  Prefix := '';
  if Tab.Pair.Number > 0 then
    Prefix := '#' + IntToStr(Tab.Pair.Number) + ' ';
  if Tab.Locked then
    Prefix := Prefix + '!';
  Name := Tab.AliasName;
  if Name = '' then
    Name := VfsUriDirTabTitle(Tab.CurrentURI, MaxCols);
  Result := WorkspaceTabTitleFit(Prefix + Name, MaxCols);
end;

function PanelTabCaption(const ATitle: string; AShowClose: Boolean): string;
begin
  if AShowClose then
    Result := '[ ' + ATitle + ' ' + cTabCloseChar + ' ]'
  else
    Result := '[ ' + ATitle + ' ]';
end;

function TabCaptionCloseCol(ATabLeft: Integer; const ACap: string;
  AShowClose: Boolean; APanelStyle: Boolean): Integer;
begin
  // Close mark sits just before the trailing ']' (panel captions have a space after it).
  Result := -1;
  if not AShowClose then
    Exit;
  if APanelStyle then
    Result := ATabLeft + TextDisplayWidth(ACap) - 3
  else
    Result := ATabLeft + TextDisplayWidth(ACap) - 2;
end;

procedure PaintTabCloseMark(const AGrid: TTerminalGrid; ACol, ARow: Integer;
  AFg, ABg: TAlphaColor);
begin
  if ACol < 0 then
    Exit;
  DrawGridChar(AGrid, ACol, ARow, cTabCloseChar, AFg, ABg);
end;

function PanelTabHeadX(const ABounds: TRectI): Integer;
begin
  Result := ABounds.Left + 1;
  // Without the header row the sort letter sits in the first cell of the tab row.
  if GShowSortLetter and not GShowColumnHeaders then
    Inc(Result);
end;

procedure ComputePanelTabLayout(const APanel: TPanelState; const ABounds: TRectI;
  out ATabsRight, ATabMaxLen: Integer);
const
  cReservedRightCols = 5;
var
  TabCount, ChromeLen: Integer;
begin
  ATabsRight := ABounds.Right - cReservedRightCols;
  TabCount := Max(Length(APanel.Tabs), 1);
  ChromeLen := 4; // '[ ' + ' ]'
  if Length(APanel.Tabs) > 1 then
    Inc(ChromeLen, 2); // ' x'
  Inc(ChromeLen); // separator before the next tab
  // The [+] button after the last tab takes its share of the row.
  ATabMaxLen := Max((ATabsRight - PanelTabHeadX(ABounds) - Length(cPanelTabPlus) - 1) div
    TabCount - ChromeLen, 3);
end;

function PanelTabPlusCol(const APanel: TPanelState; const ABounds: TRectI): Integer;
var
  I, HeadX, TabsRight, TabMaxLen: Integer;
  Cap: string;
  ShowClose: Boolean;
begin
  ShowClose := Length(APanel.Tabs) > 1;
  HeadX := PanelTabHeadX(ABounds);
  ComputePanelTabLayout(APanel, ABounds, TabsRight, TabMaxLen);
  for I := 0 to High(APanel.Tabs) do
  begin
    Cap := PanelTabCaption(
      PanelTabTitle(APanel.Tabs[I], TabMaxLen), ShowClose);
    if HeadX + TextDisplayWidth(Cap) >= TabsRight then
      Exit(-1);
    Inc(HeadX, TextDisplayWidth(Cap));
    if (I < High(APanel.Tabs)) and (HeadX < TabsRight) then
      Inc(HeadX);
  end;
  Result := HeadX + 1;
  if Result + Length(cPanelTabPlus) > TabsRight then
    Result := -1;
end;

function HitPanelPlusAtCol(const APanel: TPanelState; const ABounds: TRectI;
  ACol: Integer): Boolean;
var
  Col: Integer;
begin
  Col := PanelTabPlusCol(APanel, ABounds);
  Result := (Col >= 0) and (ACol >= Col) and (ACol < Col + Length(cPanelTabPlus));
end;

{ =========================================================================
  Hit-testing
  ========================================================================= }

function HitWorkspaceTabAtCol(const AWorkspaceTabs: TArray<TDualPanelWorkspaceTab>;
  ACol: Integer; out AIndex: Integer; out AIsClose: Boolean;
  AMaxTitle: Integer): Boolean;
var
  I, X, CloseCol: Integer;
  Cap: string;
  ShowClose: Boolean;
begin
  Result   := False;
  AIndex   := -1;
  AIsClose := False;
  ShowClose := Length(AWorkspaceTabs) > 1;
  X := 0;
  for I := 0 to High(AWorkspaceTabs) do
  begin
    Cap := WorkspaceTabCaption(
      WorkspaceTabTitleFit(AWorkspaceTabs[I].Title, AMaxTitle), ShowClose);
    if (ACol >= X) and (ACol < X + TextDisplayWidth(Cap)) then
    begin
      CloseCol := TabCaptionCloseCol(X, Cap, ShowClose, False);
      AIndex   := I;
      AIsClose := ShowClose and (ACol = CloseCol);
      Result   := True;
      Exit;
    end;
    Inc(X, TextDisplayWidth(Cap) + 1);
  end;
end;

function HitPanelTabAtCol(const APanel: TPanelState; const ABounds: TRectI;
  ACol: Integer; out AIndex: Integer; out AIsClose: Boolean): Boolean;
var
  I, HeadX, CloseCol, TabsRight, TabMaxLen: Integer;
  Cap: string;
  ShowClose: Boolean;
begin
  Result   := False;
  AIndex   := -1;
  AIsClose := False;
  ShowClose := Length(APanel.Tabs) > 1;
  HeadX := PanelTabHeadX(ABounds);
  ComputePanelTabLayout(APanel, ABounds, TabsRight, TabMaxLen);
  for I := 0 to High(APanel.Tabs) do
  begin
    Cap := PanelTabCaption(
      PanelTabTitle(APanel.Tabs[I], TabMaxLen), ShowClose);
    if HeadX + TextDisplayWidth(Cap) >= TabsRight then
      Break;
    if (ACol >= HeadX) and (ACol < HeadX + TextDisplayWidth(Cap)) then
    begin
      CloseCol := TabCaptionCloseCol(HeadX, Cap, ShowClose, True);
      AIndex   := I;
      AIsClose := ShowClose and (ACol = CloseCol);
      Result   := True;
      Exit;
    end;
    Inc(HeadX, TextDisplayWidth(Cap));
    if (I < High(APanel.Tabs)) and (HeadX < TabsRight) then
      Inc(HeadX);
  end;
end;

{ =========================================================================
  TDualPanelTabManager
  ========================================================================= }

class function TDualPanelTabManager.CreateDefaultTab(AId: Cardinal;
  const ATitle, AURI: string): TTab;
begin
  Result := MakeTab(AId, ATitle, AURI);
end;

class function TDualPanelTabManager.FindTabById(const ATabs: TArray<TTab>;
  AId: Cardinal): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ATabs) do
  begin
    if ATabs[I].Id = AId then
      Exit(I);
  end;
  Result := -1;
end;

class function TDualPanelTabManager.AddTab(var ATabs: TArray<TTab>;
  var ANextId: Cardinal; const ATitle, AURI: string): Integer;
var
  LIndex: Integer;
begin
  Inc(ANextId);
  LIndex := Length(ATabs);
  SetLength(ATabs, LIndex + 1);
  ATabs[LIndex] := CreateDefaultTab(ANextId, ATitle, AURI);
  Result := LIndex;
end;

class function TDualPanelTabManager.CloseTab(var ATabs: TArray<TTab>;
  var AActiveIndex: Integer; AIndexToClose: Integer): Boolean;
var
  I, LCount: Integer;
begin
  LCount := Length(ATabs);
  // Do not close the last tab
  if LCount <= 1 then
    Exit(False);

  if (AIndexToClose < 0) or (AIndexToClose >= LCount) then
    Exit(False);

  for I := AIndexToClose to LCount - 2 do
    ATabs[I] := ATabs[I + 1];

  SetLength(ATabs, LCount - 1);

  if AActiveIndex >= Length(ATabs) then
    AActiveIndex := Length(ATabs) - 1;

  Result := True;
end;

class procedure TDualPanelTabManager.NavigateTab(var ATab: TTab;
  const AURI: string; AAddToHistory: Boolean);
begin
  ATab.CurrentURI := AURI;
  if AAddToHistory then
  begin
    // Truncate forward history if navigating to a new URI
    SetLength(ATab.History, ATab.HistoryIndex + 1);
    SetLength(ATab.History, ATab.HistoryIndex + 2);
    Inc(ATab.HistoryIndex);
    ATab.History[ATab.HistoryIndex] := AURI;
  end;
  ATab.CursorIndex := 0;
  ATab.ScrollOffset := 0;
  SetLength(ATab.SelectedURIs, 0);
  SetLength(ATab.PrevSelectedURIs, 0);
end;

class function TDualPanelTabManager.CanGoBack(const ATab: TTab): Boolean;
begin
  Result := ATab.HistoryIndex > 0;
end;

class function TDualPanelTabManager.CanGoForward(const ATab: TTab): Boolean;
begin
  Result := ATab.HistoryIndex < High(ATab.History);
end;

class procedure TDualPanelTabManager.GoBack(var ATab: TTab);
begin
  if CanGoBack(ATab) then
  begin
    Dec(ATab.HistoryIndex);
    ATab.CurrentURI := ATab.History[ATab.HistoryIndex];
    ATab.CursorIndex := 0;
    ATab.ScrollOffset := 0;
  end;
end;

class procedure TDualPanelTabManager.GoForward(var ATab: TTab);
begin
  if CanGoForward(ATab) then
  begin
    Inc(ATab.HistoryIndex);
    ATab.CurrentURI := ATab.History[ATab.HistoryIndex];
    ATab.CursorIndex := 0;
    ATab.ScrollOffset := 0;
  end;
end;

procedure AdjustActiveAfterReorder(var AActiveIndex: Integer; AFrom, ATo: Integer);
begin
  if AActiveIndex = AFrom then
    AActiveIndex := ATo
  else if (AFrom < ATo) and (AActiveIndex > AFrom) and (AActiveIndex <= ATo) then
    Dec(AActiveIndex)
  else if (AFrom > ATo) and (AActiveIndex >= ATo) and (AActiveIndex < AFrom) then
    Inc(AActiveIndex);
end;

class function TDualPanelTabManager.ReorderTab(var ATabs: TArray<TTab>;
  var AActiveIndex: Integer; AFrom, ATo: Integer): Boolean;
var
  Tmp: TTab;
  I: Integer;
begin
  Result := False;
  if (AFrom = ATo) or (AFrom < 0) or (ATo < 0) or
     (AFrom > High(ATabs)) or (ATo > High(ATabs)) then
    Exit;
  Tmp := ATabs[AFrom];
  if AFrom < ATo then
    for I := AFrom to ATo - 1 do
      ATabs[I] := ATabs[I + 1]
  else
    for I := AFrom downto ATo + 1 do
      ATabs[I] := ATabs[I - 1];
  ATabs[ATo] := Tmp;
  AdjustActiveAfterReorder(AActiveIndex, AFrom, ATo);
  Result := True;
end;

class function TDualPanelTabManager.ReorderWorkspace(
  var ATabs: TArray<TDualPanelWorkspaceTab>; var AActiveIndex: Integer;
  AFrom, ATo: Integer): Boolean;
var
  Tmp: TDualPanelWorkspaceTab;
  I: Integer;
begin
  Result := False;
  if (AFrom = ATo) or (AFrom < 0) or (ATo < 0) or
     (AFrom > High(ATabs)) or (ATo > High(ATabs)) then
    Exit;
  Tmp := ATabs[AFrom];
  if AFrom < ATo then
    for I := AFrom to ATo - 1 do
      ATabs[I] := ATabs[I + 1]
  else
    for I := AFrom downto ATo + 1 do
      ATabs[I] := ATabs[I - 1];
  ATabs[ATo] := Tmp;
  AdjustActiveAfterReorder(AActiveIndex, AFrom, ATo);
  Result := True;
end;

class function TDualPanelTabManager.PanelsWorkspaceCount(
  const ATabs: TArray<TDualPanelWorkspaceTab>): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(ATabs) do
    if ATabs[I].Kind = wkPanels then
      Inc(Result);
end;

class function TDualPanelTabManager.FindFirstPanelsWorkspaceIndex(
  const ATabs: TArray<TDualPanelWorkspaceTab>): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ATabs) do
    if ATabs[I].Kind = wkPanels then
      Exit(I);
  Result := -1;
end;

class function TDualPanelTabManager.FindWorkspaceIndexById(
  const ATabs: TArray<TDualPanelWorkspaceTab>; AId: Cardinal): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ATabs) do
    if ATabs[I].Id = AId then
      Exit(I);
  Result := -1;
end;

class function TDualPanelTabManager.CanClosePanelsWorkspace(
  const ATabs: TArray<TDualPanelWorkspaceTab>): Boolean;
begin
  Result := (PanelsWorkspaceCount(ATabs) > 1) and (Length(ATabs) > 1);
end;

class function TDualPanelTabManager.NextWorkspaceIndex(AActive, ACount: Integer): Integer;
begin
  if ACount <= 1 then
    Result := AActive
  else
    Result := (AActive + 1) mod ACount;
end;

class function TDualPanelTabManager.PrevWorkspaceIndex(AActive, ACount: Integer): Integer;
begin
  if ACount <= 1 then
    Result := AActive
  else if AActive - 1 < 0 then
    Result := ACount - 1
  else
    Result := AActive - 1;
end;

class function TDualPanelTabManager.ActiveIndexAfterRemove(AActive, ARemoved,
  ANewCount, AReturnIdx: Integer): Integer;
begin
  if AReturnIdx >= 0 then
    Result := AReturnIdx
  else if AActive > ARemoved then
    Result := AActive - 1
  else if AActive >= ANewCount then
    Result := ANewCount - 1
  else
    Result := AActive;
  if Result < 0 then
    Result := 0;
end;

class function TDualPanelTabManager.RemoveWorkspaceAt(
  var ATabs: TArray<TDualPanelWorkspaceTab>; AIndex: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (AIndex < 0) or (AIndex > High(ATabs)) then
    Exit;
  for I := AIndex to High(ATabs) - 1 do
    ATabs[I] := ATabs[I + 1];
  SetLength(ATabs, Length(ATabs) - 1);
  Result := True;
end;

class function TDualPanelTabManager.ClonePanelsWorkspaceFrom(
  const ASrc: TDualPanelWorkspaceTab; var ANextId: Cardinal;
  AExistingCount: Integer): TDualPanelWorkspaceTab;
begin
  Result := Default(TDualPanelWorkspaceTab);
  Result.Id := ANextId;
  Inc(ANextId);
  Result.Kind := wkPanels;
  Result.DocURI := '';
  Result.ViewOnly := False;
  Result.OriginWorkspaceId := 0;
  Result.State.ActiveSide := ASrc.State.ActiveSide;
  Result.State.LeftVisible := ASrc.State.LeftVisible;
  Result.State.RightVisible := ASrc.State.RightVisible;
  Result.State.LeftPanel := ClonePanelState(ASrc.State.LeftPanel, ANextId);
  Result.State.RightPanel := ClonePanelState(ASrc.State.RightPanel, ANextId);
  Result.Title := MakePanelsWorkspaceTitle(Result.State);
  if Result.Title = '' then
    Result.Title := T('ui.workspace.session', 'Session %d', [AExistingCount + 1]);
end;

class function TDualPanelTabManager.FindDocumentWorkspaceIndex(
  const ATabs: TArray<TDualPanelWorkspaceTab>; const AURI: string;
  AViewOnly: Boolean): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ATabs) do
    if (ATabs[I].Kind = wkDocument) and
       SameVfsUri(ATabs[I].DocURI, AURI) and
       (ATabs[I].ViewOnly = AViewOnly) then
      Exit(I);
  Result := -1;
end;

class function TDualPanelTabManager.FindWorkspaceIndexByKindAndId(
  const ATabs: TArray<TDualPanelWorkspaceTab>; AKind: TWorkspaceKind;
  AId: Cardinal): Integer;
var
  I: Integer;
begin
  for I := 0 to High(ATabs) do
    if (ATabs[I].Kind = AKind) and (ATabs[I].Id = AId) then
      Exit(I);
  Result := -1;
end;

class function TDualPanelTabManager.WorkspaceInsertIndex(AActive, ACount: Integer): Integer;
begin
  Result := AActive + 1;
  if Result < 0 then
    Result := 0;
  if Result > ACount then
    Result := ACount;
end;

class function TDualPanelTabManager.InsertWorkspaceAfterActive(
  var ATabs: TArray<TDualPanelWorkspaceTab>; var AActive: Integer;
  const AWs: TDualPanelWorkspaceTab): Integer;
var
  N: Integer;
begin
  N := Length(ATabs);
  Result := WorkspaceInsertIndex(AActive, N);
  SetLength(ATabs, N + 1);
  while N > Result do
  begin
    ATabs[N] := ATabs[N - 1];
    Dec(N);
  end;
  ATabs[Result] := AWs;
  AActive := Result;
end;

class function TDualPanelTabManager.MakeEmbeddedWorkspaceTab(AId: Cardinal;
  const ATitle: string; AKind: TWorkspaceKind; AOriginId: Cardinal): TDualPanelWorkspaceTab;
begin
  Result := Default(TDualPanelWorkspaceTab);
  Result.Id := AId;
  Result.Title := ATitle;
  Result.Kind := AKind;
  Result.OriginWorkspaceId := AOriginId;
  Result.State.ActiveSide := psLeft;
  Result.State.LeftVisible := True;
  Result.State.RightVisible := True;
  Result.State.LeftPanel.ActiveTabIndex := 0;
  SetLength(Result.State.LeftPanel.Tabs, 0);
  ClearPanelDriveDirs(Result.State.LeftPanel.DriveDirs);
  Result.State.RightPanel.ActiveTabIndex := 0;
  SetLength(Result.State.RightPanel.Tabs, 0);
  ClearPanelDriveDirs(Result.State.RightPanel.DriveDirs);
end;

class function TDualPanelTabManager.EmbeddedDocumentTitle(const AEditorCaption,
  AFallback: string): string;
begin
  Result := AEditorCaption;
  if Result = '' then
    Result := AFallback;
end;

class function TDualPanelTabManager.ClassifyCloseWorkspace(AIndex: Integer;
  const ATabs: TArray<TDualPanelWorkspaceTab>): TCloseWorkspaceKind;
begin
  if (AIndex < 0) or (AIndex > High(ATabs)) then
    Exit(cwkNone);
  case ATabs[AIndex].Kind of
    wkDocument:
      Result := cwkDocument;
    wkTerminal:
      Result := cwkTerminal;
  else
    if CanClosePanelsWorkspace(ATabs) then
      Result := cwkPanels
    else
      Result := cwkNone;
  end;
end;

class procedure TDualPanelTabManager.DispatchCloseWorkspace(
  const AHost: TDualPanelEmbeddedHost; AKind: TCloseWorkspaceKind; AIndex: Integer);
begin
  case AKind of
    cwkDocument:
      AHost.CloseDocument(AIndex);
    cwkTerminal:
      AHost.CloseTerminal(AIndex);
    cwkPanels:
      AHost.RemoveWorkspace(AIndex);
  end;
end;

class function TDualPanelTabManager.ExportPanelsSession(
  const AState: TDualPanelWindowState): TDualPanelWindowState;
var
  I, N, ActivePanels: Integer;
begin
  Result.ActiveWorkspaceIndex := 0;
  SetLength(Result.WorkspaceTabs, 0);
  N := 0;
  ActivePanels := 0;
  for I := 0 to High(AState.WorkspaceTabs) do
  begin
    if AState.WorkspaceTabs[I].Kind <> wkPanels then
      Continue;
    SetLength(Result.WorkspaceTabs, N + 1);
    Result.WorkspaceTabs[N] := AState.WorkspaceTabs[I];
    if I <= AState.ActiveWorkspaceIndex then
      ActivePanels := N;
    Inc(N);
  end;
  if Length(Result.WorkspaceTabs) = 0 then
    Exit(AState);
  Result.ActiveWorkspaceIndex := ActivePanels;
end;

class function TDualPanelTabManager.FilterImportedSession(
  const AState: TDualPanelWindowState): TDualPanelWindowState;
var
  W, N: Integer;
  Ws: TDualPanelWorkspaceTab;
begin
  Result.ActiveWorkspaceIndex := 0;
  SetLength(Result.WorkspaceTabs, 0);
  N := 0;
  for W := 0 to High(AState.WorkspaceTabs) do
  begin
    Ws := AState.WorkspaceTabs[W];
    if (Ws.Kind = wkDocument) or (Ws.Kind = wkTerminal) then
      Continue;
    Ws.Kind := wkPanels;
    Ws.DocURI := '';
    Ws.ViewOnly := False;
    Ws.OriginWorkspaceId := 0;
    SetLength(Result.WorkspaceTabs, N + 1);
    Result.WorkspaceTabs[N] := Ws;
    if W <= AState.ActiveWorkspaceIndex then
      Result.ActiveWorkspaceIndex := N;
    Inc(N);
  end;
end;

function AvailableFolderUri(const AUri: string): string;
var
  Cur, Up: string;
  C: Char;
  Root: string;
begin
  Cur := AUri;
  while Cur <> '' do
  begin
    if LocalPathIsDirectory(FileUriToPath(Cur)) then
      Exit(Cur);
    Up := ParentFileUri(Cur);
    if SameText(Up, Cur) then
      Break;
    Cur := Up;
  end;
  if PlatformPosixPaths then
    Exit(PathToFileUri('/'));
  Root := GetEnvironmentVariable('SystemDrive');
  if Root <> '' then
  begin
    Root := IncludeTrailingPathDelimiter(Root);
    if LocalPathIsDirectory(Root) then
      Exit(PathToFileUri(Root));
  end;
  for C := 'C' to 'Z' do
    if not PlatformIsNetworkPath(C + ':\') and LocalPathIsDirectory(C + ':\') then
      Exit(PathToFileUri(C + ':\'));
  Result := AUri;
end;

function UnavailableUri(const Uri: string; const Disabled: TFunc<string, Boolean>): Boolean;
begin
  Result := IsFindUri(Uri) or (Assigned(Disabled) and IsGenericVfsUri(Uri) and
    Disabled(GenericVfsSchemeOf(Uri)));
end;

procedure RestorePreviousFolder(var ATab: TTab; const Disabled: TFunc<string, Boolean>);
var
  J: Integer;
  Target: string;
  Kept: TArray<string>;
begin
  Target := '';
  for J := Min(ATab.HistoryIndex, High(ATab.History)) downto 0 do
    if (ATab.History[J] <> '') and not UnavailableUri(ATab.History[J], Disabled) then
    begin
      Target := ATab.History[J];
      Break;
    end;
  if Target = '' then
    Target := AvailableFolderUri('');
  for J := 0 to High(ATab.History) do
    if not UnavailableUri(ATab.History[J], Disabled) then
      Kept := Kept + [ATab.History[J]];
  ATab.History := Kept;
  ATab.HistoryIndex := Length(Kept) - 1;
  for J := High(Kept) downto 0 do
    if SameVfsUri(Kept[J], Target) then
    begin
      ATab.HistoryIndex := J;
      Break;
    end;
  ATab.CurrentURI := Target;
  ATab.Title := VfsUriTitle(Target);
  ATab.CursorIndex := 0;
  ATab.CursorName := '';
  ATab.ScrollOffset := 0;
  SetLength(ATab.SelectedURIs, 0);
  SetLength(ATab.PrevSelectedURIs, 0);
end;

class procedure TDualPanelTabManager.ReplaceUnavailableFolders(
  var AState: TDualPanelWindowState; const ADisabled: TFunc<string, Boolean>);
var
  W, I, Side: Integer;
  Panel: TPanelState;
  Path, NewUri: string;
begin
  for W := 0 to High(AState.WorkspaceTabs) do
    for Side := 0 to 1 do
    begin
      if Side = 0 then
        Panel := AState.WorkspaceTabs[W].State.LeftPanel
      else
        Panel := AState.WorkspaceTabs[W].State.RightPanel;
      for I := 0 to High(Panel.Tabs) do
      begin
        if UnavailableUri(Panel.Tabs[I].CurrentURI, ADisabled) then
          RestorePreviousFolder(Panel.Tabs[I], ADisabled);
        if not Panel.Tabs[I].CurrentURI.StartsWith('file:', True) then
          Continue;
        Path := FileUriToPath(Panel.Tabs[I].CurrentURI);
        if (Path = '') or PlatformIsNetworkPath(Path) or LocalPathIsDirectory(Path) then
          Continue;
        NewUri := AvailableFolderUri(Panel.Tabs[I].CurrentURI);
        if NewUri = Panel.Tabs[I].CurrentURI then
          Continue;
        Panel.Tabs[I].CurrentURI := NewUri;
        Panel.Tabs[I].Title := FileUriTitle(NewUri);
        Panel.Tabs[I].CursorIndex := 0;
        Panel.Tabs[I].CursorName := '';
        Panel.Tabs[I].ScrollOffset := 0;
        SetLength(Panel.Tabs[I].SelectedURIs, 0);
        SetLength(Panel.Tabs[I].PrevSelectedURIs, 0);
      end;
      if Side = 0 then
        AState.WorkspaceTabs[W].State.LeftPanel := Panel
      else
        AState.WorkspaceTabs[W].State.RightPanel := Panel;
    end;
end;

class function TDualPanelTabManager.NextIdAfterSession(
  const AState: TDualPanelWindowState): Cardinal;
var
  W, I: Integer;
  Panel: TPanelState;
begin
  Result := 1;
  for W := 0 to High(AState.WorkspaceTabs) do
  begin
    if AState.WorkspaceTabs[W].Id >= Result then
      Result := AState.WorkspaceTabs[W].Id + 1;
    Panel := AState.WorkspaceTabs[W].State.LeftPanel;
    for I := 0 to High(Panel.Tabs) do
      if Panel.Tabs[I].Id >= Result then
        Result := Panel.Tabs[I].Id + 1;
    Panel := AState.WorkspaceTabs[W].State.RightPanel;
    for I := 0 to High(Panel.Tabs) do
      if Panel.Tabs[I].Id >= Result then
        Result := Panel.Tabs[I].Id + 1;
  end;
end;

class procedure TDualPanelTabManager.RestoreBothVisibleIfHidden(
  var AWs: TDualPanelWorkspaceTab);
begin
  if not AWs.State.LeftVisible and not AWs.State.RightVisible then
  begin
    AWs.State.LeftVisible := True;
    AWs.State.RightVisible := True;
  end;
end;

end.
