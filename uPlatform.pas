unit uPlatform;

{ Todo lo que depende del sistema operativo vive aqui, para que el resto
  del codigo sea igual en Windows y Android.

  Windows (TWinIntegration):
    - Aviso de cambios del portapapeles (AddClipboardFormatListener).
    - Expansion de abreviaturas en cualquier programa con un hook de
      teclado de bajo nivel (WH_KEYBOARD_LL) y SendInput.
    - Icono en la bandeja del sistema con menu.
    - Deteccion del cambio de tema claro/oscuro de Windows.
  Android:
    - Compartir texto (exportar) con el menu "Compartir" del sistema.
    - Nombre del dispositivo. }

interface

uses
  System.SysUtils, System.Classes, System.Generics.Collections,
  FMX.Forms, uDatabase
  {$IFDEF MSWINDOWS}, Winapi.Windows, Winapi.Messages{$ENDIF};

function IsAnotherInstanceRunning: Boolean;
procedure NotifyRunningInstance;
function DeviceName: string;
{ Direcciones IPv4 de este dispositivo, separadas por coma }
function LocalIPs: string;
function SystemIsDark: Boolean;
procedure ApplyNativeTitleBar(AForm: TCommonCustomForm; ADark: Boolean);
procedure BringFormToFront(AForm: TCommonCustomForm);
procedure ShareText(const ATitle, AText: string);

{ Autocompletado en otras apps (servicio de accesibilidad de Android).
  En otras plataformas no hacen nada. }
procedure WriteExpansionFile(const AItems: TArray<TShortcut>);
function TakeUsageLog: TArray<string>;
function AccessibilityEnabled: Boolean;
procedure OpenAccessibilitySettings;

{$IFDEF MSWINDOWS}
type
  TTrigger = (tgSpace, tgTab, tgBoth);

  TWinIntegration = class
  private
    FWnd: HWND;
    FHook: HHOOK;
    FBuffer: string;
    FLastForeground: HWND;
    FExpansions: TDictionary<string, TShortcut>;  // clave: abreviatura en minusculas
    FExpansionOn: Boolean;
    FPaused: Boolean;
    FTrigger: TTrigger;
    FTrayAdded: Boolean;
    FPendingBackspaces: Integer;
    FPendingText: string;
    FPendingUuid: string;
    FPendingAddSpace: Boolean;
    FSavedClip: string;
    FHasSavedClip: Boolean;
    FRestorePending: Boolean;
    FSuppressClipUntil: UInt64;
    FOnClipboardChanged: TProc;
    FOnTrayOpen: TProc;
    FOnTrayExit: TProc;
    FOnExpanded: TProc<string>;
    FOnSystemThemeChanged: TProc;
    procedure WndProc(var Msg: TMessage);
    procedure ShowTrayMenu;
    procedure DoExpansion;
    procedure TypeTextFallback(const AText: string);
    procedure RestoreClipboard;
    function KeyToText(AVK, AScan: DWORD): string;
    function TryExpand(AAddSpace: Boolean): Boolean;
    procedure InstallHook;
    procedure RemoveHook;
  public
    constructor Create;
    destructor Destroy; override;
    { Llamado desde el hook. Devuelve True si la tecla debe bloquearse. }
    function HandleKey(AVK, AScan: DWORD): Boolean;
    procedure SetShortcuts(const AItems: TArray<TShortcut>);
    procedure SetExpansionEnabled(AValue: Boolean);
    procedure AddTrayIcon;
    procedure RemoveTrayIcon;
    property Trigger: TTrigger read FTrigger write FTrigger;
    property Paused: Boolean read FPaused write FPaused;
    property OnClipboardChanged: TProc read FOnClipboardChanged write FOnClipboardChanged;
    property OnTrayOpen: TProc read FOnTrayOpen write FOnTrayOpen;
    property OnTrayExit: TProc read FOnTrayExit write FOnTrayExit;
    property OnExpanded: TProc<string> read FOnExpanded write FOnExpanded;
    property OnSystemThemeChanged: TProc read FOnSystemThemeChanged write FOnSystemThemeChanged;
  end;

procedure SetRunAtStartup(AEnable: Boolean);
function GetRunAtStartup: Boolean;
{$ENDIF}

implementation

uses
  System.Character, System.UITypes, System.IOUtils, System.JSON,
  FMX.Platform, IdStack, IdGlobal
  {$IFDEF MSWINDOWS}, Winapi.ShellAPI, System.Win.Registry, FMX.Platform.Win{$ENDIF}
  {$IFDEF ANDROID}, Androidapi.JNI.GraphicsContentViewText, Androidapi.Helpers,
  Androidapi.JNI.JavaTypes, Androidapi.JNI.Os, Androidapi.JNIBridge{$ENDIF};

