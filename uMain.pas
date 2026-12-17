unit uMain;

{ Ventana principal de ClipShort.

  Toda la interfaz se construye en codigo (no en el diseñador) para que los
  colores del modo claro/oscuro se controlen al 100 % sin depender de los
  estilos de cada plataforma. Cada control "pintable" se registra con un
  rol (fondo, tarjeta, texto, acento...) y ApplyTheme los recolorea. }

interface

uses
  System.SysUtils, System.Types, System.UITypes, System.Classes, System.Rtti,
  System.Generics.Collections, System.Math, System.IOUtils, System.DateUtils,
  FMX.Types, FMX.Controls, FMX.Forms, FMX.Graphics, FMX.Dialogs, FMX.Objects,
  FMX.Layouts, FMX.StdCtrls, FMX.Edit, FMX.Memo, FMX.Memo.Types, FMX.ScrollBox,
  FMX.TabControl, FMX.Platform, FMX.Controls.Presentation,
  uDatabase, uTheme, uSync, uPlatform;

type
  TThemeRole = (trBg, trSurface, trSurfaceAlt, trAccentFill, trInputBox, trClear,
                trText, trMuted, trAccentText, trAccentInk, trDangerText);

  TButtonKind = (bkPrimary, bkSecondary, bkDanger, bkLink, bkLinkDanger);

  { Permite asignar un metodo anonimo a OnClick. Se libera junto con el
    control al que pertenece. }
  TClickHandler = class(TComponent)
  private
    FProc: TProc;
  public
    constructor CreateFor(AOwner: TComponent; const AProc: TProc);
    procedure Handle(Sender: TObject);
  end;

  { Control segmentado (botones de opcion en fila). }
  TSegmented = class
  private
    FItems: TList<TRectangle>;
    FLabels: TList<TLabel>;
    FIndex: Integer;
    FOnChange: TProc<Integer>;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Restyle(const C: TThemeColors);
    property Index: Integer read FIndex write FIndex;
  end;

  TThemedRef = record
    Obj: TFmxObject;
    Role: TThemeRole;
  end;

  TfrmMain = class(TForm)
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure FormResize(Sender: TObject);
    procedure FormShow(Sender: TObject);
    procedure FormKeyUp(Sender: TObject; var Key: Word; var KeyChar: Char; Shift: TShiftState);
  private
    FDB: TClipDB;
    FSync: TSyncService;
    FTheme: TThemeColors;
    FThemeMode: TThemeMode;
    FThemed: TList<TThemedRef>;
    FSegs: TObjectList<TSegmented>;
    FOrder: Integer;
    FShownOnce: Boolean;
    FQuitting: Boolean;
    FLastClip: string;
    FFirstShortcutUuid: string;
    FFirstShortcutText: string;
    FSyncLines: TStringList;
    FStartHidden: Boolean;

    // Estructura
    FHeader: TRectangle;
    FHeaderSub: TLabel;
    FTabs: TTabControl;
    FNav: TRectangle;
    FNavItems: array[0..3] of TRectangle;
    FNavLabels: array[0..3] of TLabel;
    FNavBars: array[0..3] of TRectangle;

    // Pagina Portapapeles
    FHistSearch: TEdit;
    FHistList: TVertScrollBox;

    // Pagina Shortcuts
    FScSearch: TEdit;
    FScList: TVertScrollBox;
    FScHint: TLabel;

    // Pagina Sincronizar
    FSyncCode: TEdit;
    FSyncTarget: TEdit;
    FSyncDevice: TLabel;
    FSyncLast: TLabel;
    FSyncLog: TLabel;

    // Pagina Ajustes
    FThemeSeg: TSegmented;
    FAccStatus: TLabel;

    // Editor de shortcuts
    FOverlay: TRectangle;
    FEditCard: TRectangle;
    FEdTitle: TLabel;
    FEdAbbr: TEdit;
    FEdCat: TEdit;
    FEdText: TMemo;
    FEdError: TLabel;
    FEditingUuid: string;

    // Confirmacion
    FConfirm: TRectangle;
    FConfirmCard: TRectangle;
    FConfirmMsg: TLabel;
    FConfirmOkLabel: TLabel;
    FConfirmProc: TProc;

    // Aviso flotante
    FToast: TRectangle;
    FToastLabel: TLabel;
    FToastTimer: TTimer;

    FClipTimer: TTimer;
    {$IFDEF MSWINDOWS}
    FWin: TWinIntegration;
    {$ENDIF}

    // Construccion de la interfaz
    procedure Reg(AObj: TFmxObject; ARole: TThemeRole);
    procedure PaintObj(AObj: TFmxObject; ARole: TThemeRole);
    procedure Place(C: TControl; AAlign: TAlignLayout);
    function NewRect(AParent: TFmxObject; AAlign: TAlignLayout; AHeight: Single;
      ARole: TThemeRole; ARadius: Single = 0; AReg: Boolean = True): TRectangle;
    function NewLabel(AParent: TFmxObject; const AText: string; ASize: Single;
      ARole: TThemeRole; ABold: Boolean = False; AReg: Boolean = True): TLabel;
    function NewButton(AParent: TFmxObject; const ACaption: string; AKind: TButtonKind;
      const AProc: TProc; AWidth: Single; AAlign: TAlignLayout; AReg: Boolean = True): TRectangle;
    function NewInput(AParent: TFmxObject; const APrompt: string; AHeight: Single): TEdit;
    function NewCard(AParent: TFmxObject; AHeight: Single): TRectangle;
    function NewSegmented(AParent: TFmxObject; const AOptions: array of string;
      AItemWidth: Single; AIndex: Integer; const AOnChange: TProc<Integer>): TSegmented;
    function SegClick(ASeg: TSegmented; AIndex: Integer): TProc;
    function NavClick(AIndex: Integer): TProc;
    procedure InputPainting(Sender: TObject; Canvas: TCanvas; const ARect: TRectF);
    procedure BuildUI;
    procedure BuildHistoryPage(APage: TFmxObject);
    procedure BuildShortcutsPage(APage: TFmxObject);
    procedure BuildSyncPage(APage: TFmxObject);
    procedure BuildSettingsPage(APage: TFmxObject);
    procedure BuildEditor;
    procedure BuildConfirm;
    procedure BuildToast;
    procedure LayoutNav;
    procedure LayoutOverlays;

    // Navegacion y tema
    procedure SelectTab(AIndex: Integer);
    procedure UpdateNav;
    procedure ApplyTheme;
    procedure SetThemeMode(AMode: TThemeMode);

    // Listas
    procedure ClearList(AList: TVertScrollBox);
    procedure RefreshHistory;
    procedure RefreshShortcuts;
    procedure RequestRefresh;
    procedure AddHistoryRow(const AItem: THistItem);
    procedure AddShortcutRow(const S: TShortcut);
    procedure HistSearchChange(Sender: TObject);
    procedure ScSearchChange(Sender: TObject);
    procedure ScSearchKeyDown(Sender: TObject; var Key: Word; var KeyChar: Char; Shift: TShiftState);
    procedure SyncCodeChange(Sender: TObject);
    procedure SyncTargetChange(Sender: TObject);
    procedure UpdateDeviceInfo;

    // Acciones
    procedure CopyText(const AText, AShortcutUuid: string);
    procedure CheckClipboard;
    procedure ClipTimerTick(Sender: TObject);
    procedure ToastTimerTick(Sender: TObject);
    procedure ShowToast(const AText: string);
    procedure ShowEditor(const AUuid, APrefill: string);
    procedure HideEditor;
    procedure SaveEditor;
    procedure ShowConfirm(const AMessage, AOkCaption: string; const AProc: TProc);
    procedure HideConfirm;
    procedure ReloadExpansions;
    procedure ImportUsage;
    procedure UpdateAccessibilityStatus;
    procedure AddSyncLog(const AText: string);
    procedure ExportShortcuts;
    procedure ImportShortcuts;
    function HistLimit: Integer;
    function AppEvent(AAppEvent: TApplicationEvent; AContext: TObject): Boolean;
  public
  end;

var
  frmMain: TfrmMain;

implementation

{$R *.fmx}

const
  NAV_CAPTIONS: array[0..3] of string = ('Portapapeles', 'Shortcuts', 'Sincronizar', 'Ajustes');
  NAV_SUBTITLES: array[0..3] of string = (
    'Lo último que has copiado',
    'Tus textos rápidos',
    'Entre Windows y Android',
    'Tema y preferencias');

{ ---------- Utilidades ---------- }

function GetClipSvc(out Svc: IFMXClipboardService): Boolean;
begin
  Result := TPlatformServices.Current.SupportsPlatformService(IFMXClipboardService, Svc);
end;

function GetClipText: string;
var
  Svc: IFMXClipboardService;
  V: TValue;
