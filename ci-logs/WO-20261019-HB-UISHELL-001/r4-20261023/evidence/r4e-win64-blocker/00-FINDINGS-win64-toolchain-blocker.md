# R4-E Win64 toolchain blocker — machine facts (captured 2026-10-22T23:58:22Z)

## 1. Install layout (real install = C:\Program Files (x86)\Embarcadero\Studio\37.0 symlink -> D:\Program Files\Embarcadero\Studio\13.2)
- dcc32.exe (Win32 stub): bin\dcc32.exe  -> PRESENT
- dcc64.exe (Win64 stub): bin64\dcc64.exe -> PRESENT ; bin\dcc64.exe -> ABSENT (non-standard layout)
- dcc64370.dll (Win64 engine): bin\dcc64370.dll -> PRESENT
    -rwxr-xr-x 1 fuyi.it 197121   23040 Aug 24  2010 /d/Program Files/Embarcadero/Studio/13.2/bin/dcc32.exe
    -rwxr-xr-x 1 fuyi.it 197121 4567624 Sep  9 09:58 /d/Program Files/Embarcadero/Studio/13.2/bin/dcc64370.dll
    -rwxr-xr-x 1 fuyi.it 197121   23040 Sep 23  2025 /d/Program Files/Embarcadero/Studio/13.2/bin64/dcc64.exe
- bin\dcc64.exe present?

## 2. License state = UNLICENSED (root cause of command-line block)
- cglm.ini: ProductId=8224 SkuId=0 ; [Embarcadero Serial Numbers] empty ; SLIPFile= empty
- License dir empty:
    total 8
    drwxr-xr-x 1 fuyi.it 197121 0 Oct 22 10:22 .
    drwxr-xr-x 1 fuyi.it 197121 0 Oct 22 12:43 ..
- No Studio .slip under COMMON_APPDATA\Embarcadero (only InterBase redist slips)

## 3. Command-line compile = BLOCKED (reproduce: license_test.bat)
    dcc64.exe -B W64Probe.dpr  -> 'This version of the product does not support command line compiling.' (exit 0, no exe)
    dcc32.exe -B W64Probe.dpr  -> same message (control)
    dcc64.exe -h               -> same message

## 4. Build-system path requirement vs layout (reproduce: build_w64.bat -> msbuild)
    CodeGear.Delphi.Targets(434,5) <DCC> task derives compiler as $(BDS)\bin\dcc64.exe
    -> error MSB6004: task executable location '...\bin\dcc64.exe' is invalid (it is in bin64\)
    scripts/build_packages_win64.ps1 line 21 has the same bin\dcc64.exe expectation

## 5. Cannot repair layout: bin\ and bin64\ are NOT writable without elevation
    whoami = fuyi.it ; not elevated (no High-Mandatory-Level / Administrators in token)
    touch bin\__wtest.tmp   -> Permission denied
    cp bin64\dcc64.exe bin\ -> Permission denied

## 6. What DOES work: IDE-licensed build (bds -b) for Win32
    bds.exe -b proj\UIShellR3Audit.dproj -ns -> .err 'Building ...(Debug, Win32)', invokes bin\dcc32.exe as licensed subprocess, exe produced
    bds.exe replaced today 07:11 (sha256 differs from bds.exe.bak Sep 9):
    8c21c26ea2b388be541a017828b64f80a9379896b5db3dcab923cee83fd10e30 */d/Program Files/Embarcadero/Studio/13.2/bin/bds.exe
    76996c15bef67dcd25fbbff7fc6aa028f789f666bbf5316b7442f448241cd16c */d/Program Files/Embarcadero/Studio/13.2/bin/bds.exe.bak
    bds -b Win64 (W64Probe2.dproj, Platform default Win64) -> NO .err, NO log, NO exe (DCC task cannot find bin\dcc64.exe; IDE swallows headless)

## 7. Unblock requires boss action (pick one):
    A) Register a genuine official D13 license (serial/SLIP) AND repair install so dcc64.exe is at bin\dcc64.exe -> official gate scripts/build_packages_win64.ps1 runs.
    B) Grant admin elevation to copy bin64\dcc64.exe -> bin\dcc64.exe -> then bds -b Win64 (IDE-licensed path, analogous to working Win32 bds -b) can be attempted; no command-line license needed.
    C) Point to the real official install if one exists elsewhere (user-stated path D:\Program Files (x86)\Embarcadero\Studio\37.0\bin\dcc64.exe is a near-empty folder: only cglm.ini + 2 Path txt).