{$IFDEF ANDROID}
type
  { Importaciones minimas de java.net para leer las IP del telefono
    (incluye la red del hotspot cuando el telefono comparte Internet). }
  JNetIfClass = interface(JObjectClass)
    ['{57A02227-11C4-43FA-BDB6-AEC0142063AC}']
    {class} function getNetworkInterfaces: JEnumeration; cdecl;
  end;

  [JavaSignature('java/net/NetworkInterface')]
  JNetIf = interface(JObject)
    ['{6820D9FB-6370-4CF4-9430-670C56DA924B}']
    function getInetAddresses: JEnumeration; cdecl;
    function isUp: Boolean; cdecl;
    function isLoopback: Boolean; cdecl;
  end;
  TJNetIf = class(TJavaGenericImport<JNetIfClass, JNetIf>) end;

  JInetAddrClass = interface(JObjectClass)
    ['{FDE4970E-3A46-43D1-B42E-BB92D46B232E}']
  end;

  [JavaSignature('java/net/InetAddress')]
  JInetAddr = interface(JObject)
    ['{BB8BB22B-0B58-49A0-AECD-0C85DE5FE670}']
    function getHostAddress: JString; cdecl;
  end;
  TJInetAddr = class(TJavaGenericImport<JInetAddrClass, JInetAddr>) end;

  JSecureSettingsClass = interface(JObjectClass)
    ['{7BAA1D73-3208-45DE-A7DE-F91E6241C6EC}']
    {class} function getString(resolver: JContentResolver; name: JString): JString; cdecl;
  end;

  [JavaSignature('android/provider/Settings$Secure')]
  JSecureSettings = interface(JObject)
    ['{68D9A31A-D17D-4068-8330-2674222304A1}']
  end;
  TJSecureSettings = class(TJavaGenericImport<JSecureSettingsClass, JSecureSettings>) end;

function AndroidIPs: string;
var
  Ifs, Addrs: JEnumeration;
  NI: JNetIf;
  A: JInetAddr;
  S: string;
begin
  Result := '';
  Ifs := TJNetIf.JavaClass.getNetworkInterfaces;
  if Ifs = nil then
    Exit;
  while Ifs.hasMoreElements do
  begin
    NI := TJNetIf.Wrap((Ifs.nextElement as ILocalObject).GetObjectID);
    try
      if (not NI.isUp) or NI.isLoopback then
        Continue;
    except
      Continue;
    end;
    Addrs := NI.getInetAddresses;
    while (Addrs <> nil) and Addrs.hasMoreElements do
    begin
      A := TJInetAddr.Wrap((Addrs.nextElement as ILocalObject).GetObjectID);
      S := JStringToString(A.getHostAddress);
      // Solo IPv4 (las IPv6 llevan ':')
      if (S <> '') and (Pos(':', S) = 0) and not S.StartsWith('127.') and
         not S.StartsWith('169.254.') then
      begin
        if Result <> '' then
          Result := Result + ', ';
        Result := Result + S;
      end;
    end;
  end;
end;
{$ENDIF}

{$IFDEF MSWINDOWS}
const
  CS_WH_KEYBOARD_LL      = 13;
  CS_LLKHF_INJECTED      = $10;
  CS_WM_CLIPBOARDUPDATE  = $031D;
  WM_CS_EXPAND           = WM_APP + 101;
  WM_CS_TRAY             = WM_APP + 102;
  TRAY_ID                = 1;
  TIMER_RESTORE          = 1;
  RESTORE_DELAY_MS       = 700;
  MENU_OPEN              = 1;
  MENU_PAUSE             = 2;
  MENU_EXIT              = 3;
  RUN_KEY                = 'Software\Microsoft\Windows\CurrentVersion\Run';
  RUN_VALUE              = 'ClipShort';
  DWMWA_USE_IMMERSIVE_DARK_MODE = 20;

type
  TKbdLLHookStruct = record
    vkCode: DWORD;
    scanCode: DWORD;
    flags: DWORD;
    time: DWORD;
    dwExtraInfo: ULONG_PTR;
  end;
  PKbdLLHookStruct = ^TKbdLLHookStruct;

function CS_AddClipboardFormatListener(hwnd: HWND): BOOL; stdcall;
  external user32 name 'AddClipboardFormatListener';
function CS_RemoveClipboardFormatListener(hwnd: HWND): BOOL; stdcall;
  external user32 name 'RemoveClipboardFormatListener';
function CS_ToUnicodeEx(wVirtKey, wScanCode: UINT; lpKeyState: PByte;
  pwszBuff: PWideChar; cchBuff: Integer; wFlags: UINT; dwhkl: HKL): Integer; stdcall;
  external user32 name 'ToUnicodeEx';