begin
  Result := '';
  if not GetClipSvc(Svc) then
    Exit;
  try
    V := Svc.GetClipboard;
    if (not V.IsEmpty) and V.IsType<string> then
      Result := V.AsString;
  except
    // El portapapeles puede estar ocupado por otra aplicacion
    Result := '';
  end;
end;

procedure SetClipText(const S: string);
var
  Svc: IFMXClipboardService;
begin
  if GetClipSvc(Svc) then
    Svc.SetClipboard(S);
end;

function IfStr(ACond: Boolean; const ATrue, AFalse: string): string;
begin
  if ACond then
    Result := ATrue
  else
    Result := AFalse;
end;

function Preview(const S: string; AMax: Integer): string;
begin
  Result := StringReplace(S, #13#10, ' · ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' · ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' · ', [rfReplaceAll]);
  Result := StringReplace(Result, #9, ' ', [rfReplaceAll]);
  Result := Trim(Result);
  if Length(Result) > AMax then
    Result := Copy(Result, 1, AMax) + '...';
end;

function FriendlyDate(const AIso: string): string;
var
  D: TDateTime;
begin
  try
    D := ISO8601ToDate(AIso, False);  // a hora local
    if Trunc(D) = Trunc(Now) then
      Result := 'Hoy ' + FormatDateTime('hh:nn', D)
    else if Trunc(D) = Trunc(Now) - 1 then
      Result := 'Ayer ' + FormatDateTime('hh:nn', D)
    else
      Result := FormatDateTime('dd"/"mm"/"yyyy hh:nn', D);
  except
    Result := '';
  end;
end;

{ Oculta el fondo del estilo nativo de TEdit/TMemo para que se vea el
  recuadro propio (necesario para el modo oscuro). }
function HideStyleBackground(AObj: TFmxObject): Boolean;
var
  I: Integer;
  Ch: TFmxObject;
begin
  Result := False;
  for I := 0 to AObj.ChildrenCount - 1 do
  begin
    Ch := AObj.Children[I];
    if SameText(Ch.StyleName, 'background') and (Ch is TControl) then
    begin
      TControl(Ch).Opacity := 0;
      Result := True;
    end
    else if HideStyleBackground(Ch) then
      Result := True;
  end;
end;

{ ---------- TClickHandler ---------- }

constructor TClickHandler.CreateFor(AOwner: TComponent; const AProc: TProc);
begin
  inherited Create(AOwner);
  FProc := AProc;
end;

procedure TClickHandler.Handle(Sender: TObject);
begin
  if Assigned(FProc) then
    FProc();
end;

{ ---------- TSegmented ---------- }

constructor TSegmented.Create;
begin
  inherited;
  FItems := TList<TRectangle>.Create;
  FLabels := TList<TLabel>.Create;
end;

destructor TSegmented.Destroy;
begin
  FItems.Free;
  FLabels.Free;
  inherited;
end;

procedure TSegmented.Restyle(const C: TThemeColors);
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
  begin
    FItems[I].Fill.Kind := TBrushKind.Solid;
    FItems[I].Stroke.Kind := TBrushKind.None;
    if I = FIndex then
    begin
      FItems[I].Fill.Color := C.Accent;
      FLabels[I].TextSettings.FontColor := C.AccentText;
      FLabels[I].TextSettings.Font.Style := [TFontStyle.fsBold];
    end
    else
    begin
      FItems[I].Fill.Color := C.SurfaceAlt;
      FLabels[I].TextSettings.FontColor := C.Text;
      FLabels[I].TextSettings.Font.Style := [];
    end;
  end;
end;

{ ---------- Construccion de la interfaz ---------- }

procedure TfrmMain.Reg(AObj: TFmxObject; ARole: TThemeRole);
var
  R: TThemedRef;
begin
  R.Obj := AObj;
  R.Role := ARole;
  FThemed.Add(R);
end;

procedure TfrmMain.PaintObj(AObj: TFmxObject; ARole: TThemeRole);
var
  R: TRectangle;
  Col: TAlphaColor;
begin
  if AObj is TRectangle then
  begin
    R := TRectangle(AObj);
    R.Fill.Kind := TBrushKind.Solid;
    R.Stroke.Kind := TBrushKind.None;
    case ARole of
      trBg:         R.Fill.Color := FTheme.Bg;
      trSurfaceAlt: R.Fill.Color := FTheme.SurfaceAlt;
      trAccentFill: R.Fill.Color := FTheme.Accent;
      trClear:      R.Fill.Kind := TBrushKind.None;
      trSurface, trInputBox:
        begin
          if ARole = trSurface then
            R.Fill.Color := FTheme.Surface
          else
            R.Fill.Color := FTheme.InputBg;
          R.Stroke.Kind := TBrushKind.Solid;
          R.Stroke.Color := FTheme.Border;
          R.Stroke.Thickness := 1;
        end;
    end;
    Exit;
  end;

  case ARole of
    trMuted:      Col := FTheme.Muted;
    trAccentText: Col := FTheme.AccentText;
    trAccentInk:  Col := FTheme.Accent;
    trDangerText: Col := FTheme.Danger;
  else
    Col := FTheme.Text;
  end;

  if AObj is TLabel then
    TLabel(AObj).TextSettings.FontColor := Col
  else if AObj is TEdit then
  begin
    TEdit(AObj).TextSettings.FontColor := Col;
    TEdit(AObj).Caret.Color := Col;
  end
  else if AObj is TMemo then
  begin
    TMemo(AObj).TextSettings.FontColor := Col;
    TMemo(AObj).Caret.Color := Col;
  end;
end;

procedure TfrmMain.Place(C: TControl; AAlign: TAlignLayout);
begin
  // FMX ordena los controles con la misma alineacion segun su posicion;
  // un contador creciente garantiza el orden de creacion.
  Inc(FOrder);
  case AAlign of
    TAlignLayout.Top:
      C.Position.Y := 100000 + FOrder;
    TAlignLayout.Left, TAlignLayout.Right:
      C.Position.X := 100000 + FOrder;
  end;
  C.Align := AAlign;
end;

function TfrmMain.NewRect(AParent: TFmxObject; AAlign: TAlignLayout; AHeight: Single;
  ARole: TThemeRole; ARadius: Single; AReg: Boolean): TRectangle;
begin
  Result := TRectangle.Create(AParent);
  Result.Parent := AParent;
  if AHeight > 0 then
    Result.Height := AHeight;
  Result.XRadius := ARadius;
  Result.YRadius := ARadius;
  PaintObj(Result, ARole);
  if AReg then
    Reg(Result, ARole);
  Place(Result, AAlign);
end;

function TfrmMain.NewLabel(AParent: TFmxObject; const AText: string; ASize: Single;
  ARole: TThemeRole; ABold: Boolean; AReg: Boolean): TLabel;
begin
  Result := TLabel.Create(AParent);
  Result.Parent := AParent;
  Result.StyledSettings := [];
  Result.TextSettings.Font.Size := ASize;
  if ABold then
    Result.TextSettings.Font.Style := [TFontStyle.fsBold];
  Result.TextSettings.WordWrap := False;
  Result.HitTest := False;
  Result.Text := AText;
  PaintObj(Result, ARole);
  if AReg then
    Reg(Result, ARole);
end;

function TfrmMain.NewButton(AParent: TFmxObject; const ACaption: string; AKind: TButtonKind;
  const AProc: TProc; AWidth: Single; AAlign: TAlignLayout; AReg: Boolean): TRectangle;
var
  RectRole, TextRole: TThemeRole;
  L: TLabel;
  H: TClickHandler;
begin
  case AKind of
    bkPrimary:    begin RectRole := trAccentFill; TextRole := trAccentText; end;
    bkSecondary:  begin RectRole := trSurfaceAlt; TextRole := trText; end;
    bkDanger:     begin RectRole := trSurfaceAlt; TextRole := trDangerText; end;
    bkLink:       begin RectRole := trClear; TextRole := trAccentInk; end;
  else
    begin RectRole := trClear; TextRole := trDangerText; end;
  end;

  Result := NewRect(AParent, AAlign, 0, RectRole, 10, AReg);
  if AWidth > 0 then
    Result.Width := AWidth;
  Result.Cursor := crHandPoint;
  H := TClickHandler.CreateFor(Result, AProc);
  Result.OnClick := H.Handle;

  L := NewLabel(Result, ACaption, 14, TextRole, AKind <> bkLink, AReg);
  L.Align := TAlignLayout.Client;
  L.TextSettings.HorzAlign := TTextAlign.Center;
  L.TextSettings.VertAlign := TTextAlign.Center;
end;

function TfrmMain.NewInput(AParent: TFmxObject; const APrompt: string; AHeight: Single): TEdit;
var
  Box: TRectangle;
begin
  Box := NewRect(AParent, TAlignLayout.Top, AHeight, trInputBox, 10);
  Box.Margins.Bottom := 8;
  Result := TEdit.Create(Box);
  Result.Parent := Box;
  Result.Align := TAlignLayout.Client;
  Result.Margins.Left := 10;
  Result.Margins.Right := 10;
  Result.Margins.Top := 2;
  Result.Margins.Bottom := 2;
  Result.TextPrompt := APrompt;
  Result.StyledSettings := Result.StyledSettings - [TStyledSetting.FontColor, TStyledSetting.Size];
  Result.TextSettings.Font.Size := 15;
  Result.OnPainting := InputPainting;
  PaintObj(Result, trText);
  Reg(Result, trText);
end;

procedure TfrmMain.InputPainting(Sender: TObject; Canvas: TCanvas; const ARect: TRectF);
begin
  // Se ejecuta hasta encontrar el fondo del estilo y ocultarlo
  if TFmxObject(Sender).Tag = 0 then
    if HideStyleBackground(TFmxObject(Sender)) then
      TFmxObject(Sender).Tag := 1;
end;

function TfrmMain.NewCard(AParent: TFmxObject; AHeight: Single): TRectangle;
begin
  Result := NewRect(AParent, TAlignLayout.Top, AHeight, trSurface, 12);
  Result.Margins.Bottom := 12;
  Result.Padding.Left := 14;
  Result.Padding.Right := 14;
  Result.Padding.Top := 12;
  Result.Padding.Bottom := 12;
end;

function TfrmMain.SegClick(ASeg: TSegmented; AIndex: Integer): TProc;
begin
  // Funcion aparte para que cada boton capture su propio indice
  Result :=
    procedure
    begin
      ASeg.Index := AIndex;
      ASeg.Restyle(FTheme);
      if Assigned(ASeg.FOnChange) then
        ASeg.FOnChange(AIndex);
    end;
end;

function TfrmMain.NavClick(AIndex: Integer): TProc;
begin
  Result :=
    procedure
    begin
      SelectTab(AIndex);
    end;
end;

function TfrmMain.NewSegmented(AParent: TFmxObject; const AOptions: array of string;
  AItemWidth: Single; AIndex: Integer; const AOnChange: TProc<Integer>): TSegmented;
var
  Row: TLayout;
  I: Integer;
  R: TRectangle;
  L: TLabel;
  H: TClickHandler;
begin
  Result := TSegmented.Create;
  Result.Index := AIndex;
  Result.FOnChange := AOnChange;
  FSegs.Add(Result);

  Row := TLayout.Create(AParent);
  Row.Parent := AParent;
  Row.Height := 38;
  Row.Margins.Bottom := 8;
  Place(Row, TAlignLayout.Top);

  for I := 0 to High(AOptions) do
  begin
    R := NewRect(Row, TAlignLayout.Left, 0, trSurfaceAlt, 8, False);
    R.Width := AItemWidth;
    R.Margins.Right := 6;
    R.Cursor := crHandPoint;
    H := TClickHandler.CreateFor(R, SegClick(Result, I));
    R.OnClick := H.Handle;
    L := NewLabel(R, AOptions[I], 13, trText, False, False);
    L.Align := TAlignLayout.Client;
    L.TextSettings.HorzAlign := TTextAlign.Center;
    Result.FItems.Add(R);
    Result.FLabels.Add(L);
  end;
  Result.Restyle(FTheme);
end;

procedure TfrmMain.BuildUI;
var
  I: Integer;
  Tab: TTabItem;
  Page: TRectangle;
  Txt: TLayout;
  Title: TLabel;
  Btn: TRectangle;
  H: TClickHandler;
begin
  Fill.Kind := TBrushKind.Solid;

  { Barra superior }
  FHeader := NewRect(Self, TAlignLayout.Top, 64, trSurface);
  FHeader.Sides := [TSide.Bottom];
  FHeader.Padding.Left := 16;
  FHeader.Padding.Right := 12;

  Btn := NewButton(FHeader, '◐', bkSecondary,
    procedure
    begin
      if FTheme.IsDark then
        SetThemeMode(tmLight)
      else
        SetThemeMode(tmDark);
    end, 44, TAlignLayout.Right);
  Btn.Margins.Top := 10;
  Btn.Margins.Bottom := 10;
  Btn.Hint := 'Cambiar entre modo claro y oscuro';

  Txt := TLayout.Create(FHeader);
  Txt.Parent := FHeader;
  Txt.Align := TAlignLayout.Client;
  Txt.Margins.Top := 10;
  Title := NewLabel(Txt, 'ClipShort', 20, trText, True);
  Title.Height := 26;
  Place(Title, TAlignLayout.Top);
  FHeaderSub := NewLabel(Txt, '', 12, trMuted);
  FHeaderSub.Height := 18;
  Place(FHeaderSub, TAlignLayout.Top);

  { Barra de navegacion inferior }
  FNav := NewRect(Self, TAlignLayout.Bottom, 62, trSurface);
  FNav.Sides := [TSide.Top];
  for I := 0 to 3 do
  begin
    FNavItems[I] := NewRect(FNav, TAlignLayout.Left, 0, trClear);
    FNavItems[I].Width := 100;
    FNavItems[I].Cursor := crHandPoint;
    H := TClickHandler.CreateFor(FNavItems[I], NavClick(I));
    FNavItems[I].OnClick := H.Handle;

    FNavBars[I] := NewRect(FNavItems[I], TAlignLayout.Top, 3, trAccentFill, 2, False);
    FNavBars[I].Margins.Left := 22;
    FNavBars[I].Margins.Right := 22;

    FNavLabels[I] := NewLabel(FNavItems[I], NAV_CAPTIONS[I], 12, trMuted, False, False);
    FNavLabels[I].Align := TAlignLayout.Client;
    FNavLabels[I].TextSettings.HorzAlign := TTextAlign.Center;
  end;

  { Paginas }
  FTabs := TTabControl.Create(Self);
  FTabs.Parent := Self;
  FTabs.Align := TAlignLayout.Client;
  FTabs.TabPosition := TTabPosition.None;
  for I := 0 to 3 do
  begin
    Tab := TTabItem.Create(FTabs);
    Tab.Parent := FTabs;
    Tab.Text := NAV_CAPTIONS[I];
    Page := NewRect(Tab, TAlignLayout.Client, 0, trBg);
    Page.Padding.Left := 16;
    Page.Padding.Right := 16;
    Page.Padding.Top := 14;
    case I of
      0: BuildHistoryPage(Page);
      1: BuildShortcutsPage(Page);
      2: BuildSyncPage(Page);
      3: BuildSettingsPage(Page);
    end;
  end;

  BuildEditor;
  BuildConfirm;
  BuildToast;
end;

procedure TfrmMain.BuildHistoryPage(APage: TFmxObject);
var
  Bar: TLayout;
  Clear: TRectangle;
  HintLbl: TLabel;
begin
  Bar := TLayout.Create(APage);
  Bar.Parent := APage;
  Bar.Height := 44;
  Bar.Margins.Bottom := 4;
  Place(Bar, TAlignLayout.Top);

  Clear := NewButton(Bar, 'Limpiar', bkSecondary,
    procedure
    begin
      ShowConfirm('¿Borrar todo el historial? Los elementos fijados se conservan.', 'Borrar',
        procedure
        begin
          FDB.ClearHistory;
          RequestRefresh;
          ShowToast('Historial borrado');
        end);
    end, 92, TAlignLayout.Right);
  Clear.Margins.Left := 8;

  FHistSearch := NewInput(Bar, 'Buscar en el historial...', 44);
  TControl(FHistSearch.Parent).Align := TAlignLayout.Client;
  TControl(FHistSearch.Parent).Margins.Bottom := 0;
  FHistSearch.OnChangeTracking := HistSearchChange;

  HintLbl := NewLabel(APage, 'Toca un elemento para volver a copiarlo.', 12, trMuted);
  HintLbl.Height := 26;
  Place(HintLbl, TAlignLayout.Top);

  FHistList := TVertScrollBox.Create(APage);
  FHistList.Parent := APage;
  FHistList.Align := TAlignLayout.Client;
end;

procedure TfrmMain.BuildShortcutsPage(APage: TFmxObject);
var
  Bar: TLayout;
  NewBtn: TRectangle;
begin
  Bar := TLayout.Create(APage);
  Bar.Parent := APage;
  Bar.Height := 44;
  Bar.Margins.Bottom := 4;
  Place(Bar, TAlignLayout.Top);

  NewBtn := NewButton(Bar, '+ Nuevo', bkPrimary,
    procedure
    begin
      ShowEditor('', '');
    end, 96, TAlignLayout.Right);
  NewBtn.Margins.Left := 8;

  FScSearch := NewInput(Bar, 'Buscar o escribir abreviatura...', 44);
  TControl(FScSearch.Parent).Align := TAlignLayout.Client;
  TControl(FScSearch.Parent).Margins.Bottom := 0;
  FScSearch.OnChangeTracking := ScSearchChange;
  FScSearch.OnKeyDown := ScSearchKeyDown;

{$IFDEF MSWINDOWS}
  FScHint := NewLabel(APage, 'En cualquier programa: escribe la abreviatura y pulsa Espacio.', 12, trMuted);
{$ELSE}
  FScHint := NewLabel(APage, 'En otras apps: abreviatura + Espacio (actívalo en Ajustes). Aquí: toca uno para copiarlo.', 12, trMuted);
{$ENDIF}
  FScHint.Height := 26;
  Place(FScHint, TAlignLayout.Top);

  FScList := TVertScrollBox.Create(APage);
  FScList.Parent := APage;
  FScList.Align := TAlignLayout.Client;
end;

procedure TfrmMain.BuildSyncPage(APage: TFmxObject);
var
  SB: TVertScrollBox;
  Card: TRectangle;
  L: TLabel;
  Btn: TRectangle;
begin
  SB := TVertScrollBox.Create(APage);
  SB.Parent := APage;
  SB.Align := TAlignLayout.Client;

  // Instrucciones
  Card := NewCard(SB, 168);
  L := NewLabel(Card, 'Cómo sincronizar', 16, trText, True);
  L.Height := 26;
  Place(L, TAlignLayout.Top);
  L := NewLabel(Card,
    '1. Abre ClipShort en tu PC y en tu teléfono.' + sLineBreak +
    '2. Conéctalos a la misma red (Wi-Fi o el hotspot del teléfono).' + sLineBreak +
    '3. Escribe el mismo código en los dos.' + sLineBreak +
    '4. En uno, escribe la IP del otro y pulsa "Sincronizar ahora".', 13, trMuted);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 104;
  Place(L, TAlignLayout.Top);

  // Codigo e IP
  Card := NewCard(SB, 262);
  L := NewLabel(Card, 'Código de emparejamiento', 16, trText, True);
  L.Height := 26;
  Place(L, TAlignLayout.Top);
  FSyncCode := NewInput(Card, 'Mínimo 4 caracteres, igual en ambos', 42);
  FSyncCode.OnChangeTracking := SyncCodeChange;
  L := NewLabel(Card, 'IP del otro dispositivo', 14, trText, True);
  L.Height := 24;
  Place(L, TAlignLayout.Top);
  FSyncTarget := NewInput(Card, 'Ej. 192.168.43.1', 42);
  FSyncTarget.KeyboardType := TVirtualKeyboardType.NumbersAndPunctuation;
  FSyncTarget.OnChangeTracking := SyncTargetChange;
  L := NewLabel(Card, 'Escríbela solo en el dispositivo donde pulses "Sincronizar ahora". ' +
    'La IP del otro aparece abajo, en su propia pantalla.', 11, trMuted);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 30;
  Place(L, TAlignLayout.Top);
  FSyncDevice := NewLabel(Card, '', 12, trMuted, True);
  FSyncDevice.TextSettings.WordWrap := True;
  FSyncDevice.TextSettings.VertAlign := TTextAlign.Leading;
  FSyncDevice.Height := 36;
  Place(FSyncDevice, TAlignLayout.Top);

  // Boton
  Btn := NewButton(SB, 'Sincronizar ahora', bkPrimary,
    procedure
    begin
      if Assigned(FSync) then
        FSync.SyncNow
      else
        AddSyncLog('La sincronización no está disponible en este dispositivo.');
    end, 0, TAlignLayout.Top);
  Btn.Height := 48;
  Btn.Margins.Bottom := 12;

  // Estado
  Card := NewCard(SB, 236);
  L := NewLabel(Card, 'Estado', 16, trText, True);
  L.Height := 26;
  Place(L, TAlignLayout.Top);
  FSyncLast := NewLabel(Card, '', 12, trMuted);
  FSyncLast.Height := 20;
  Place(FSyncLast, TAlignLayout.Top);
  FSyncLog := NewLabel(Card, 'Sin actividad.', 12, trText);
  FSyncLog.TextSettings.WordWrap := True;
  FSyncLog.TextSettings.VertAlign := TTextAlign.Leading;
  FSyncLog.Height := 160;
  Place(FSyncLog, TAlignLayout.Top);
end;

procedure TfrmMain.BuildSettingsPage(APage: TFmxObject);
var
  SB: TVertScrollBox;
  Card: TRectangle;
  L: TLabel;
  Row: TLayout;
  B: TRectangle;
  Idx: Integer;
begin
  SB := TVertScrollBox.Create(APage);
  SB.Parent := APage;
  SB.Align := TAlignLayout.Client;

  { Tema }
  Card := NewCard(SB, 100);
  L := NewLabel(Card, 'Tema', 16, trText, True);
  L.Height := 28;
  Place(L, TAlignLayout.Top);
  FThemeSeg := NewSegmented(Card, ['Claro', 'Oscuro', 'Sistema'], 92, Ord(FThemeMode),
    procedure(I: Integer)
    begin
      SetThemeMode(TThemeMode(I));
    end);

{$IFDEF MSWINDOWS}
  { Autocompletado global }
  Card := NewCard(SB, 214);
  L := NewLabel(Card, 'Autocompletado en Windows', 16, trText, True);
  L.Height := 28;
  Place(L, TAlignLayout.Top);
  L := NewLabel(Card, 'Expandir abreviaturas en cualquier programa', 13, trMuted);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  if FDB.GetSetting('expansion', '1') = '1' then Idx := 0 else Idx := 1;
  NewSegmented(Card, ['Activado', 'Desactivado'], 116, Idx,
    procedure(I: Integer)
    begin
      if I = 0 then FDB.SetSetting('expansion', '1') else FDB.SetSetting('expansion', '0');
      FWin.SetExpansionEnabled(I = 0);
    end);
  L := NewLabel(Card, 'Tecla que activa la expansión', 13, trMuted);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  Idx := StrToIntDef(FDB.GetSetting('disparador', '0'), 0);
  NewSegmented(Card, ['Espacio', 'Tab', 'Ambas'], 92, Idx,
    procedure(I: Integer)
    begin
      FDB.SetSetting('disparador', I.ToString);
      FWin.Trigger := TTrigger(I);
    end);

  { Ventana }
  Card := NewCard(SB, 206);
  L := NewLabel(Card, 'Windows', 16, trText, True);
  L.Height := 28;
  Place(L, TAlignLayout.Top);
  L := NewLabel(Card, 'Al cerrar la ventana', 13, trMuted);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  if FDB.GetSetting('bandeja', '1') = '1' then Idx := 0 else Idx := 1;
  NewSegmented(Card, ['Ir a la bandeja', 'Salir'], 130, Idx,
    procedure(I: Integer)
    begin
      if I = 0 then FDB.SetSetting('bandeja', '1') else FDB.SetSetting('bandeja', '0');
    end);
  L := NewLabel(Card, 'Iniciar con Windows (minimizado)', 13, trMuted);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  if GetRunAtStartup then Idx := 0 else Idx := 1;
  NewSegmented(Card, ['Sí', 'No'], 80, Idx,
    procedure(I: Integer)
    begin
      SetRunAtStartup(I = 0);
    end);
{$ENDIF}

{$IFDEF ANDROID}
  { Autocompletado en otras apps }
  Card := NewCard(SB, 236);
  L := NewLabel(Card, 'Autocompletado en otras apps', 16, trText, True);
  L.Height := 28;
  Place(L, TAlignLayout.Top);
  FAccStatus := NewLabel(Card, '', 14, trAccentInk, True);
  FAccStatus.Height := 24;
  Place(FAccStatus, TAlignLayout.Top);
  L := NewLabel(Card, 'Escribe una abreviatura y un espacio en cualquier app y se reemplaza ' +
    'por su texto. Actívalo una vez en Accesibilidad > ClipShort. Si el interruptor sale ' +
    'en gris: Información de la app > menú ⋮ > Permitir ajustes restringidos.', 12, trMuted);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 86;
  Place(L, TAlignLayout.Top);
  Row := TLayout.Create(Card);
  Row.Parent := Card;
  Row.Height := 40;
  Place(Row, TAlignLayout.Top);
  NewButton(Row, 'Abrir ajustes de accesibilidad', bkPrimary,
    procedure
    begin
      OpenAccessibilitySettings;
    end, 260, TAlignLayout.Left);
{$ENDIF}

  { Historial }
  Card := NewCard(SB, 156);
  L := NewLabel(Card, 'Historial', 16, trText, True);
  L.Height := 28;
  Place(L, TAlignLayout.Top);
  L := NewLabel(Card, 'Elementos que se guardan (sin contar los fijados)', 13, trMuted);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  case HistLimit of
    50: Idx := 0;
    200: Idx := 2;
    500: Idx := 3;
  else
    Idx := 1;
  end;
  NewSegmented(Card, ['50', '100', '200', '500'], 64, Idx,
    procedure(I: Integer)
    const
      LIMITS: array[0..3] of Integer = (50, 100, 200, 500);
    begin
      FDB.SetSetting('hist_limite', LIMITS[I].ToString);
    end);
  Row := TLayout.Create(Card);
  Row.Parent := Card;
  Row.Height := 36;
  Place(Row, TAlignLayout.Top);
  B := NewButton(Row, 'Borrar historial', bkDanger,
    procedure
    begin
      ShowConfirm('¿Borrar todo el historial? Los elementos fijados se conservan.', 'Borrar',
        procedure
        begin
          FDB.ClearHistory;
          RequestRefresh;
          ShowToast('Historial borrado');
        end);
    end, 160, TAlignLayout.Left);

  { Copia de seguridad }
  Card := NewCard(SB, 150);
  L := NewLabel(Card, 'Copia de seguridad', 16, trText, True);
  L.Height := 28;
  Place(L, TAlignLayout.Top);
{$IFDEF MSWINDOWS}
  L := NewLabel(Card, 'Guarda o carga tus shortcuts en un archivo JSON. ' +
    'Al importar se combinan con los que ya tienes.', 13, trMuted);
{$ELSE}
  L := NewLabel(Card, 'Exportar abre el menú Compartir (correo, Drive, etc.). ' +
    'Importar lee el JSON que tengas copiado en el portapapeles.', 13, trMuted);
{$ENDIF}
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 40;
  Place(L, TAlignLayout.Top);
  Row := TLayout.Create(Card);
  Row.Parent := Card;
  Row.Height := 36;
  Place(Row, TAlignLayout.Top);
  B := NewButton(Row, 'Exportar', bkSecondary,
    procedure
    begin
      ExportShortcuts;
    end, 120, TAlignLayout.Left);
  B.Margins.Right := 8;
  NewButton(Row, 'Importar', bkSecondary,
    procedure
    begin
      ImportShortcuts;
    end, 120, TAlignLayout.Left);

  { Acerca de }
  Card := NewCard(SB, 92);
  L := NewLabel(Card, 'ClipShort 1.0', 16, trText, True);
  L.Height := 26;
  Place(L, TAlignLayout.Top);
  L := NewLabel(Card, 'Base de datos: ' + FDB.FileName, 11, trMuted);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 32;
  Place(L, TAlignLayout.Top);
end;

procedure TfrmMain.BuildEditor;
var
  L: TLabel;
  Box: TRectangle;
  Buttons: TLayout;
begin
  FOverlay := TRectangle.Create(Self);
  FOverlay.Parent := Self;
  FOverlay.Align := TAlignLayout.Contents;
  FOverlay.Fill.Kind := TBrushKind.Solid;
  FOverlay.Fill.Color := $99000000;
  FOverlay.Stroke.Kind := TBrushKind.None;
  FOverlay.Visible := False;

  FEditCard := NewRect(FOverlay, TAlignLayout.Top, 512, trSurface, 16);
  FEditCard.Padding.Left := 16;
  FEditCard.Padding.Right := 16;
  FEditCard.Padding.Top := 14;
  FEditCard.Padding.Bottom := 14;

  FEdTitle := NewLabel(FEditCard, 'Nuevo shortcut', 18, trText, True);
  FEdTitle.Height := 32;
  Place(FEdTitle, TAlignLayout.Top);

  L := NewLabel(FEditCard, 'Abreviatura', 13, trMuted, True);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  FEdAbbr := NewInput(FEditCard, 'Ej. ;dir', 42);
  L := NewLabel(FEditCard, 'Sin espacios. Un prefijo como ; o / evita que se active por accidente.', 11, trMuted);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 30;
  Place(L, TAlignLayout.Top);

  L := NewLabel(FEditCard, 'Categoría (opcional)', 13, trMuted, True);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  FEdCat := NewInput(FEditCard, 'Ej. Trabajo, Escuela', 42);

  L := NewLabel(FEditCard, 'Texto que se insertará', 13, trMuted, True);
  L.Height := 22;
  Place(L, TAlignLayout.Top);
  Box := NewRect(FEditCard, TAlignLayout.Top, 140, trInputBox, 10);
  FEdText := TMemo.Create(Box);
  FEdText.Parent := Box;
  FEdText.Align := TAlignLayout.Client;
  FEdText.Margins.Left := 6;
  FEdText.Margins.Right := 6;
  FEdText.Margins.Top := 6;
  FEdText.Margins.Bottom := 6;
  FEdText.TextSettings.WordWrap := True;
  FEdText.StyledSettings := FEdText.StyledSettings - [TStyledSetting.FontColor, TStyledSetting.Size];
  FEdText.TextSettings.Font.Size := 15;
  FEdText.OnPainting := InputPainting;
  PaintObj(FEdText, trText);
  Reg(FEdText, trText);

  FEdError := NewLabel(FEditCard, '', 12, trDangerText);
  FEdError.Height := 26;
  Place(FEdError, TAlignLayout.Top);

  Buttons := TLayout.Create(FEditCard);
  Buttons.Parent := FEditCard;
  Buttons.Height := 44;
  Place(Buttons, TAlignLayout.Top);
  NewButton(Buttons, 'Cancelar', bkSecondary,
    procedure
    begin
      HideEditor;
    end, 110, TAlignLayout.Right).Margins.Right := 8;
  NewButton(Buttons, 'Guardar', bkPrimary,
    procedure
    begin
      SaveEditor;
    end, 120, TAlignLayout.Right);
end;

procedure TfrmMain.BuildConfirm;
var
  Buttons: TLayout;
  Ok: TRectangle;
begin
  FConfirm := TRectangle.Create(Self);
  FConfirm.Parent := Self;
  FConfirm.Align := TAlignLayout.Contents;
  FConfirm.Fill.Kind := TBrushKind.Solid;
  FConfirm.Fill.Color := $99000000;
  FConfirm.Stroke.Kind := TBrushKind.None;
  FConfirm.Visible := False;

  FConfirmCard := NewRect(FConfirm, TAlignLayout.Top, 170, trSurface, 16);
  FConfirmCard.Padding.Left := 18;
  FConfirmCard.Padding.Right := 18;
  FConfirmCard.Padding.Top := 16;
  FConfirmCard.Padding.Bottom := 14;

  FConfirmMsg := NewLabel(FConfirmCard, '', 15, trText);
  FConfirmMsg.TextSettings.WordWrap := True;
  FConfirmMsg.TextSettings.VertAlign := TTextAlign.Leading;
  FConfirmMsg.Height := 82;
  Place(FConfirmMsg, TAlignLayout.Top);

  Buttons := TLayout.Create(FConfirmCard);
  Buttons.Parent := FConfirmCard;
  Buttons.Height := 44;
  Place(Buttons, TAlignLayout.Top);
  NewButton(Buttons, 'Cancelar', bkSecondary,
    procedure
    begin
      HideConfirm;
    end, 110, TAlignLayout.Right).Margins.Right := 8;
  Ok := NewButton(Buttons, 'Aceptar', bkPrimary,
    procedure
    var
      P: TProc;
    begin
      P := FConfirmProc;
      HideConfirm;
      if Assigned(P) then
        P();
    end, 120, TAlignLayout.Right);
  FConfirmOkLabel := TLabel(Ok.Children[Ok.ChildrenCount - 1]);
end;

procedure TfrmMain.BuildToast;
begin
  FToast := TRectangle.Create(Self);
  FToast.Parent := Self;
  FToast.Height := 42;
  FToast.XRadius := 21;
  FToast.YRadius := 21;
  FToast.Fill.Kind := TBrushKind.Solid;
  FToast.Stroke.Kind := TBrushKind.None;
  FToast.HitTest := False;
  FToast.Visible := False;
  FToastLabel := NewLabel(FToast, '', 14, trText, True, False);
  FToastLabel.Align := TAlignLayout.Client;
  FToastLabel.TextSettings.HorzAlign := TTextAlign.Center;

  FToastTimer := TTimer.Create(Self);
  FToastTimer.Enabled := False;
  FToastTimer.Interval := 1800;
  FToastTimer.OnTimer := ToastTimerTick;
end;

procedure TfrmMain.LayoutNav;
var
  I: Integer;
  W: Single;
begin
  if (FNav = nil) or (FNav.Width <= 0) then
    Exit;
  W := FNav.Width / 4;
  for I := 0 to 3 do
    FNavItems[I].Width := W;
end;

procedure TfrmMain.LayoutOverlays;
var
  M: Single;
begin
  if FEditCard = nil then
    Exit;
  M := Max(16.0, (ClientWidth - 480) / 2);
  FEditCard.Margins.Left := M;
  FEditCard.Margins.Right := M;
  FEditCard.Margins.Top := IfThen(ClientHeight > 720, 60, 16);
  M := Max(16.0, (ClientWidth - 420) / 2);
  FConfirmCard.Margins.Left := M;
  FConfirmCard.Margins.Right := M;
  FConfirmCard.Margins.Top := Max(16.0, ClientHeight / 3 - 85);
end;

{ ---------- Navegacion y tema ---------- }

procedure TfrmMain.SelectTab(AIndex: Integer);
begin
  FTabs.TabIndex := AIndex;
  FHeaderSub.Text := NAV_SUBTITLES[AIndex];
  UpdateNav;
  case AIndex of
    0: RefreshHistory;
    1: RefreshShortcuts;
    2: UpdateDeviceInfo;
    3: UpdateAccessibilityStatus;
  end;
end;

procedure TfrmMain.UpdateNav;
var
  I: Integer;
  Sel: Boolean;
begin
  for I := 0 to 3 do
  begin
    Sel := FTabs.TabIndex = I;
    FNavBars[I].Visible := Sel;
    FNavBars[I].Fill.Color := FTheme.Accent;
    if Sel then
    begin
      FNavLabels[I].TextSettings.FontColor := FTheme.Accent;
      FNavLabels[I].TextSettings.Font.Style := [TFontStyle.fsBold];
    end
    else
    begin
      FNavLabels[I].TextSettings.FontColor := FTheme.Muted;
      FNavLabels[I].TextSettings.Font.Style := [];
    end;
  end;
end;

procedure TfrmMain.ApplyTheme;
var
  Ref: TThemedRef;
  Seg: TSegmented;
  Dark: Boolean;
begin
  case FThemeMode of
    tmLight: Dark := False;
    tmDark:  Dark := True;
  else
    Dark := SystemIsDark;
  end;
  if Dark then
    FTheme := DarkTheme
  else
    FTheme := LightTheme;

  Fill.Color := FTheme.Bg;
  for Ref in FThemed do
    PaintObj(Ref.Obj, Ref.Role);
  for Seg in FSegs do
    Seg.Restyle(FTheme);
  UpdateNav;
  ApplyNativeTitleBar(Self, Dark);
  // Las filas de las listas se crean con los colores actuales
  RefreshHistory;
  RefreshShortcuts;
end;

procedure TfrmMain.SetThemeMode(AMode: TThemeMode);
begin
  FThemeMode := AMode;
  FDB.SetSetting('tema', ThemeModeToStr(AMode));
  if FThemeSeg <> nil then
  begin
    FThemeSeg.Index := Ord(AMode);
    FThemeSeg.Restyle(FTheme);
  end;
  ApplyTheme;
end;

{ ---------- Listas ---------- }

procedure TfrmMain.ClearList(AList: TVertScrollBox);
var
  I: Integer;
begin
  for I := AList.Content.ChildrenCount - 1 downto 0 do
    AList.Content.Children[I].Free;
end;

procedure TfrmMain.RequestRefresh;
begin
  // Se aplaza para no destruir el boton cuyo OnClick se esta ejecutando
  TThread.ForceQueue(nil,
    procedure
    begin
      RefreshHistory;
      RefreshShortcuts;
    end);
end;

procedure TfrmMain.RefreshHistory;
var
  Items: TArray<THistItem>;
  It: THistItem;
  L: TLabel;
begin
  if FHistList = nil then
    Exit;
  FHistList.BeginUpdate;
  try
    ClearList(FHistList);
    Items := FDB.ListHistory(FHistSearch.Text);
    if Length(Items) = 0 then
    begin
      if Trim(FHistSearch.Text) = '' then
        L := NewLabel(FHistList, 'Todavía no hay nada. Copia un texto en cualquier lugar y aparecerá aquí.', 14, trMuted, False, False)
      else
        L := NewLabel(FHistList, 'Sin resultados.', 14, trMuted, False, False);
      L.TextSettings.WordWrap := True;
      L.TextSettings.HorzAlign := TTextAlign.Center;
      L.Height := 80;
      Place(L, TAlignLayout.Top);
    end;
    for It in Items do
      AddHistoryRow(It);
  finally
    FHistList.EndUpdate;
  end;
end;

procedure TfrmMain.AddHistoryRow(const AItem: THistItem);
var
  Row: TRectangle;
  L: TLabel;
  Actions: TLayout;
  H: TClickHandler;
  Id: Int64;
  Txt, Meta: string;
begin
  Id := AItem.Id;
  Txt := AItem.Contenido;

  Row := NewRect(FHistList, TAlignLayout.Top, 112, trSurface, 12, False);
  Row.Margins.Bottom := 8;
  Row.ClipChildren := True;
  Row.Cursor := crHandPoint;
  H := TClickHandler.CreateFor(Row,
    procedure
    begin
      CopyText(Txt, '');
    end);
  Row.OnClick := H.Handle;

  L := NewLabel(Row, Preview(Txt, 120), 14, trText, False, False);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 40;
  L.Margins.Left := 12;
  L.Margins.Right := 12;
  L.Margins.Top := 10;
  Place(L, TAlignLayout.Top);

  Meta := FriendlyDate(AItem.Fecha);
  if AItem.Fijado then
    Meta := 'Fijado  -  ' + Meta;
  L := NewLabel(Row, Meta, 11, trMuted, AItem.Fijado, False);
  L.Height := 18;
  L.Margins.Left := 12;
  L.Margins.Top := 2;
  Place(L, TAlignLayout.Top);

  Actions := TLayout.Create(Row);
  Actions.Parent := Row;
  Actions.Height := 34;
  Actions.Margins.Left := 4;
  Actions.Margins.Right := 4;
  Actions.Margins.Bottom := 4;
  Actions.Align := TAlignLayout.Bottom;

  NewButton(Actions, 'Copiar', bkLink,
    procedure
    begin
      CopyText(Txt, '');
    end, 64, TAlignLayout.Left, False);
  NewButton(Actions, IfStr(AItem.Fijado, 'Desfijar', 'Fijar'), bkLink,
    procedure
    begin
      FDB.TogglePin(Id);
      RequestRefresh;
    end, 72, TAlignLayout.Left, False);
  NewButton(Actions, '+ Shortcut', bkLink,
    procedure
    begin
      ShowEditor('', Txt);
    end, 92, TAlignLayout.Left, False);
  NewButton(Actions, 'Borrar', bkLinkDanger,
    procedure
    begin
      FDB.DeleteHistory(Id);
      RequestRefresh;
    end, 64, TAlignLayout.Right, False);
end;

procedure TfrmMain.RefreshShortcuts;
var
  Items: TArray<TShortcut>;
  S: TShortcut;
  L: TLabel;
begin
  if FScList = nil then
    Exit;
  FScList.BeginUpdate;
  try
    ClearList(FScList);
    Items := FDB.ListShortcuts(FScSearch.Text);
    FFirstShortcutUuid := '';
    FFirstShortcutText := '';
    if Length(Items) > 0 then
    begin
      FFirstShortcutUuid := Items[0].Uuid;
      FFirstShortcutText := Items[0].Texto;
    end
    else
    begin
      if Trim(FScSearch.Text) = '' then
        L := NewLabel(FScList, 'Aún no tienes shortcuts. Pulsa "+ Nuevo" para crear el primero.', 14, trMuted, False, False)
      else
        L := NewLabel(FScList, 'Ningún shortcut coincide con la búsqueda.', 14, trMuted, False, False);
      L.TextSettings.WordWrap := True;
      L.TextSettings.HorzAlign := TTextAlign.Center;
      L.Height := 80;
      Place(L, TAlignLayout.Top);
    end;
    for S in Items do
      AddShortcutRow(S);
  finally
    FScList.EndUpdate;
  end;
end;

procedure TfrmMain.AddShortcutRow(const S: TShortcut);
var
  Row, Chip: TRectangle;
  Line, Actions: TLayout;
  L: TLabel;
  H: TClickHandler;
  Uuid, Txt, Abbr: string;
begin
  Uuid := S.Uuid;
  Txt := S.Texto;
  Abbr := S.Abreviatura;

  Row := NewRect(FScList, TAlignLayout.Top, 120, trSurface, 12, False);
  Row.Margins.Bottom := 8;
  Row.ClipChildren := True;
  Row.Cursor := crHandPoint;
  H := TClickHandler.CreateFor(Row,
    procedure
    begin
      CopyText(Txt, Uuid);
    end);
  Row.OnClick := H.Handle;

  Line := TLayout.Create(Row);
  Line.Parent := Row;
  Line.Height := 26;
  Line.HitTest := False;
  Line.Margins.Left := 12;
  Line.Margins.Right := 12;
  Line.Margins.Top := 10;
  Place(Line, TAlignLayout.Top);

  Chip := NewRect(Line, TAlignLayout.Left, 0, trAccentFill, 6, False);
  Chip.Width := Min(180.0, Length(Abbr) * 8.5 + 20);
  Chip.HitTest := False;
  L := NewLabel(Chip, Abbr, 13, trAccentText, True, False);
  L.Align := TAlignLayout.Client;
  L.TextSettings.HorzAlign := TTextAlign.Center;

  L := NewLabel(Line, 'Usado ' + S.Usos.ToString + IfStr(S.Usos = 1, ' vez', ' veces'), 11, trMuted, False, False);
  L.Width := 96;
  L.TextSettings.HorzAlign := TTextAlign.Trailing;
  Place(L, TAlignLayout.Right);

  if S.Categoria <> '' then
  begin
    L := NewLabel(Line, S.Categoria, 12, trMuted, False, False);
    L.Margins.Left := 8;
    Place(L, TAlignLayout.Client);
  end;

  L := NewLabel(Row, Preview(Txt, 110), 14, trText, False, False);
  L.TextSettings.WordWrap := True;
  L.TextSettings.VertAlign := TTextAlign.Leading;
  L.Height := 40;
  L.Margins.Left := 12;
  L.Margins.Right := 12;
  L.Margins.Top := 8;
  Place(L, TAlignLayout.Top);

  Actions := TLayout.Create(Row);
  Actions.Parent := Row;
  Actions.Height := 34;
  Actions.Margins.Left := 4;
  Actions.Margins.Right := 4;
  Actions.Margins.Bottom := 4;
  Actions.Align := TAlignLayout.Bottom;

  NewButton(Actions, 'Copiar', bkLink,
    procedure
    begin
      CopyText(Txt, Uuid);
    end, 64, TAlignLayout.Left, False);
  NewButton(Actions, 'Editar', bkLink,
    procedure
    begin
      ShowEditor(Uuid, '');
    end, 64, TAlignLayout.Left, False);
  NewButton(Actions, 'Borrar', bkLinkDanger,
    procedure
    begin
      ShowConfirm('¿Eliminar el shortcut "' + Abbr + '"? También se eliminará en los ' +
        'dispositivos con los que sincronices.', 'Eliminar',
        procedure
        begin
          FDB.DeleteShortcut(Uuid);
          ReloadExpansions;
          RequestRefresh;
          ShowToast('Shortcut eliminado');
        end);
    end, 64, TAlignLayout.Right, False);
end;

procedure TfrmMain.HistSearchChange(Sender: TObject);
begin
  RefreshHistory;
end;

procedure TfrmMain.ScSearchChange(Sender: TObject);
begin
  RefreshShortcuts;
end;

procedure TfrmMain.ScSearchKeyDown(Sender: TObject; var Key: Word; var KeyChar: Char;
  Shift: TShiftState);
begin
  // Enter: copiar el primer resultado (autocompletado dentro de la app)
  if (Key = vkReturn) and (FFirstShortcutUuid <> '') then
  begin
    Key := 0;
    CopyText(FFirstShortcutText, FFirstShortcutUuid);
  end;
end;

procedure TfrmMain.SyncTargetChange(Sender: TObject);
begin
  FDB.SetSetting('sync_ip', Trim(FSyncTarget.Text));
  if Assigned(FSync) then
    FSync.Target := Trim(FSyncTarget.Text);
end;

procedure TfrmMain.UpdateDeviceInfo;
var
  Ips: string;
begin
  // La IP cambia al pasar de una red a otra, por eso se lee cada vez
  Ips := LocalIPs;
  if Ips = '' then
    Ips := 'no disponible';
  FSyncDevice.Text := 'Este dispositivo: ' + DeviceName + sLineBreak +
    'Su IP: ' + Ips + '  (puerto ' + IntToStr(SYNC_PORT) + ')';
end;

procedure TfrmMain.SyncCodeChange(Sender: TObject);
begin
  FDB.SetSetting('sync_codigo', FSyncCode.Text);
  if Assigned(FSync) then
    FSync.SetPassword(FSyncCode.Text);
end;

{ ---------- Acciones ---------- }

function TfrmMain.HistLimit: Integer;
begin
  Result := StrToIntDef(FDB.GetSetting('hist_limite', '100'), 100);
end;

procedure TfrmMain.CopyText(const AText, AShortcutUuid: string);
begin
  FLastClip := AText;
  SetClipText(AText);
  FDB.AddHistory(AText, HistLimit);
  if AShortcutUuid <> '' then
    FDB.IncUsage(AShortcutUuid);
  ShowToast('Copiado al portapapeles');
  RequestRefresh;
end;

procedure TfrmMain.CheckClipboard;
var
  S: string;
begin
  S := GetClipText;
  if (S = '') or (S = FLastClip) or (Length(S) > 100000) then
    Exit;
  FLastClip := S;
  FDB.AddHistory(S, HistLimit);
  if FTabs.TabIndex = 0 then
    RefreshHistory;
end;

procedure TfrmMain.ClipTimerTick(Sender: TObject);
begin
  CheckClipboard;
end;

procedure TfrmMain.ToastTimerTick(Sender: TObject);
begin
  FToastTimer.Enabled := False;
  FToast.Visible := False;
end;

procedure TfrmMain.ShowToast(const AText: string);
begin
  FToastLabel.Text := AText;
  FToast.Fill.Color := FTheme.Text;
  FToastLabel.TextSettings.FontColor := FTheme.Bg;
  FToast.Width := Min(340, ClientWidth - 32);
  FToast.Position.X := (ClientWidth - FToast.Width) / 2;
  FToast.Position.Y := ClientHeight - FNav.Height - FToast.Height - 16;
  FToast.Visible := True;
  FToast.BringToFront;
  FToastTimer.Enabled := False;
  FToastTimer.Enabled := True;
end;

procedure TfrmMain.ShowEditor(const AUuid, APrefill: string);
var
  S: TShortcut;
begin
  FEditingUuid := '';
  FEdAbbr.Text := '';
  FEdCat.Text := '';
  FEdText.Text := APrefill;
  FEdError.Text := '';
  FEdTitle.Text := 'Nuevo shortcut';
  if (AUuid <> '') and FDB.GetShortcut(AUuid, S) then
  begin
    FEditingUuid := S.Uuid;
    FEdAbbr.Text := S.Abreviatura;
    FEdCat.Text := S.Categoria;
    FEdText.Text := S.Texto;
    FEdTitle.Text := 'Editar shortcut';
  end;
  LayoutOverlays;
  FOverlay.Visible := True;
  FOverlay.BringToFront;
  FEdAbbr.SetFocus;
end;

procedure TfrmMain.HideEditor;
begin
  FOverlay.Visible := False;
  Focused := nil;
end;

procedure TfrmMain.SaveEditor;
var
  S: TShortcut;
begin
  S.Uuid := FEditingUuid;
  S.Abreviatura := Trim(FEdAbbr.Text);
  S.Categoria := Trim(FEdCat.Text);
  S.Texto := FEdText.Text;
  S.Usos := 0;

  if S.Abreviatura = '' then
    FEdError.Text := 'Escribe una abreviatura.'
  else if S.Abreviatura.Contains(' ') then
    FEdError.Text := 'La abreviatura no puede tener espacios.'
  else if Length(S.Abreviatura) < 2 then
    FEdError.Text := 'Usa al menos 2 caracteres.'
  else if Trim(S.Texto) = '' then
    FEdError.Text := 'Escribe el texto del shortcut.'
  else if FDB.AbbrevInUse(S.Abreviatura, FEditingUuid) then
    FEdError.Text := 'Ya existe un shortcut con esa abreviatura.'
  else
  begin
    FDB.SaveShortcut(S);
    HideEditor;
    ReloadExpansions;
    RequestRefresh;
    ShowToast('Shortcut guardado');
    if FTabs.TabIndex <> 1 then
      SelectTab(1);
  end;
end;

procedure TfrmMain.ShowConfirm(const AMessage, AOkCaption: string; const AProc: TProc);
begin
  FConfirmMsg.Text := AMessage;
  FConfirmOkLabel.Text := AOkCaption;
  FConfirmProc := AProc;
  LayoutOverlays;
  FConfirm.Visible := True;
  FConfirm.BringToFront;
end;

procedure TfrmMain.HideConfirm;
begin
  FConfirm.Visible := False;
  FConfirmProc := nil;
end;

procedure TfrmMain.ReloadExpansions;
begin
{$IFDEF MSWINDOWS}
  if Assigned(FWin) then
    FWin.SetShortcuts(FDB.ActiveShortcuts);
{$ENDIF}
{$IFDEF ANDROID}
  // Lista que lee el servicio de accesibilidad
  WriteExpansionFile(FDB.ActiveShortcuts);
{$ENDIF}
end;

procedure TfrmMain.ImportUsage;
var
  Uuid: string;
  Any: Boolean;
begin
  // Usos registrados por el servicio de accesibilidad
  Any := False;
  for Uuid in TakeUsageLog do
  begin
    FDB.IncUsage(Uuid);
    Any := True;
  end;
  if Any and (FTabs.TabIndex = 1) then
    RefreshShortcuts;
end;

procedure TfrmMain.UpdateAccessibilityStatus;
begin
  if FAccStatus = nil then
    Exit;
  if AccessibilityEnabled then
    FAccStatus.Text := 'Estado: activado'
  else
    FAccStatus.Text := 'Estado: desactivado';
end;

procedure TfrmMain.AddSyncLog(const AText: string);
begin
  FSyncLines.Add(AText);
  while FSyncLines.Count > 8 do
    FSyncLines.Delete(0);
  FSyncLog.Text := Trim(FSyncLines.Text);
end;

procedure TfrmMain.ExportShortcuts;
{$IFDEF MSWINDOWS}
var
  D: TSaveDialog;
begin
  D := TSaveDialog.Create(nil);
  try
    D.Filter := 'Archivo JSON (*.json)|*.json';
    D.DefaultExt := 'json';
    D.FileName := 'clipshort-shortcuts.json';
    if D.Execute then
    begin
      TFile.WriteAllText(D.FileName, FDB.ShortcutsToJSON, TEncoding.UTF8);
      ShowToast('Shortcuts exportados');
    end;
  finally
    D.Free;
  end;
end;
{$ELSE}
begin
  ShareText('Exportar shortcuts de ClipShort', FDB.ShortcutsToJSON);
end;
{$ENDIF}

procedure TfrmMain.ImportShortcuts;
var
  Json: string;
  N: Integer;
{$IFDEF MSWINDOWS}
  D: TOpenDialog;
{$ENDIF}
begin
  Json := '';
{$IFDEF MSWINDOWS}
  D := TOpenDialog.Create(nil);
  try
    D.Filter := 'Archivo JSON (*.json)|*.json';
    if D.Execute then
      Json := TFile.ReadAllText(D.FileName, TEncoding.UTF8);
  finally
    D.Free;
  end;
  if Json = '' then
    Exit;
{$ELSE}
  Json := Trim(GetClipText);
  if not Json.StartsWith('[') then
  begin
    ShowToast('Copia primero el JSON exportado');
    Exit;
  end;
{$ENDIF}
  try
    N := FDB.MergeJSON(Json);
    ReloadExpansions;
    RequestRefresh;
    ShowToast(N.ToString + ' shortcut(s) importado(s)');
  except
    on E: Exception do
      ShowToast('No se pudo importar: ' + E.Message);
  end;
end;

function TfrmMain.AppEvent(AAppEvent: TApplicationEvent; AContext: TObject): Boolean;
begin
  Result := True;
  case AAppEvent of
    TApplicationEvent.BecameActive:
      begin
{$IFDEF ANDROID}
        FClipTimer.Enabled := True;
        CheckClipboard;
        ImportUsage;
        UpdateAccessibilityStatus;
{$ENDIF}
        if (FThemeMode = tmSystem) and (SystemIsDark <> FTheme.IsDark) then
          ApplyTheme;
      end;
    TApplicationEvent.WillBecomeInactive, TApplicationEvent.EnteredBackground:
      FClipTimer.Enabled := False;
  end;
end;

{ ---------- Eventos del formulario ---------- }

procedure TfrmMain.FormCreate(Sender: TObject);
var
  AppSvc: IFMXApplicationEventService;
begin
  FThemed := TList<TThemedRef>.Create;
  FSegs := TObjectList<TSegmented>.Create(True);
  FSyncLines := TStringList.Create;
  FStartHidden := FindCmdLineSwitch('min', ['/', '-'], True);

  FDB := TClipDB.Create(TClipDB.DefaultPath);
  FThemeMode := StrToThemeMode(FDB.GetSetting('tema', 'sistema'));
  if (FThemeMode = tmDark) or ((FThemeMode = tmSystem) and SystemIsDark) then
    FTheme := DarkTheme
  else
    FTheme := LightTheme;

{$IFDEF MSWINDOWS}
  FWin := TWinIntegration.Create;
{$ENDIF}

  BuildUI;

  FSyncCode.Text := FDB.GetSetting('sync_codigo', '');
  FSyncTarget.Text := FDB.GetSetting('sync_ip', '');
  FSyncLast.Text := 'Última sincronización: ' + FDB.GetSetting('ultima_sync', 'nunca');
  try
    FSync := TSyncService.Create(FDB, FSyncCode.Text, FSyncTarget.Text);
    FSync.OnLog :=
      procedure(S: string)
      begin
        AddSyncLog(S);
      end;
    AddSyncLog(FSync.ServerStatus);
    FSync.OnDataChanged :=
      procedure(N: Integer)
      var
        Stamp: string;
      begin
        Stamp := FormatDateTime('dd"/"mm"/"yyyy hh:nn', Now);
        FDB.SetSetting('ultima_sync', Stamp);
        FSyncLast.Text := 'Última sincronización: ' + Stamp;
        ReloadExpansions;
        RefreshShortcuts;
      end;
  except
    on E: Exception do
    begin
      FSync := nil;
      AddSyncLog('No se pudo iniciar la sincronización: ' + E.Message);
    end;
  end;

{$IFDEF MSWINDOWS}
  FWin.Trigger := TTrigger(StrToIntDef(FDB.GetSetting('disparador', '0'), 0));
  FWin.SetExpansionEnabled(FDB.GetSetting('expansion', '1') = '1');
  FWin.OnClipboardChanged :=
    procedure
    begin
      CheckClipboard;
    end;
  FWin.OnExpanded :=
    procedure(Uuid: string)
    begin
      FDB.IncUsage(Uuid);
      if FTabs.TabIndex = 1 then
        RefreshShortcuts;
    end;
  FWin.OnTrayOpen :=
    procedure
    begin
      BringFormToFront(Self);
    end;
  FWin.OnTrayExit :=
    procedure
    begin
      FQuitting := True;
      Close;
    end;
  FWin.OnSystemThemeChanged :=
    procedure
    begin
      if FThemeMode = tmSystem then
        ApplyTheme;
    end;
  FWin.AddTrayIcon;
  ReloadExpansions;
{$ENDIF}

  FClipTimer := TTimer.Create(Self);
  FClipTimer.Interval := 1500;
  FClipTimer.OnTimer := ClipTimerTick;
  FClipTimer.Enabled := False;
{$IFDEF ANDROID}
  FClipTimer.Enabled := True;
  ReloadExpansions;   // crea shortcuts.json para el servicio de accesibilidad
  ImportUsage;
{$ENDIF}

  if TPlatformServices.Current.SupportsPlatformService(IFMXApplicationEventService, AppSvc) then
    AppSvc.SetApplicationEventHandler(AppEvent);

  FLastClip := GetClipText;  // lo que ya estaba copiado no se duplica
  ApplyTheme;
  SelectTab(0);
end;

procedure TfrmMain.FormDestroy(Sender: TObject);
var
  AppSvc: IFMXApplicationEventService;
begin
  if TPlatformServices.Current.SupportsPlatformService(IFMXApplicationEventService, AppSvc) then
    AppSvc.SetApplicationEventHandler(nil);
  FClipTimer.Enabled := False;
  FSync.Free;
{$IFDEF MSWINDOWS}
  FWin.Free;
{$ENDIF}
  FDB.Free;
  FSegs.Free;
  FThemed.Free;
  FSyncLines.Free;
end;

procedure TfrmMain.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
{$IFDEF MSWINDOWS}
  // Cerrar = ocultar en la bandeja, para que el autocompletado siga activo
  if (not FQuitting) and (FDB.GetSetting('bandeja', '1') = '1') then
  begin
    CanClose := False;
    Hide;
  end;
{$ENDIF}
end;

procedure TfrmMain.FormResize(Sender: TObject);
begin
  LayoutNav;
  LayoutOverlays;
end;

procedure TfrmMain.FormShow(Sender: TObject);
begin
  LayoutNav;
  LayoutOverlays;
  ApplyNativeTitleBar(Self, FTheme.IsDark);
  if not FShownOnce then
  begin
    FShownOnce := True;
    if FStartHidden then
      TThread.ForceQueue(nil,
        procedure
        begin
          Hide;
        end);
  end;
end;

procedure TfrmMain.FormKeyUp(Sender: TObject; var Key: Word; var KeyChar: Char;
  Shift: TShiftState);
begin
  if (Key = vkHardwareBack) or (Key = vkEscape) then
  begin
    if FConfirm.Visible then
    begin
      HideConfirm;
      Key := 0;
    end
    else if FOverlay.Visible then
    begin
      HideEditor;
      Key := 0;
    end;
  end;
end;

end.
