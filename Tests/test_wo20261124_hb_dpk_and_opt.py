"""WO-20261124-DB-WP1..WP4 DeepBase HB Package & Deep Adoption TDD Suite."""
from __future__ import annotations

import os
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

REPO_ROOT = Path(r"D:\_Progs\02Business\DeepBase")
CAND_ROOT = Path.cwd().resolve()
RSVARS = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat")
MSBUILD = Path(r"C:\Windows\Microsoft.NET\Framework\v4.0.30319\MSBuild.exe")


def _read_cand(rel: str) -> str:
    p = CAND_ROOT / rel
    if not p.is_file():
        p = REPO_ROOT / rel
    raw = p.read_bytes()
    if rel.lower().endswith((".pas", ".dpr", ".dpk")):
        assert raw.startswith(b"\xef\xbb\xbf"), f"Missing UTF-8 BOM on {rel}"
    return raw.decode("utf-8-sig")


# --- DB-WP1: Package DPK Registration & Full Win64 Package Chain Build ---

def test_wp1_counterfactual_dpk_contains_all_new_units() -> None:
    core_dpk = _read_cand("DeepBaseCore.dpk")
    for unit in (
        "DeepBase.SecureMemory",
        "DeepBase.HB.StyleResolver",
        "DeepBase.HB.ViewportEngine",
    ):
        assert unit in core_dpk, f"DeepBaseCore.dpk must contain {unit}"

    vcl_dpk = _read_cand("DeepBaseVCL.dpk")
    for unit in (
        "DeepBase.VCL.HB.RenderInfra",
        "DeepBase.VCL.HB.GraphicControl",
    ):
        assert unit in vcl_dpk, f"DeepBaseVCL.dpk must contain {unit}"


def test_wp1_msbuild_win64_package_chain() -> None:
    assert RSVARS.is_file(), f"Missing {RSVARS}"
    assert MSBUILD.is_file(), f"Missing {MSBUILD}"
    # Build in formal repo ONLY after overlaying candidate .dpk into a temp copy?
    # Better: compile Core + VCL package chain using temp overlay of candidate .dpk files if in SPW workspace!
    if CAND_ROOT != REPO_ROOT and (CAND_ROOT / "DeepBaseCore.dpk").is_file():
        # Copy minimal dpk/dproj overlay into temp dir? MSBuild .dproj uses relative Core\ / VCL\ paths,
        # so verify via dcc64 package compile (-B) directly in temp dir against CAND_ROOT + REPO_ROOT!
        dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
        assert dcc64.is_file()
        subs = ("Core", "VCL", "Services", "Persistence", "Governance", "Features", "UI", "LLM", "Inference", "Platform")
        u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
            str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
        ]
        with tempfile.TemporaryDirectory(prefix="db_dpk_spw_") as td:
            tmp = Path(td)
            dcu = tmp / "dcu"
            dcp = tmp / "dcp"
            bpl = tmp / "bpl"
            dcu.mkdir(); dcp.mkdir(); bpl.mkdir()
            for res_file in (*REPO_ROOT.glob("DeepBase*.res"), *REPO_ROOT.glob("DeepBase*.otares")):
                shutil.copy2(res_file, tmp / res_file.name)
            u_path = ";".join([str(dcp), str(dcu), str(tmp), *u_dirs, str(REPO_ROOT)])
            ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell"
            for dpk_name in ("DeepBaseCore.dpk", "DeepBaseServices.dpk", "DeepBaseLLM.dpk", "DeepBaseFeatures.dpk", "DeepBaseVCL.dpk"):
                src_dpk = (CAND_ROOT / dpk_name) if (CAND_ROOT / dpk_name).is_file() else (REPO_ROOT / dpk_name)
                # Copy dpk into REPO_ROOT? Never mutate REPO_ROOT! Compile with -U pointing to REPO_ROOT and rewritten relative paths in tmp dpk
                txt = src_dpk.read_text(encoding="utf-8-sig")
                # Rewrite relative 'Core\...' / 'VCL\...' / 'Services\...' / 'LLM\...' / 'Features\...' paths to absolute REPO_ROOT (or CAND_ROOT if present)
                def _abs_in(m: re.Match[str]) -> str:
                    rel_p = m.group(1).replace("\\", "/")
                    cand_p = CAND_ROOT / rel_p
                    real_p = cand_p if cand_p.is_file() else (REPO_ROOT / rel_p)
                    return f"in '{str(real_p)}'"
                txt_abs = re.sub(r"in\s+'([^']+)'", _abs_in, txt)
                dst_dpk = tmp / dpk_name
                dst_dpk.write_bytes(b"\xef\xbb\xbf" + txt_abs.encode("utf-8"))
                build_flag = ["-B"] if dpk_name == "DeepBaseCore.dpk" else []
                cmd = [
                    str(dcc64), *build_flag, "-Q", "--codepage:65001",
                    f"-LE{bpl}", f"-LN{dcp}", f"-N0{dcu}",
                    f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
                    f"-NS{ns}", str(dst_dpk),
                ]
                cp = subprocess.run(cmd, cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=240)
                assert cp.returncode == 0, f"{dpk_name} compile failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-500:]}"
                for u in ("DeepBase.HB.StyleResolver", "DeepBase.HB.ViewportEngine", "DeepBase.VCL.HB.RenderInfra", "DeepBase.VCL.HB.GraphicControl"):
                    assert f"W1033 Unit '{u}'" not in cp.stdout, f"Implicit import W1033 for {u} in {dpk_name}"
        return

    # Formal workspace MSBuild full chain verification
    pkgs = ("DeepBaseCore.dproj", "DeepBaseServices.dproj", "DeepBaseLLM.dproj", "DeepBaseFeatures.dproj", "DeepBaseVCL.dproj")
    for proj in pkgs:
        cmd_str = f'call "{RSVARS}" && "{MSBUILD}" "{REPO_ROOT / proj}" /t:Build /p:Config=Debug /p:Platform=Win64 /v:minimal /nologo'
        cp = subprocess.run(["cmd.exe", "/c", cmd_str], cwd=str(REPO_ROOT), capture_output=True, text=True, timeout=240)
        assert cp.returncode == 0, f"MSBuild {proj} failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-500:]}"
        for u in ("DeepBase.HB.StyleResolver", "DeepBase.HB.ViewportEngine", "DeepBase.VCL.HB.RenderInfra", "DeepBase.VCL.HB.GraphicControl"):
            assert f"W1033 Unit '{u}'" not in cp.stdout, f"Implicit import W1033 for {u} in {proj}"


# --- DB-WP2A: Eliminate all 6 standalone animation TTimer.Create -> THbAnimationScheduler ---