function CS_DwmSetWindowAttribute(hwnd: HWND; dwAttribute: DWORD;
  pvAttribute: Pointer; cbAttribute: DWORD): HRESULT; stdcall;
  external 'dwmapi.dll' name 'DwmSetWindowAttribute' delayed;

var
  GInstance: TWinIntegration = nil;
  GMutex: THandle = 0;
  GShowMsg: UINT = 0;

{ Portapapeles con la API de Windows (se usa desde la ventana oculta). }

function OpenClipboardRetry(AWnd: HWND): Boolean;
var
  I: Integer;
begin
  // Otra aplicacion puede tenerlo abierto un instante
  for I := 1 to 10 do
  begin
    if OpenClipboard(AWnd) then
      Exit(True);
    Sleep(20);
  end;
  Result := False;
end;

function WinGetClipText(AWnd: HWND; out AText: string): Boolean;
var
  H: THandle;
  P: PChar;
begin
  Result := False;
  AText := '';
  if not IsClipboardFormatAvailable(CF_UNICODETEXT) then
    Exit;
  if not OpenClipboardRetry(AWnd) then
    Exit;
  try
    H := GetClipboardData(CF_UNICODETEXT);
    if H = 0 then
      Exit;
    P := GlobalLock(H);
    if P = nil then
      Exit;
    try
      AText := P;
      Result := True;
    finally
      GlobalUnlock(H);
    end;
  finally
    CloseClipboard;
  end;
end;

function WinSetClipText(AWnd: HWND; const AText: string; AExcludeFromHistory: Boolean): Boolean;
var
  H, HEx: HGLOBAL;
  P: Pointer;
  Size: NativeUInt;
begin
  Result := False;
  if not OpenClipboardRetry(AWnd) then
    Exit;
  try
    EmptyClipboard;
    Size := (Length(AText) + 1) * SizeOf(Char);
    H := GlobalAlloc(GMEM_MOVEABLE, Size);
    if H = 0 then
      Exit;
    P := GlobalLock(H);
    if P = nil then
    begin
      GlobalFree(H);
      Exit;
    end;
    Move(PChar(AText)^, P^, Size);
    GlobalUnlock(H);
    if SetClipboardData(CF_UNICODETEXT, H) = 0 then
    begin
      GlobalFree(H);
      Exit;
    end;
    Result := True;

    // Marca estandar para que el historial de Windows (Win+V) y otros
    // gestores ignoren este contenido temporal.
    if AExcludeFromHistory then
    begin
      HEx := GlobalAlloc(GMEM_MOVEABLE, SizeOf(DWORD));
      if HEx <> 0 then
        if SetClipboardData(RegisterClipboardFormat('ExcludeClipboardContentFromMonitorProcessing'), HEx) = 0 then
          GlobalFree(HEx);
    end;
  finally
    CloseClipboard;
  end;
end;

function LowLevelKeyboardProc(nCode: Integer; wParam: WPARAM; lParam: LPARAM): LRESULT; stdcall;
var
  K: PKbdLLHookStruct;
begin
  if (nCode = HC_ACTION) and Assigned(GInstance) and
     ((wParam = WM_KEYDOWN) or (wParam = WM_SYSKEYDOWN)) then
  begin
    K := PKbdLLHookStruct(lParam);
    // Las teclas que enviamos nosotros (SendInput) vienen marcadas como
    // inyectadas y se ignoran.
    if (K^.flags and CS_LLKHF_INJECTED) = 0 then
      if GInstance.HandleKey(K^.vkCode, K^.scanCode) then
        Exit(1);  // bloquear la tecla de activacion
  end;
  Result := CallNextHookEx(0, nCode, wParam, lParam);
end;
{$ENDIF}

{ ---------- Funciones comunes ---------- }

function IsAnotherInstanceRunning: Boolean;
begin
{$IFDEF MSWINDOWS}
  GMutex := CreateMutex(nil, True, 'ClipShort.Instancia.Unica');
  Result := GetLastError = ERROR_ALREADY_EXISTS;
{$ELSE}
  Result := False;
{$ENDIF}
end;

procedure NotifyRunningInstance;
begin
{$IFDEF MSWINDOWS}
  if GShowMsg <> 0 then
    PostMessage(HWND_BROADCAST, GShowMsg, 0, 0);
{$ENDIF}
end;

function DeviceName: string;
begin
{$IF DEFINED(MSWINDOWS)}
  Result := GetEnvironmentVariable('COMPUTERNAME');
{$ELSEIF DEFINED(ANDROID)}
  Result := JStringToString(TJBuild.JavaClass.MODEL);
{$ELSE}
  Result := '';
{$ENDIF}
  if Result = '' then
    Result := 'Dispositivo';
end;

function LocalIPs: string;
var
  L: TIdStackLocalAddressList;
  I: Integer;
  Ip: string;
