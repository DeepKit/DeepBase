@echo off
chcp 65001 >nul
set "TESTDIR=D:\_Progs\02Business\DeepBase\ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\evidence\r4e-win64-gate\test-w64"
set "MSBUILD=C:\Windows\Microsoft.NET\Framework\v4.0.30319\MSBuild.exe"
call "D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat"

echo === Running Case 1: DCC_PreferredToolArchitecture=x64 ===
"%MSBUILD%" "%TESTDIR%\W64Probe.dproj" /t:Build /p:Config=Release /p:Platform=Win64 /v:normal /nologo /p:DCC_PreferredToolArchitecture=x64 > "%TESTDIR%\case1-preferred-x64.log" 2>&1
echo %ERRORLEVEL% > "%TESTDIR%\case1.exit"

echo === Running Case 2: DCC_ToolExe pointing to bin64\dcc64.exe ===
"%MSBUILD%" "%TESTDIR%\W64Probe.dproj" /t:Build /p:Config=Release /p:Platform=Win64 /v:normal /nologo /p:DCC_ToolExe="D:\Program Files (x86)\Embarcadero\Studio\37.0\bin64\dcc64.exe" > "%TESTDIR%\case2-explicit-exe.log" 2>&1
echo %ERRORLEVEL% > "%TESTDIR%\case2.exit"