_WP2A_FILES = (
    "VCL/DeepBase.VCL.HB.Glass.pas",
    "VCL/DeepBase.VCL.HB.Status.pas",
    "VCL/DeepBase.VCL.HB.Terminal.pas",
    "VCL/DeepBase.VCL.HB.Voice.pas",
    "VCL/DeepBase.VCL.HB.Controls.pas",
)


def test_wp2a_counterfactual_zero_anim_timers_and_scheduler_wired() -> None:
    for rel in _WP2A_FILES:
        txt = _read_cand(rel)
        assert "TTimer.Create" not in txt, f"{rel} still creates standalone TTimer instead of using THbAnimationScheduler"
        assert "THbAnimationScheduler" in txt, f"{rel} must wire animations through THbAnimationScheduler"
        assert "CM_SHOWINGCHANGED" in txt, f"{rel} must unsubscribe animations when hidden (CM_SHOWINGCHANGED)"


def test_wp2a_delphi_compile_and_hidden_zero_active_runtime() -> None:
    dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    assert dcc64.is_file()
    subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
    u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
        str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
    ]
    u_path = ";".join(u_dirs)
    ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
    dpr_code = """program ProbeWp2aTimers;
{$APPTYPE CONSOLE}
uses
  System.SysUtils, Vcl.Forms, Vcl.ExtCtrls,
  DeepBase.HB.Core, DeepBase.HB.PerfTier, DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.RenderInfra, DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Glass, DeepBase.VCL.HB.Status,
  DeepBase.VCL.HB.Terminal, DeepBase.VCL.HB.Voice;
var
  F: TForm;
  TabPanel: TPanel;
  Ring: THbProgressRing;
  Skel: THbSkeleton;
  Glass: THbGlassPanel;
  Dot: THbStatusDot;
  Blk: THbStreamBlock;
  Wave: THbVoiceWaveform;
begin
  Application.Initialize;
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  THbAnimationScheduler.Instance.ClearAll;

  F := TForm.CreateNew(nil);
  try
    F.SetBounds(0, 0, 760, 620);
    TabPanel := TPanel.Create(F);
    TabPanel.Parent := F;
    TabPanel.SetBounds(0, 0, 720, 560);

    // Form is NOT shown -> all animation controls must hold 0 active scheduler subscriptions!
    Ring := THbProgressRing.Create(F); Ring.Parent := TabPanel; Ring.SetBounds(8, 8, 74, 74); Ring.Indeterminate := True;
    Skel := THbSkeleton.Create(F); Skel.Parent := TabPanel; Skel.SetBounds(96, 8, 160, 20); Skel.Animated := True;
    Glass := THbGlassPanel.Create(F); Glass.Parent := TabPanel; Glass.SetBounds(270, 8, 160, 80); Glass.FadeIn(150);
    Dot := THbStatusDot.Create(F); Dot.Parent := TabPanel; Dot.SetBounds(450, 8, 32, 32); Dot.Pulse := True;
    Blk := THbStreamBlock.Create(F); Blk.Parent := TabPanel; Blk.SetBounds(8, 110, 460, 150);
    Wave := THbVoiceWaveform.Create(F); Wave.Parent := TabPanel; Wave.SetBounds(8, 280, 560, 120); Wave.StartRecording;

    if THbAnimationScheduler.Instance.ActiveCount <> 0 then
    begin
      Writeln('FAIL: hidden form has active animations = ', THbAnimationScheduler.Instance.ActiveCount);
      Halt(1);
    end;

    // Show form -> animated controls subscribe to the single shared scheduler
    F.Show;
    Application.ProcessMessages;
    if THbAnimationScheduler.Instance.ActiveCount < 4 then
    begin
      Writeln('FAIL: shown form expected >=4 active animations, got ', THbAnimationScheduler.Instance.ActiveCount);
      Halt(1);
    end;

    // Step scheduler deterministically without AV
    THbAnimationScheduler.Instance.StepForTest(16.0);
    THbAnimationScheduler.Instance.StepForTest(16.0);

    // Hide container tab + 2 scheduler ticks (>=60ms) -> IsWindowVisible(Handle)=False auto-unsubscribes all!
    TabPanel.Visible := False;
    Application.ProcessMessages;
    THbAnimationScheduler.Instance.StepForTest(50.0);
    THbAnimationScheduler.Instance.StepForTest(50.0);
    if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
    begin
      Writeln('FAIL: hidden tab leaked active=', THbAnimationScheduler.Instance.ActiveCount);
      Halt(1);
    end;

    // Show container tab again -> WM_PAINT / CM_SHOWINGCHANGED re-subscribes cleanly
    TabPanel.Visible := True;
    F.Invalidate;
    TabPanel.Invalidate;
    Application.ProcessMessages;
    F.Update;
    if THbAnimationScheduler.Instance.ActiveCount < 4 then
    begin
      Writeln('FAIL: re-shown tab expected >=4 active animations, got ', THbAnimationScheduler.Instance.ActiveCount);
      Halt(1);
    end;

    // Hide top-level form + 2 ticks (>=60ms) -> IsWindowVisible(Handle)=False guard auto-unsubscribes all!
    F.Hide;
    Application.ProcessMessages;
    THbAnimationScheduler.Instance.StepForTest(50.0);
    THbAnimationScheduler.Instance.StepForTest(50.0);
    if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
    begin
      Writeln('FAIL: hidden form leaked active=', THbAnimationScheduler.Instance.ActiveCount);
      Halt(1);
    end;
  finally
    F.Free;
  end;
  if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
  begin
    Writeln('FAIL: after destroy leaked active=', THbAnimationScheduler.Instance.ActiveCount);
    Halt(1);
  end;
  Writeln('WP2A_ALL_6_TIMERS_CONVERGED_OK');
end.
"""
    with tempfile.TemporaryDirectory(prefix="db_wp2a_") as td:
        tmp = Path(td)
        ob = tmp / "bin"; od = tmp / "dcu"
        ob.mkdir(); od.mkdir()
        dpr = tmp / "ProbeWp2aTimers.dpr"
        dpr.write_bytes(b"\xef\xbb\xbf" + dpr_code.encode("utf-8"))
        cmd = [
            str(dcc64), "-B", "-Q", "--codepage:65001",
            f"-E{ob}", f"-N0{od}",
            f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
            f"-NS{ns}", str(dpr),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=180)
        assert cp.returncode == 0, f"dcc64 failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-400:]}"
        rcp = subprocess.run([str(ob / "ProbeWp2aTimers.exe")], cwd=str(ob), capture_output=True, text=True, timeout=30)
        assert rcp.returncode == 0 and "WP2A_ALL_6_TIMERS_CONVERGED_OK" in rcp.stdout, (
            f"Runtime failed (rc={rcp.returncode}):\n{rcp.stdout}\n{rcp.stderr}"
        )


