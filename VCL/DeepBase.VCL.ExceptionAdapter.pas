{ ============================================================================
  DeepBase.VCL.ExceptionAdapter - VCL Application.OnException bridge

  Keeps DeepBase.Exception and DeepBase.AIErrorHandler UI-neutral while wiring
  the global VCL exception hooks and dialogs when this adapter unit is linked
  by a VCL application.
  ============================================================================ }

unit DeepBase.VCL.ExceptionAdapter;

interface

implementation

uses
  System.SysUtils,
  System.Classes,
  System.UITypes,
  Vcl.Forms,
  Vcl.Dialogs,
  DeepBase.Exception,
  DeepBase.AIErrorHandler;

type
  TDeepBaseVCLExceptionBridge = class
  public
    procedure ApplicationException(Sender: TObject; E: Exception);
    procedure AIApplicationException(Sender: TObject; E: Exception);
  end;

var
  GVCLExceptionBridge: TDeepBaseVCLExceptionBridge;
  GPreviousOnException: TExceptionEvent;
  GInstalled: Boolean;
  GPreviousAIOnException: TExceptionEvent;
  GAIInstalled: Boolean;

procedure EnsureBridge;
begin
  if not Assigned(GVCLExceptionBridge) then
    GVCLExceptionBridge := TDeepBaseVCLExceptionBridge.Create;
end;

procedure TDeepBaseVCLExceptionBridge.ApplicationException(Sender: TObject;
  E: Exception);
begin
  TDeepBaseExceptionHandler.HandleException(Sender, E);
end;

procedure TDeepBaseVCLExceptionBridge.AIApplicationException(Sender: TObject;
  E: Exception);
begin
  try
    TAIErrorHandler.Handle(E);
  finally
    if Assigned(GPreviousAIOnException) then
    begin
      try
        GPreviousAIOnException(Sender, E);
      except
        // Never let chained handler crash AIErrorHandler itself.
      end;
    end;
  end;
end;

procedure InstallVCLExceptionHandler;
begin
  EnsureBridge;
  if not GInstalled then
  begin
    GPreviousOnException := Application.OnException;
    GInstalled := True;
  end;
  Application.OnException := GVCLExceptionBridge.ApplicationException;
end;

procedure ShowVCLException(Sender: TObject; E: Exception);
begin
  if E is EAbort then
    Exit;
  if Assigned(Application) then
    Application.ShowException(E);
end;

procedure InstallVCLAIErrorHandler;
begin
  EnsureBridge;
  if not GAIInstalled then
  begin
    GPreviousAIOnException := Application.OnException;
    GAIInstalled := True;
  end;
  Application.OnException := GVCLExceptionBridge.AIApplicationException;
end;

procedure ShowVCLAIError(const AMessage: string; ALevel: TErrorLevel);
var
  LDlgType: TMsgDlgType;
begin
  if ALevel = elFatal then
    LDlgType := mtError
  else
    LDlgType := mtWarning;
  // B4（WO-20260919-AUDIT-乙）：UI 对话框须在主线程执行。
  TThread.Synchronize(nil,
    procedure
    begin
      MessageDlg(AMessage, LDlgType, [mbOK], 0);
    end);
end;

procedure TerminateVCLApp;
begin
  TThread.Synchronize(nil,
    procedure
    begin
      if Assigned(Application) then
        Application.Terminate;
    end);
end;

initialization
  TDeepBaseExceptionHandler.SetPlatformAdapter(
    InstallVCLExceptionHandler,
    ShowVCLException);
  TAIErrorHandler.SetPlatformAdapter(
    InstallVCLAIErrorHandler,
    ShowVCLAIError,
    TerminateVCLApp);

finalization
  if Assigned(Application) and GAIInstalled then
    Application.OnException := GPreviousAIOnException;
  if Assigned(Application) and GInstalled then
    Application.OnException := GPreviousOnException;
  TAIErrorHandler.SetPlatformAdapter(nil, nil, nil);
  TDeepBaseExceptionHandler.SetPlatformAdapter(nil, nil);
  FreeAndNil(GVCLExceptionBridge);

end.
