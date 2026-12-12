library MtpPlugin;

uses
  System.SysUtils,
  uPluginHostAbi in '..\..\Core\uPluginHostAbi.pas',
  uPluginSdk in '..\..\Core\uPluginSdk.pas',
  uWpd in 'uWpd.pas',
  uMtpVfs in 'uMtpVfs.pas';

const
  Id = 'mtn.mtp';
  Scheme: UTF8String = 'mtp';

var
  Callbacks: TVfsCallbacksCdeclV2;

function mtn_plugin_get_abi_version: Int64; cdecl;
begin
  Result := cPluginAbiVersion;
end;

function mtn_plugin_init(Host: PHostApiTable): Int64; cdecl;
var
  Plugin, Caption: UTF8String;
begin
  Result := -1;
  try
    if (Host = nil) or (Host.AbiVersion < 4) or not Assigned(Host.RegisterVfsSchemeV2) then
      Exit;
    SdkAttach(Host, Id);
    Plugin := Id;
    Callbacks := MtpCallbacks;
    UnlockHint := Tr('ui.error.unlock', UnlockHint);
    if Host.RegisterVfsSchemeV2(PAnsiChar(Plugin), PAnsiChar(Scheme), @Callbacks, nil, 60) <> 0 then
      Exit;
    if Assigned(Host.RegisterPanelPlugin) then
      Host.RegisterPanelPlugin(PAnsiChar(Plugin), PAnsiChar(Scheme), 60);
    if Assigned(Host.RegisterDriveItem) then
    begin
      Caption := UTF8String(Tr('ui.drive.mtp', 'Portable devices (MTP)'));
      Host.RegisterDriveItem(PAnsiChar(Plugin), PAnsiChar(Scheme), PAnsiChar(Caption), 'mtp:///', 124);
    end;
    if Assigned(Host.SetPanelFBar) then
      Host.SetPanelFBar(PAnsiChar(Plugin), PAnsiChar(Scheme),
        '{"root":{"F3":"","F4":"","F5":"","F6":"","F7":"","F8":""}}');
    Result := 0;
  except
    Result := -1;
  end;
end;

procedure mtn_plugin_shutdown; cdecl;
begin
  SdkDetach;
end;

exports
  mtn_plugin_get_abi_version,
  mtn_plugin_init,
  mtn_plugin_shutdown;

begin
end.