# --- DB-WP2B: Eliminate last 3 debounce/hover TTimer.Create + Per-Slot Pacing ---

def test_wp2b_counterfactual_zero_timers_across_all_hb() -> None:
    vcl_dir = REPO_ROOT / "VCL"
    offenders: list[str] = []
    for p in sorted(vcl_dir.glob("DeepBase.VCL.HB.*.pas")):
        if p.name == "DeepBase.VCL.HB.RenderInfra.pas":
            continue
        rel = f"VCL/{p.name}"
        txt = _read_cand(rel)
        if "TTimer.Create" in txt:
            offenders.append(rel)
    assert offenders == [], f"Standalone TTimer.Create remains outside RenderInfra: {offenders}"

    infra = _read_cand("VCL/DeepBase.VCL.HB.RenderInfra.pas")
    assert "AIntervalMs" in infra, "THbAnimationScheduler.Subscribe must support optional AIntervalMs pacing"
    assert "CurrentIntervalMs" in infra, "THbAnimationScheduler must expose CurrentIntervalMs"
    for rel in ("VCL/DeepBase.VCL.HB.CommandPalette.pas", "VCL/DeepBase.VCL.HB.VirtualList.pas"):
        txt = _read_cand(rel)
        assert "THbAnimationScheduler.Instance" in txt, f"{rel} must use THbAnimationScheduler.Instance"
    for rel in ("VCL/DeepBase.VCL.HB.Status.pas", "VCL/DeepBase.VCL.HB.Terminal.pas", "VCL/DeepBase.VCL.HB.Voice.pas"):
        txt = _read_cand(rel)
        assert "Subscribe(OnAnimTick, 60" in txt or "Subscribe(OnAnimTick, 50" in txt, (
            f"{rel} must pass ambient pacing interval (50..60ms) to THbAnimationScheduler.Subscribe"
        )


def test_wp2b_delphi_pacing_and_debounce_runtime() -> None:
    dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    assert dcc64.is_file()
    subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
    u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
        str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
    ]
    u_path = ";".join(u_dirs)
    ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
    dpr_code = """program ProbeWp2bSchedDebounce;
{$APPTYPE CONSOLE}
uses
  System.SysUtils, Vcl.Forms, Vcl.Controls, Vcl.StdCtrls, Vcl.ExtCtrls,
  DeepBase.HB.Core, DeepBase.HB.PerfTier, DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.RenderInfra, DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.CommandPalette, DeepBase.VCL.HB.VirtualList,
  DeepBase.VCL.HB.Status, DeepBase.VCL.HB.Terminal, DeepBase.VCL.HB.Voice;

type
  TTickProbe = class
  public
    Count: Integer;
    LastDelta: Double;
    procedure OnTick(ADeltaMs: Double);
  end;

procedure TTickProbe.OnTick(ADeltaMs: Double);
begin
  Inc(Count);
  LastDelta := ADeltaMs;
end;

function FindFirstEdit(AParent: TWinControl): TEdit;
var
  I: Integer;
begin
  Result := nil;
  for I := 0 to AParent.ControlCount - 1 do
  begin
    if AParent.Controls[I] is TEdit then
      Exit(TEdit(AParent.Controls[I]));
    if AParent.Controls[I] is TWinControl then
    begin
      Result := FindFirstEdit(TWinControl(AParent.Controls[I]));
      if Result <> nil then
        Exit;
    end;
  end;
end;

var
  Sched: THbAnimationScheduler;
  SlowProbe, FastProbe: TTickProbe;
  IdSlow, IdFast: Integer;
  F: TForm;
  Pal: THbCommandPalette;
  VList: THbVirtualList;
  Edt: TEdit;
begin
  Application.Initialize;
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  Sched := THbAnimationScheduler.Instance;
  Sched.ClearAll;

  // 1. Per-slot pacing & dynamic timer interval (ambient 60ms vs 60fps 0ms)
  SlowProbe := TTickProbe.Create;
  FastProbe := TTickProbe.Create;
  try
    IdSlow := Sched.Subscribe(SlowProbe.OnTick, 60.0);
    if Sched.CurrentIntervalMs < 50 then
    begin
      Writeln('FAIL: ambient 60ms slot expected CurrentIntervalMs>=50, got ', Sched.CurrentIntervalMs);
      Halt(1);
    end;
    Sched.StepForTest(30.0);
    if SlowProbe.Count <> 0 then
    begin
      Writeln('FAIL: 60ms slot fired early at 30ms');
      Halt(1);
    end;
    Sched.StepForTest(30.0);
    if (SlowProbe.Count <> 1) or (SlowProbe.LastDelta < 59.0) then
    begin
      Writeln('FAIL: 60ms slot expected count=1 delta>=59, got ', SlowProbe.Count, ' ', SlowProbe.LastDelta:0:2);
      Halt(1);
    end;

    IdFast := Sched.Subscribe(FastProbe.OnTick);
    if Sched.CurrentIntervalMs <> 16 then
    begin
      Writeln('FAIL: fast 60fps slot expected CurrentIntervalMs=16, got ', Sched.CurrentIntervalMs);
      Halt(1);
    end;
    Sched.StepForTest(500.0);
    if (FastProbe.Count <> 1) or (FastProbe.LastDelta > 50.001) then
    begin
      Writeln('FAIL: fast slot 50ms clamp broken, delta=', FastProbe.LastDelta:0:2);
      Halt(1);
    end;

    Sched.Unsubscribe(IdFast);
    if Sched.CurrentIntervalMs < 50 then
    begin
      Writeln('FAIL: after unsubscribing fast slot, expected CurrentIntervalMs>=50, got ', Sched.CurrentIntervalMs);
      Halt(1);
    end;
    Sched.Unsubscribe(IdSlow);
    if (Sched.ActiveCount <> 0) or Sched.IsRunning then
    begin
      Writeln('FAIL: scheduler did not stop at 0 active');
      Halt(1);
    end;
  finally
    SlowProbe.Free;
    FastProbe.Free;
  end;

  // 2. CommandPalette 80ms search debounce & VirtualList lifecycle
  F := TForm.CreateNew(nil);
  try
    F.SetBounds(0, 0, 760, 560);
    Pal := THbCommandPalette.Create(F);
    Pal.Parent := F;
    Pal.SetBounds(10, 10, 400, 240);
    Pal.AddCommand('cmd.alpha', 'Alpha Action', 'General', 'Ctrl+A', '');
    Pal.AddCommand('cmd.beta', 'Beta Action', 'General', 'Ctrl+B', '');

    VList := THbVirtualList.Create(F);
    VList.Parent := F;
    VList.SetBounds(10, 260, 400, 240);
    VList.AddItem('1', 'g1', 'Group 1', 'First Row', 'Sum1', '', btBrand, 'OK', nil);
    VList.AddItem('2', 'g1', 'Group 1', 'Second Row', 'Sum2', '', btSuccess, 'OK', nil);

    if Sched.ActiveCount <> 0 then
    begin
      Writeln('FAIL: idle CommandPalette+VirtualList has active slots=', Sched.ActiveCount);
      Halt(1);
    end;

    Edt := FindFirstEdit(Pal);
    if Edt = nil then
    begin
      Writeln('FAIL: CommandPalette internal TEdit not found');
      Halt(1);
    end;

    if Pal.FilteredCount <> 2 then
    begin
      Writeln('FAIL: expected initial FilteredCount=2, got ', Pal.FilteredCount);
      Halt(1);
    end;

    // Typing triggers 80ms debounce via THbAnimationScheduler
    Edt.Text := 'nomatch_xyz';
    if (Sched.ActiveCount <> 1) or (Pal.FilteredCount <> 2) then
    begin
      Writeln('FAIL: debounce did not defer rebuild: active=', Sched.ActiveCount, ' count=', Pal.FilteredCount);
      Halt(1);
    end;
    Sched.StepForTest(40.0);
    if (Sched.ActiveCount <> 1) or (Pal.FilteredCount <> 2) then
    begin
      Writeln('FAIL: debounce fired early at 40ms');
      Halt(1);
    end;
    Sched.StepForTest(45.0);
    if (Sched.ActiveCount <> 0) or Sched.IsRunning or (Pal.FilteredCount <> 0) then
    begin
      Writeln('FAIL: debounce did not fire/stop at 85ms: active=', Sched.ActiveCount, ' count=', Pal.FilteredCount);
      Halt(1);
    end;
  finally
    F.Free;
  end;

  if (Sched.ActiveCount <> 0) or Sched.IsRunning then
  begin
    Writeln('FAIL: leaked scheduler slot after destroy');
    Halt(1);
  end;
  Writeln('WP2B_ZERO_TIMERS_AND_PACING_OK');
end.
"""
    with tempfile.TemporaryDirectory(prefix="db_wp2b_") as td:
        tmp = Path(td)
        ob = tmp / "bin"; od = tmp / "dcu"
        ob.mkdir(); od.mkdir()
        dpr = tmp / "ProbeWp2bSchedDebounce.dpr"
        dpr.write_bytes(b"\xef\xbb\xbf" + dpr_code.encode("utf-8"))
        cmd = [
            str(dcc64), "-B", "-Q", "--codepage:65001",
            f"-E{ob}", f"-N0{od}",
            f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
            f"-NS{ns}", str(dpr),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=180)
        assert cp.returncode == 0, f"dcc64 failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-400:]}"
        rcp = subprocess.run([str(ob / "ProbeWp2bSchedDebounce.exe")], cwd=str(ob), capture_output=True, text=True, timeout=30)
        assert rcp.returncode == 0 and "WP2B_ZERO_TIMERS_AND_PACING_OK" in rcp.stdout, (
            f"Runtime failed (rc={rcp.returncode}):\n{rcp.stdout}\n{rcp.stderr}"
        )


