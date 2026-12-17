unit uSync;

{ Sincronizacion de shortcuts entre Windows y Android por HTTP (Indy).

  Cada ClipShort abre un servidor HTTP pequeño en el puerto 8765:
    GET  /ping  -> "ClipShort - <dispositivo>"  (para probar desde un navegador)
    POST /sync  -> recibe los shortcuts del otro dispositivo (JSON), los
                   combina con los propios y responde con la lista combinada.

  Quien pulsa "Sincronizar ahora" hace un solo POST a la IP del otro y
  combina la respuesta. No hace falta conexion de vuelta ni busqueda
  automatica. El codigo de emparejamiento viaja en la cabecera
  X-ClipShort-Code y el servidor rechaza (403) si no coincide. }

interface

uses
  System.SysUtils, System.Classes,
  IdContext, IdCustomHTTPServer, IdHTTPServer, IdHTTP, IdGlobal,
  uDatabase;

const
  SYNC_PORT  = 8765;
  HDR_CODE   = 'X-ClipShort-Code';
  HDR_DEVICE = 'X-ClipShort-Device';

type
  TSyncService = class
  private
    FDB: TClipDB;
    FServer: TIdHTTPServer;
    FServerStatus: string;
    FPassword: string;
    FTarget: string;
    FDeviceName: string;
    FBusy: Boolean;
    FOnLog: TProc<string>;
    FOnDataChanged: TProc<Integer>;
    procedure ServerCommandGet(AContext: TIdContext; ARequestInfo: TIdHTTPRequestInfo;
      AResponseInfo: TIdHTTPResponseInfo);
    procedure FinishSync(const AResponse, AError: string; AStatus: Integer);
    procedure Log(const AText: string);
  public
    constructor Create(ADB: TClipDB; const APassword, ATarget: string);
    destructor Destroy; override;
    procedure SetPassword(const AValue: string);
    procedure SyncNow;
    { IP del otro dispositivo (obligatoria). Puede incluir puerto: 1.2.3.4:8765 }
    property Target: string read FTarget write FTarget;
    { Resultado de abrir el servidor, para mostrarlo en Estado }
    property ServerStatus: string read FServerStatus;
    property OnLog: TProc<string> read FOnLog write FOnLog;
    { Se llama con el numero de shortcuts que cambiaron }
    property OnDataChanged: TProc<Integer> read FOnDataChanged write FOnDataChanged;
  end;

implementation

uses
  uPlatform;

constructor TSyncService.Create(ADB: TClipDB; const APassword, ATarget: string);
begin
  inherited Create;
  FDB := ADB;
  FTarget := Trim(ATarget);
  FDeviceName := DeviceName;  // se guarda aqui: el servidor corre en otro hilo
  SetPassword(APassword);

  FServer := TIdHTTPServer.Create(nil);
  FServer.DefaultPort := SYNC_PORT;
  FServer.OnCommandGet := ServerCommandGet;
  try
    FServer.Active := True;
    FServerStatus := 'Listo para recibir en el puerto ' + IntToStr(SYNC_PORT) + '.';
  except
    on E: Exception do
      FServerStatus := 'No se pudo abrir el puerto ' + IntToStr(SYNC_PORT) + ': ' + E.Message;
  end;
end;

destructor TSyncService.Destroy;
begin
  try
    FServer.Active := False;
  except
    // al cerrar la app no importa
  end;
  FServer.Free;
  inherited;
end;

procedure TSyncService.Log(const AText: string);
begin
  if Assigned(FOnLog) then
    FOnLog(FormatDateTime('hh:nn:ss', Now) + '  ' + AText);
end;

procedure TSyncService.SetPassword(const AValue: string);
begin
  FPassword := Trim(AValue);
end;

{ ---------- Servidor (se ejecuta en hilos de Indy) ---------- }

procedure TSyncService.ServerCommandGet(AContext: TIdContext;
  ARequestInfo: TIdHTTPRequestInfo; AResponseInfo: TIdHTTPResponseInfo);
var
  Doc, Body, Remote, Peer, RespJson, ErrMsg, Pwd: string;
