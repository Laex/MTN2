unit uDualPanelInfoPanel;

{ Ctrl+L information panel with space for an embedded folder description. }

interface

uses
  System.SysUtils, System.Math, System.UITypes,
  uTerminalTypes, uThemeTypes, uDriveInfo;

/// <summary>Returns the top frame row for the embedded viewer, or the
/// bottom of the panel when there is no description.</summary>
function DrawPanelInfoContent(const ABuffer: TTerminalGrid;
  const ATheme: IThemeRenderer; const ABounds: TRectI;
  AFrame, ABodyBg: TAlphaColor; const APath: string;
  ABytes: Int64; AFiles, AFolders: Integer; const ADescription: string = ''): Integer;

/// <summary>A bar AWidth cells wide: APercent of it filled (full blocks),
/// the rest medium shade.</summary>
function InfoPercentBar(APercent, AWidth: Integer): string;

implementation

uses
  uStrings, uPlatformHostInfo;

const
  cFileFg   = TAlphaColor($FFAAAAAA);
  cHeaderFg = TAlphaColor($FF55FFFF);
  cBarFull  = #$2588;
  cBarEmpty = #$2592;
  /// <summary>Narrower room than this shows no bar.</summary>
  cMinBarWidth = 4;
  /// <summary>Room kept right of every bar for its value, "100%, 1023.99 GB".</summary>
  cBarValueRoom = 16;

function InfoPercentBar(APercent, AWidth: Integer): string;
var
  Full: Integer;
begin
  if AWidth <= 0 then
    Exit('');
  Full := EnsureRange(Round(EnsureRange(APercent, 0, 100) * AWidth / 100), 0, AWidth);
  Result := StringOfChar(cBarFull, Full) + StringOfChar(cBarEmpty, AWidth - Full);
end;

function DrawPanelInfoContent(const ABuffer: TTerminalGrid;
  const ATheme: IThemeRenderer; const ABounds: TRectI;
  AFrame, ABodyBg: TAlphaColor; const APath: string;
  ABytes: Int64; AFiles, AFolders: Integer; const ADescription: string): Integer;
var
  Path, Serial, Access, Elevated, DiskTitle: string;
  Info: TDriveInfo;
  Host: TPlatformHostInfo;
  X, Y, InnerW, MaxY: Integer;
  Fg, ValFg, DiscardBg: TAlphaColor;
  Used: Int64;
  Tick: UInt64;
  Days, Hours, Mins: Integer;
  BarLeft, BarWidth: Integer;

  procedure PutRaw(AX, AY: Integer; const AText: string; AFg: TAlphaColor);
  var
    T: string;
  begin
    if (AY < ABounds.Top + 1) or (AY > MaxY) then
      Exit;
    T := AText;
    if Length(T) > InnerW then
      T := Copy(T, 1, InnerW);
    PutGridText(ABuffer, AX, AY, T, AFg, ABodyBg);
  end;

  procedure PutCentered(const AText: string; AFg: TAlphaColor);
  var
    T: string;
    Pad: Integer;
  begin
    if Y > MaxY then
      Exit;
    T := AText;
    if Length(T) > InnerW then
      T := Copy(T, 1, InnerW);
    Pad := Max((InnerW - Length(T)) div 2, 0);
    PutRaw(X + Pad, Y, T, AFg);
    Inc(Y);
  end;

  procedure PutSection(const ATitle: string);
  var
    Head, Line: string;
    I: Integer;
  begin
    if Y > MaxY then
      Exit;
    Head := '+[-] ' + ATitle + ' ';
    Line := Head;
    for I := Length(Head) + 1 to InnerW do
      Line := Line + chBoxH;
    if Length(Line) > InnerW then
      Line := Copy(Line, 1, InnerW);
    PutRaw(X, Y, Line, AFrame);
    Inc(Y);
  end;

  // APercent >= 0 adds a bar between the key and the value. Every bar has
  // the same place and width (BarLeft, BarWidth): past the longest caption
  // that has a bar, with room for the value on the right.
  procedure PutLR(const AKey, AValue: string; APercent: Integer = -1);
  var
    KeyPart, ValPart, Bar: string;
    Gap, I, Full: Integer;
    Line: string;
  begin
    if (AValue = '') or (Y > MaxY) then
      Exit;
    KeyPart := AKey;
    ValPart := AValue;
    if Length(KeyPart) + 1 + Length(ValPart) > InnerW then
    begin
      if Length(ValPart) > InnerW - 8 then
        ValPart := Copy(ValPart, 1, Max(InnerW - 8, 4));
      if Length(KeyPart) + 1 + Length(ValPart) > InnerW then
        KeyPart := Copy(KeyPart, 1, Max(InnerW - Length(ValPart) - 1, 1));
    end;
    Gap := InnerW - Length(KeyPart) - Length(ValPart);
    if Gap < 1 then
      Gap := 1;
    Line := KeyPart;
    for I := 1 to Gap do
      Line := Line + ' ';
    PutRaw(X, Y, Copy(Line, 1, Length(KeyPart) + Gap), Fg);
    PutRaw(X + Length(KeyPart) + Gap, Y, ValPart, ValFg);
    if (APercent >= 0) and (BarWidth >= cMinBarWidth) and
       (BarLeft > X + Length(KeyPart)) and
       (BarLeft + BarWidth < X + Length(KeyPart) + Gap) then
    begin
      // Filled part in the value colour, the rest in the caption colour.
      Bar := InfoPercentBar(APercent, BarWidth);
      Full := Pos(cBarEmpty, Bar) - 1;
      if Full < 0 then
        Full := Length(Bar);
      PutRaw(BarLeft, Y, Copy(Bar, 1, Full), ValFg);
      PutRaw(BarLeft + Full, Y, Copy(Bar, Full + 1, MaxInt), Fg);
    end;
    Inc(Y);
  end;

  procedure PutBlank;
  begin
    if Y <= MaxY then
      Inc(Y);
  end;