# --- DB-WP3A: Waterfall TextMeasureCache + Controls ShadowCache & Scratchpad + Ambient 60ms ---

def test_wp3a_counterfactual_cache_and_scratchpad() -> None:
    wf = _read_cand("VCL/DeepBase.VCL.HB.Waterfall.pas")
    assert "TBitmap.Create" not in wf, "Waterfall.pas must replace TBitmap.Create text measurement with THbTextMeasureCache"
    assert "THbTextMeasureCache.MeasureText" in wf, "Waterfall.pas must call THbTextMeasureCache.MeasureText"

    ctrl = _read_cand("VCL/DeepBase.VCL.HB.Controls.pas")
    assert "TGPSolidBrush.Create" not in ctrl, "Controls.pas must migrate all TGPSolidBrush.Create to THbGdiPlusScratchpad.SolidBrush"
    assert "THbShadowCache.DrawShadow" in ctrl, "HbDrawWebRoundedSurface must delegate elevation shadows to THbShadowCache.DrawShadow"
    assert ctrl.count("Subscribe(OnAnimTick, 60") + ctrl.count("Subscribe(OnAnimTick, 50") >= 2, (
        "THbProgressRing and THbSkeleton in Controls.pas must use 50..60ms ambient pacing"
    )


def test_wp3a_delphi_compile_and_cache_runtime() -> None:
    dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    assert dcc64.is_file()
    subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
    u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
        str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
    ]
    u_path = ";".join(u_dirs)
    ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
    dpr_code = """program ProbeWp3aCacheScratchpad;
{$APPTYPE CONSOLE}
uses
  Winapi.GDIPAPI, Winapi.GDIPOBJ,
  System.SysUtils, Vcl.Forms, Vcl.Graphics, Vcl.Controls,
  DeepBase.HB.Core, DeepBase.HB.PerfTier, DeepBase.HB.Waterfall.Types,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.RenderInfra, DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Waterfall;
var
  F: TForm;
  Bmp: TBitmap;
  G: TGPGraphics;
  WF: THbFacetWaterfall;
  Ring: THbProgressRing;
  Skel: THbSkeleton;
  Btn: THbButton;
  Dual: THbDualButton;
  Chip: THbChip;
  Badge: THbBadge;
  Av: THbAvatar;
  Toast: THbToast;
  Hdr: THbSectionHeader;
  Flex: THbFlexPanel;
begin
  Application.Initialize;
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  THbAnimationScheduler.Instance.ClearAll;
  THbShadowCache.Clear;
  THbTextMeasureCache.Clear;

  // 1. HbDrawWebRoundedSurface with Elevation>0 must populate THbShadowCache
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(240, 120);
    G := TGPGraphics.Create(Bmp.Canvas.Handle);
    try
      HbDrawWebRoundedSurface(G, MakeRect(16.0, 16.0, 180.0, 72.0), 12.0,
        THbTheme.Tokens.SurfaceAlt, THbTheme.Tokens.Border, 2, False);
    finally
      G.Free;
    end;
    if THbShadowCache.CacheCount < 1 then
    begin
      Writeln('FAIL: HbDrawWebRoundedSurface did not populate THbShadowCache');
      Halt(1);
    end;
  finally
    Bmp.Free;
  end;

  // 2. Waterfall layout/update uses THbTextMeasureCache & Controls paint/pace cleanly
  F := TForm.CreateNew(nil);
  try
    F.SetBounds(0, 0, 960, 640);
    WF := THbFacetWaterfall.Create(F);
    WF.Parent := F;
    WF.SetBounds(8, 8, 520, 320);
    WF.Granularity := gFinest;
    WF.BeginUpdate;
    try
      WF.AddFacet('c1', 'Core', 2);
      WF.AddCard('id1', 'c1', 'Core', 'Card One', 'Summary line 1',
        'Detailed long description text to trigger wrapped text measurement in cache.', '',
        Succ(wisNormal), btBrand);
      WF.AddCard('id2', 'c1', 'Core', 'Card Two', 'Summary line 2',
        'Second detail paragraph.', '', Succ(wisNormal), btSuccess);
    finally
      WF.EndUpdate;
    end;

    Btn := THbButton.Create(F); Btn.Parent := F; Btn.SetBounds(540, 8, 120, 34); Btn.Caption := 'OK';
    Dual := THbDualButton.Create(F); Dual.Parent := F; Dual.SetBounds(540, 50, 220, 36);
    Chip := THbChip.Create(F); Chip.Parent := F; Chip.SetBounds(540, 94, 110, 28); Chip.Caption := 'Chip';
    Badge := THbBadge.Create(F); Badge.Parent := F; Badge.SetBounds(660, 94, 80, 24); Badge.Caption := 'NEW';
    Av := THbAvatar.Create(F); Av.Parent := F; Av.SetBounds(750, 90, 36, 36); Av.Initials := 'FY';
    Toast := THbToast.Create(F); Toast.Parent := F; Toast.SetBounds(540, 134, 340, 36); Toast.MessageText := 'Saved';
    Hdr := THbSectionHeader.Create(F); Hdr.Parent := F; Hdr.SetBounds(540, 178, 340, 28); Hdr.Title := 'Section';
    Flex := THbFlexPanel.Create(F); Flex.Parent := F; Flex.SetBounds(540, 212, 340, 44);
    Ring := THbProgressRing.Create(F); Ring.Parent := F; Ring.SetBounds(540, 266, 68, 68); Ring.Indeterminate := True;
    Skel := THbSkeleton.Create(F); Skel.Parent := F; Skel.SetBounds(620, 280, 180, 18); Skel.Animated := True;

    F.Show;
    Application.ProcessMessages;
    F.Update;

    if THbTextMeasureCache.CacheCount < 1 then
    begin
      Writeln('FAIL: Waterfall did not populate THbTextMeasureCache');
      Halt(1);
    end;

    if THbAnimationScheduler.Instance.CurrentIntervalMs < 50 then
    begin
      Writeln('FAIL: Ring+Skeleton ambient pacing expected CurrentIntervalMs>=50, got ',
        THbAnimationScheduler.Instance.CurrentIntervalMs);
      Halt(1);
    end;

    THbAnimationScheduler.Instance.StepForTest(50.0);
    THbAnimationScheduler.Instance.StepForTest(50.0);
    F.Hide;
    Application.ProcessMessages;
    THbAnimationScheduler.Instance.StepForTest(50.0);
    THbAnimationScheduler.Instance.StepForTest(50.0);
    if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
    begin
      Writeln('FAIL: hidden form leaked active=', THbAnimationScheduler.Instance.ActiveCount);
      Halt(1);
    end;
  finally
    F.Free;
  end;
  if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
  begin
    Writeln('FAIL: leaked scheduler slot after destroy');
    Halt(1);
  end;
  Writeln('WP3A_CACHE_AND_SCRATCHPAD_OK');
end.
"""
    with tempfile.TemporaryDirectory(prefix="db_wp3a_") as td:
        tmp = Path(td)
        ob = tmp / "bin"; od = tmp / "dcu"
        ob.mkdir(); od.mkdir()
        dpr = tmp / "ProbeWp3aCacheScratchpad.dpr"
        dpr.write_bytes(b"\xef\xbb\xbf" + dpr_code.encode("utf-8"))
        cmd = [
            str(dcc64), "-B", "-Q", "--codepage:65001",
            f"-E{ob}", f"-N0{od}",
            f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
            f"-NS{ns}", str(dpr),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=180)
        assert cp.returncode == 0, f"dcc64 failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-400:]}"
        rcp = subprocess.run([str(ob / "ProbeWp3aCacheScratchpad.exe")], cwd=str(ob), capture_output=True, text=True, timeout=30)
        assert rcp.returncode == 0 and "WP3A_CACHE_AND_SCRATCHPAD_OK" in rcp.stdout, (
            f"Runtime failed (rc={rcp.returncode}):\n{rcp.stdout}\n{rcp.stderr}"
        )


