program DeepBaseTests;

{$IFNDEF TESTDeepInsight}
{$APPTYPE CONSOLE}
{$ENDIF}

{$STRONGLINKTYPES ON}

uses
  System.SysUtils,
  System.IOUtils,
  {$IFDEF TESTDeepInsight}
  TestDeepInsight.DUnitX,
  {$ELSE}
  DUnitX.Loggers.Console,
  DUnitX.Loggers.Xml.NUnit,
  {$ENDIF}
  DUnitX.TestFramework,
  Test.DeepBase.DiagnosticLogger,
  Test.DeepBase.LicenseSecret in 'Test.DeepBase.LicenseSecret.pas',
  Test.DeepBase.KeyManagerFormat in 'Test.DeepBase.KeyManagerFormat.pas',
  Test.DeepBase.GovernanceChainKey in 'Test.DeepBase.GovernanceChainKey.pas',
  Test.DeepBase.ConfigurationDecrypt in 'Test.DeepBase.ConfigurationDecrypt.pas',
  Test.DeepBase.SecureRandomDouble in 'Test.DeepBase.SecureRandomDouble.pas',
  Test.DeepBase.AutoFixSelfTermination in 'Test.DeepBase.AutoFixSelfTermination.pas',
  Test.DeepBase.PluginUnloadOrder in 'Test.DeepBase.PluginUnloadOrder.pas',
  Test.DeepBase.CollectionsCircularBufferCapacity in 'Test.DeepBase.CollectionsCircularBufferCapacity.pas',
  Test.DeepBase.VirtualScrollZeroHeight in 'Test.DeepBase.VirtualScrollZeroHeight.pas',
  Test.DeepBase.TemplateElseBranch in 'Test.DeepBase.TemplateElseBranch.pas',
  Test.DeepBase.HBThemeListenerIdentity in 'Test.DeepBase.HBThemeListenerIdentity.pas',
  Test.DeepBase.SQLIdentifierWhitelist in 'Test.DeepBase.SQLIdentifierWhitelist.pas',
  Test.DeepBase.LoggingQueueBackpressure in 'Test.DeepBase.LoggingQueueBackpressure.pas',
  Test.DeepBase.ConfigRegistrarDefaultMode in 'Test.DeepBase.ConfigRegistrarDefaultMode.pas',
  Test.DeepBase.SQLLoggerDialect in 'Test.DeepBase.SQLLoggerDialect.pas',
  Test.DeepBase.AuthorizationUpsertDialect in 'Test.DeepBase.AuthorizationUpsertDialect.pas',
  // Test units - 乙 B2 (功能与集成层 13 项回归)
  Test.DeepBase.Commerce.Adapter.Firebase in 'Test.DeepBase.Commerce.Adapter.Firebase.pas',
  Test.DeepBase.UIA.ElementWindow in 'Test.DeepBase.UIA.ElementWindow.pas',
  Test.DeepBase.Browser.RecorderOwnership in 'Test.DeepBase.Browser.RecorderOwnership.pas',
  Test.DeepBase.Desktop.Screen.Click.SmartExecutor in 'Test.DeepBase.Desktop.Screen.Click.SmartExecutor.pas',
  Test.DeepBase.Desktop.Screen.Click.RegionLocator in 'Test.DeepBase.Desktop.Screen.Click.RegionLocator.pas',
  Test.DeepBase.Desktop.Screen.Click.DPIMapper in 'Test.DeepBase.Desktop.Screen.Click.DPIMapper.pas',
  Test.DeepBase.CloudBackup.EncryptedVerify in 'Test.DeepBase.CloudBackup.EncryptedVerify.pas',
  Test.DeepBase.Updater.Install in 'Test.DeepBase.Updater.Install.pas',
  Test.DeepBase.LLM.HTTP.Stream in 'Test.DeepBase.LLM.HTTP.Stream.pas',
  Test.DeepBase.DeepFlow.ContextResolve in 'Test.DeepBase.DeepFlow.ContextResolve.pas',
  Test.DeepBase.DeepFlow.RoleGuid in 'Test.DeepBase.DeepFlow.RoleGuid.pas',
  Test.DeepBase.DoQry.Literal in 'Test.DeepBase.DoQry.Literal.pas',
  Test.DeepBase.VCL.CommandBinding in 'Test.DeepBase.VCL.CommandBinding.pas',
  // Test units - Phase 0
  Test.DeepBase.Manager in 'Test.DeepBase.Manager.pas',
  Test.DeepBase.ManagedWorker in 'Test.DeepBase.ManagedWorker.pas',
  // Test units - Phase 0 (more)
  Test.DeepBase.Config in 'Test.DeepBase.Config.pas',
  Test.DeepBase.i18n in 'Test.DeepBase.i18n.pas',
  Test.DeepBase.FormState in 'Test.DeepBase.FormState.pas',
  Test.DeepBase.Logging in 'Test.DeepBase.Logging.pas',
  Test.DeepBase.MRU in 'Test.DeepBase.MRU.pas',
  Test.DeepBase.Hotkeys in 'Test.DeepBase.Hotkeys.pas',
  Test.DeepBase.Theme in 'Test.DeepBase.Theme.pas',
  Test.DeepBase.License in 'Test.DeepBase.License.pas',
  Test.DeepBase.LicensingTimeSource in 'Test.DeepBase.LicensingTimeSource.pas',
  Test.DeepBase.TimeGuardSecretStore in 'Test.DeepBase.TimeGuardSecretStore.pas',
  Test.DeepBase.Updater in 'Test.DeepBase.Updater.pas',
  Test.DeepBase.Unlock in 'Test.DeepBase.Unlock.pas',
  // MAINT: Core infra tests
  Test.DeepBase.Consts in 'Test.DeepBase.Consts.pas',
  Test.DeepBase.DBException in 'Test.DeepBase.DBException.pas',
  Test.DeepBase.SQLLogger in 'Test.DeepBase.SQLLogger.pas',
  Test.DeepBase.Protection in 'Test.DeepBase.Protection.pas',
  // Persistence tests
  Test.DeepBase.DB.Factory in 'Test.DeepBase.DB.Factory.pas',
  Test.DeepBase.DB.Pool in 'Test.DeepBase.DB.Pool.pas',
  Test.DeepBase.DB.Migrations in 'Test.DeepBase.DB.Migrations.pas',
  // LLM & Crypto tests
  Test.DeepBase.Crypto in 'Test.DeepBase.Crypto.pas',
  Test.DeepBase.LLM in 'Test.DeepBase.LLM.pas',
  Test.DeepBase.LLM.Manager in 'Test.DeepBase.LLM.Manager.pas',
  Test.DeepBase.IntentClarification in 'Test.DeepBase.IntentClarification.pas',
  Test.DeepBase.IntentClarification.Integration in 'Test.DeepBase.IntentClarification.Integration.pas',
  Test.DeepBase.IntentClarification.LLMResilience in 'Test.DeepBase.IntentClarification.LLMResilience.pas',
  Test.DeepBase.BrowserAutomation in 'Test.DeepBase.BrowserAutomation.pas',
  Test.DeepBase.Browser.PageDriver in 'Test.DeepBase.Browser.PageDriver.pas',
  Test.DeepBase.Browser.Types in 'Test.DeepBase.Browser.Types.pas',
  Test.DeepBase.Browser.Registry in 'Test.DeepBase.Browser.Registry.pas',
  Test.DeepBase.Browser.Recovery in 'Test.DeepBase.Browser.Recovery.pas',
  Test.DeepBase.Browser.Recovery.Integration in 'Test.DeepBase.Browser.Recovery.Integration.pas',
  Test.DeepBase.Browser.ResponseWaiter in 'Test.DeepBase.Browser.ResponseWaiter.pas',
  Test.DeepBase.Browser.Session in 'Test.DeepBase.Browser.Session.pas',
  Test.DeepBase.Browser.Events in 'Test.DeepBase.Browser.Events.pas',
  Test.DeepBase.Browser.Selectors in 'Test.DeepBase.Browser.Selectors.pas',
  Test.DeepBase.Browser.Selectors.Integration in 'Test.DeepBase.Browser.Selectors.Integration.pas',
  Test.DeepBase.Browser.Async in 'Test.DeepBase.Browser.Async.pas',
  Test.DeepBase.Browser.WindowPool in 'Test.DeepBase.Browser.WindowPool.pas',
  Test.DeepBase.Browser.Vision in 'Test.DeepBase.Browser.Vision.pas',
  Test.DeepBase.Desktop.Perception in 'Test.DeepBase.Desktop.Perception.pas',
  Test.DeepBase.Desktop.Perception.ColorMatch in 'Test.DeepBase.Desktop.Perception.ColorMatch.pas',
  Test.DeepBase.Desktop.Perception.FrameCache in 'Test.DeepBase.Desktop.Perception.FrameCache.pas',
  Test.DeepBase.Desktop.Perception.FrameDiffer in 'Test.DeepBase.Desktop.Perception.FrameDiffer.pas',
  Test.DeepBase.Desktop.Perception.BitmapSource in 'Test.DeepBase.Desktop.Perception.BitmapSource.pas',
  Test.DeepBase.UIA.UnifiedActuator in 'Test.DeepBase.UIA.UnifiedActuator.pas',
  Test.DeepBase.Browser.ScriptStore in 'Test.DeepBase.Browser.ScriptStore.pas',
  Test.DeepBase.Browser.CDP in 'Test.DeepBase.Browser.CDP.pas',
  Test.DeepBase.Browser.CDPSession.Impl in 'Test.DeepBase.Browser.CDPSession.Impl.pas',
  // ORPHANFIX G2：以下 5 个 fixture 此前从未注册 ⇒ 从未编译、从未进任何跑录与门禁。
  // 编译错已按 ORPHANFIX 逐条清零（81 条 → 0），注册后方才第一次真正进入运行面。
  Test.DeepBase.Browser.Session.Impl in 'Test.DeepBase.Browser.Session.Impl.pas',
  Test.DeepBase.Browser.WebElement.Impl in 'Test.DeepBase.Browser.WebElement.Impl.pas',
  Test.DeepBase.FMX.UpdateDialog in 'Test.DeepBase.FMX.UpdateDialog.pas',
  Test.DeepBase.Speech.WakeWord in 'Test.DeepBase.Speech.WakeWord.pas',
  Test.SeedTool in 'Test.SeedTool.pas',
  Test.DeepBase.Browser.Service in 'Test.DeepBase.Browser.Service.pas',
  Test.DeepBase.Inference.Types in 'Test.DeepBase.Inference.Types.pas',
  Test.DeepBase.Inference.Runtime in 'Test.DeepBase.Inference.Runtime.pas',
  Test.DeepBase.Inference.Session in 'Test.DeepBase.Inference.Session.pas',
  Test.DeepBase.Inference.Service in 'Test.DeepBase.Inference.Service.pas',
  Test.DeepBase.Inference.IoC in 'Test.DeepBase.Inference.IoC.pas',
  Test.DeepBase.Crypto.OpenSSL in 'Test.DeepBase.Crypto.OpenSSL.pas',
  // Payment & Social tests
  Test.DeepBase.Payment in 'Test.DeepBase.Payment.pas',
  Test.DeepBase.Payment.Integration in 'Test.DeepBase.Payment.Integration.pas',
  Test.DeepBase.Commerce in 'Test.DeepBase.Commerce.pas',
  Test.DeepBase.Commerce.SDK in 'Test.DeepBase.Commerce.SDK.pas',
  Test.DeepBase.Commerce.PaymentBridge in 'Test.DeepBase.Commerce.PaymentBridge.pas',
  Test.DeepBase.Speech in 'Test.DeepBase.Speech.pas',
  Test.DeepBase.Speech.ASR.SenseVoice in 'Test.DeepBase.Speech.ASR.SenseVoice.pas',
  Test.DeepBase.Speech.Voiceprint in 'Test.DeepBase.Speech.Voiceprint.pas',
  Test.DeepBase.Speech.Intent in 'Test.DeepBase.Speech.Intent.pas',
  Test.DeepBase.Speech.Intent.LLMBackend in 'Test.DeepBase.Speech.Intent.LLMBackend.pas',
  Test.DeepBase.Speech.Wiring in 'Test.DeepBase.Speech.Wiring.pas',
  Test.DeepBase.Social in 'Test.DeepBase.Social.pas',
  // Types tests
  Test.DeepBase.Types in 'Test.DeepBase.Types.pas',
  Test.DeepBase.Serialization in 'Test.DeepBase.Serialization.pas',
  // Resilience tests (core module fixed)
  Test.DeepBase.Resilience in 'Test.DeepBase.Resilience.pas',
  // Additional tests that should compile
  Test.DeepBase.DateTime in 'Test.DeepBase.DateTime.pas',
  Test.DeepBase.Math in 'Test.DeepBase.Math.pas',
  Test.DeepBase.Memory in 'Test.DeepBase.Memory.pas',
  Test.DeepBase.ObjectPool in 'Test.DeepBase.ObjectPool.pas',
  Test.DeepBase.RateLimiter in 'Test.DeepBase.RateLimiter.pas',
  Test.DeepBase.FeatureFlags in 'Test.DeepBase.FeatureFlags.pas',
  Test.DeepBase.Metrics in 'Test.DeepBase.Metrics.pas',
  // Data Platform v0.7 tests
  Test.DeepBase.DataPlatform in 'Test.DeepBase.DataPlatform.pas',
  Test.DeepBase.i18n.Plural in 'Test.DeepBase.i18n.Plural.pas',
  Test.DeepBase.i18n.Gender in 'Test.DeepBase.i18n.Gender.pas',
  Test.DeepBase.Compression in 'Test.DeepBase.Compression.pas',
  Test.DeepBase.Benchmark in 'Test.DeepBase.Benchmark.pas',
  Test.DeepBase.LockContention in 'Test.DeepBase.LockContention.pas',
  Test.DeepBase.PerformanceSuite in 'Test.DeepBase.PerformanceSuite.pas',
  Test.DeepBase.Diagnose in 'Test.DeepBase.Diagnose.pas',
  Test.DeepBase.Exception in 'Test.DeepBase.Exception.pas',
  Test.DeepBase.Exceptions in 'Test.DeepBase.Exceptions.pas',
  Test.DeepBase.Security in 'Test.DeepBase.Security.pas',
  Test.DeepBase.Authorization in 'Test.DeepBase.Authorization.pas',
  Test.DeepBase.Interfaces in 'Test.DeepBase.Interfaces.pas',
  Test.DeepBase.ORM in 'Test.DeepBase.ORM.pas',
  Test.DeepBase.ORM.Mapping in 'Test.DeepBase.ORM.Mapping.pas',
  // GUI Test helper
  Test.DeepBase.TestHelper in 'Test.DeepBase.TestHelper.pas',
  // Services module tests (OPT-007)
  Test.DeepBase.Services.HealthCheck in 'Test.DeepBase.Services.HealthCheck.pas',
  // PKG-001: Previously unregistered test units
  Test.DeepBase.AntiTamper in 'Test.DeepBase.AntiTamper.pas',
  Test.DeepBase.AppLifecycle in 'Test.DeepBase.AppLifecycle.pas',
  Test.DeepBase.AutoUpdate in 'Test.DeepBase.AutoUpdate.pas',
  Test.DeepBase.Cache in 'Test.DeepBase.Cache.pas',
  Test.DeepBase.CLI.SSH in 'Test.DeepBase.CLI.SSH.pas',
  Test.DeepBase.CloudBackup in 'Test.DeepBase.CloudBackup.pas',
  Test.DeepBase.CloudSync in 'Test.DeepBase.CloudSync.pas',
  Test.DeepBase.Collections in 'Test.DeepBase.Collections.pas',
  Test.DeepBase.Configuration in 'Test.DeepBase.Configuration.pas',
  Test.DeepBase.DataBinding in 'Test.DeepBase.DataBinding.pas',
  // A5-R02 (WO-20261001-MC-甲-A16) 落笔② 新增/触及的夹具并网（主控笔，A15 谱系）：
  // 两件此前只在一次性 harness 下真跑，主套件 uses 零命中 = 覆盖缺口。
  Test.DeepBase.DataBindingLifetime in 'Test.DeepBase.DataBindingLifetime.pas',
  Test.DeepBase.DataBindingUnbindRefCount in 'Test.DeepBase.DataBindingUnbindRefCount.pas',
  Test.DeepBase.DB.AutoRefreshConfig in 'Test.DeepBase.DB.AutoRefreshConfig.pas',
  Test.DeepBase.DB.ConnectionPool in 'Test.DeepBase.DB.ConnectionPool.pas',
  Test.DeepBase.DB.DoQry in 'Test.DeepBase.DB.DoQry.pas',
  Test.DeepBase.DB.JobQueue in 'Test.DeepBase.DB.JobQueue.pas',
  Test.DeepBase.DB.StatusMachine in 'Test.DeepBase.DB.StatusMachine.pas',
  Test.DeepBase.Diff in 'Test.DeepBase.Diff.pas',
  Test.DeepBase.EventBus in 'Test.DeepBase.EventBus.pas',
  Test.DeepBase.Export in 'Test.DeepBase.Export.pas',
  Test.DeepBase.Export.Gen in 'Test.DeepBase.Export.Gen.pas',
  Test.DeepBase.Expression in 'Test.DeepBase.Expression.pas',
  Test.DeepBase.Feedback in 'Test.DeepBase.Feedback.pas',
  Test.DeepBase.FileWatcher in 'Test.DeepBase.FileWatcher.pas',
  Test.DeepBase.Graph in 'Test.DeepBase.Graph.pas',
  Test.DeepBase.HttpServer in 'Test.DeepBase.HttpServer.pas',
  Test.DeepBase.WebAPI.Observability in 'Test.DeepBase.WebAPI.Observability.pas',
  Test.DeepBase.IoC in 'Test.DeepBase.IoC.pas',
  Test.DeepBase.KeyManager in 'Test.DeepBase.KeyManager.pas',
  Test.DeepBase.LLM.BillingClient in 'Test.DeepBase.LLM.BillingClient.pas',
  Test.DeepBase.LLM.E2E in 'Test.DeepBase.LLM.E2E.pas',
  Test.DeepBase.LLM.ImportExport in 'Test.DeepBase.LLM.ImportExport.pas',
  Test.DeepBase.LLM.PromptTemplate in 'Test.DeepBase.LLM.PromptTemplate.pas',
  Test.DeepBase.LogAggregator in 'Test.DeepBase.LogAggregator.pas',
  Test.DeepBase.MVVM in 'Test.DeepBase.MVVM.pas',
  Test.DeepBase.Net in 'Test.DeepBase.Net.pas',
  Test.DeepBase.Performance in 'Test.DeepBase.Performance.pas',
  Test.DeepBase.Persistence.RuntimeRegistration in 'Test.DeepBase.Persistence.RuntimeRegistration.pas',
  Test.DeepBase.Persistence.Speech.Voiceprint.FireDAC in 'Test.DeepBase.Persistence.Speech.Voiceprint.FireDAC.pas',
  Test.DeepBase.Plugin in 'Test.DeepBase.Plugin.pas',
  Test.DeepBase.PluginManager in 'Test.DeepBase.PluginManager.pas',
  Test.DeepBase.PluginFramework.WO014 in 'Test.DeepBase.PluginFramework.WO014.pas',
  Test.DeepBase.DllPlugin in 'Test.DeepBase.DllPlugin.pas',
  // HB Visual Infrastructure Tests
  Test.DeepBase.EHAI.Conformance in 'Test.DeepBase.EHAI.Conformance.pas',
  Test.DeepBase.HB.DeepRW in 'Test.DeepBase.HB.DeepRW.pas',
  Test.DeepBase.HB.Suite in 'Test.DeepBase.HB.Suite.pas',
  Test.DeepBase.HB.CommandRouter in 'Test.DeepBase.HB.CommandRouter.pas',
  Test.DeepBase.HB.Tray in 'Test.DeepBase.HB.Tray.pas',
  Test.DeepBase.HB.Dock in 'Test.DeepBase.HB.Dock.pas',
  Test.DeepBase.HB.FivePiece in 'Test.DeepBase.HB.FivePiece.pas',
  Test.DeepBase.HB.PageHost in 'Test.DeepBase.HB.PageHost.pas',
  TestUtil.GuardHeap in 'TestUtil.GuardHeap.pas',
  Test.DeepBase.HB.Voice.CF in 'Test.DeepBase.HB.Voice.CF.pas',
  Test.DeepBase.VCL.HB.Theme in 'Test.DeepBase.VCL.HB.Theme.pas',
  Test.DeepBase.FMX.HB.Dialogs in 'Test.DeepBase.FMX.HB.Dialogs.pas',
  Test.DeepBase.FMX.HB.Lifecycle in 'Test.DeepBase.FMX.HB.Lifecycle.pas',
  Test.DeepBase.HB.Touchpoint in 'Test.DeepBase.HB.Touchpoint.pas',
  Test.DeepBase.HB.Lifecycle in 'Test.DeepBase.HB.Lifecycle.pas',
  Test.DeepBase.HB.Benchmark in 'Test.DeepBase.HB.Benchmark.pas',
  Test.DeepBase.HB.Font in 'Test.DeepBase.HB.Font.pas',
  Test.DeepBase.HB.Persistence in 'Test.DeepBase.HB.Persistence.pas',
  Test.DeepBase.HB.PerfTier in 'Test.DeepBase.HB.PerfTier.pas',
  Test.DeepBase.HB.DualParity in 'Test.DeepBase.HB.DualParity.pas',
  Test.DeepBase.A13TimeFraming in 'Test.DeepBase.A13TimeFraming.pas',
  Test.DeepBase.CLI.Interactive in 'Test.DeepBase.CLI.Interactive.pas',
  Test.DeepBase.CLI.Pipeline in 'Test.DeepBase.CLI.Pipeline.pas',
  Test.DeepBase.Config.Upload in 'Test.DeepBase.Config.Upload.pas',
  Test.DeepBase.ExportDOCXAttrEscape in 'Test.DeepBase.ExportDOCXAttrEscape.pas',
  Test.DeepBase.ExportPDFObjGraph in 'Test.DeepBase.ExportPDFObjGraph.pas',
  Test.DeepBase.FMX in 'Test.DeepBase.FMX.pas',
  Test.DeepBase.FMX.LLMChatFrame in 'Test.DeepBase.FMX.LLMChatFrame.pas',
  Test.DeepBase.IoCSingletonIdentity in 'Test.DeepBase.IoCSingletonIdentity.pas',
  Test.DeepBase.LogQuerySourceLifetime in 'Test.DeepBase.LogQuerySourceLifetime.pas',
  Test.DeepBase.ManagerInitFailureLeak in 'Test.DeepBase.ManagerInitFailureLeak.pas',
  Test.DeepBase.Manifest.Verifier in 'Test.DeepBase.Manifest.Verifier.pas',
  Test.DeepBase.PluginBplUnload in 'Test.DeepBase.PluginBplUnload.pas',
  Test.DeepBase.SerializationTypeGuard in 'Test.DeepBase.SerializationTypeGuard.pas',
  Test.DeepBase.Speech.MFCC in 'Test.DeepBase.Speech.MFCC.pas',
  Test.DeepBase.TimeSource in 'Test.DeepBase.TimeSource.pas',
  { Test.DeepBase.PublishConfig excluded: depends on Tools/UniPublisher unit Publisher.Config }
  { Test.LogAnalyzer excluded: tool-specific test suite for Tools/LogAnalyzer }
  { Test.Tools.UpdaterHelper excluded: tool-specific test suite for Tools/UpdaterHelper }
  { Test.GUI.* excluded: executed via dedicated GUI test runner Tests/GUI/DeepBaseGUITests.dpr }
  { Test.Integration.* excluded: executed via dedicated runner Tests/Integration/DeepBaseIntegrationTests.dpr }
  { Test.Regression.BUG007/020/034 excluded: governed under WO-20261003-MC-ORPHANREG/ORPHANRED }
  Test.DeepBase.Reflection in 'Test.DeepBase.Reflection.pas',
  Test.DeepBase.RuntimeContext in 'Test.DeepBase.RuntimeContext.pas',
  Test.DeepBase.Scheduler in 'Test.DeepBase.Scheduler.pas',
  Test.DeepBase.Schema in 'Test.DeepBase.Schema.pas',
  Test.DeepBase.Platform.Interfaces in 'Test.DeepBase.Platform.Interfaces.pas',
  Test.DeepBase.Security.DPAPI in 'Test.DeepBase.Security.DPAPI.pas',
  Test.DeepBase.Services.Protection in 'Test.DeepBase.Services.Protection.pas',
  Test.DeepBase.Services.Registration in 'Test.DeepBase.Services.Registration.pas',
  Test.DeepBase.SingleInstance in 'Test.DeepBase.SingleInstance.pas',
  Test.DeepBase.SplashScreen in 'Test.DeepBase.SplashScreen.pas',
  Test.DeepBase.StateMachine in 'Test.DeepBase.StateMachine.pas',
  Test.DeepBase.Template in 'Test.DeepBase.Template.pas',
  Test.DeepBase.Validation in 'Test.DeepBase.Validation.pas',
  Test.DeepBase.VirtualScroll in 'Test.DeepBase.VirtualScroll.pas',
  Test.DeepBase.Speech.PBT in 'Test.DeepBase.Speech.PBT.pas',
  Test.DeepBase.WorkerQueue in 'Test.DeepBase.WorkerQueue.pas',
  Test.DeepBase.TrayIcon in 'Test.DeepBase.TrayIcon.pas',
  Test.DeepBase.VCL.DeepShell in 'Test.DeepBase.VCL.DeepShell.pas',
  Test.Arch.PackageBoundaries in 'Architecture\Test.Arch.PackageBoundaries.pas',
  // AutoFix tests + their dependencies (must come before DCCReference order)
  DeepBase.AutoFix.StackWalker in '..\Core\DeepBase.AutoFix.StackWalker.pas',
  DeepBase.AutoFix.ErrorRecorder in '..\Core\DeepBase.AutoFix.ErrorRecorder.pas',
  DeepBase.AutoFix.HealthSignal in '..\Core\DeepBase.AutoFix.HealthSignal.pas',
  DeepBase.AutoFix.ScenarioRunner in '..\Core\DeepBase.AutoFix.ScenarioRunner.pas',
  DeepBase.AutoFix.SelfTerminator in '..\Core\DeepBase.AutoFix.SelfTerminator.pas',
  DeepBase.AutoFix in '..\Core\DeepBase.AutoFix.pas',
  Test.DeepBase.AutoFix.ErrorRecorder in 'AutoFix\Test.DeepBase.AutoFix.ErrorRecorder.pas',
  Test.DeepBase.AutoFix.StackWalker in 'AutoFix\Test.DeepBase.AutoFix.StackWalker.pas',
  Test.DeepBase.AutoFix.HealthSignal in 'AutoFix\Test.DeepBase.AutoFix.HealthSignal.pas',
  Test.DeepBase.AutoFix.ScenarioRunner in 'AutoFix\Test.DeepBase.AutoFix.ScenarioRunner.pas',
  Test.DeepBase.AutoFix.ExitCodes in 'AutoFix\Test.DeepBase.AutoFix.ExitCodes.pas',
  // AIErrorHandler rollout (aierrorhandler-rollout)
  DeepBase.AIErrorHandler in '..\Core\DeepBase.AIErrorHandler.pas',
  DeepBase.AIErrorHandler.LLMBridge in '..\Core\DeepBase.AIErrorHandler.LLMBridge.pas',
  DeepBase.AIErrorHandler.Bootstrap in '..\Core\DeepBase.AIErrorHandler.Bootstrap.pas',
  // P0/P1/P2 bug-fix property tests (deepbase-bug-fixes-p0p1p2)
  Test.DeepBase.LLM.Schema.PBT in 'Test.DeepBase.LLM.Schema.PBT.pas',
  Test.DeepBase.Security.SecretStore in 'Test.DeepBase.Security.SecretStore.pas',
  Test.DeepBase.Security.UBS2 in 'Test.DeepBase.Security.UBS2.pas',
  Test.DeepBase.Security.MachineIdentity in 'Test.DeepBase.Security.MachineIdentity.pas',
  Test.DeepBase.SecureMemory in 'Test.DeepBase.SecureMemory.pas',
  Test.DeepBase.Security.MasterKey in 'Test.DeepBase.Security.MasterKey.pas',
  Test.DeepBase.IntentClarification.PBT in 'Test.DeepBase.IntentClarification.PBT.pas',
  Test.DeepBase.Graph.PBT in 'Test.DeepBase.Graph.PBT.pas',
  Test.DeepBase.Encoding.Fix.PBT in 'Test.DeepBase.Encoding.Fix.PBT.pas',
  Test.DeepBase.VCL.DeepShell.Settings.PBT in 'Test.DeepBase.VCL.DeepShell.Settings.PBT.pas',
  Test.DeepBase.VCL.DeepShell.Commands.PBT in 'Test.DeepBase.VCL.DeepShell.Commands.PBT.pas',
  // Round-2 security PBT (deepbase-round2-fixes)
  DeepBase.SQL.Utils in '..\Core\DeepBase.SQL.Utils.pas',
  DeepBase.DB.Guardian in '..\Persistence\DeepBase.DB.Guardian.pas',
  Test.DeepBase.Crypto.PBT in 'Test.DeepBase.Crypto.PBT.pas',
  Test.DeepBase.SQL.Security.PBT in 'Test.DeepBase.SQL.Security.PBT.pas',
  Test.DeepBase.Commerce.Adapter.PBT in 'Test.DeepBase.Commerce.Adapter.PBT.pas',
  // Round-2 mid/low-difficulty PBT batch (deepbase-round2-fixes)
  Test.DeepBase.StateMachine.PBT in 'Test.DeepBase.StateMachine.PBT.pas',
  Test.DeepBase.Resilience.CircuitBreaker.PBT in 'Test.DeepBase.Resilience.CircuitBreaker.PBT.pas',
  Test.DeepBase.EventBus.PBT in 'Test.DeepBase.EventBus.PBT.pas',
  Test.DeepBase.Cache.PBT in 'Test.DeepBase.Cache.PBT.pas',
  Test.DeepBase.Commerce.Enum.PBT in 'Test.DeepBase.Commerce.Enum.PBT.pas',
  Test.DeepBase.Browser.Contract.PBT in 'Test.DeepBase.Browser.Contract.PBT.pas',
  Test.DeepBase.IntentClarification.SignalDetector.PBT in 'Test.DeepBase.IntentClarification.SignalDetector.PBT.pas',
  Test.DeepBase.Speech.Performance.PBT in 'Test.DeepBase.Speech.Performance.PBT.pas',
  // Round-2 heavy-fixture PBT batch (deepbase-round2-fixes)
  Test.DeepBase.Resilience.Timeout.PBT in 'Test.DeepBase.Resilience.Timeout.PBT.pas',
  Test.DeepBase.DB.Pool.PBT in 'Test.DeepBase.DB.Pool.PBT.pas',
  Test.DeepBase.Commerce.Service.PBT in 'Test.DeepBase.Commerce.Service.PBT.pas',
  Test.DeepBase.Config.PBT in 'Test.DeepBase.Config.PBT.pas',
  Test.DeepBase.DB.ConnectionPool.PBT in 'Test.DeepBase.DB.ConnectionPool.PBT.pas',
  Test.DeepBase.DB.Upsert.PBT in 'Test.DeepBase.DB.Upsert.PBT.pas',
  // P0/P1/P2 PBT additions (deepbase-bug-fixes-p0p1p2)
  Test.DeepBase.Net.Streaming.PBT in 'Test.DeepBase.Net.Streaming.PBT.pas',
  Test.DeepBase.Browser.ResponseWaiter.PBT in 'Test.DeepBase.Browser.ResponseWaiter.PBT.pas',
  Test.DeepBase.DeepFlow.PBT in 'Test.DeepBase.DeepFlow.PBT.pas',
  // P0/P1/P2 PBT - last 3 sub-tasks (deepbase-bug-fixes-p0p1p2 - 6.2/11.2/12.3)
  Test.DeepBase.IntentClarification.Concurrent.PBT in 'Test.DeepBase.IntentClarification.Concurrent.PBT.pas',
  Test.DeepBase.DeepShell.EventBus.PBT in 'Test.DeepBase.DeepShell.EventBus.PBT.pas',
  Test.DeepBase.DeepShell.ThemeDispatch.PBT in 'Test.DeepBase.DeepShell.ThemeDispatch.PBT.pas',
  // Round-2 last 3 PBT batches (deepbase-round2-fixes - 19.17 / 20.9 / 21.9)
  DeepBase.Governance.Types in '..\Governance\DeepBase.Governance.Types.pas',
  DeepBase.Governance.Interfaces in '..\Governance\DeepBase.Governance.Interfaces.pas',
  DeepBase.Governance.Model in '..\Governance\DeepBase.Governance.Model.pas',
  DeepBase.Governance.JsonLogic in '..\Governance\DeepBase.Governance.JsonLogic.pas',
  DeepBase.Governance.KeyResolver in '..\Governance\DeepBase.Governance.KeyResolver.pas',
  DeepBase.Governance.RouteResolver in '..\Governance\DeepBase.Governance.RouteResolver.pas',
  DeepBase.Governance.ActionGrid in '..\Governance\DeepBase.Governance.ActionGrid.pas',
  DeepBase.Governance.Validation in '..\Governance\DeepBase.Governance.Validation.pas',
  DeepBase.Governance.Purpose in '..\Governance\DeepBase.Governance.Purpose.pas',
  DeepBase.Governance.DueChecker in '..\Governance\DeepBase.Governance.DueChecker.pas',
  DeepBase.Governance.ConfigRegistrar in '..\Governance\DeepBase.Governance.ConfigRegistrar.pas',
  DeepBase.Governance.ReviewQueue in '..\Governance\DeepBase.Governance.ReviewQueue.pas',
  DeepBase.Governance.ReviewQueue.SQLite in '..\Governance\DeepBase.Governance.ReviewQueue.SQLite.pas',
  DeepBase.Governance.RouteStore.SQLite in '..\Governance\DeepBase.Governance.RouteStore.SQLite.pas',
  Test.DeepBase.IntentClarification.Round2.PBT in 'Test.DeepBase.IntentClarification.Round2.PBT.pas',
  Test.DeepBase.Governance.PBT in 'Test.DeepBase.Governance.PBT.pas',
  Test.DeepBase.Governance.ConfigRegistrar in 'Test.DeepBase.Governance.ConfigRegistrar.pas',
  Test.DeepBase.Inference.PBT in 'Test.DeepBase.Inference.PBT.pas',
  DeepBase.Security.SecretStore in '..\Core\DeepBase.Security.SecretStore.pas',
  Test.WebService in 'Test.WebService.pas',
  // REVIEW5 Regression tests
  Test.Regression.Base in 'Regression\Test.Regression.Base.pas',
  Test.Regression.CR20260824_P0Batch1 in 'Regression\Test.Regression.CR20260824_P0Batch1.pas',
  Test.Regression.CR20260824_P0Batch2 in 'Regression\Test.Regression.CR20260824_P0Batch2.pas',
  Test.Regression.CR20260824_P0Batch3 in 'Regression\Test.Regression.CR20260824_P0Batch3.pas',
  Test.Regression.CR20260824_P0Batch4 in 'Regression\Test.Regression.CR20260824_P0Batch4.pas',
  Test.Regression.CR20260824_P0Batch5 in 'Regression\Test.Regression.CR20260824_P0Batch5.pas',
  Test.Regression.CR20260824_OwnerDecisions in 'Regression\Test.Regression.CR20260824_OwnerDecisions.pas',
  Test.Regression.BUG320_FileWatcherLifecycle in 'Regression\Test.Regression.BUG320_FileWatcherLifecycle.pas',
  Test.Regression.BUG324_WorkerQueueCallbackSafety in 'Regression\Test.Regression.BUG324_WorkerQueueCallbackSafety.pas',
  Test.Regression.BUG325_WorkerQueueTimeout in 'Regression\Test.Regression.BUG325_WorkerQueueTimeout.pas',
  Test.Regression.BUG326_SchedulerCallbackSafety in 'Regression\Test.Regression.BUG326_SchedulerCallbackSafety.pas',
  Test.Regression.BUG327_KeyManagerAEAD in 'Regression\Test.Regression.BUG327_KeyManagerAEAD.pas',
  Test.Regression.BUG328_MetricsConcurrentInit in 'Regression\Test.Regression.BUG328_MetricsConcurrentInit.pas',
  Test.Regression.BUG330_SQLiteReaderSchemaCache in 'Regression\Test.Regression.BUG330_SQLiteReaderSchemaCache.pas',
  Test.Regression.BUG331_SafeQueryIdentifierValidation in 'Regression\Test.Regression.BUG331_SafeQueryIdentifierValidation.pas',
  Test.Regression.BUG332_WeChatSchemaRegistryResolve in 'Regression\Test.Regression.BUG332_WeChatSchemaRegistryResolve.pas',
  Test.Regression.BUG333_RecycleAllConnectionsUAF in 'Regression\Test.Regression.BUG333_RecycleAllConnectionsUAF.pas',
  Test.Regression.BUG334_PoolShutdownInUse in 'Regression\Test.Regression.BUG334_PoolShutdownInUse.pas',
  Test.Regression.BUG335_GuardianTransientOpen in 'Regression\Test.Regression.BUG335_GuardianTransientOpen.pas',
  Test.Regression.BUG336_WorkerQueueStopWait in 'Regression\Test.Regression.BUG336_WorkerQueueStopWait.pas',
  Test.Regression.BUG337_AuthorizationUpdateSync in 'Regression\Test.Regression.BUG337_AuthorizationUpdateSync.pas',
  Test.Regression.BUG338_DoQryBindTrim in 'Regression\Test.Regression.BUG338_DoQryBindTrim.pas',
  Test.Regression.CR005_DoQryInt64Precision in 'Regression\Test.Regression.CR005_DoQryInt64Precision.pas',
  Test.Regression.BUG339_DoQrySweepInUse in 'Regression\Test.Regression.BUG339_DoQrySweepInUse.pas',
  Test.Regression.BUG340_PluginUnloadOrder in 'Regression\Test.Regression.BUG340_PluginUnloadOrder.pas',
  Test.Regression.BUG341_ObjectPoolCallbackOutsideLock in 'Regression\Test.Regression.BUG341_ObjectPoolCallbackOutsideLock.pas',
  Test.Regression.BUG342_EventBusMainThreadDrain in 'Regression\Test.Regression.BUG342_EventBusMainThreadDrain.pas',
  Test.Regression.BUG343_SchedulerStartRace in 'Regression\Test.Regression.BUG343_SchedulerStartRace.pas',
  Test.Regression.BUG344_WorkerQueueTimeoutSlotReuse in 'Regression\Test.Regression.BUG344_WorkerQueueTimeoutSlotReuse.pas',
  Test.Regression.BUG345_PoolReleaseInvalidate in 'Regression\Test.Regression.BUG345_PoolReleaseInvalidate.pas',
  Test.Regression.BUG346_JobQueueConcurrentDequeue in 'Regression\Test.Regression.BUG346_JobQueueConcurrentDequeue.pas',
  Test.Regression.BUG347_DoQryConnectionSerialize in 'Regression\Test.Regression.BUG347_DoQryConnectionSerialize.pas',
  // WO-20261003-MC-甲-ORPHANREG batch1: signature + crypto primitives (6)
  Test.Regression.BUG013_RSASignature in 'Regression\Test.Regression.BUG013_RSASignature.pas',
  Test.Regression.BUG014_WeChatPaySignature in 'Regression\Test.Regression.BUG014_WeChatPaySignature.pas',
  Test.Regression.BUG033_WeakEncryption in 'Regression\Test.Regression.BUG033_WeakEncryption.pas',
  Test.Regression.BUG035_InsecureRandom in 'Regression\Test.Regression.BUG035_InsecureRandom.pas',
  Test.Regression.BUG037_KeyDerivation in 'Regression\Test.Regression.BUG037_KeyDerivation.pas',
  Test.Regression.BUG058_XOREncryption in 'Regression\Test.Regression.BUG058_XOREncryption.pas',
  // WO-20261003-MC-甲-ORPHANREG batch2: security posture + in-flight gate (6)
  Test.Regression.A8_InFlightUnloadGate in 'Regression\Test.Regression.A8_InFlightUnloadGate.pas',
  Test.Regression.BUG062_PluginSandbox in 'Regression\Test.Regression.BUG062_PluginSandbox.pas',
  Test.Regression.BUG063_PluginConfigBypass in 'Regression\Test.Regression.BUG063_PluginConfigBypass.pas',
  Test.Regression.BUG066_PathTraversal in 'Regression\Test.Regression.BUG066_PathTraversal.pas',
  Test.Regression.BUG070_LogInjection in 'Regression\Test.Regression.BUG070_LogInjection.pas',
  Test.Regression.BUG073_EventTypeInjection in 'Regression\Test.Regression.BUG073_EventTypeInjection.pas',
  // WO-20261003-MC-甲-ORPHANREG batch3: concurrency + serialization + visual (7)
  Test.Regression.BUG001_AnimationMemoryLeak in 'Regression\Test.Regression.BUG001_AnimationMemoryLeak.pas',
  Test.Regression.BUG009_LoggingRace in 'Regression\Test.Regression.BUG009_LoggingRace.pas',
  Test.Regression.BUG010_WorkerQueueRace in 'Regression\Test.Regression.BUG010_WorkerQueueRace.pas',
  Test.Regression.BUG054_SemaphoreLeak in 'Regression\Test.Regression.BUG054_SemaphoreLeak.pas',
  Test.Regression.BUG059_JsonDeserializationType in 'Regression\Test.Regression.BUG059_JsonDeserializationType.pas',
  Test.Regression.BUG060_SerializationDepth in 'Regression\Test.Regression.BUG060_SerializationDepth.pas',
  Test.Regression.CR606_FrameDifferAlpha in 'Regression\Test.Regression.CR606_FrameDifferAlpha.pas',
  Test.Regression.P3ARCH02_A4 in 'Regression\Test.Regression.P3ARCH02_A4.pas',
  // WO-20261212-030 GB4: 测试跑自检/排放（emission）逻辑的脚本级自测
  Test.RunnerEmission in 'Test.RunnerEmission.pas',
  // REVIEW5-GOV-007: DeepFlow production source code and tests
  DeepFlow.Message in '..\DeepFlow\Source\Core\DeepFlow.Message.pas',
  DeepFlow.Role in '..\DeepFlow\Source\Core\DeepFlow.Role.pas',
  DeepFlow.Config in '..\DeepFlow\Source\Core\DeepFlow.Config.pas',
  DeepFlow.Engine in '..\DeepFlow\Source\Core\DeepFlow.Engine.pas',
  DeepFlow.Commander in '..\DeepFlow\Source\Roles\DeepFlow.Commander.pas',
  DeepFlow.Executor in '..\DeepFlow\Source\Roles\DeepFlow.Executor.pas',
  DeepFlow.Guard in '..\DeepFlow\Source\Roles\DeepFlow.Guard.pas',
  DeepFlow.Chronicler in '..\DeepFlow\Source\Roles\DeepFlow.Chronicler.pas',
  DeepFlow.Workflow.Definition in '..\DeepFlow\Source\Workflow\DeepFlow.Workflow.Definition.pas',
  DeepFlow.Workflow.Context in '..\DeepFlow\Source\Workflow\DeepFlow.Workflow.Context.pas',
  DeepFlow.Skill.Client in '..\DeepFlow\Source\AI\DeepFlow.Skill.Client.pas',
  Test.DeepFlow.Engine in '..\DeepFlow\Tests\Test.DeepFlow.Engine.pas',
  // REVIEW5-UI-006: Design-time registration architecture tests
  Test.DeepBase.DesignTime.Registration in 'Test.DeepBase.DesignTime.Registration.pas',
  // Core units
  DeepBase.Types in '..\Core\DeepBase.Types.pas',
  DeepBase.Manager in '..\Core\DeepBase.Manager.pas',
  DeepBase.Unlock in '..\Features\DeepBase.Unlock.pas',
  DeepBase.Config in '..\Core\DeepBase.Config.pas',
  DeepBase.IoC in '..\Core\DeepBase.IoC.pas',
  DeepBase.i18n in '..\Core\DeepBase.i18n.pas',
  DeepBase.FormState in '..\Core\DeepBase.FormState.pas',
  DeepBase.Logging in '..\Core\DeepBase.Logging.pas',
  DeepBase.MRU in '..\Core\DeepBase.MRU.pas',
  DeepBase.Hotkeys in '..\Core\DeepBase.Hotkeys.pas',
  DeepBase.Theme in '..\Core\DeepBase.Theme.pas',
  DeepBase.License in '..\Core\DeepBase.License.pas',
  DeepBase.RateLimiter in '..\Core\DeepBase.RateLimiter.pas',
  DeepBase.FeatureFlags in '..\Core\DeepBase.FeatureFlags.pas',
  // SchemaAdapter 单元（REVIEW5-DATA-003）
  DeepBase.SchemaAdapter.Types in '..\Core\DeepBase.SchemaAdapter.Types.pas',
  DeepBase.SchemaAdapter in '..\Core\DeepBase.SchemaAdapter.pas',
  DeepBase.SchemaAdapter.Registry in '..\Core\DeepBase.SchemaAdapter.Registry.pas',
  DeepBase.SchemaAdapter.WeChat39x in '..\Core\DeepBase.SchemaAdapter.WeChat39x.pas',
  DeepBase.SchemaAdapter.WeChat4x in '..\Core\DeepBase.SchemaAdapter.WeChat4x.pas',
  DeepBase.External.Types in '..\Core\DeepBase.External.Types.pas',
  // DoQry 集成模块（Persistence 包的唯一实现）
  DeepBase.DB.DoQry in '..\Persistence\DeepBase.DB.DoQry.pas',
  DeepBase.Persistence.Manager.FireDAC in '..\Persistence\DeepBase.Persistence.Manager.FireDAC.pas',
  DeepBase.Persistence.License.FireDAC in '..\Persistence\DeepBase.Persistence.License.FireDAC.pas',
  DeepBase.Persistence.Exception.FireDAC in '..\Persistence\DeepBase.Persistence.Exception.FireDAC.pas',
  DeepBase.Persistence.Diagnose.FireDAC in '..\Persistence\DeepBase.Persistence.Diagnose.FireDAC.pas',
  DeepBase.Persistence.ORM.FireDAC in '..\Persistence\DeepBase.Persistence.ORM.FireDAC.pas',
  DeepBase.Persistence.LLM.FireDAC in '..\Persistence\DeepBase.Persistence.LLM.FireDAC.pas',
  DeepBase.Persistence.TestHelper.FireDAC in '..\Persistence\DeepBase.Persistence.TestHelper.FireDAC.pas',
  // LLM unit for LLM tests
  DeepBase.LLM in '..\Core\DeepBase.LLM.pas',
  DeepBase.LLM.Manager in '..\Core\DeepBase.LLM.Manager.pas',
  DeepBase.IntentClarification in '..\Features\DeepBase.IntentClarification.pas',
  DeepBase.IntentClarification.Logging in '..\Features\DeepBase.IntentClarification.Logging.pas',
  DeepBase.IntentClarification.Types in '..\Features\DeepBase.IntentClarification.Types.pas',
  DeepBase.IntentClarification.Interfaces in '..\Features\DeepBase.IntentClarification.Interfaces.pas',
  DeepBase.IntentClarification.Engine in '..\Features\DeepBase.IntentClarification.Engine.pas',
  DeepBase.IntentClarification.IoC in '..\Features\DeepBase.IntentClarification.IoC.pas',
  DeepBase.IntentClarification.Provider.L0 in '..\Features\DeepBase.IntentClarification.Provider.L0.pas',
  DeepBase.IntentClarification.Provider.L1 in '..\Features\DeepBase.IntentClarification.Provider.L1.pas',
  DeepBase.IntentClarification.Provider.L2 in '..\Features\DeepBase.IntentClarification.Provider.L2.pas',
  DeepBase.IntentClarification.Provider.L3 in '..\Features\DeepBase.IntentClarification.Provider.L3.pas',
  DeepBase.IntentClarification.Provider.L4 in '..\Features\DeepBase.IntentClarification.Provider.L4.pas',
  DeepBase.IntentClarification.Session in '..\Features\DeepBase.IntentClarification.Session.pas',
  DeepBase.IntentClarification.SessionFSM in '..\Features\DeepBase.IntentClarification.SessionFSM.pas',
  DeepBase.IntentClarification.Router in '..\Features\DeepBase.IntentClarification.Router.pas',
  DeepBase.IntentClarification.SignalDetector in '..\Features\DeepBase.IntentClarification.SignalDetector.pas',
  DeepBase.IntentClarification.Budget in '..\Features\DeepBase.IntentClarification.Budget.pas',
  DeepBase.IntentClarification.Exit in '..\Features\DeepBase.IntentClarification.Exit.pas',
  DeepBase.IntentClarification.OptionFrame in '..\Features\DeepBase.IntentClarification.OptionFrame.pas',
  DeepBase.IntentClarification.Storage in '..\Persistence\DeepBase.IntentClarification.Storage.pas',
  DeepBase.IntentClarification.Metrics in '..\Features\DeepBase.IntentClarification.Metrics.pas',
  DeepBase.IntentClarification.FeatureConfig in '..\Features\DeepBase.IntentClarification.FeatureConfig.pas',
  DeepBase.IntentClarification.Templates in '..\Features\DeepBase.IntentClarification.Templates.pas',
  DeepBase.IntentClarification.Validation in '..\Features\DeepBase.IntentClarification.Validation.pas',
  DeepBase.IntentClarification.LLMResilience in '..\Features\DeepBase.IntentClarification.LLMResilience.pas',
  DeepBase.IntentClarification.Anticipation in '..\Features\DeepBase.IntentClarification.Anticipation.pas',
  DeepBase.IntentClarification.Degradation in '..\Features\DeepBase.IntentClarification.Degradation.pas',
  DeepBase.IntentClarification.Moments in '..\Features\DeepBase.IntentClarification.Moments.pas',
  DeepBase.IntentClarification.Rapport in '..\Features\DeepBase.IntentClarification.Rapport.pas',
  DeepBase.IntentClarification.Registration in '..\Features\DeepBase.IntentClarification.Registration.pas',
  DeepBase.BrowserAutomation in '..\Features\DeepBase.BrowserAutomation.pas',
  DeepBase.Browser.Types in '..\Features\DeepBase.Browser.Types.pas',
  DeepBase.Browser.Registry in '..\Features\DeepBase.Browser.Registry.pas',
  DeepBase.Browser.Recovery in '..\Features\DeepBase.Browser.Recovery.pas',
  DeepBase.Browser.ResponseWaiter in '..\Features\DeepBase.Browser.ResponseWaiter.pas',
  DeepBase.Browser.Session in '..\Features\DeepBase.Browser.Session.pas',
  DeepBase.Browser.CDP in '..\Features\DeepBase.Browser.CDP.pas',
  DeepBase.Browser.Service in '..\Features\DeepBase.Browser.Service.pas',
  DeepBase.Browser.Events in '..\Features\DeepBase.Browser.Events.pas',
  DeepBase.Browser.Selectors in '..\Features\DeepBase.Browser.Selectors.pas',
  DeepBase.Browser.WindowPool in '..\Features\DeepBase.Browser.WindowPool.pas',
  DeepBase.Browser.Vision in '..\Features\DeepBase.Browser.Vision.pas',
  DeepBase.Browser.ScriptStore in '..\Features\DeepBase.Browser.ScriptStore.pas',
  DeepBase.Browser.AutomationAdapter in '..\Features\DeepBase.Browser.AutomationAdapter.pas',
  DeepBase.Browser.PageDriver in '..\Features\DeepBase.Browser.PageDriver.pas',
  DeepBase.Browser.IoC in '..\Features\DeepBase.Browser.IoC.pas',
  DeepBase.Inference.Types in '..\Features\DeepBase.Inference.Types.pas',
  DeepBase.Inference.Runtime in '..\Features\DeepBase.Inference.Runtime.pas',
  DeepBase.Inference.Session in '..\Features\DeepBase.Inference.Session.pas',
  DeepBase.Inference.Service in '..\Features\DeepBase.Inference.Service.pas',
  DeepBase.Inference.IoC in '..\Features\DeepBase.Inference.IoC.pas',
  // Payment & Social integration units
  DeepBase.Authorization in '..\Core\DeepBase.Authorization.pas',
  DeepBase.Interfaces in '..\Core\DeepBase.Interfaces.pas',
  DeepBase.Payment in '..\ThirdParty\Payment\DeepBase.Payment.pas',
  DeepBase.Commerce.Types in '..\Features\DeepBase.Commerce.Types.pas',
  DeepBase.Commerce.Storage in '..\Features\DeepBase.Commerce.Storage.pas',
  DeepBase.Commerce.Service in '..\Features\DeepBase.Commerce.Service.pas',
  DeepBase.Commerce.Backend.Contract in '..\Features\DeepBase.Commerce.Backend.Contract.pas',
  DeepBase.Commerce.Backend.Http in '..\Features\DeepBase.Commerce.Backend.Http.pas',
  DeepBase.Speech.Types in '..\Features\DeepBase.Speech.Types.pas',
  DeepBase.Speech.VAD in '..\Features\DeepBase.Speech.VAD.pas',
  DeepBase.Speech.Audio.WinMM in '..\Features\DeepBase.Speech.Audio.WinMM.pas',
  DeepBase.Speech.ASR.Baidu in '..\Features\DeepBase.Speech.ASR.Baidu.pas',
  DeepBase.Speech.ASR.SAPI in '..\Features\DeepBase.Speech.ASR.SAPI.pas',
  DeepBase.Speech.ASR.SAPIAdapter in '..\Features\DeepBase.Speech.ASR.SAPIAdapter.pas',
  DeepBase.Speech.ASR.SenseVoice in '..\Features\DeepBase.Speech.ASR.SenseVoice.pas',
  DeepBase.Speech.TTS.Edge in '..\Features\DeepBase.Speech.TTS.Edge.pas',
  DeepBase.Speech.TTS.StepFun in '..\Features\DeepBase.Speech.TTS.StepFun.pas',
  DeepBase.Speech.Service in '..\Features\DeepBase.Speech.Service.pas',
  DeepBase.Speech.MFCC in '..\Features\DeepBase.Speech.MFCC.pas',
  DeepBase.Speech.DTW in '..\Features\DeepBase.Speech.DTW.pas',
  DeepBase.Speech.Voiceprint.Contracts in '..\Features\DeepBase.Speech.Voiceprint.Contracts.pas',
  DeepBase.Speech.Voiceprint in '..\Features\DeepBase.Speech.Voiceprint.pas',
  DeepBase.Social in '..\ThirdParty\Social\DeepBase.Social.pas',
  DeepBase.Social.OAuth in '..\ThirdParty\Social\DeepBase.Social.OAuth.pas',
  DeepBase.Social.WeChat in '..\ThirdParty\Social\DeepBase.Social.WeChat.pas',
  DeepBase.Social.Weibo in '..\ThirdParty\Social\DeepBase.Social.Weibo.pas',
  DeepBase.Social.QQ in '..\ThirdParty\Social\DeepBase.Social.QQ.pas',
  DeepBase.Metrics in '..\Core\DeepBase.Metrics.pas',
  DeepBase.Compression in '..\Core\DeepBase.Compression.pas',
  DeepBase.Diagnose in '..\Core\DeepBase.Diagnose.pas',
  DeepBase.Schema in '..\Core\DeepBase.Schema.pas',
  DeepBase.Benchmark in '..\Core\DeepBase.Benchmark.pas',
  // Cache unit for PerformanceSuite tests
  DeepBase.Cache in '..\Core\DeepBase.Cache.pas',
  // Security unit for Security tests
  DeepBase.Security in '..\Core\DeepBase.Security.pas',
  // Services units for HealthCheck tests
  DeepBase.Services.HealthCheck in '..\Core\DeepBase.Services.HealthCheck.pas',
  // Exception handler unit for Exception tests
  DeepBase.Exception in '..\Core\DeepBase.Exception.pas',
  DeepBase.VCL.ExceptionAdapter in '..\VCL\DeepBase.VCL.ExceptionAdapter.pas',
  // Memory unit for Memory tests
  DeepBase.ObjectPool in '..\Core\DeepBase.ObjectPool.pas',
  DeepBase.Memory in '..\Core\DeepBase.Memory.pas',
  // TrayIcon unit for TrayIcon tests
  DeepBase.TrayIcon in '..\Core\DeepBase.TrayIcon.pas',
  // WebService units
  DeepBase.WebAPI.Core in '..\Tools\WebService\DeepBase.WebAPI.Core.pas',
  DeepBase.WebAPI.Auth in '..\Tools\WebService\DeepBase.WebAPI.Auth.pas',
  DeepBase.WebAPI.WebSocket in '..\Tools\WebService\DeepBase.WebAPI.WebSocket.pas',
  DeepBase.WebAPI.OpenAPI in '..\Tools\WebService\DeepBase.WebAPI.OpenAPI.pas',
  DeepBase.WebAPI.Observability in '..\Tools\WebService\DeepBase.WebAPI.Observability.pas',
  Test.DeepBase.HandleBoundProbe in 'Test.DeepBase.HandleBoundProbe.pas',
  // WO-20261215-053: 工作台七件套公共视觉能力 DUnitX 回归夹具
  Test.DeepBase.HB.WebViewHost in 'Test.DeepBase.HB.WebViewHost.pas',
  Test.DeepBase.HB.StatusStrip in 'Test.DeepBase.HB.StatusStrip.pas',
  Test.DeepBase.HB.Breadcrumb in 'Test.DeepBase.HB.Breadcrumb.pas',
  Test.DeepBase.HB.Drawer in 'Test.DeepBase.HB.Drawer.pas',
  Test.DeepBase.HB.WorkspacePreset in 'Test.DeepBase.HB.WorkspacePreset.pas',
  Test.DeepBase.HB.Menu in 'Test.DeepBase.HB.Menu.pas',
  Test.DeepBase.HB.Timeline in 'Test.DeepBase.HB.Timeline.pas',
  // WO-20261216-058: 功能熟练度 / 瀑布流向导 / 四形态伴随主壳 DUnitX 回归夹具
  Test.DeepBase.FeatureMastery in 'Test.DeepBase.FeatureMastery.pas',
  Test.DeepBase.GuidedFlow in 'Test.DeepBase.GuidedFlow.pas',
  Test.DeepBase.MorphShell in 'Test.DeepBase.MorphShell.pas';