begin
  Result := ABounds.Bottom;
  Path := APath;

  InnerW := Max(ABounds.Width - 2, 10);
  X := ABounds.Left + 1;
  Y := ABounds.Top + 1;
  MaxY := ABounds.Bottom - 1;
  BarLeft := X + Max(Length(T('ui.info.spaceUsed', 'Space, used:')),
    Length(T('ui.info.memoryLoad', 'Memory load:'))) + 1;
  BarWidth := X + InnerW - cBarValueRoom - 1 - BarLeft;
  if Assigned(ATheme) then
  begin
    ATheme.ResolvePanelChromeColors(pcpListBody, True, Fg, DiscardBg);
    ATheme.ResolvePanelChromeColors(pcpColumnHeader, True, ValFg, DiscardBg);
  end
  else
  begin
    Fg := cFileFg;
    ValFg := cHeaderFg;
  end;
  FillGridRect(ABuffer, X, Y, ABounds.Right - 1, MaxY, ' ', Fg, ABodyBg);
  if ADescription <> '' then
    Dec(MaxY, Min(7, Max(2, ABounds.Height div 4)));

  Host := PlatformHostInfo;
  if Host.IsElevated then
    Access := T('ui.info.administrator', 'Administrator')
  else
    Access := T('ui.info.user', 'User');
  if Host.IsElevated then
    Elevated := T('ui.info.yes', 'Yes')
  else
    Elevated := T('ui.info.noLimited', 'No (Limited)');

  PutLR(T('ui.info.computerName', 'Computer name:'), Host.ComputerName);
  PutLR(T('ui.info.userName', 'User name:'), Host.UserName);
  PutLR(T('ui.info.accessLevel', 'Access level:'), Access);
  PutLR(T('ui.info.elevated', 'Elevated:'), Elevated);
  PutBlank;

  PutSection(T('ui.info.currentDirectory', 'Current directory'));
  PutCentered(Path, ValFg);
  PutCentered(T('ui.info.files', '%d files with %s bytes',
    [AFiles, FormatByteCount(ABytes)]), Fg);
  PutCentered(T('ui.info.subdirs', '%d subdirs', [AFolders]), Fg);
  PutBlank;

  // Cached (non-blocking): this draws every repaint while Ctrl+L is active,
  // so it must not risk a GetVolumeInformation/GetDiskFreeSpaceEx hang.
  if TryCachedPathVolume(Path, Info) then
  begin
    // KindLabel is an English identifier ('Hard disk'); only the shown
    // text is translated.
    if Info.KindLabel = 'Hard disk' then
      DiskTitle := T('ui.info.fixedDisk', 'Fixed disk')
    else
      DiskTitle := DriveKindTitle(Info.KindLabel);
    DiskTitle := Format('%s %s', [DiskTitle, Info.RootPath]);
    if Info.FsName <> '' then
      DiskTitle := DiskTitle + ' (' + Info.FsName + ')';
    PutSection(DiskTitle);
    Used := Info.TotalBytes - Info.FreeBytes;
    if Used < 0 then
      Used := 0;
    PutLR(T('ui.info.spaceTotal', 'Space, total:'), FormatSizeFar(Info.TotalBytes));
    // One bar per disk: the used share (free is the rest of the same bar).
    PutLR(T('ui.info.spaceAvailable', 'Space, available:'),
      FormatPctSize(Info.FreeBytes, Info.TotalBytes));
    PutLR(T('ui.info.spaceUsed', 'Space, used:'), FormatPctSize(Used, Info.TotalBytes),
      PercentOfTotal(Used, Info.TotalBytes));
    if Info.LabelOrPath <> '' then
      PutLR(T('ui.info.volumeLabel', 'Volume label:'), Info.LabelOrPath);
    Serial := FormatVolumeSerial(Info.SerialNumber);
    if Serial <> '' then
      PutLR(T('ui.info.serialNumber', 'Serial number:'), Serial);
    if Info.VolumeFlags <> 0 then
      PutLR(T('ui.info.volumeFlags', 'Volume flags:'), IntToStr(Info.VolumeFlags));
  end
  else
  begin
    PutSection(T('ui.info.disk', 'Disk'));
    PutCentered(T('ui.info.diskUnavailable', 'Disk information unavailable'), Fg);
  end;
  PutBlank;

  if Host.HasMemory then
  begin
    PutSection(T('ui.info.memory', 'Memory'));
    PutLR(T('ui.info.memoryLoad', 'Memory load:'), Format('%d%%', [Host.MemoryLoadPercent]),
      Host.MemoryLoadPercent);
    PutLR(T('ui.info.totalPhysical', 'Total Physical:'), FormatByteCount(Host.TotalPhysical));
    PutLR(T('ui.info.availPhysical', 'Avail Physical:'), FormatByteCount(Host.AvailPhysical));
    PutLR(T('ui.info.totalPageFile', 'Total PageFile:'), FormatByteCount(Host.TotalPageFile));
    PutLR(T('ui.info.availPageFile', 'Avail PageFile:'), FormatByteCount(Host.AvailPageFile));
    PutLR(T('ui.info.totalVirtual', 'Total Virtual:'), FormatByteCount(Host.TotalVirtual));
    PutLR(T('ui.info.availVirtual', 'Avail Virtual:'), FormatByteCount(Host.AvailVirtual));
  end;
  PutBlank;

  PutSection(T('ui.info.hostInfo', 'Host Info'));
  PutLR(T('ui.info.processId', 'Process ID:'), IntToStr(Host.ProcessId));
  if Host.ProfileDir <> '' then
    PutLR(T('ui.info.userProfile', 'User profile:'), Host.ProfileDir);
  if Host.Domain <> '' then
    PutLR(T('ui.info.userDomain', 'Userdomain:'), Host.Domain);
  PutLR(T('ui.info.os', 'OS:'), Format('[v%d.%d.%d] %s',
    [TOSVersion.Major, TOSVersion.Minor, TOSVersion.Build, TOSVersion.Name]));
  Tick := Host.UptimeMs;
  Days := Tick div (UInt64(24) * 60 * 60 * 1000);
  Hours := (Tick div (UInt64(60) * 60 * 1000)) mod 24;
  Mins := (Tick div (UInt64(60) * 1000)) mod 60;
  PutLR(T('ui.info.uptime', 'Uptime:'), T('ui.info.uptimeValue', '%dd %2.2d:%2.2d', [Days, Hours, Mins]));
  PutBlank;

  if ADescription <> '' then
  begin
    MaxY := ABounds.Bottom - 1;
    Result := Y;
    PutSection(T('ui.info.description', 'Description') + ': ' + ADescription);
  end
  else
  begin
    PutSection(T('ui.info.description', 'Description'));
    PutCentered(T('ui.info.noDescription', 'Folder description file is absent'), Fg);
  end;
end;

end.