# --- DB-WP3B: Zero per-paint TGPSolidBrush.Create in Inputs/Choice/Cards/Glass/Status/Text ---

_WP3B_FILES = (
    "VCL/DeepBase.VCL.HB.Inputs.pas",
    "VCL/DeepBase.VCL.HB.Choice.pas",
    "VCL/DeepBase.VCL.HB.Cards.pas",
    "VCL/DeepBase.VCL.HB.Glass.pas",
    "VCL/DeepBase.VCL.HB.Status.pas",
    "VCL/DeepBase.VCL.HB.Text.pas",
)


def test_wp3b_counterfactual_zero_brush_alloc_batch2() -> None:
    offenders: list[str] = []
    for rel in _WP3B_FILES:
        txt = _read_cand(rel)
        if "TGPSolidBrush.Create" in txt:
            offenders.append(rel)
        assert "THbGdiPlusScratchpad.SolidBrush" in txt, f"{rel} must use THbGdiPlusScratchpad.SolidBrush"
    assert offenders == [], f"TGPSolidBrush.Create still present in WP3B files: {offenders}"


def test_wp3b_delphi_compile_and_paint_batch2() -> None:
    dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    assert dcc64.is_file()
    subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
    u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
        str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
    ]
    u_path = ";".join(u_dirs)
    ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
    dpr_code = """program ProbeWp3bBrushBatch2;
{$APPTYPE CONSOLE}
uses
  System.SysUtils, Vcl.Forms, Vcl.Controls,
  DeepBase.HB.Core, DeepBase.HB.PerfTier,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.RenderInfra, DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Inputs, DeepBase.VCL.HB.Choice,
  DeepBase.VCL.HB.Cards, DeepBase.VCL.HB.Glass,
  DeepBase.VCL.HB.Status, DeepBase.VCL.HB.Text;
var
  F: TForm;
  Edt: THbEdit;
  Cmb: THbComboBox;
  Chk: THbCheckBox;
  Tog: THbToggleSwitch;
  Sel: THbThemeSelector;
  Ch: THbChoiceDeck;
  Card: THbCard;
  Stat: THbStatBig;
  Row: THbListRow;
  Emp: THbEmptyState;
  Gls: THbGlassPanel;
  Dot: THbStatusDot;
  Txt: THbText;
begin
  Application.Initialize;
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  THbAnimationScheduler.Instance.ClearAll;

  F := TForm.CreateNew(nil);
  try
    F.SetBounds(0, 0, 1024, 720);
    Edt := THbEdit.Create(F); Edt.Parent := F; Edt.SetBounds(8, 8, 220, 34); Edt.PlaceholderText := 'Search...';
    Cmb := THbComboBox.Create(F); Cmb.Parent := F; Cmb.SetBounds(240, 8, 200, 34); Cmb.Items.Add('One'); Cmb.ItemIndex := 0;
    Chk := THbCheckBox.Create(F); Chk.Parent := F; Chk.SetBounds(450, 12, 120, 26); Chk.Caption := 'Checked'; Chk.Checked := True;
    Tog := THbToggleSwitch.Create(F); Tog.Parent := F; Tog.SetBounds(580, 12, 110, 28); Tog.Checked := True;
    Sel := THbThemeSelector.Create(F); Sel.Parent := F; Sel.SetBounds(700, 8, 280, 36);

    Ch := THbChoiceDeck.Create(F); Ch.Parent := F; Ch.SetBounds(8, 56, 360, 220); Ch.ContextTitle := 'Pick one';
    Card := THbCard.Create(F); Card.Parent := F; Card.SetBounds(380, 56, 260, 96); Card.Elevation := 2;
    Stat := THbStatBig.Create(F); Stat.Parent := Card; Stat.SetBounds(12, 12, 220, 68); Stat.Value := '99.9%'; Stat.Caption := 'Uptime';
    Row := THbListRow.Create(F); Row.Parent := F; Row.SetBounds(380, 164, 580, 56); Row.Title := 'Alice'; Row.Badge1Text := 'VIP';
    Emp := THbEmptyState.Create(F); Emp.Parent := F; Emp.SetBounds(8, 290, 360, 150); Emp.Title := 'Empty'; Emp.ActionCaption := 'Retry';
    Gls := THbGlassPanel.Create(F); Gls.Parent := F; Gls.SetBounds(380, 232, 320, 120); Gls.Acrylic := True;
    Dot := THbStatusDot.Create(F); Dot.Parent := F; Dot.SetBounds(720, 240, 140, 26); Dot.Status := sdSuccess; Dot.ShowLabel := True; Dot.Caption := 'Online';
    Txt := THbText.Create(F); Txt.Parent := F; Txt.SetBounds(720, 280, 220, 28); Txt.Role := trHeading; Txt.Caption := 'Heading';

    F.Show;
    Application.ProcessMessages;
    F.Update;
    // Switch dark theme & repaint all 6 units to verify zero brush lifetime / color bugs
    THbTheme.ApplyTheme('ocean-deep', hdComfortable);
    F.Invalidate;
    Application.ProcessMessages;
    F.Update;
  finally
    F.Free;
  end;
  if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
  begin
    Writeln('FAIL: leaked scheduler slot after WP3B destroy');
    Halt(1);
  end;
  Writeln('WP3B_BRUSH_BATCH2_OK');
end.
"""
    with tempfile.TemporaryDirectory(prefix="db_wp3b_") as td:
        tmp = Path(td)
        ob = tmp / "bin"; od = tmp / "dcu"
        ob.mkdir(); od.mkdir()
        dpr = tmp / "ProbeWp3bBrushBatch2.dpr"
        dpr.write_bytes(b"\xef\xbb\xbf" + dpr_code.encode("utf-8"))
        cmd = [
            str(dcc64), "-B", "-Q", "--codepage:65001",
            f"-E{ob}", f"-N0{od}",
            f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
            f"-NS{ns}", str(dpr),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=180)
        assert cp.returncode == 0, f"dcc64 failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-400:]}"
        rcp = subprocess.run([str(ob / "ProbeWp3bBrushBatch2.exe")], cwd=str(ob), capture_output=True, text=True, timeout=30)
        assert rcp.returncode == 0 and "WP3B_BRUSH_BATCH2_OK" in rcp.stdout, (
            f"Runtime failed (rc={rcp.returncode}):\n{rcp.stdout}\n{rcp.stderr}"
        )


