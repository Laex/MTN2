unit uWpd;

interface

uses
  System.SysUtils, System.Classes, Winapi.Windows, Winapi.ActiveX,
  Winapi.PropSys, Winapi.PortableDeviceTypes, uPluginHostAbi;

type
  TWpdItem = record
    Id, Name: string;
    Folder: Boolean;
    Size: UInt64;
    Modified: TDateTime;
  end;

  TWpdSession = class
  private
    FInitialized: Boolean;
    FDevice, FContent, FProperties: IUnknown;
    FKeys: IPortableDeviceKeyCollection;
    FCtx: PVfsOpContext;
    function Devices: TArray<TWpdItem>;
    function ObjectInfo(const Id: string): TWpdItem;
  public
    constructor Create(Ctx: PVfsOpContext);
    destructor Destroy; override;
    procedure CheckCancel;
    procedure Open(const Id: string); virtual;
    function Children(const Parent: string): TArray<TWpdItem>; virtual;
    function Reader(const Id: string): IStream; virtual;
    function Writer(const Parent, Name, Existing: string; Size: Int64): IStream; virtual;
    procedure MakeFolder(const Parent, Name: string);
    procedure Remove(const Id: string);
    procedure Rename(const Id, Name: string);
  end;

implementation

uses
  System.IOUtils, System.Win.ComObj, System.Generics.Collections, System.Hash;

// Vtable order follows PortableDeviceApi.idl. Only the prefixes used here are declared.
type
  IDeviceManager = interface(IUnknown)
    ['{A1567595-4C2F-4574-A6FA-ECEF917B9A40}']
    function GetDevices(Ids: PPWideChar; var Count: Cardinal): HRESULT; stdcall;
    function RefreshDeviceList: HRESULT; stdcall;
    function GetDeviceFriendlyName(Id, Name: PWideChar; var Len: Cardinal): HRESULT; stdcall;
  end;

  IObjectIds = interface(IUnknown)
    ['{10ECE955-CF41-4728-BFA0-41EEDF1BBF19}']
    function Next(Count: Cardinal; out Id: PWideChar; out Fetched: Cardinal): HRESULT; stdcall;
  end;

  IProperties = interface(IUnknown)
    ['{7F6D695C-03DF-4439-A809-59266BEEE3A6}']
    function GetSupportedProperties(Id: PWideChar; out Keys: IPortableDeviceKeyCollection): HRESULT; stdcall;
    function GetPropertyAttributes(Id: PWideChar; const Key: PROPERTYKEY;
      out Values: IPortableDeviceValues): HRESULT; stdcall;
    function GetValues(Id: PWideChar; const Keys: IPortableDeviceKeyCollection;
      out Values: IPortableDeviceValues): HRESULT; stdcall;
    function SetValues(Id: PWideChar; const Values: IPortableDeviceValues;
      out Errors: IPortableDeviceValues): HRESULT; stdcall;
  end;

  IResources = interface(IUnknown)
    ['{FD8878AC-D841-4D17-891C-E6829CDB6934}']
    function GetSupportedResources(Id: PWideChar; out Keys: IPortableDeviceKeyCollection): HRESULT; stdcall;
    function GetResourceAttributes(Id: PWideChar; const Key: PROPERTYKEY;
      out Values: IPortableDeviceValues): HRESULT; stdcall;
    function GetStream(Id: PWideChar; const Key: PROPERTYKEY; Mode: Cardinal;
      Optimal: PCardinal; out Stream: IStream): HRESULT; stdcall;
  end;

  IContent = interface(IUnknown)
    ['{6A96ED84-7C73-4480-9938-BF5AF477D426}']
    function EnumObjects(Flags: Cardinal; Parent: PWideChar; Filter: Pointer;
      out Ids: IObjectIds): HRESULT; stdcall;
    function Properties(out Props: IProperties): HRESULT; stdcall;
    function Transfer(out Resources: IResources): HRESULT; stdcall;
    function CreateObjectWithPropertiesOnly(const Values: IPortableDeviceValues;
      Id: PPWideChar): HRESULT; stdcall;
    function CreateObjectWithPropertiesAndData(const Values: IPortableDeviceValues;
      out Stream: IStream; Optimal: PCardinal; Cookie: PPWideChar): HRESULT; stdcall;
    function Delete(Options: Cardinal; const Ids: IPortableDevicePropVariantCollection;
      Results: Pointer): HRESULT; stdcall;
    function GetObjectIDsFromPersistentUniqueIDs(const Keys: IPortableDevicePropVariantCollection;
      out Ids: IPortableDevicePropVariantCollection): HRESULT; stdcall;
    function Cancel: HRESULT; stdcall;
    function Move(const Ids: IPortableDevicePropVariantCollection; Destination: PWideChar;
      Results: Pointer): HRESULT; stdcall;
    function Copy(const Ids: IPortableDevicePropVariantCollection; Destination: PWideChar;
      Results: Pointer): HRESULT; stdcall;
  end;

  IContent2 = interface(IContent)
    ['{9B4ADD96-F6BF-4034-8708-ECA72BF10554}']
    function UpdateObjectWithPropertiesAndData(Id: PWideChar; const Values: IPortableDeviceValues;
      out Stream: IStream; Optimal: PCardinal): HRESULT; stdcall;
  end;

  IDevice = interface(IUnknown)
    ['{625E2DF8-6392-4CF0-9AD1-3CFA5F17775C}']
    function Open(Id: PWideChar; const Client: IPortableDeviceValues): HRESULT; stdcall;
    function SendCommand(Flags: Cardinal; const Values: IPortableDeviceValues;
      out Results: IPortableDeviceValues): HRESULT; stdcall;
    function Content(out ContentObject: IContent): HRESULT; stdcall;
  end;

