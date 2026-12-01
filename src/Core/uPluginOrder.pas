unit uPluginOrder;

{ The place of each plugin in the list of the Plugins window. Registries that
  ask plugins in turn put equal priorities in this order, so who is asked first
  does not depend on which plugin happened to load first. Main thread, like the
  registrations themselves. }

interface

/// <summary>Plugin ids in the order of the list, first asked first.</summary>
procedure SetPluginRanks(const AIds: TArray<string>);

/// <summary>Place of the plugin in the list; -1 for what is built in
/// (APluginId ''), High(Integer) for a plugin outside the list.</summary>
function PluginRank(const APluginId: string): Integer;

/// <summary>Whether A is asked after B: a higher priority number, or an equal
/// one and a lower place in the list. False for two the list does not tell
/// apart, so a stable sort keeps their registration order.</summary>
function PluginAskedAfter(APriorityA: Int64; const APluginA: string;
  APriorityB: Int64; const APluginB: string): Boolean;

implementation

uses
  System.SysUtils;

var
  GIds: TArray<string>;

procedure SetPluginRanks(const AIds: TArray<string>);
begin
  GIds := Copy(AIds);
end;

function PluginRank(const APluginId: string): Integer;
var
  I: Integer;
begin
  if APluginId = '' then
    Exit(-1);
  for I := 0 to High(GIds) do
    if SameText(GIds[I], APluginId) then
      Exit(I);
  Result := High(Integer);
end;

function PluginAskedAfter(APriorityA: Int64; const APluginA: string;
  APriorityB: Int64; const APluginB: string): Boolean;
begin
  Result := (APriorityA > APriorityB) or
    ((APriorityA = APriorityB) and (PluginRank(APluginA) > PluginRank(APluginB)));
end;

end.