# --- DB-WP3C: Zero per-paint TGPSolidBrush.Create in Voice/PageControl/Tray/NavTree/Terminal/Dialogs/SectionHost ---

_WP3C_FILES = (
    "VCL/DeepBase.VCL.HB.Voice.pas",
    "VCL/DeepBase.VCL.HB.PageControl.pas",
    "VCL/DeepBase.VCL.HB.Tray.pas",
    "VCL/DeepBase.VCL.HB.NavTree.pas",
    "VCL/DeepBase.VCL.HB.Terminal.pas",
    "VCL/DeepBase.VCL.HB.Dialogs.pas",
    "VCL/DeepBase.VCL.HB.SectionHost.pas",
)


def test_wp3c_counterfactual_zero_brush_alloc_batch3() -> None:
    offenders: list[str] = []
    for rel in _WP3C_FILES:
        txt = _read_cand(rel)
        if "TGPSolidBrush.Create" in txt:
            offenders.append(rel)
        assert "THbGdiPlusScratchpad.SolidBrush" in txt, f"{rel} must use THbGdiPlusScratchpad.SolidBrush"
    assert offenders == [], f"TGPSolidBrush.Create still present in WP3C files: {offenders}"


def test_wp3c_delphi_compile_and_paint_batch3() -> None:
    dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    assert dcc64.is_file()
    subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
    u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
        str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
    ]
    u_path = ";".join(u_dirs)
    ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
    dpr_code = """program ProbeWp3cBrushBatch3;
{$APPTYPE CONSOLE}
uses
  System.SysUtils, Vcl.Forms, Vcl.Controls,
  DeepBase.HB.Core, DeepBase.HB.PerfTier,
  DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.RenderInfra, DeepBase.VCL.HB.Controls,
  DeepBase.VCL.HB.Voice, DeepBase.VCL.HB.PageControl,
  DeepBase.VCL.HB.Tray, DeepBase.VCL.HB.NavTree,
  DeepBase.VCL.HB.Terminal, DeepBase.VCL.HB.Dialogs,
  DeepBase.VCL.HB.SectionHost;
var
  F: TForm;
  Wave: THbVoiceWaveform;
  VCard: THbVoiceFieldCard;
  Pg: THbPageControl;
  Nav: THbNavTree;
  KV: THbKeyValRow;
  Blk: THbStreamBlock;
  Sum: THbSummaryBar;
  Sec: THbSectionHost;
  TrayMenu: THbTrayMenu;
begin
  Application.Initialize;
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
  THbAnimationScheduler.Instance.ClearAll;

  F := TForm.CreateNew(nil);
  try
    F.SetBounds(0, 0, 1080, 740);
    Wave := THbVoiceWaveform.Create(F); Wave.Parent := F; Wave.SetBounds(8, 8, 300, 96);
    VCard := THbVoiceFieldCard.Create(F); VCard.Parent := F; VCard.SetBounds(320, 8, 320, 96);
    Pg := THbPageControl.Create(F); Pg.Parent := F; Pg.SetBounds(8, 116, 480, 160);
    Nav := THbNavTree.Create(F); Nav.Parent := F; Nav.SetBounds(500, 116, 220, 260);
    KV := THbKeyValRow.Create(F); KV.Parent := F; KV.SetBounds(8, 290, 480, 36);
    Blk := THbStreamBlock.Create(F); Blk.Parent := F; Blk.SetBounds(8, 336, 480, 120);
    Sum := THbSummaryBar.Create(F); Sum.Parent := F; Sum.SetBounds(8, 468, 480, 44);
    Sec := THbSectionHost.Create(F); Sec.Parent := F; Sec.SetBounds(500, 390, 480, 180);
    TrayMenu := THbTrayMenu.Create(F);
    TrayMenu.AddItem('Open Window', nil);
    TrayMenu.AddItem('Exit', nil);

    F.Show;
    Application.ProcessMessages;
    F.Update;
    THbTheme.ApplyTheme('ocean-deep', hdComfortable);
    F.Invalidate;
    Application.ProcessMessages;
    F.Update;
    F.Hide;
    Application.ProcessMessages;
    THbAnimationScheduler.Instance.StepForTest(50.0);
    THbAnimationScheduler.Instance.StepForTest(50.0);
  finally
    F.Free;
  end;
  if (THbAnimationScheduler.Instance.ActiveCount <> 0) or THbAnimationScheduler.Instance.IsRunning then
  begin
    Writeln('FAIL: leaked scheduler slot after WP3C destroy');
    Halt(1);
  end;
  Writeln('WP3C_BRUSH_BATCH3_OK');
end.
"""
    with tempfile.TemporaryDirectory(prefix="db_wp3c_") as td:
        tmp = Path(td)
        ob = tmp / "bin"; od = tmp / "dcu"
        ob.mkdir(); od.mkdir()
        dpr = tmp / "ProbeWp3cBrushBatch3.dpr"
        dpr.write_bytes(b"\xef\xbb\xbf" + dpr_code.encode("utf-8"))
        cmd = [
            str(dcc64), "-B", "-Q", "--codepage:65001",
            f"-E{ob}", f"-N0{od}",
            f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
            f"-NS{ns}", str(dpr),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=180)
        assert cp.returncode == 0, f"dcc64 failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-400:]}"
        rcp = subprocess.run([str(ob / "ProbeWp3cBrushBatch3.exe")], cwd=str(ob), capture_output=True, text=True, timeout=30)
        assert rcp.returncode == 0 and "WP3C_BRUSH_BATCH3_OK" in rcp.stdout, (
            f"Runtime failed (rc={rcp.returncode}):\n{rcp.stdout}\n{rcp.stderr}"
        )


