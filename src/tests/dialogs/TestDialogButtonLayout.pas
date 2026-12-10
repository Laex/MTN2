unit TestDialogButtonLayout;

{ Every built-in dialog (each DIALOG_* resource), laid out as the program
  shows it - translated and with captions fitted - in English and Russian.
  Also the dialogs code builds on top of a resource (the background-console
  profile picker, a one-button update message). The content starts on the
  row right under the title bar. The bottom button row keeps:
  - at least one empty cell between the frame and the leftmost face, and
    between the rightmost face's shadow and the frame;
  - exactly one empty row above it, and a separator rule on the row above
    that empty row;
  - below it the shadow row, then the frame;
  - a block of explanatory text lines (labels whose id has "hint" or "help")
    starts right under a separator rule and ends right above one.
  A block of two button rows (a shadow row apart) has an empty row above the
  block and the same space below it.
  A message dialog - text lines and the buttons, nothing else - has no rule:
  an empty row under the title, the lines, an empty row, the buttons.
  A dialog whose content is a single line (a caption with its field, one
  question) has an empty row under the title and another between that line
  and the separator rule. }

interface

uses
  DUnitX.TestFramework;

type
  [TestFixture]
  TTestDialogButtonLayout = class
  public
    [Test] procedure TestEnglish;
    [Test] procedure TestRussian;
    [Test] procedure TestGerman;
    [Test] procedure TestChinese;
    [Test] procedure TestExitDialogWarnsOnlyWithRunningWork;
  end;

implementation

uses
  System.SysUtils, System.StrUtils, System.Classes, System.UITypes, System.Math,
  Winapi.Windows,
  uTerminalTypes, uThemeTypes, uStrings, uDialogTypes, uDialogBuilders, uDialogResources, uDialogHost;

const
  cAreaW = 120;
  cAreaH = 50;

var
  GNames: TStringList;

function CollectName(hModule: HMODULE; lpType, lpName: PChar;
  lParam: LONG_PTR): BOOL; stdcall;
var
  Name: string;
begin
  if NativeUInt(lpName) > $FFFF then
  begin
    Name := lpName;
    if Name.StartsWith('DIALOG_', True) then
      GNames.Add(UpperCase(Name));
  end;
  Result := True;
end;

function DialogResourceNames: TArray<string>;
begin
  GNames := TStringList.Create;
  try
    GNames.Sorted := True;
    GNames.Duplicates := dupIgnore;
    EnumResourceNames(HInstance, RT_RCDATA, @CollectName, 0);
    Result := GNames.ToStringArray;
  finally
    FreeAndNil(GNames);
  end;
end;

// '' when the dialog follows the rules, else what is wrong with it.
function CheckDeclaration(const AName: string; const ADecl: TDialogDeclaration): string;
var
  Host: TDialogHost;
  Grid: TTerminalGrid;
  Frame, R: TRectI;
  I, Top, Left, Right, BlockTop, Texts, ContentTop, ContentBottom: Integer;
  RuleAbove, HintsAboveButtons, MessageOnly, SingleLine: Boolean;
  Problems: TStringList;

  function RuleAt(ARow: Integer): Boolean;
  var
    J: Integer;
    B: TRectI;
  begin
    Result := False;
    for J := 0 to Host.ControlCount - 1 do
    begin
      B := Host.ControlBoundsAt(J);
      if (B.Top = ARow) and (Host.GetControl(J).Kind = dckLabel) and
         IsHRuleText(Host.GetControl(J).Text) then
        Exit(True);
    end;
  end;

  function IsHintLabel(AIndex: Integer): Boolean;
  var
    C: TDialogControl;
  begin
    C := Host.GetControl(AIndex);
    Result := (C.Kind = dckLabel) and (Trim(C.Text) <> '') and
      (ContainsText(C.Id, 'hint') or ContainsText(C.Id, 'help'));
  end;

  function HintAt(ARow: Integer): Boolean;
  var
    J: Integer;
  begin
    Result := False;
    for J := 0 to Host.ControlCount - 1 do
      if IsHintLabel(J) and (Host.ControlBoundsAt(J).Top = ARow) then
        Exit(True);
  end;

  function RowUsed(ARow: Integer; AIgnoreEmptyLabels: Boolean = False): Boolean;
  var
    J: Integer;
    B: TRectI;
  begin
    Result := False;
    for J := 0 to Host.ControlCount - 1 do
    begin
      B := Host.ControlBoundsAt(J);
      if (Host.GetControl(J).Kind = dckButton) and (B.Top >= BlockTop) then
        Continue;
      // An empty label (a status line with no message) leaves its row blank.
      if AIgnoreEmptyLabels and (Host.GetControl(J).Kind = dckLabel) and
         (Trim(Host.GetControl(J).Text) = '') then
        Continue;
      if (B.Top <= ARow) and (B.Bottom >= ARow) then
        Exit(True);
    end;
  end;