const
  ManagerClass: TGUID = '{0AF10CEC-2ECD-4B92-9581-34F6AE0637F3}';
  DeviceFTM: TGUID = '{F7C0039A-4762-488A-B4B3-760EF9A1BA9B}';
  FolderType: TGUID = '{27E2E392-A111-48E0-AB0C-E17705A05F85}';
  FunctionalType: TGUID = '{99ED0160-17FF-4C44-9D98-1D7A6F941921}';
  StorageCategory: TGUID = '{23F05BBC-15DE-4C2A-A55B-A9AF5CE412EF}';
  FileTypeId: TGUID = '{0085E0A6-8D34-45D7-BC5C-447E59C73D48}';
  PropertiesOnly: TGUID = '{30010000-AE6C-4804-98BA-C57B46965FE7}';
  Unspecified: TGUID = '{30000000-AE6C-4804-98BA-C57B46965FE7}';
  ClientKey = '{204D9F0C-2292-4080-9F42-40664E70F859}';
  ObjectKey = '{EF6B490D-5CD8-437A-AFFC-DA8B60EE4A3C}';
  ClientName: PROPERTYKEY = (fmtid: ClientKey; pid: 2);
  ClientSecurity: PROPERTYKEY = (fmtid: ClientKey; pid: 8);
  ClientAccess: PROPERTYKEY = (fmtid: ClientKey; pid: 9);
  ParentId: PROPERTYKEY = (fmtid: ObjectKey; pid: 3);
  ObjectName: PROPERTYKEY = (fmtid: ObjectKey; pid: 4);
  ObjectFormat: PROPERTYKEY = (fmtid: ObjectKey; pid: 6);
  ContentType: PROPERTYKEY = (fmtid: ObjectKey; pid: 7);
  ObjectSize: PROPERTYKEY = (fmtid: ObjectKey; pid: 11);
  OriginalName: PROPERTYKEY = (fmtid: ObjectKey; pid: 12);
  DateModified: PROPERTYKEY = (fmtid: ObjectKey; pid: 19);
  Category: PROPERTYKEY = (fmtid: '{8F052D93-ABCA-4FC5-A5AC-B01DF4DBE598}'; pid: 2);
  DefaultResource: PROPERTYKEY = (fmtid: '{E81E79BE-34F0-41BF-B53F-F1A06AE87842}'; pid: 0);

function NewValues: IPortableDeviceValues;
begin
  Result := CreateComObject(CLSID_PortableDeviceValues) as IPortableDeviceValues;
end;

constructor TWpdSession.Create(Ctx: PVfsOpContext);
var
  Code: HRESULT;
begin
  inherited Create;
  FCtx := Ctx;
  CheckCancel;
  Code := CoInitializeEx(nil, COINIT_MULTITHREADED);
  if Code <> RPC_E_CHANGED_MODE then
    OleCheck(Code);
  FInitialized := Succeeded(Code);
end;

destructor TWpdSession.Destroy;
begin
  FKeys := nil;
  FProperties := nil;
  FContent := nil;
  FDevice := nil;
  if FInitialized then
    CoUninitialize;
  inherited;
end;

