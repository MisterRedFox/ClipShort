program ClipShort;

uses
  System.StartUpCopy,
  FMX.Forms,
  uMain in 'uMain.pas' {frmMain},
  uDatabase in 'uDatabase.pas',
  uTheme in 'uTheme.pas',
  uSync in 'uSync.pas',
  uPlatform in 'uPlatform.pas';

{$R *.res}

begin
  // En Windows solo se permite una instancia (el hook de teclado y el
  // icono de la bandeja no deben duplicarse). Si ya hay una abierta,
  // se le pide que se muestre y esta termina.
  if IsAnotherInstanceRunning then
  begin
    NotifyRunningInstance;
    Exit;
  end;

  Application.Initialize;
  Application.CreateForm(TfrmMain, frmMain);
  Application.Run;
end.