begin
  Result := '';
{$IFDEF ANDROID}
  // En Android Indy no devuelve las direcciones: se usa la API de Java
  try
    Result := AndroidIPs;
  except
    Result := '';
  end;
  if Result <> '' then
    Exit;
{$ENDIF}
  try
    TIdStack.IncUsage;
    try
      L := TIdStackLocalAddressList.Create;
      try
        GStack.GetLocalAddressList(L);
        for I := 0 to L.Count - 1 do
          if L[I].IPVersion = Id_IPv4 then
          begin
            Ip := L[I].IPAddress;
            if (Ip <> '') and not Ip.StartsWith('127.') and not Ip.StartsWith('169.254.') then
            begin
              if Result <> '' then
                Result := Result + ', ';
              Result := Result + Ip;
            end;
          end;
      finally
        L.Free;
      end;
    finally
      TIdStack.DecUsage;
    end;
  except
    Result := '';
  end;
end;

function SystemIsDark: Boolean;
{$IFDEF MSWINDOWS}
var
  Reg: TRegistry;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly('Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') then
      if Reg.ValueExists('AppsUseLightTheme') then
        Result := Reg.ReadInteger('AppsUseLightTheme') = 0;
  finally
    Reg.Free;
  end;
end;
{$ELSE}
var
  Svc: IFMXSystemAppearanceService;
begin
  Result := False;
  if TPlatformServices.Current.SupportsPlatformService(IFMXSystemAppearanceService, Svc) then
    Result := Svc.ThemeKind = TSystemThemeKind.Dark;
end;
{$ENDIF}

procedure ApplyNativeTitleBar(AForm: TCommonCustomForm; ADark: Boolean);
{$IFDEF MSWINDOWS}
var
  V: Integer;
  H: HWND;
begin
  // Barra de titulo oscura en Windows 10 (20H1+) y 11
  try
    H := FormToHWND(AForm);
    if H = 0 then
      Exit;
    V := Ord(ADark);
    CS_DwmSetWindowAttribute(H, DWMWA_USE_IMMERSIVE_DARK_MODE, @V, SizeOf(V));
    // Forzar el redibujado del marco
    SetWindowPos(H, 0, 0, 0, 0, 0, SWP_NOMOVE or SWP_NOSIZE or SWP_NOZORDER or SWP_FRAMECHANGED);
  except
    // Versiones antiguas de Windows: se ignora
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

procedure BringFormToFront(AForm: TCommonCustomForm);
begin
  AForm.Show;
  if AForm.WindowState = TWindowState.wsMinimized then
    AForm.WindowState := TWindowState.wsNormal;
  AForm.BringToFront;
{$IFDEF MSWINDOWS}
  SetForegroundWindow(FormToHWND(AForm));
{$ENDIF}
end;

procedure ShareText(const ATitle, AText: string);
{$IFDEF ANDROID}
var
  Intent: JIntent;
begin
  Intent := TJIntent.Create;
  Intent.setAction(TJIntent.JavaClass.ACTION_SEND);
  Intent.setType(StringToJString('text/plain'));
  Intent.putExtra(TJIntent.JavaClass.EXTRA_TEXT, StringToJString(AText));
  TAndroidHelper.Activity.startActivity(
    TJIntent.JavaClass.createChooser(Intent, StrToJCharSequence(ATitle)));
end;
{$ELSE}
begin
end;
{$ENDIF}

{ ---------- Autocompletado en Android ---------- }

const
  FILE_SHORTCUTS = 'shortcuts.json';
  FILE_USAGE     = 'usos.txt';
  SERVICE_CLASS  = 'com.clipshort.ClipShortExpander';

procedure WriteExpansionFile(const AItems: TArray<TShortcut>);
{$IFDEF ANDROID}
var
  Arr: TJSONArray;
  O: TJSONObject;
  S: TShortcut;
  Dir, Tmp: string;
begin
  // Misma carpeta que getFilesDir() del servicio de Java
  Dir := TPath.GetDocumentsPath;
  Tmp := TPath.Combine(Dir, FILE_SHORTCUTS + '.tmp');
  Arr := TJSONArray.Create;
  try
    for S in AItems do
    begin
      O := TJSONObject.Create;
      O.AddPair('a', S.Abreviatura);
      O.AddPair('t', S.Texto);
      O.AddPair('u', S.Uuid);
      Arr.AddElement(O);
    end;
    try
      TFile.WriteAllText(Tmp, Arr.ToJSON, TEncoding.UTF8);
      // rename reemplaza el archivo de golpe: el servicio nunca lee uno a medias
      RenameFile(Tmp, TPath.Combine(Dir, FILE_SHORTCUTS));
    except
      // Si falla, el servicio sigue con la lista anterior
    end;
  finally
    Arr.Free;
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