begin
  Result := '';
  Problems := TStringList.Create;
  Host := TDialogHost.Create(nil);
  try
    Host.Open(ADecl, nil);
    AllocTerminalGrid(Grid, cAreaW, cAreaH);
    Host.Draw(Grid, cAreaW, cAreaH);
    Frame := Host.Bounds;

    Top := -1;
    for I := 0 to Host.ControlCount - 1 do
      if Host.GetControl(I).Kind = dckButton then
        Top := Max(Top, Host.ControlBoundsAt(I).Top);
    if Top < 0 then
      Exit; // no buttons

    BlockTop := Top;
    for I := 0 to Host.ControlCount - 1 do
      if (Host.GetControl(I).Kind = dckButton) and
         (Host.ControlBoundsAt(I).Top = Top - 2) then
        BlockTop := Top - 2;
    RuleAbove := (not RowUsed(BlockTop - 1, True)) and RuleAt(BlockTop - 2);
    // Terminal profile shortcuts sit between the list separator and the button gap.
    HintsAboveButtons := SameText(AName, cResDialogTerminalProfile) and
      RuleAt(BlockTop - 4) and HintAt(BlockTop - 3) and HintAt(BlockTop - 2);
    Texts := 0;
    MessageOnly := True;
    for I := 0 to Host.ControlCount - 1 do
      case Host.GetControl(I).Kind of
        dckButton: ;
        dckLabel:
          if IsHRuleText(Host.GetControl(I).Text) then
            MessageOnly := False
          else if Trim(Host.GetControl(I).Text) <> '' then
            Inc(Texts);
      else
        MessageOnly := False;
      end;
    MessageOnly := MessageOnly and (Texts >= 1);

    // The rows of the content proper: not buttons or rules. An empty label is
    // a line the program fills in later, so it counts.
    ContentTop := MaxInt;
    ContentBottom := -1;
    for I := 0 to Host.ControlCount - 1 do
    begin
      if (Host.GetControl(I).Kind = dckButton) or
         ((Host.GetControl(I).Kind = dckLabel) and
          IsHRuleText(Host.GetControl(I).Text)) then
        Continue;
      R := Host.ControlBoundsAt(I);
      ContentTop := Min(ContentTop, R.Top);
      ContentBottom := Max(ContentBottom, R.Bottom);
    end;
    SingleLine := (not MessageOnly) and (ContentBottom >= 0) and
      (ContentTop = ContentBottom);

    Left := MaxInt;
    Right := -1;
    for I := 0 to Host.ControlCount - 1 do
      if Host.GetControl(I).Kind = dckButton then
      begin
        R := Host.ControlBoundsAt(I);
        if R.Top <> Top then
          Continue;
        Left := Min(Left, R.Left);
        Right := Max(Right, R.Right);
      end;

    if Left - Frame.Left - 1 < 1 then
      Problems.Add(Format('left gap %d', [Left - Frame.Left - 1]));
    // Right + 1 is the shadow cell.
    if Frame.Right - (Right + 1) - 1 < 1 then
      Problems.Add(Format('right gap after the shadow %d', [Frame.Right - (Right + 1) - 1]));
    if Top <> Frame.Bottom - 2 then
      Problems.Add(Format('buttons %d rows above the frame (want 2: shadow, frame)',
        [Frame.Bottom - Top]));
    if RowUsed(BlockTop - 1, True) then
      Problems.Add('no empty row above the buttons')
    else if MessageOnly then
    begin
      if RuleAbove then
        Problems.Add('separator rule in a message dialog');
    end
    else if not (RuleAbove or HintsAboveButtons or SameText(AName, cResDialogCheckboxSettings)) then
      Problems.Add('no separator rule above the buttons');
    for I := 0 to Host.ControlCount - 1 do
      if IsHintLabel(I) then
      begin
        R := Host.ControlBoundsAt(I);
        if (not HintAt(R.Top - 1)) and (not RuleAt(R.Top - 1)) then
          Problems.Add('no separator rule above the hint ' + Host.GetControl(I).Id);
        if (not HintAt(R.Top + 1)) and (not RuleAt(R.Top + 1)) and
           not (HintsAboveButtons and (R.Top = BlockTop - 2)) then
          Problems.Add('no separator rule below the hint ' + Host.GetControl(I).Id);
      end;
    if MessageOnly then
    begin
      if RowUsed(Frame.Top + 1) then
        Problems.Add('no empty row under the title of a message dialog');
    end
    else if SingleLine then
    begin
      if RowUsed(Frame.Top + 1) then
        Problems.Add('no empty row under the title of a single-line dialog');
      if ContentTop <> Frame.Top + 2 then
        Problems.Add('single line is not on the second row');
      if RowUsed(ContentBottom + 1) or not RuleAt(ContentBottom + 2) then
        Problems.Add('single line needs an empty row, then the rule, below it');
    end
    // Standalone forms with a top margin or a tab strip leave the title row clear.
    else if not RowUsed(Frame.Top + 1) and not SameText(AName, 'DIALOG_MULTIRENAME') and
            not SameText(AName, cResDialogCheckboxSettings) and
            not SameText(AName, 'DIALOG_SSHCONNECTIONEDIT') and
            not SameText(AName, 'DIALOG_INTERFACE') and
            not SameText(AName, 'DIALOG_DISPLAY') and
            not SameText(AName, 'DIALOG_MARKDOWNCOLORS') and
            not SameText(AName, 'DIALOG_SEARCH') and
            not SameText(AName, 'DIALOG_JOBPROGRESSPLUGIN') and
            not SameText(AName, 'DIALOG_SETATTR') and
            not SameText(AName, 'DIALOG_SETMODE') then
      Problems.Add('empty row under the title');
    if RowUsed(Top + 1) then
      Problems.Add('controls on the shadow row');
    if Problems.Count > 0 then
      Result := AName + ': ' + String.Join(', ', Problems.ToStringArray);
  finally
    Host.Free;
    Problems.Free;
  end;
