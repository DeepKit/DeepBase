@echo off
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
echo === TEST 1: dcc64 from bin64 real compile ===
cd /d "D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\build\w64test"
"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe" -B W64Probe.dpr
echo === DCC64_EXIT=%ERRORLEVEL% ===
echo === TEST 2: dcc32 real compile (control) ===
"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc32.exe" -B W64Probe.dpr
echo === DCC32_EXIT=%ERRORLEVEL% ===
echo === TEST 3: where dcc64 resolves on PATH ===
where dcc64
echo === TEST 4: dcc64 -h (help/license banner) ===
"C:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe" -h
echo === DCC64H_EXIT=%ERRORLEVEL% ===