begin
  AResponseInfo.CharSet := 'utf-8';
  Doc := ARequestInfo.Document;

  if (Doc = '/') or SameText(Doc, '/ping') then
  begin
    AResponseInfo.ContentType := 'text/plain';
    AResponseInfo.ContentText := 'ClipShort - ' + FDeviceName;
    Exit;
  end;

  if (not SameText(Doc, '/sync')) or (ARequestInfo.CommandType <> hcPOST) then
  begin
    AResponseInfo.ResponseNo := 404;
    AResponseInfo.ContentText := 'No encontrado';
    Exit;
  end;

  Remote := ARequestInfo.RawHeaders.Values[HDR_DEVICE];
  Peer := AContext.Binding.PeerIP;
  if Remote = '' then
    Remote := 'otro dispositivo';

  Pwd := FPassword;
  if (Length(Pwd) < 4) or (ARequestInfo.RawHeaders.Values[HDR_CODE] <> Pwd) then
  begin
    AResponseInfo.ResponseNo := 403;
    AResponseInfo.ContentText := 'Codigo incorrecto';
    TThread.Queue(nil,
      procedure
      begin
        Log(Remote + ' (' + Peer + ') intentó sincronizar con otro código.');
      end);
    Exit;
  end;

  Body := '';
  if Assigned(ARequestInfo.PostStream) then
  begin
    ARequestInfo.PostStream.Position := 0;
    Body := ReadStringFromStream(ARequestInfo.PostStream, -1, IndyTextEncoding_UTF8);
  end;

  // La base de datos y la interfaz se usan solo desde el hilo principal
  ErrMsg := '';
  RespJson := '';
  TThread.Synchronize(nil,
    procedure
    var
      Changed: Integer;
    begin
      try
        Changed := FDB.MergeJSON(Body);
        RespJson := FDB.ShortcutsToJSON;
        if Assigned(FOnDataChanged) then
          FOnDataChanged(Changed);
        Log('Sincronizado con ' + Remote + ' (' + Peer + '): ' + Changed.ToString + ' cambio(s).');
      except
        on E: Exception do
        begin
          ErrMsg := E.Message;
          Log('Datos recibidos no válidos de ' + Remote + ': ' + E.Message);
        end;
      end;
    end);

  if ErrMsg <> '' then
  begin
    AResponseInfo.ResponseNo := 400;
    AResponseInfo.ContentText := ErrMsg;
    Exit;
  end;

  AResponseInfo.ContentType := 'application/json';
  AResponseInfo.ContentText := RespJson;
end;

{ ---------- Cliente ---------- }

procedure TSyncService.SyncNow;
var
  Url, Json, Code, Dev: string;
begin
  if FBusy then
    Exit;
  if Length(FPassword) < 4 then
  begin
    Log('Escribe un código de al menos 4 caracteres (el mismo en ambos dispositivos).');
    Exit;
  end;
  if FTarget = '' then
  begin
    Log('Escribe la IP del otro dispositivo (aparece en su pestaña Sincronizar).');
    Exit;
  end;

  if FTarget.Contains(':') then
    Url := 'http://' + FTarget + '/sync'
  else
    Url := 'http://' + FTarget + ':' + IntToStr(SYNC_PORT) + '/sync';
  Json := FDB.ShortcutsToJSON;
  Code := FPassword;
  Dev := FDeviceName;
  FBusy := True;
  Log('Conectando con ' + FTarget + '...');

  // La peticion va en otro hilo para no congelar la ventana
  TThread.CreateAnonymousThread(
    procedure
    var
      Http: TIdHTTP;
      Src: TStringStream;
      Resp, Err: string;
      Status: Integer;
    begin
      Resp := '';
      Err := '';
      Status := 0;
      Http := TIdHTTP.Create(nil);
      Src := TStringStream.Create(Json, TEncoding.UTF8);
      try
        try
          Http.ConnectTimeout := 5000;
          Http.ReadTimeout := 15000;
          Http.Request.ContentType := 'application/json';
          Http.Request.CharSet := 'utf-8';
          Http.Request.CustomHeaders.Values[HDR_CODE] := Code;
          Http.Request.CustomHeaders.Values[HDR_DEVICE] := Dev;
          Resp := Http.Post(Url, Src);
        except
          on E: EIdHTTPProtocolException do
          begin
            Status := E.ErrorCode;
            Err := E.ErrorMessage;
            if Err = '' then
              Err := E.Message;
          end;
          on E: Exception do
            Err := E.Message;
        end;
      finally
        Src.Free;
        Http.Free;
      end;
      TThread.Queue(nil,
        procedure
        begin
          FinishSync(Resp, Err, Status);
        end);
    end).Start;
end;

procedure TSyncService.FinishSync(const AResponse, AError: string; AStatus: Integer);
var
  Changed: Integer;
begin
  FBusy := False;
  if AError <> '' then
  begin
    if AStatus = 403 then
      Log('El otro dispositivo rechazó el código. Escribe el mismo en ambos.')
    else if AStatus <> 0 then
      Log('El otro dispositivo respondió con error ' + AStatus.ToString + ': ' + AError)
    else
      Log('No se pudo conectar con ' + FTarget + ' (' + AError + '). Revisa la IP y que ' +
          'ClipShort esté abierto allá. Puedes probar abriendo http://' + FTarget + ':' +
          IntToStr(SYNC_PORT) + '/ping en un navegador.');
    Exit;
  end;

  try
    Changed := FDB.MergeJSON(AResponse);
  except
    on E: Exception do
    begin
      Log('La respuesta no es válida: ' + E.Message);
      Exit;
    end;
  end;
  if Assigned(FOnDataChanged) then
    FOnDataChanged(Changed);
  Log('Sincronización completa (' + Changed.ToString + ' cambio(s) aquí).');
end;

end.
