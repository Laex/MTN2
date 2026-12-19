unit uFolderDescriptionCache;

{ File descriptions for the status line and the Ctrl+L preview path. File
  is read off the UI thread: on an unreachable network drive the probes block.
  The cached text is shown until a refresh lands, and a refresh is not started
  again while one is already running. }

interface

uses
  System.SysUtils, System.Generics.Collections;

type
  TFolderDescriptionCache = class
  private
    FDir, FNames, FPath: string;
    FPreviewDir, FPreviewMasks, FPreviewPath: string;
    FPreviewBusy: Boolean;
    FPreviewChecked: UInt64;
    FStamp: TDateTime;
    FCheckedAt: UInt64;
    FBusy: Boolean;
    FMap: TDictionary<string, string>;
    FAlive: TFunc<Boolean>;
    FOnChanged: TProc;
  public
    constructor Create(const AAlive: TFunc<Boolean>; const AOnChanged: TProc);
    destructor Destroy; override;
    /// <summary>The next lookup reads the file again. The text already shown
    /// stays until that read finishes.</summary>
    procedure Forget;
    function PreviewPath(const ADir, AMasks: string): string;
    function TextOf(const ADirUri, AName: string; const ANames: string = ''): string;
  end;

/// <summary>True when a lookup should read the description file. ABusy skips it, so
/// two reads of the same folder do not run at once. The same folder is read
/// again only after 1500 ms.</summary>
function DescriptionCacheDue(ABusy: Boolean; const ADir, AKnownDir: string;
  AHasMap: Boolean; ATick, ACheckedAt: UInt64): Boolean;

implementation

uses
  System.Classes,
  uVfsTypes, uDescriptIon, uPlatformInfo;

function DescriptionCacheDue(ABusy: Boolean; const ADir, AKnownDir: string;
  AHasMap: Boolean; ATick, ACheckedAt: UInt64): Boolean;
begin
  Result := (not ABusy) and
    ((not SameLocalPath(ADir, AKnownDir)) or (not AHasMap) or
     (ATick - ACheckedAt > 1500));
end;

constructor TFolderDescriptionCache.Create(const AAlive: TFunc<Boolean>;
  const AOnChanged: TProc);
begin
  inherited Create;
  FAlive := AAlive;
  FOnChanged := AOnChanged;
end;

destructor TFolderDescriptionCache.Destroy;
begin
  FMap.Free;
  inherited Destroy;
end;

procedure TFolderDescriptionCache.Forget;
begin
  FPreviewChecked := 0;
  FCheckedAt := 0;
  FStamp := -1;
end;

function TFolderDescriptionCache.PreviewPath(const ADir, AMasks: string): string;
var
  Dir, Masks: string;
  Life: TFunc<Boolean>;
  Changed: TProc;
  Known: Boolean;
begin
  Result := '';
  if ADir = '' then
    Exit;
  Known := SameLocalPath(ADir, FPreviewDir) and (AMasks = FPreviewMasks);
  if Known then
    Result := FPreviewPath;
  if FPreviewBusy or (Known and (PlatformTickCount64 - FPreviewChecked <= 1500)) then
    Exit;
  FPreviewBusy := True;
  Dir := ADir;
  Masks := AMasks;
  Life := FAlive;
  Changed := FOnChanged;
  TThread.CreateAnonymousThread(
    procedure
    var
      Path: string;
    begin
      try
        Path := FolderDescriptionPath(Dir, Masks);
      except
        Path := '';
      end;
      TThread.Queue(nil,
        procedure
        begin
          if not Assigned(Life) or not Life() then
            Exit;
          FPreviewBusy := False;
          FPreviewChecked := PlatformTickCount64;
          FPreviewDir := Dir;
          FPreviewMasks := Masks;
          FPreviewPath := Path;
          if Assigned(Changed) then
            Changed();
        end);
    end).Start;
end;

function TFolderDescriptionCache.TextOf(const ADirUri, AName: string; const ANames: string): string;
var
  Dir, KnownDir, Names, KnownPath: string;
  KnownStamp: TDateTime;
  Tick: UInt64;
  Life: TFunc<Boolean>;
  Changed: TProc;
begin
  Result := '';
  Dir := FileUriToPath(ADirUri);
  if (Dir = '') or (AName = '') then
    Exit;
  Tick := PlatformTickCount64;
  Names := ANames;
  if DescriptionCacheDue(FBusy, Dir, FDir, (FMap <> nil) and (Names = FNames), Tick, FCheckedAt) then
  begin
    FBusy := True;
    KnownDir := FDir;
    KnownPath := FPath;
    KnownStamp := FStamp;
    if (FMap = nil) or (Names <> FNames) then
      KnownDir := '';
    // Copied before the read. The queued update can run after this object is
    // freed; taking the flag from the object then reads freed memory. The
    // flag is cleared before the object is freed, so a set flag means the
    // fields below are still there.
    Life := FAlive;
    Changed := FOnChanged;
    TThread.CreateAnonymousThread(
      procedure
      var
        Path: string;
        Stamp: TDateTime;
        Loaded: TDictionary<string, string>;
      begin
        Loaded := nil;
        try
          Path := DescriptionsFilePath(Dir, Names);
          if not FileAge(Path, Stamp) then
            Stamp := 0;
          if (not SameLocalPath(Dir, KnownDir)) or (Path <> KnownPath) or (Stamp <> KnownStamp) then
            Loaded := LoadDescriptionFile(Path);
        except
          FreeAndNil(Loaded);
          Stamp := 0;
        end;
        TThread.Queue(nil,
          procedure
          begin
            if not Assigned(Life) or not Life() then
            begin
              Loaded.Free;
              Exit;
            end;
            FBusy := False;
            FCheckedAt := PlatformTickCount64;
            if Loaded <> nil then
            begin
              FMap.Free;
              FMap := Loaded;
              FDir := Dir;
              FNames := Names;
              FPath := Path;
              FStamp := Stamp;
              if Assigned(Changed) then
                Changed();
            end;
          end);
      end).Start;
  end;
  if (FMap = nil) or (FNames <> Names) or not SameLocalPath(Dir, FDir) or not FMap.TryGetValue(AName, Result) then
    Result := '';
end;

end.