procedure TWpdSession.CheckCancel;
begin
  if Assigned(FCtx) and Assigned(FCtx.IsCancelled) and (FCtx.IsCancelled(FCtx) <> 0) then
    Abort;
end;

function TWpdSession.Devices: TArray<TWpdItem>;
var
  Manager: IDeviceManager;
  Ids: TArray<PWideChar>;
  Id: PWideChar;
  Count, Len: Cardinal;
  I: Integer;
  LabelText: string;
begin
  Manager := CreateComObject(ManagerClass) as IDeviceManager;
  Count := 0;
  OleCheck(Manager.GetDevices(nil, Count));
  if Count = 0 then
    Exit(nil);
  SetLength(Ids, Count);
  try
    OleCheck(Manager.GetDevices(@Ids[0], Count));
    if Count > Cardinal(Length(Ids)) then
      raise EInOutError.Create('Device list changed. Refresh the panel.');
    SetLength(Result, Count);
    for I := 0 to High(Result) do
    begin
      CheckCancel;
      Id := Ids[I];
      Result[I].Id := Id;
      Result[I].Folder := True;
      Len := 0;
      LabelText := '';
      if Succeeded(Manager.GetDeviceFriendlyName(Id, nil, Len)) and (Len > 0) then
      begin
        SetLength(LabelText, Len);
        if Succeeded(Manager.GetDeviceFriendlyName(Id, PChar(LabelText), Len)) then
          LabelText := Trim(PChar(LabelText))
        else
          LabelText := '';
      end;
      if LabelText = '' then
        LabelText := 'MTP';
      for var C in TPath.GetInvalidFileNameChars do
        LabelText := LabelText.Replace(C, '_');
      // Identical phone models must keep distinct paths across reconnects.
      Result[I].Name := LabelText + ' [' + Copy(THashSHA2.GetHashString(Result[I].Id), 1, 12) + ']';
    end;
  finally
    for Id in Ids do
      CoTaskMemFree(Id);
  end;
end;

procedure TWpdSession.Open(const Id: string);
var
  Client: IPortableDeviceValues;
  Device: IDevice;
  Content: IContent;
  Props: IProperties;
  Code: HRESULT;
begin
  Client := NewValues;
  OleCheck(Client.SetStringValue(ClientName, 'MTN2'));
  OleCheck(Client.SetUnsignedIntegerValue(ClientSecurity, SECURITY_IMPERSONATION));
  Device := CreateComObject(DeviceFTM) as IDevice;
  Code := Device.Open(PChar(Id), Client);
  if Code = E_ACCESSDENIED then
  begin
    OleCheck(Client.SetUnsignedIntegerValue(ClientAccess, GENERIC_READ));
    Code := Device.Open(PChar(Id), Client);
  end;
  OleCheck(Code);
  FDevice := Device;
  OleCheck(Device.Content(Content));
  FContent := Content;
  OleCheck(Content.Properties(Props));
  FProperties := Props;
  FKeys := CreateComObject(CLSID_PortableDeviceKeyCollection) as IPortableDeviceKeyCollection;
  OleCheck(FKeys.Add(ContentType));
  OleCheck(FKeys.Add(Category));
  OleCheck(FKeys.Add(ObjectName));
  OleCheck(FKeys.Add(OriginalName));
  OleCheck(FKeys.Add(ObjectSize));
  OleCheck(FKeys.Add(DateModified));
end;

function ValueText(const Values: IPortableDeviceValues; const Key: PROPERTYKEY): string;
var
  S: PWideChar;
begin
  Result := '';
  if Succeeded(Values.GetStringValue(Key, S)) then
  try
    Result := S;
  finally
    CoTaskMemFree(S);
  end;
end;

function TWpdSession.ObjectInfo(const Id: string): TWpdItem;
var
  Values: IPortableDeviceValues;
  Kind, Group: TGUID;
  Value: PROPVARIANT;
begin
  Result := Default(TWpdItem);
  OleCheck((FProperties as IProperties).GetValues(PChar(Id), FKeys, Values));
  OleCheck(Values.GetGuidValue(ContentType, Kind));
  if IsEqualGUID(Kind, FunctionalType) then
  begin
    if Failed(Values.GetGuidValue(Category, Group)) or not IsEqualGUID(Group, StorageCategory) then
      Exit;
    Result.Folder := True;
  end
  else
    Result.Folder := IsEqualGUID(Kind, FolderType);
  Result.Id := Id;
  Result.Name := ValueText(Values, OriginalName);
  if Result.Name = '' then
    Result.Name := ValueText(Values, ObjectName);
  if not Result.Folder then
    OleCheck(Values.GetUnsignedLargeIntegerValue(ObjectSize, Result.Size));
  if Succeeded(Values.GetValue(DateModified, Value)) then
  try
    if Value.vt = VT_DATE then
      Result.Modified := Value.date;
  finally
    PropVariantClear(Value);
  end;
