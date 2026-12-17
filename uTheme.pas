unit uTheme;

{ Paletas de color para el modo claro y el modo oscuro. }

interface

uses
  System.UITypes;

type
  TThemeMode = (tmLight, tmDark, tmSystem);

  TThemeColors = record
    IsDark: Boolean;
    Bg: TAlphaColor;          // fondo general
    Surface: TAlphaColor;     // tarjetas, barra superior e inferior
    SurfaceAlt: TAlphaColor;  // botones secundarios, segmentos
    Border: TAlphaColor;
    Text: TAlphaColor;
    Muted: TAlphaColor;       // texto secundario
    Accent: TAlphaColor;
    AccentText: TAlphaColor;  // texto sobre el color de acento
    Danger: TAlphaColor;
    InputBg: TAlphaColor;
  end;

function LightTheme: TThemeColors;
function DarkTheme: TThemeColors;
function ThemeModeToStr(M: TThemeMode): string;
function StrToThemeMode(const S: string): TThemeMode;

implementation

function LightTheme: TThemeColors;
begin
  Result.IsDark     := False;
  Result.Bg         := $FFF3F5F9;
  Result.Surface    := $FFFFFFFF;
  Result.SurfaceAlt := $FFE6EAF1;
  Result.Border     := $FFD6DCE6;
  Result.Text       := $FF1A2130;
  Result.Muted      := $FF5E6A7C;
  Result.Accent     := $FF2563EB;
  Result.AccentText := $FFFFFFFF;
  Result.Danger     := $FFC9302C;
  Result.InputBg    := $FFFFFFFF;
end;

function DarkTheme: TThemeColors;
begin
  Result.IsDark     := True;
  Result.Bg         := $FF11141A;
  Result.Surface    := $FF1B2029;
  Result.SurfaceAlt := $FF2A313E;
  Result.Border     := $FF353D4C;
  Result.Text       := $FFE9EDF3;
  Result.Muted      := $FF9BA6B7;
  Result.Accent     := $FF3B74F0;
  Result.AccentText := $FFFFFFFF;
  Result.Danger     := $FFFF6B66;
  Result.InputBg    := $FF151920;
end;

function ThemeModeToStr(M: TThemeMode): string;
begin
  case M of
    tmLight: Result := 'claro';
    tmDark:  Result := 'oscuro';
  else
    Result := 'sistema';
  end;
end;

function StrToThemeMode(const S: string): TThemeMode;
begin
  if S = 'claro' then
    Result := tmLight
  else if S = 'oscuro' then
    Result := tmDark
  else
    Result := tmSystem;
end;

end.