# --- DB-WP4: Zero-HWND THbGraphicControl Migration + Controls.pas Structural Slimming ---

def test_wp4_counterfactual_lightweight_gc_and_controls_slimming() -> None:
    gc = _read_cand("VCL/DeepBase.VCL.HB.GraphicControl.pas")
    assert "DeepBase.VCL.HB.Controls" not in gc, "GraphicControl.pas must not depend on Controls.pas (circular dep)"

    disp = _read_cand("VCL/DeepBase.VCL.HB.Display.pas")
    for cls_decl in (
        "THbBadge = class(THbGraphicControl)",
        "THbAvatar = class(THbGraphicControl)",
        "THbSectionHeader = class(THbGraphicControl)",
    ):
        assert cls_decl in disp, f"Display.pas must declare {cls_decl}"

    txt_unit = _read_cand("VCL/DeepBase.VCL.HB.Text.pas")
    assert "THbText = class(THbGraphicControl)" in txt_unit, "Text.pas must migrate THbText to THbGraphicControl"

    dpk = _read_cand("DeepBaseVCL.dpk")
    assert "DeepBase.VCL.HB.Display" in dpk, "DeepBaseVCL.dpk must register DeepBase.VCL.HB.Display"

    ctrl = _read_cand("VCL/DeepBase.VCL.HB.Controls.pas")
    ctrl_lines = len(ctrl.splitlines())
    assert ctrl_lines <= 2600, f"Controls.pas must slim to <= 2600 LOC after extracting Display.pas, got {ctrl_lines}"
    assert "THbBadge = DeepBase.VCL.HB.Display.THbBadge" in ctrl, "Controls.pas must re-export THbBadge alias"
    assert "THbAvatar = DeepBase.VCL.HB.Display.THbAvatar" in ctrl, "Controls.pas must re-export THbAvatar alias"
    assert "THbSectionHeader = DeepBase.VCL.HB.Display.THbSectionHeader" in ctrl, "Controls.pas must re-export THbSectionHeader alias"


