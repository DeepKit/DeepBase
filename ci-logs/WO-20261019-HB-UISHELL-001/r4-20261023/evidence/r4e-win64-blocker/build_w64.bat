@echo off
call "C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"
echo === BDS=%BDS% ===
echo === msbuild Win64 ===
msbuild "D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\build\w64test\W64Probe.dproj" /t:Build /p:Config=Release /p:Platform=Win64 /v:normal /nologo
echo === MSBUILD_EXIT=%ERRORLEVEL% ===
