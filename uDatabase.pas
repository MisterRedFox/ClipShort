unit uDatabase;

{ Acceso a la base de datos SQLite (FireDAC).
  Tablas:
    shortcuts  - abreviaturas y su texto. Los borrados son "suaves"
                 (eliminado = 1) para que la sincronizacion sepa que algo
                 se borro en otro dispositivo.
    historial  - lo que se ha copiado al portapapeles.
    ajustes    - pares clave/valor con las preferencias. }

interface

uses
  System.SysUtils, System.Classes, System.IOUtils, System.JSON,
  System.DateUtils, System.Variants, System.Math,
  Data.DB,
  FireDAC.Stan.Intf, FireDAC.Stan.Option, FireDAC.Stan.Error,
  FireDAC.UI.Intf, FireDAC.Phys.Intf, FireDAC.Stan.Def, FireDAC.Stan.Pool,
  FireDAC.Stan.Async, FireDAC.Phys, FireDAC.Phys.SQLite,
  FireDAC.Phys.SQLiteDef, FireDAC.Stan.ExprFuncs,
  FireDAC.Phys.SQLiteWrapper.Stat, FireDAC.FMXUI.Wait,
  FireDAC.Stan.Param, FireDAC.DatS, FireDAC.DApt.Intf, FireDAC.DApt,
  FireDAC.Comp.Client, FireDAC.Comp.DataSet;

type
  TShortcut = record
    Uuid: string;
    Abreviatura: string;
    Texto: string;
    Categoria: string;
    Usos: Integer;
    Modificado: string;   // ISO 8601 en UTC, comparable como texto
    Eliminado: Boolean;
  end;

  THistItem = record
    Id: Int64;
    Contenido: string;
    Fecha: string;        // ISO 8601 en UTC
    Fijado: Boolean;
  end;

  TClipDB = class
  private
    FConn: TFDConnection;
    FFileName: string;
    function NewQuery(const ASQL: string): TFDQuery;
    procedure CreateSchema;
    function ReadShortcut(Q: TFDQuery): TShortcut;
  public
    constructor Create(const AFileName: string);
    destructor Destroy; override;

    class function DefaultPath: string; static;
    class function NowUtc: string; static;
    class function NewUuid: string; static;

    { Ajustes }
    function GetSetting(const AKey, ADefault: string): string;
    procedure SetSetting(const AKey, AValue: string);

    { Shortcuts }
    function ListShortcuts(const AFilter: string): TArray<TShortcut>;
    function ActiveShortcuts: TArray<TShortcut>;
    function GetShortcut(const AUuid: string; out S: TShortcut): Boolean;
    function AbbrevInUse(const AAbbr, AExceptUuid: string): Boolean;
    procedure SaveShortcut(var S: TShortcut);
    procedure DeleteShortcut(const AUuid: string);
    procedure IncUsage(const AUuid: string);
    function ShortcutsToJSON: string;
    function MergeJSON(const AJson: string): Integer;

    { Historial }
    procedure AddHistory(const AText: string; ALimit: Integer);
    function ListHistory(const AFilter: string): TArray<THistItem>;
    procedure TogglePin(AId: Int64);
    procedure DeleteHistory(AId: Int64);
    procedure ClearHistory;

    property FileName: string read FFileName;
  end;

implementation

{ TClipDB }

constructor TClipDB.Create(const AFileName: string);
begin
  inherited Create;
  FFileName := AFileName;
  ForceDirectories(ExtractFilePath(AFileName));

  FConn := TFDConnection.Create(nil);
  FConn.LoginPrompt := False;
  FConn.DriverName := 'SQLite';
  FConn.Params.Values['Database'] := AFileName;
  FConn.Params.Values['OpenMode'] := 'CreateUTF8';
  FConn.Params.Values['StringFormat'] := 'Unicode';
  FConn.Params.Values['LockingMode'] := 'Normal';
  FConn.Params.Values['Synchronous'] := 'Normal';
  FConn.Connected := True;

  CreateSchema;
end;

destructor TClipDB.Destroy;
begin
  FConn.Free;
  inherited;
end;

class function TClipDB.DefaultPath: string;
begin
{$IFDEF MSWINDOWS}
  // C:\Users\<usuario>\AppData\Roaming\ClipShort\clipshort.db
  Result := TPath.Combine(TPath.Combine(TPath.GetHomePath, 'ClipShort'), 'clipshort.db');
{$ELSE}
  // Carpeta privada de la app en Android
  Result := TPath.Combine(TPath.GetDocumentsPath, 'clipshort.db');
{$ENDIF}
end;

class function TClipDB.NowUtc: string;
begin
  Result := DateToISO8601(TTimeZone.Local.ToUniversalTime(Now), True);
end;