def test_wp4_delphi_zero_hwnd_and_compat_runtime() -> None:
    dcc64 = Path(r"D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe")
    assert dcc64.is_file()
    subs = ("Core", "VCL", "FMX", "Services", "Persistence", "Governance", "Features", "UI")
    u_dirs = [str(CAND_ROOT / s) for s in subs if (CAND_ROOT / s).is_dir()] + [
        str(REPO_ROOT / s) for s in subs if (REPO_ROOT / s).is_dir()
    ]
    u_path = ";".join(u_dirs)
    ns = "Winapi;System.Win;Data.Win;Datasnap.Win;Web.Win;Soap.Win;Xml.Win;System;Xml;Data;Datasnap;Web;Soap;Vcl;Vcl.Imaging;Vcl.Touch;Vcl.Samples;Vcl.Shell;FMX"
    # Intentionally uses DeepBase.VCL.HB.Controls (NOT Display) to verify 100% backward compatibility
    dpr_code = """program ProbeWp4ZeroHwnd;
{$APPTYPE CONSOLE}
uses
  Winapi.Windows, System.SysUtils, Vcl.Forms, Vcl.Controls,
  DeepBase.HB.Core, DeepBase.VCL.HB.Theme, DeepBase.VCL.HB.Palettes,
  DeepBase.VCL.HB.GraphicControl, DeepBase.VCL.HB.Controls, DeepBase.VCL.HB.Text;

function EnumChildCountProc(AHwnd: HWND; ALParam: LPARAM): BOOL; stdcall;
begin
  Inc(PInteger(ALParam)^);
  Result := True;
end;

function CountChildHwnds(AParent: HWND): Integer;
begin
  Result := 0;
  EnumChildWindows(AParent, @EnumChildCountProc, LPARAM(@Result));
end;

var
  F: TForm;
  I, ChildHwnds: Integer;
  U0, U1: DWORD;
  Txt: THbText;
  Bdg: THbBadge;
  Av: THbAvatar;
  Hdr: THbSectionHeader;
begin
  Application.Initialize;
  RegisterBuiltInThemes;
  THbTheme.ApplyTheme('huanjin-gold', hdComfortable);

  F := TForm.CreateNew(nil);
  try
    F.SetBounds(0, 0, 960, 640);
    // Warm up one-time process GDI+ & theme/SystemAppearance handles before measuring U0
    Txt := THbText.Create(F); Txt.Parent := F; Txt.SetBounds(8, 560, 120, 22); Txt.Caption := 'Warm';
    Bdg := THbBadge.Create(F); Bdg.Parent := F; Bdg.SetBounds(140, 560, 60, 22); Bdg.Caption := 'W';
    Av := THbAvatar.Create(F); Av.Parent := F; Av.SetBounds(210, 560, 32, 32);
    Hdr := THbSectionHeader.Create(F); Hdr.Parent := F; Hdr.SetBounds(250, 560, 180, 24); Hdr.TrailingLink := 'Go';
    F.Show;
    Application.ProcessMessages;
    F.Update;
    THbTheme.ApplyTheme('ocean-deep', hdComfortable);
    F.Invalidate;
    Application.ProcessMessages;
    F.Update;
    THbTheme.ApplyTheme('huanjin-gold', hdComfortable);
    F.Invalidate;
    Application.ProcessMessages;
    F.Update;
    U0 := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);

    // Create 80 lightweight display controls (20 each) -> MUST consume 0 child HWNDs!
    for I := 0 to 19 do
    begin
      Txt := THbText.Create(F);
      Txt.Parent := F;
      Txt.SetBounds(8, 8 + I * 24, 180, 22);
      Txt.Role := trHeading;
      Txt.Caption := 'Label #' + IntToStr(I);

      Bdg := THbBadge.Create(F);
      Bdg.Parent := F;
      Bdg.SetBounds(200, 8 + I * 24, 76, 22);
      Bdg.Tone := btBrand;
      Bdg.Shape := hpPill;
      Bdg.Caption := 'NEW';

      Av := THbAvatar.Create(F);
      Av.Parent := F;
      Av.SetBounds(290, 8 + I * 26, 24, 24);
      Av.Size := avsS;
      Av.StatusDot := sdOnline;
      Av.Initials := 'FY';

      Hdr := THbSectionHeader.Create(F);
      Hdr.Parent := F;
      Hdr.SetBounds(340, 8 + I * 26, 320, 24);
      Hdr.Title := 'Section #' + IntToStr(I);
      Hdr.Count := I + 1;
      Hdr.TrailingLink := 'More';

      if I = 0 then
      begin
        if (not (TControl(Txt) is THbGraphicControl)) or (TControl(Txt) is TWinControl) then
        begin Writeln('FAIL: THbText is not zero-HWND THbGraphicControl'); Halt(1); end;
        if (not (TControl(Bdg) is THbGraphicControl)) or (TControl(Bdg) is TWinControl) then
        begin Writeln('FAIL: THbBadge is not zero-HWND THbGraphicControl'); Halt(1); end;
        if (not (TControl(Av) is THbGraphicControl)) or (TControl(Av) is TWinControl) then
        begin Writeln('FAIL: THbAvatar is not zero-HWND THbGraphicControl'); Halt(1); end;
        if (not (TControl(Hdr) is THbGraphicControl)) or (TControl(Hdr) is TWinControl) then
        begin Writeln('FAIL: THbSectionHeader is not zero-HWND THbGraphicControl'); Halt(1); end;
      end;
    end;

    Application.ProcessMessages;
    F.Update;
    THbTheme.ApplyTheme('ocean-deep', hdComfortable);
    F.Invalidate;
    Application.ProcessMessages;
    F.Update;

    ChildHwnds := CountChildHwnds(F.Handle);
    if ChildHwnds <> 0 then
    begin
      Writeln('FAIL: expected 0 child HWNDs for 84 lightweight controls, got ', ChildHwnds);
      Halt(1);
    end;

    U1 := GetGuiResources(GetCurrentProcess, GR_USEROBJECTS);
    if (U1 > U0) and ((U1 - U0) > 15) then
    begin
      Writeln('FAIL: 80 lightweight controls allocated USER handles delta=', U1 - U0);
      Halt(1);
    end;
    Writeln('WP4_ZERO_HWND_AND_COMPAT_OK child_hwnds=', ChildHwnds, ' user_delta=', Integer(U1) - Integer(U0));
  finally
    F.Free;
  end;
end.
"""
    with tempfile.TemporaryDirectory(prefix="db_wp4_") as td:
        tmp = Path(td)
        ob = tmp / "bin"; od = tmp / "dcu"
        ob.mkdir(); od.mkdir()
        dpr = tmp / "ProbeWp4ZeroHwnd.dpr"
        dpr.write_bytes(b"\xef\xbb\xbf" + dpr_code.encode("utf-8"))
        cmd = [
            str(dcc64), "-B", "-Q", "--codepage:65001",
            f"-E{ob}", f"-N0{od}",
            f"-U{u_path}", f"-I{u_path}", f"-R{u_path}",
            f"-NS{ns}", str(dpr),
        ]
        cp = subprocess.run(cmd, cwd=str(tmp), capture_output=True, text=True, timeout=180)
        assert cp.returncode == 0, f"dcc64 failed:\n{cp.stdout[-1500:]}\n{cp.stderr[-400:]}"
        rcp = subprocess.run([str(ob / "ProbeWp4ZeroHwnd.exe")], cwd=str(ob), capture_output=True, text=True, timeout=30)
        assert rcp.returncode == 0 and "WP4_ZERO_HWND_AND_COMPAT_OK" in rcp.stdout, (
            f"Runtime failed (rc={rcp.returncode}):\n{rcp.stdout}\n{rcp.stderr}"
        )