end;

function TWpdSession.Children(const Parent: string): TArray<TWpdItem>;
var
  Ids: IObjectIds;
  Id: PWideChar;
  Count: Cardinal;
  Item: TWpdItem;
  List: TList<TWpdItem>;
begin
  if Parent = '' then
    Exit(Devices);
  OleCheck((FContent as IContent).EnumObjects(0, PChar(Parent), nil, Ids));
  List := TList<TWpdItem>.Create;
  try
    repeat
      CheckCancel;
      OleCheck(Ids.Next(1, Id, Count));
      if Count = 0 then
        Break;
      try
        Item := ObjectInfo(Id);
        if Item.Name <> '' then
          List.Add(Item);
      finally
        CoTaskMemFree(Id);
      end;
    until False;
    Result := List.ToArray;
  finally
    List.Free;
  end;
end;

function TWpdSession.Reader(const Id: string): IStream;
var
  Resources: IResources;
begin
  OleCheck((FContent as IContent).Transfer(Resources));
  OleCheck(Resources.GetStream(PChar(Id), DefaultResource, STGM_READ, nil, Result));
end;

function TWpdSession.Writer(const Parent, Name, Existing: string; Size: Int64): IStream;
var
  Values: IPortableDeviceValues;
  Update: IContent2;
begin
  Values := NewValues;
  OleCheck(Values.SetUnsignedLargeIntegerValue(ObjectSize, Size));
  if Existing <> '' then
  begin
    // Never delete the original to emulate a driver that cannot update a file.
    OleCheck(FContent.QueryInterface(IContent2, Update));
    OleCheck(Update.UpdateObjectWithPropertiesAndData(PChar(Existing), Values, Result, nil));
    Exit;
  end;
  OleCheck(Values.SetStringValue(ParentId, PChar(Parent)));
  OleCheck(Values.SetStringValue(ObjectName, PChar(Name)));
  OleCheck(Values.SetStringValue(OriginalName, PChar(Name)));
  OleCheck(Values.SetGuidValue(ContentType, FileTypeId));
  OleCheck(Values.SetGuidValue(ObjectFormat, Unspecified));
  OleCheck((FContent as IContent).CreateObjectWithPropertiesAndData(Values, Result, nil, nil));
end;

procedure TWpdSession.MakeFolder(const Parent, Name: string);
var
  Values: IPortableDeviceValues;
begin
  Values := NewValues;
  OleCheck(Values.SetStringValue(ParentId, PChar(Parent)));
  OleCheck(Values.SetStringValue(ObjectName, PChar(Name)));
  OleCheck(Values.SetStringValue(OriginalName, PChar(Name)));
  OleCheck(Values.SetGuidValue(ContentType, FolderType));
  OleCheck(Values.SetGuidValue(ObjectFormat, PropertiesOnly));
  OleCheck((FContent as IContent).CreateObjectWithPropertiesOnly(Values, nil));
end;

procedure TWpdSession.Remove(const Id: string);
var
  Ids: IPortableDevicePropVariantCollection;
  V: PROPVARIANT;
begin
  Ids := CreateComObject(CLSID_PortableDevicePropVariantCollection) as IPortableDevicePropVariantCollection;
  V := Default(PROPVARIANT);
  V.vt := VT_LPWSTR;
  V.pwszVal := PChar(Id);
  OleCheck(Ids.Add(@V));
  if (FContent as IContent).Delete(0, Ids, nil) <> S_OK then
    raise EInOutError.Create('Cannot delete item. The folder must be empty.');
end;

procedure TWpdSession.Rename(const Id, Name: string);
var
  Values, Errors: IPortableDeviceValues;
  Code: HRESULT;
begin
  Values := NewValues;
  OleCheck(Values.SetStringValue(OriginalName, PChar(Name)));
  OleCheck((FProperties as IProperties).SetValues(PChar(Id), Values, Errors));
  OleCheck(Errors.GetErrorValue(OriginalName, Code));
  OleCheck(Code);
end;

end.