end;

function CheckDialog(const AName: string): string;
var
  Decl: TDialogDeclaration;
begin
  if not TryLoadDialogResource(AName, Decl) then
    Exit(AName + ': not loaded');
  Result := CheckDeclaration(AName, Decl);
end;

procedure CheckAll(const ALocale: string);
var
  Name: string;
  Report: TStringList;
  Names: TArray<string>;

  procedure Add(const AProblem: string);
  begin
    if AProblem <> '' then
      Report.Add(AProblem);
  end;

begin
  Names := DialogResourceNames;
  Assert.IsTrue(Length(Names) > 40, 'dialog resources found: ' + IntToStr(Length(Names)));
  Report := TStringList.Create;
  try
    SetLocale(ALocale);
    try
      for Name in Names do
        Add(CheckDialog(Name));
      Add(CheckDeclaration('console profile',
        BuildConsoleProfileDialog(['Command Prompt', 'PowerShell'], 0, False)));
      Add(CheckDeclaration('delete one item',
        BuildDeleteNameDialog('Delete', 'Move file', '"A long file name.txt"',
          'to Recycle Bin?', 'Recycle')));
      Add(CheckDeclaration('delete error with the administrator button',
        BuildDeleteErrorDialog('Cannot delete', 'C:\Toolspp', '', 'Access denied', True, True)));
      Add(CheckDeclaration('i/o error with the administrator button',
        BuildIOErrorDialog('Cannot create', 'C:\Toolspp', 'Access denied', True)));
      Add(CheckDeclaration('administrator confirmation',
        BuildConfirmDialog(T('ui.admin.title', 'Administrator rights'),
          T('ui.admin.confirm', 'Access denied. Repeat as administrator?'))));
      Add(CheckDeclaration('exit with running programs',
        BuildExitDialog('Exit', 'Exit the program?',
          ['File operations: 2', 'Terminal with a running program: PowerShell'])));
      Add(CheckDeclaration('update message, one button',
        BuildUpdateMessageDialog('Message', 'Details', '', False)));
    finally
      SetLocale('');
    end;
    Assert.IsTrue(Report.Count = 0, sLineBreak + Report.Text);
  finally
    Report.Free;
  end;
end;

procedure TTestDialogButtonLayout.TestEnglish;
begin
  CheckAll('');
end;

procedure TTestDialogButtonLayout.TestExitDialogWarnsOnlyWithRunningWork;
var
  Plain, Busy: TDialogDeclaration;
begin
  Plain := BuildExitDialog('Exit', 'Exit the program?', nil);
  Busy := BuildExitDialog('Exit', 'Exit the program?', ['one', 'two']);
  Assert.IsFalse(Plain.IsWarning, 'nothing runs: plain dialog');
  Assert.IsTrue(Busy.IsWarning, 'work runs: warning dialog');
  Assert.AreEqual(Length(Plain.Controls) + 2, Length(Busy.Controls), 'one label per line');
  Assert.AreEqual(Plain.Height + 3, Busy.Height, 'a row per line plus a gap');
end;

procedure TTestDialogButtonLayout.TestRussian;
begin
  CheckAll('ru');
end;

procedure TTestDialogButtonLayout.TestGerman;
begin
  CheckAll('de');
end;

procedure TTestDialogButtonLayout.TestChinese;
begin
  CheckAll('zh');
end;

initialization
  TDUnitX.RegisterTestFixture(TTestDialogButtonLayout);

end.