class function TClipDB.NewUuid: string;
begin
  // {xxxxxxxx-...} -> xxxxxxxx-...
  Result := TGUID.NewGuid.ToString;
  Result := Copy(Result, 2, Length(Result) - 2).ToLower;
end;

function TClipDB.NewQuery(const ASQL: string): TFDQuery;
begin
  Result := TFDQuery.Create(nil);
  Result.Connection := FConn;
  Result.SQL.Text := ASQL;
end;

procedure TClipDB.CreateSchema;
begin
  FConn.ExecSQL(
    'CREATE TABLE IF NOT EXISTS shortcuts (' +
    '  uuid        TEXT PRIMARY KEY,' +
    '  abreviatura TEXT NOT NULL,' +
    '  texto       TEXT NOT NULL,' +
    '  categoria   TEXT NOT NULL DEFAULT '''',' +
    '  usos        INTEGER NOT NULL DEFAULT 0,' +
    '  modificado  TEXT NOT NULL,' +
    '  eliminado   INTEGER NOT NULL DEFAULT 0)');
  FConn.ExecSQL('CREATE INDEX IF NOT EXISTS ix_shortcuts_abrev ON shortcuts(abreviatura)');

  FConn.ExecSQL(
    'CREATE TABLE IF NOT EXISTS historial (' +
    '  id        INTEGER PRIMARY KEY AUTOINCREMENT,' +
    '  contenido TEXT NOT NULL,' +
    '  fecha     TEXT NOT NULL,' +
    '  fijado    INTEGER NOT NULL DEFAULT 0)');

  FConn.ExecSQL(
    'CREATE TABLE IF NOT EXISTS ajustes (' +
    '  clave TEXT PRIMARY KEY,' +
    '  valor TEXT)');

  // Shortcuts de ejemplo la primera vez que se abre la app
  if FConn.ExecSQLScalar('SELECT COUNT(*) FROM shortcuts') = 0 then
  begin
    FConn.ExecSQL('INSERT INTO shortcuts(uuid, abreviatura, texto, categoria, usos, modificado, eliminado) ' +
      'VALUES (:u, :a, :t, :c, 0, :m, 0)',
      [NewUuid, ';saludo', 'Hola, buen día. Espero que se encuentre muy bien.', 'Ejemplos', NowUtc]);
    FConn.ExecSQL('INSERT INTO shortcuts(uuid, abreviatura, texto, categoria, usos, modificado, eliminado) ' +
      'VALUES (:u, :a, :t, :c, 0, :m, 0)',
      [NewUuid, ';gracias', 'Muchas gracias por su atención. Quedo al pendiente.', 'Ejemplos', NowUtc]);
  end;
end;

{ ---------- Ajustes ---------- }

function TClipDB.GetSetting(const AKey, ADefault: string): string;
var
  V: Variant;
begin
  V := FConn.ExecSQLScalar('SELECT valor FROM ajustes WHERE clave = :k', [AKey]);
  if VarIsNull(V) or VarIsEmpty(V) then
    Result := ADefault
  else
    Result := VarToStr(V);
end;

procedure TClipDB.SetSetting(const AKey, AValue: string);
begin
  FConn.ExecSQL('INSERT OR REPLACE INTO ajustes(clave, valor) VALUES (:k, :v)', [AKey, AValue]);
end;

{ ---------- Shortcuts ---------- }

function TClipDB.ReadShortcut(Q: TFDQuery): TShortcut;
begin
  Result.Uuid        := Q.FieldByName('uuid').AsString;
  Result.Abreviatura := Q.FieldByName('abreviatura').AsString;
  Result.Texto       := Q.FieldByName('texto').AsString;
  Result.Categoria   := Q.FieldByName('categoria').AsString;
  Result.Usos        := Q.FieldByName('usos').AsInteger;
  Result.Modificado  := Q.FieldByName('modificado').AsString;
  Result.Eliminado   := Q.FieldByName('eliminado').AsInteger <> 0;
end;

function TClipDB.ListShortcuts(const AFilter: string): TArray<TShortcut>;
var
  Q: TFDQuery;
  F: string;
begin
  Result := nil;
  F := Trim(AFilter);
  if F = '' then
    Q := NewQuery('SELECT * FROM shortcuts WHERE eliminado = 0 ' +
                  'ORDER BY usos DESC, abreviatura COLLATE NOCASE')
  else
  begin
    // Orden: coincidencia exacta de abreviatura, luego las que empiezan
    // igual, luego las que contienen el texto; dentro de cada grupo las
    // mas usadas primero.
    Q := NewQuery('SELECT * FROM shortcuts WHERE eliminado = 0 AND ' +
                  '(abreviatura LIKE :p OR texto LIKE :p OR categoria LIKE :p) ' +
                  'ORDER BY CASE WHEN lower(abreviatura) = lower(:f) THEN 0 ' +
                  '              WHEN abreviatura LIKE :pre THEN 1 ELSE 2 END, ' +
                  'usos DESC, abreviatura COLLATE NOCASE');
    Q.ParamByName('p').AsString := '%' + F + '%';
    Q.ParamByName('f').AsString := F;
    Q.ParamByName('pre').AsString := F + '%';
  end;
  try
    Q.Open;
    while not Q.Eof do
    begin
      Result := Result + [ReadShortcut(Q)];
      Q.Next;
    end;
  finally
    Q.Free;
  end;
end;

function TClipDB.ActiveShortcuts: TArray<TShortcut>;
var
  Q: TFDQuery;
begin
  // Ordenados del mas antiguo al mas reciente: si hay abreviaturas
  // repetidas (por ejemplo tras sincronizar), gana la mas reciente.
  Result := nil;
  Q := NewQuery('SELECT * FROM shortcuts WHERE eliminado = 0 ORDER BY modificado');
  try
    Q.Open;
    while not Q.Eof do
    begin
      Result := Result + [ReadShortcut(Q)];
      Q.Next;
    end;
  finally
    Q.Free;
  end;
end;

function TClipDB.GetShortcut(const AUuid: string; out S: TShortcut): Boolean;
var
  Q: TFDQuery;
begin
  Q := NewQuery('SELECT * FROM shortcuts WHERE uuid = :u');
  try
    Q.ParamByName('u').AsString := AUuid;
    Q.Open;
    Result := not Q.Eof;
    if Result then
      S := ReadShortcut(Q);
  finally
    Q.Free;
  end;
end;

function TClipDB.AbbrevInUse(const AAbbr, AExceptUuid: string): Boolean;
begin
  Result := FConn.ExecSQLScalar(
    'SELECT COUNT(*) FROM shortcuts WHERE eliminado = 0 AND ' +
    'lower(abreviatura) = lower(:a) AND uuid <> :u', [AAbbr, AExceptUuid]) > 0;
end;

procedure TClipDB.SaveShortcut(var S: TShortcut);
begin
  S.Modificado := NowUtc;
  S.Eliminado := False;
  if S.Uuid = '' then
  begin
    S.Uuid := NewUuid;
    FConn.ExecSQL('INSERT INTO shortcuts(uuid, abreviatura, texto, categoria, usos, modificado, eliminado) ' +
      'VALUES (:u, :a, :t, :c, 0, :m, 0)',
      [S.Uuid, S.Abreviatura, S.Texto, S.Categoria, S.Modificado]);
  end
  else
    FConn.ExecSQL('UPDATE shortcuts SET abreviatura = :a, texto = :t, categoria = :c, ' +
      'modificado = :m, eliminado = 0 WHERE uuid = :u',
      [S.Abreviatura, S.Texto, S.Categoria, S.Modificado, S.Uuid]);
end;

procedure TClipDB.DeleteShortcut(const AUuid: string);
begin
  FConn.ExecSQL('UPDATE shortcuts SET eliminado = 1, modificado = :m WHERE uuid = :u',
    [NowUtc, AUuid]);
end;

procedure TClipDB.IncUsage(const AUuid: string);
begin
  // No cambia "modificado": contar usos no debe ganarle a una edicion
  // hecha en otro dispositivo al sincronizar.
  FConn.ExecSQL('UPDATE shortcuts SET usos = usos + 1 WHERE uuid = :u', [AUuid]);
end;

function TClipDB.ShortcutsToJSON: string;
var
  Arr: TJSONArray;
  O: TJSONObject;
  Q: TFDQuery;
  S: TShortcut;
begin
  Arr := TJSONArray.Create;
  Q := NewQuery('SELECT * FROM shortcuts ORDER BY modificado');
  try
    Q.Open;
    while not Q.Eof do
    begin
      S := ReadShortcut(Q);
      O := TJSONObject.Create;
      O.AddPair('uuid', S.Uuid);
      O.AddPair('abreviatura', S.Abreviatura);
      O.AddPair('texto', S.Texto);
      O.AddPair('categoria', S.Categoria);
      O.AddPair('usos', TJSONNumber.Create(S.Usos));
      O.AddPair('modificado', S.Modificado);
      O.AddPair('eliminado', TJSONBool.Create(S.Eliminado));
      Arr.AddElement(O);
      Q.Next;
    end;
    Result := Arr.ToJSON;
  finally
    Q.Free;
    Arr.Free;
  end;
end;

function TClipDB.MergeJSON(const AJson: string): Integer;
var
  Root: TJSONValue;
  Item: TJSONValue;
  O: TJSONObject;
  R, L: TShortcut;
begin
  Result := 0;
  Root := TJSONObject.ParseJSONValue(AJson);
  if not (Root is TJSONArray) then
  begin
    Root.Free;
    raise Exception.Create('El contenido no tiene el formato de ClipShort.');
  end;

  FConn.StartTransaction;
  try
    for Item in TJSONArray(Root) do
    begin
      if not (Item is TJSONObject) then
        Continue;
      O := TJSONObject(Item);
      R.Uuid        := O.GetValue<string>('uuid', '');
      R.Abreviatura := O.GetValue<string>('abreviatura', '');
      R.Texto       := O.GetValue<string>('texto', '');
      R.Categoria   := O.GetValue<string>('categoria', '');
      R.Usos        := O.GetValue<Integer>('usos', 0);
      R.Modificado  := O.GetValue<string>('modificado', '');
      R.Eliminado   := O.GetValue<Boolean>('eliminado', False);
      if (R.Uuid = '') or (R.Abreviatura = '') or (R.Modificado = '') then
        Continue;

      if GetShortcut(R.Uuid, L) then
      begin
        // Gana la version modificada mas recientemente
        if R.Modificado > L.Modificado then
        begin
          FConn.ExecSQL('UPDATE shortcuts SET abreviatura = :a, texto = :t, categoria = :c, ' +
            'usos = :n, modificado = :m, eliminado = :e WHERE uuid = :u',
            [R.Abreviatura, R.Texto, R.Categoria, Max(R.Usos, L.Usos),
             R.Modificado, Ord(R.Eliminado), R.Uuid]);
          Inc(Result);
        end;
      end
      else
      begin
        FConn.ExecSQL('INSERT INTO shortcuts(uuid, abreviatura, texto, categoria, usos, modificado, eliminado) ' +
          'VALUES (:u, :a, :t, :c, :n, :m, :e)',
          [R.Uuid, R.Abreviatura, R.Texto, R.Categoria, R.Usos, R.Modificado, Ord(R.Eliminado)]);
        Inc(Result);
      end;
    end;
    FConn.Commit;
  except
    FConn.Rollback;
    Root.Free;
    raise;
  end;
  Root.Free;
end;

{ ---------- Historial ---------- }

procedure TClipDB.AddHistory(const AText: string; ALimit: Integer);
begin
  if Trim(AText) = '' then
    Exit;

  // Si ya esta fijado, solo se actualiza su fecha
  if FConn.ExecSQL('UPDATE historial SET fecha = :f WHERE contenido = :c AND fijado = 1',
       [NowUtc, AText]) > 0 then
    Exit;

  // Si ya estaba en el historial, se mueve al principio
  FConn.ExecSQL('DELETE FROM historial WHERE contenido = :c AND fijado = 0', [AText]);
  FConn.ExecSQL('INSERT INTO historial(contenido, fecha, fijado) VALUES (:c, :f, 0)',
    [AText, NowUtc]);

  // Respetar el limite (los fijados no cuentan)
  FConn.ExecSQL('DELETE FROM historial WHERE fijado = 0 AND id NOT IN ' +
    '(SELECT id FROM historial WHERE fijado = 0 ORDER BY id DESC LIMIT :n)', [ALimit]);
end;

function TClipDB.ListHistory(const AFilter: string): TArray<THistItem>;
var
  Q: TFDQuery;
  It: THistItem;
begin
  Result := nil;
  if Trim(AFilter) = '' then
    Q := NewQuery('SELECT * FROM historial ORDER BY fijado DESC, fecha DESC')
  else
  begin
    Q := NewQuery('SELECT * FROM historial WHERE contenido LIKE :p ORDER BY fijado DESC, fecha DESC');
    Q.ParamByName('p').AsString := '%' + Trim(AFilter) + '%';
  end;
  try
    Q.Open;
    while not Q.Eof do
    begin
      It.Id        := Q.FieldByName('id').AsLargeInt;
      It.Contenido := Q.FieldByName('contenido').AsString;
      It.Fecha     := Q.FieldByName('fecha').AsString;
      It.Fijado    := Q.FieldByName('fijado').AsInteger <> 0;
      Result := Result + [It];
      Q.Next;
    end;
  finally
    Q.Free;
  end;
end;

procedure TClipDB.TogglePin(AId: Int64);
begin
  FConn.ExecSQL('UPDATE historial SET fijado = 1 - fijado WHERE id = :i', [AId]);
end;

procedure TClipDB.DeleteHistory(AId: Int64);
begin
  FConn.ExecSQL('DELETE FROM historial WHERE id = :i', [AId]);
end;

procedure TClipDB.ClearHistory;
begin
  FConn.ExecSQL('DELETE FROM historial WHERE fijado = 0');
end;

end.
