unit uDialogJson;

{ DIALOG_PLUGIN JSON subset <-> TDialogDeclaration (in-process seam for cdecl). }

interface

uses
  System.JSON, System.SysUtils,
  uDialogTypes;

function TryParseDialogJson(const AJson: string; out ADecl: TDialogDeclaration): Boolean;
function TryParseDialogObject(AObject: TJSONObject; out ADecl: TDialogDeclaration): Boolean;
function DeclarationToJson(const ADecl: TDialogDeclaration): string;

implementation

uses
  System.StrUtils, System.Generics.Collections,
  uDialogJsonParse, uDialogJsonSerialize;

function TryParseDialogJson(const AJson: string; out ADecl: TDialogDeclaration): Boolean;
var
  Root: TJSONValue;
begin
  Root := TJSONObject.ParseJSONValue(AJson);
  try
    if Root is TJSONObject then
      Result := TryParseDialogObject(TJSONObject(Root), ADecl)
    else
      Result := TryParseDialogObject(nil, ADecl);
  finally
    Root.Free;
  end;
end;

function TryParseDialogObject(AObject: TJSONObject; out ADecl: TDialogDeclaration): Boolean;
var
  Kids: TJSONArray;
  List: TList<TDialogControl>;
  I: Integer;
  Child: TJSONValue;
begin
  Result := False;
  ADecl.Version := cDialogProtocolV1;
  ADecl.Title := '';
  ADecl.Width := 48;
  ADecl.Height := 8;
  ADecl.IsWarning := False;
  ADecl.NoAutoLayout := False;
  SetLength(ADecl.Controls, 0);
  if not Assigned(AObject) then
    Exit;
  ADecl.Version := JsonStr(AObject, 'version', cDialogProtocolV1);
  if Trim(ADecl.Version) = '' then
    ADecl.Version := cDialogProtocolV1;
  ADecl.Title := JsonStr(AObject, 'title', 'Dialog');
  ADecl.Width := JsonInt(AObject, 'width', 48);
  ADecl.Height := JsonInt(AObject, 'height', 8);
  ADecl.IsWarning := SameText(JsonStr(AObject, 'style', ''), 'warning') or
    SameText(JsonStr(AObject, 'style', ''), 'error');
  if Assigned(AObject.Values['autoLayout']) then
    ADecl.NoAutoLayout := AObject.Values['autoLayout'] is TJSONFalse;
  if ADecl.Width < 28 then
    ADecl.Width := 28;
  if ADecl.Height < 6 then
    ADecl.Height := 6;

  List := TList<TDialogControl>.Create;
  try
    Kids := AObject.Values['children'] as TJSONArray;
    if Assigned(Kids) then
      for I := 0 to Kids.Count - 1 do
      begin
        Child := Kids.Items[I];
        if Child is TJSONObject then
          ParseControlObject(TJSONObject(Child), List);
      end
    else
      // Flat controls array fallback: { "controls": [ ... ] }
      begin
        Kids := AObject.Values['controls'] as TJSONArray;
        if Assigned(Kids) then
          for I := 0 to Kids.Count - 1 do
          begin
            Child := Kids.Items[I];
            if Child is TJSONObject then
              ParseControlObject(TJSONObject(Child), List);
          end;
      end;

    if List.Count = 0 then
      Exit;
    ADecl.Controls := List.ToArray;
    Result := True;
  finally
    List.Free;
  end;
end;


function DeclarationToJson(const ADecl: TDialogDeclaration): string;
begin
  Result := uDialogJsonSerialize.DeclarationToJson(ADecl);
end;

end.