{$IFNDEF TESTDeepInsight}
{$ENDIF}

begin
  // 仅在 DEBUG 构建启用进程退出内存泄漏检查。
  // Release/CI 构建关闭：DUnitX 框架自身在 TDUnitX.Destroy 之外仍保留
  // 部分缓存（如 Assert.OnAssert 匿名方法、RunResults 中的 JSON 元数据），
  // 这些属于框架泄漏而非业务代码泄漏，详见 BUG-285。
  {$IFDEF DEBUG}
  ReportMemoryLeaksOnShutdown := True;
  {$ELSE}
  ReportMemoryLeaksOnShutdown := False;
  {$ENDIF}

  {$IFDEF TESTDeepInsight}
  TestDeepInsight.DUnitX.RunRegisteredTests;
  {$ELSE}
  try
    if GetEnvironmentVariable('DEEPBASE_HANDLE_PROBE_TARGET') <> '' then
    begin
      ReportMemoryLeaksOnShutdown := False;
      if TryRunHandleBoundProbeFromEnv then
        Exit;
    end;

    // 检查是否有命令行参数
    TDUnitX.CheckCommandLine;

    // 把 Runner/Results 放在局部块里，让它们在 FastMM 的进程退出泄漏
    // 检查运行之前被 finalize，避免框架自身保留的接口引用被误报为泄漏。
    var AllPassed: Boolean;
    begin
      var LRunner: ITestRunner := TDUnitX.CreateRunner;
      LRunner.UseRTTI := True;
      LRunner.FailsOnNoAsserts := False;

      var LConsoleLogger: ITestLogger := TDUnitXConsoleLogger.Create(True);
      LRunner.AddLogger(LConsoleLogger);

      // 诊断日志记录器：把每个 fixture/test 事件写到文件，
      // 用于定位测试套件挂死的位置。
      // Incremental XML: rewritten after every finished case so a killed
      // process still leaves per-case results. Prefer the --xmlfile path;
      // fall back beside the diagnostic log.
      var LIncXml: string;
      if TDUnitX.Options.XMLOutputFile <> '' then
        LIncXml := TDUnitX.Options.XMLOutputFile
      else
        LIncXml := TPath.Combine(
          TPath.Combine(ExtractFilePath(ParamStr(0)), 'Logs'),
          'incremental-results.xml');
      var LDiagLogger: ITestLogger := TDunitXDiagnosticLogger.Create(
        TPath.Combine(
          TPath.Combine(ExtractFilePath(ParamStr(0)), 'Logs'),
          'test-diagnostic.log'),
        LIncXml);
      LRunner.AddLogger(LDiagLogger);

      // Keep stock NUnit logger too when XML path set (final summary shape).
      var LNUnitLogger: ITestLogger := nil;
      if TDUnitX.Options.XMLOutputFile <> '' then
      begin
        // Write stock NUnit to a sibling so it does not clobber incremental XML.
        LNUnitLogger := TDUnitXXMLNUnitFileLogger.Create(
          TDUnitX.Options.XMLOutputFile + '.final.xml');
        LRunner.AddLogger(LNUnitLogger);
      end;

      var LResults: IRunResults := LRunner.Execute;
      AllPassed := LResults.AllPassed;

      // 显式置空，确保接口在 FastMM 泄漏检查之前释放
      LResults := nil;
      LNUnitLogger := nil;
      LDiagLogger := nil;
      LConsoleLogger := nil;
      LRunner := nil;
    end;

    // 如果不是从 IDE 运行，等待用户输入
    {$IFNDEF CI}
    if TDUnitX.Options.ExitBehavior <> TDUnitXExitBehavior.Continue then
    begin
      System.Write('按回车键退出..');
      System.Readln;
    end;
    {$ENDIF}

    // 根据测试结果设置退出码
    if not AllPassed then
      System.ExitCode := 1;

  except
    on E: Exception do
    begin
      System.Writeln(E.ClassName, ': ', E.Message);
      System.ExitCode := 2;
    end;
  end;
  {$ENDIF}
end.