function TakeUsageLog: TArray<string>;
{$IFDEF ANDROID}
var
  F, Line: string;
begin
  Result := nil;
  F := TPath.Combine(TPath.GetDocumentsPath, FILE_USAGE);
  if not TFile.Exists(F) then
    Exit;
  try
    for Line in TFile.ReadAllLines(F, TEncoding.UTF8) do
      if Trim(Line) <> '' then
        Result := Result + [Trim(Line)];
    TFile.Delete(F);
  except
    Result := nil;
  end;
end;
{$ELSE}
begin
  Result := nil;
end;
{$ENDIF}

function AccessibilityEnabled: Boolean;
{$IFDEF ANDROID}
var
  V: JString;
begin
  Result := False;
  try
    V := TJSecureSettings.JavaClass.getString(TAndroidHelper.Context.getContentResolver,
      StringToJString('enabled_accessibility_services'));
    if V <> nil then
      Result := Pos(SERVICE_CLASS, JStringToString(V)) > 0;
  except
    Result := False;
  end;
end;
{$ELSE}
begin
  Result := False;
end;
{$ENDIF}

procedure OpenAccessibilitySettings;
{$IFDEF ANDROID}
var
  Intent: JIntent;
begin
  Intent := TJIntent.JavaClass.init(StringToJString('android.settings.ACCESSIBILITY_SETTINGS'));
  Intent.addFlags(TJIntent.JavaClass.FLAG_ACTIVITY_NEW_TASK);
  TAndroidHelper.Activity.startActivity(Intent);
end;
{$ELSE}
begin
end;
{$ENDIF}

{$IFDEF MSWINDOWS}

{ ---------- Inicio con Windows ---------- }

procedure SetRunAtStartup(AEnable: Boolean);
var
  Reg: TRegistry;
begin
  Reg := TRegistry.Create(KEY_WRITE or KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKey(RUN_KEY, True) then
    begin
      if AEnable then
        Reg.WriteString(RUN_VALUE, '"' + ParamStr(0) + '" /min')
      else if Reg.ValueExists(RUN_VALUE) then
        Reg.DeleteValue(RUN_VALUE);
    end;
  finally
    Reg.Free;
  end;
end;

function GetRunAtStartup: Boolean;
var
  Reg: TRegistry;
begin
  Result := False;
  Reg := TRegistry.Create(KEY_READ);
  try
    Reg.RootKey := HKEY_CURRENT_USER;
    if Reg.OpenKeyReadOnly(RUN_KEY) then
      Result := Reg.ValueExists(RUN_VALUE);
  finally
    Reg.Free;
  end;
end;

{ ---------- TWinIntegration ---------- }

constructor TWinIntegration.Create;
begin
  inherited Create;
  FExpansions := TDictionary<string, TShortcut>.Create;
  FTrigger := tgSpace;
  FWnd := AllocateHWnd(WndProc);
  CS_AddClipboardFormatListener(FWnd);
  GInstance := Self;
end;

destructor TWinIntegration.Destroy;
begin
  if FRestorePending then
    RestoreClipboard;
  RemoveHook;
  RemoveTrayIcon;
  CS_RemoveClipboardFormatListener(FWnd);
  DeallocateHWnd(FWnd);
  GInstance := nil;
  FExpansions.Free;
  inherited;
end;

procedure TWinIntegration.InstallHook;
begin
  if FHook = 0 then
    FHook := SetWindowsHookEx(CS_WH_KEYBOARD_LL, @LowLevelKeyboardProc, HInstance, 0);
end;

procedure TWinIntegration.RemoveHook;
begin
  if FHook <> 0 then
  begin
    UnhookWindowsHookEx(FHook);
    FHook := 0;
  end;
end;

procedure TWinIntegration.SetExpansionEnabled(AValue: Boolean);
begin
  FExpansionOn := AValue;
  FBuffer := '';
  if AValue then
    InstallHook
  else
    RemoveHook;
end;

procedure TWinIntegration.SetShortcuts(const AItems: TArray<TShortcut>);
var
  S: TShortcut;
begin
  FExpansions.Clear;
  // AItems viene ordenado por fecha: si una abreviatura se repite, la
  // mas reciente sobrescribe a la anterior.
  for S in AItems do
    if S.Abreviatura <> '' then
      FExpansions.AddOrSetValue(S.Abreviatura.ToLower, S);
end;

function TWinIntegration.KeyToText(AVK, AScan: DWORD): string;
var
  KS: array[0..255] of Byte;
  Buf: array[0..7] of WideChar;
  Layout: HKL;
  R: Integer;
begin
  Result := '';
  FillChar(KS, SizeOf(KS), 0);
  if GetAsyncKeyState(VK_SHIFT) < 0 then
    KS[VK_SHIFT] := $80;
  if (GetKeyState(VK_CAPITAL) and 1) <> 0 then
    KS[VK_CAPITAL] := 1;
  // AltGr (Ctrl + Alt derecho), necesario para @, #, etc.
  if (GetAsyncKeyState(VK_CONTROL) < 0) and (GetAsyncKeyState(VK_MENU) < 0) then
  begin
    KS[VK_CONTROL] := $80;
    KS[VK_MENU] := $80;
  end;
  Layout := GetKeyboardLayout(GetWindowThreadProcessId(GetForegroundWindow, nil));
  // wFlags = 4: no alterar el estado de teclas muertas (acentos) del sistema.
  R := CS_ToUnicodeEx(AVK, AScan, @KS[0], @Buf[0], Length(Buf), 4, Layout);
  if R > 0 then
    SetString(Result, PWideChar(@Buf[0]), R);
end;

function TWinIntegration.HandleKey(AVK, AScan: DWORD): Boolean;
var
  Ctrl, Alt: Boolean;
  Fg: HWND;
  Pid: DWORD;
begin
  Result := False;
  if (not FExpansionOn) or FPaused or (FExpansions.Count = 0) then
    Exit;

  // No expandir dentro de ClipShort (por ejemplo, al escribir la abreviatura
  // en el editor de shortcuts).
  Fg := GetForegroundWindow;
  Pid := 0;
  GetWindowThreadProcessId(Fg, @Pid);
  if Pid = GetCurrentProcessId then
  begin
    FBuffer := '';
    Exit;
  end;

  // Si cambio la ventana activa, se empieza de cero
  if Fg <> FLastForeground then
  begin
    FLastForeground := Fg;
    FBuffer := '';
  end;

  Ctrl := GetAsyncKeyState(VK_CONTROL) < 0;
  Alt := GetAsyncKeyState(VK_MENU) < 0;
  if (Ctrl xor Alt) or (GetAsyncKeyState(VK_LWIN) < 0) or (GetAsyncKeyState(VK_RWIN) < 0) then
  begin
    FBuffer := '';
    Exit;
  end;

  case AVK of
    VK_BACK:
      if FBuffer <> '' then
        Delete(FBuffer, Length(FBuffer), 1);
    VK_SPACE:
      begin
        if (FTrigger in [tgSpace, tgBoth]) and TryExpand(True) then
          Exit(True);
        FBuffer := FBuffer + ' ';
      end;
    VK_TAB:
      begin
        if (FTrigger in [tgTab, tgBoth]) and TryExpand(False) then
          Exit(True);
        FBuffer := '';
      end;
    VK_RETURN, VK_ESCAPE, VK_LEFT, VK_RIGHT, VK_UP, VK_DOWN, VK_HOME, VK_END,
    VK_PRIOR, VK_NEXT, VK_DELETE, VK_INSERT:
      FBuffer := '';
    VK_SHIFT, VK_LSHIFT, VK_RSHIFT, VK_CONTROL, VK_LCONTROL, VK_RCONTROL,
    VK_MENU, VK_LMENU, VK_RMENU, VK_CAPITAL, VK_LWIN, VK_RWIN, VK_NUMLOCK:
      ; // teclas modificadoras: no cambian el texto
  else
    FBuffer := FBuffer + KeyToText(AVK, AScan);
  end;

  if Length(FBuffer) > 64 then
    FBuffer := Copy(FBuffer, Length(FBuffer) - 63, 64);
end;

function TWinIntegration.TryExpand(AAddSpace: Boolean): Boolean;
var
  Lower, Key, Best: string;
  P: Integer;
  S: TShortcut;
begin
  Result := False;
  Lower := FBuffer.ToLower;
  Best := '';
  for Key in FExpansions.Keys do
    if (Length(Key) <= Length(Lower)) and (Length(Key) > Length(Best)) and Lower.EndsWith(Key) then
    begin
      // Debe ser una palabra completa: antes de la abreviatura no puede
      // haber una letra o numero.
      P := Length(Lower) - Length(Key);
      if (P = 0) or not Lower.Chars[P - 1].IsLetterOrDigit then
        Best := Key;
    end;
  if Best = '' then
    Exit;

  S := FExpansions[Best];
  FPendingBackspaces := Length(Best);
  FPendingText := S.Texto;
  FPendingUuid := S.Uuid;
  FPendingAddSpace := AAddSpace;
  FBuffer := '';
  // La escritura se hace fuera del hook para no bloquear el teclado
  PostMessage(FWnd, WM_CS_EXPAND, 0, 0);
  Result := True;
end;

procedure TWinIntegration.DoExpansion;
var
  Inputs: TList<TInput>;
  Arr: TArray<TInput>;
  T, Saved: string;
  K: Integer;

  procedure AddKey(AKey: Word; AUp: Boolean);
  var
    I: TInput;
  begin
    FillChar(I, SizeOf(I), 0);
    I.Itype := INPUT_KEYBOARD;
    I.ki.wVk := AKey;
    if AUp then
      I.ki.dwFlags := KEYEVENTF_KEYUP;
    Inputs.Add(I);
  end;

begin
  // Saltos de linea al formato de Windows
  T := StringReplace(FPendingText, #13#10, #10, [rfReplaceAll]);
  T := StringReplace(T, #13, #10, [rfReplaceAll]);
  T := StringReplace(T, #10, #13#10, [rfReplaceAll]);

  // 1. Guardar el texto que hubiera en el portapapeles. Si ya hay una
  //    restauracion pendiente (dos expansiones seguidas), se conserva
  //    el original guardado la primera vez.
  if FRestorePending then
    KillTimer(FWnd, TIMER_RESTORE)
  else
  begin
    FHasSavedClip := WinGetClipText(FWnd, Saved);
    FSavedClip := Saved;
  end;

  // 2. Poner el texto del shortcut (sin que entre al historial)
  FSuppressClipUntil := GetTickCount64 + 2000;
  if not WinSetClipText(FWnd, T, True) then
  begin
    // Si el portapapeles esta bloqueado, se escribe letra por letra
    FRestorePending := False;
    TypeTextFallback(T);
  end
  else
  begin
    // 3. Borrar la abreviatura, pegar y (opcional) agregar el espacio
    Inputs := TList<TInput>.Create;
    try
      for K := 1 to FPendingBackspaces do
      begin
        AddKey(VK_BACK, False);
        AddKey(VK_BACK, True);
      end;
      AddKey(VK_CONTROL, False);
      AddKey(Ord('V'), False);
      AddKey(Ord('V'), True);
      AddKey(VK_CONTROL, True);
      if FPendingAddSpace then
      begin
        AddKey(VK_SPACE, False);
        AddKey(VK_SPACE, True);
      end;
      Arr := Inputs.ToArray;
      SendInput(Length(Arr), Arr[0], SizeOf(TInput));
    finally
      Inputs.Free;
    end;

    // 4. Devolver el portapapeles original cuando la app ya pego
    FRestorePending := True;
    SetTimer(FWnd, TIMER_RESTORE, RESTORE_DELAY_MS, nil);
  end;

  if Assigned(FOnExpanded) then
    FOnExpanded(FPendingUuid);
end;

procedure TWinIntegration.RestoreClipboard;
begin
  KillTimer(FWnd, TIMER_RESTORE);
  FRestorePending := False;
  // Solo se restaura texto. Si antes habia una imagen o un archivo,
  // queda el texto del shortcut en el portapapeles.
  if FHasSavedClip then
  begin
    FSuppressClipUntil := GetTickCount64 + 1000;
    WinSetClipText(FWnd, FSavedClip, False);
  end;
  FSavedClip := '';
  FHasSavedClip := False;
end;

procedure TWinIntegration.TypeTextFallback(const AText: string);
var
  Inputs: TList<TInput>;
  Arr: TArray<TInput>;
  C: Char;
  K: Integer;

  procedure AddVK(AKey: Word);
  var
    I: TInput;
  begin
    FillChar(I, SizeOf(I), 0);
    I.Itype := INPUT_KEYBOARD;
    I.ki.wVk := AKey;
    Inputs.Add(I);
    I.ki.dwFlags := KEYEVENTF_KEYUP;
    Inputs.Add(I);
  end;

  procedure AddChar(AChar: Char);
  var
    I: TInput;
  begin
    FillChar(I, SizeOf(I), 0);
    I.Itype := INPUT_KEYBOARD;
    I.ki.wScan := Ord(AChar);
    I.ki.dwFlags := KEYEVENTF_UNICODE;
    Inputs.Add(I);
    I.ki.dwFlags := KEYEVENTF_UNICODE or KEYEVENTF_KEYUP;
    Inputs.Add(I);
  end;

begin
  Inputs := TList<TInput>.Create;
  try
    for K := 1 to FPendingBackspaces do
      AddVK(VK_BACK);
    for C in StringReplace(AText, #13#10, #10, [rfReplaceAll]) do
      case C of
        #10: AddVK(VK_RETURN);
        #9:  AddVK(VK_TAB);
      else
        AddChar(C);
      end;
    if FPendingAddSpace then
      AddVK(VK_SPACE);
    Arr := Inputs.ToArray;
    if Length(Arr) > 0 then
      SendInput(Length(Arr), Arr[0], SizeOf(TInput));
  finally
    Inputs.Free;
  end;
end;

procedure TWinIntegration.AddTrayIcon;
var
  Nid: TNotifyIconData;
begin
  if FTrayAdded then
    Exit;
  FillChar(Nid, SizeOf(Nid), 0);
  Nid.cbSize := SizeOf(Nid);
  Nid.Wnd := FWnd;
  Nid.uID := TRAY_ID;
  Nid.uFlags := NIF_MESSAGE or NIF_ICON or NIF_TIP;
  Nid.uCallbackMessage := WM_CS_TRAY;
  Nid.hIcon := LoadIcon(HInstance, 'MAINICON');
  if Nid.hIcon = 0 then
    Nid.hIcon := LoadIcon(0, IDI_APPLICATION);
  StrPLCopy(Nid.szTip, 'ClipShort', Length(Nid.szTip) - 1);
  FTrayAdded := Shell_NotifyIcon(NIM_ADD, @Nid);
end;

procedure TWinIntegration.RemoveTrayIcon;
var
  Nid: TNotifyIconData;
begin
  if not FTrayAdded then
    Exit;
  FillChar(Nid, SizeOf(Nid), 0);
  Nid.cbSize := SizeOf(Nid);
  Nid.Wnd := FWnd;
  Nid.uID := TRAY_ID;
  Shell_NotifyIcon(NIM_DELETE, @Nid);
  FTrayAdded := False;
end;

procedure TWinIntegration.ShowTrayMenu;
var
  Menu: HMENU;
  Pt: TPoint;
  Cmd: Integer;
  PauseFlags: UINT;
begin
  Menu := CreatePopupMenu;
  try
    AppendMenu(Menu, MF_STRING, MENU_OPEN, 'Abrir ClipShort');
    PauseFlags := MF_STRING;
    if FPaused then
      PauseFlags := PauseFlags or MF_CHECKED;
    if not FExpansionOn then
      PauseFlags := PauseFlags or MF_GRAYED;
    AppendMenu(Menu, PauseFlags, MENU_PAUSE, 'Pausar autocompletado');
    AppendMenu(Menu, MF_SEPARATOR, 0, nil);
    AppendMenu(Menu, MF_STRING, MENU_EXIT, 'Salir');
    GetCursorPos(Pt);
    SetForegroundWindow(FWnd);
    Cmd := Integer(TrackPopupMenu(Menu, TPM_RETURNCMD or TPM_RIGHTBUTTON, Pt.X, Pt.Y, 0, FWnd, nil));
    PostMessage(FWnd, WM_NULL, 0, 0);
  finally
    DestroyMenu(Menu);
  end;

  case Cmd of
    MENU_OPEN:
      if Assigned(FOnTrayOpen) then FOnTrayOpen();
    MENU_PAUSE:
      begin
        FPaused := not FPaused;
        FBuffer := '';
      end;
    MENU_EXIT:
      if Assigned(FOnTrayExit) then FOnTrayExit();
  end;
end;

procedure TWinIntegration.WndProc(var Msg: TMessage);
begin
  if Msg.Msg = CS_WM_CLIPBOARDUPDATE then
  begin
    // Los cambios que hace la propia expansion no van al historial
    if (GetTickCount64 >= FSuppressClipUntil) and Assigned(FOnClipboardChanged) then
      FOnClipboardChanged();
    Msg.Result := 0;
  end
  else if (Msg.Msg = WM_TIMER) and (Msg.WParam = TIMER_RESTORE) then
  begin
    RestoreClipboard;
    Msg.Result := 0;
  end
  else if Msg.Msg = WM_CS_EXPAND then
  begin
    DoExpansion;
    Msg.Result := 0;
  end
  else if Msg.Msg = WM_CS_TRAY then
  begin
    case Msg.LParam of
      WM_LBUTTONUP, WM_LBUTTONDBLCLK:
        if Assigned(FOnTrayOpen) then FOnTrayOpen();
      WM_RBUTTONUP:
        ShowTrayMenu;
    end;
    Msg.Result := 0;
  end
  else if (GShowMsg <> 0) and (Msg.Msg = GShowMsg) then
  begin
    // Otra instancia pidio que esta se muestre
    if Assigned(FOnTrayOpen) then
      FOnTrayOpen();
    Msg.Result := 0;
  end
  else
  begin
    if (Msg.Msg = WM_SETTINGCHANGE) and (Msg.LParam <> 0) and
       (StrComp(PChar(Msg.LParam), 'ImmersiveColorSet') = 0) and
       Assigned(FOnSystemThemeChanged) then
      FOnSystemThemeChanged();
    Msg.Result := DefWindowProc(FWnd, Msg.Msg, Msg.WParam, Msg.LParam);
  end;
end;

initialization
  GShowMsg := RegisterWindowMessage('ClipShort.MostrarVentana');

finalization
  if GMutex <> 0 then
    CloseHandle(GMutex);

{$ENDIF}

end.
