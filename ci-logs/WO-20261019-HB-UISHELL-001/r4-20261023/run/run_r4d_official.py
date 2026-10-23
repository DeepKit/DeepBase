import os
import sys
import json
import shutil
import subprocess
import time

REPO_ROOT = r"D:\_Progs\02Business\DeepBase"
PROBE_EXE = os.path.join(REPO_ROOT, r"ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\build\out\HB.UIShellProbe.exe")
EVIDENCE_ROOT = os.path.join(REPO_ROOT, r"ci-logs\WO-20261019-HB-UISHELL-001\r4-20261023\evidence\r4d-slowframe-mutation")
TEMP_BASE = os.path.join(os.environ.get("LOCALAPPDATA", r"C:\Users\fuyi.it\AppData\Local"), "Temp", "hb-r4d-official")

def run_round(label, slowframe_ms):
    print(f"\n=======================================================")
    print(f"  STARTING ROUND: {label} (slowframe-ms={slowframe_ms})")
    print(f"=======================================================")
    
    work_dir = os.path.join(TEMP_BASE, label)
    if os.path.exists(work_dir):
        shutil.rmtree(work_dir, ignore_errors=True)
    
    scratch_dir = os.path.join(work_dir, "scratch")
    evidence_dir = os.path.join(work_dir, "evidence")
    os.makedirs(scratch_dir, exist_ok=True)
    os.makedirs(evidence_dir, exist_ok=True)
    
    log_file = os.path.join(work_dir, "probe.log")
    stdout_file = os.path.join(work_dir, "stdout.log")
    stderr_file = os.path.join(work_dir, "stderr.log")
    
    cmd = [
        PROBE_EXE,
        f"--log={log_file}",
        f"--scratch={scratch_dir}",
        f"--evidence={evidence_dir}",
        f"--slowframe-ms={slowframe_ms}"
    ]
    
    print(f"Command: {' '.join(cmd)}")
    start_time = time.time()
    
    with open(stdout_file, "w", encoding="utf-8", errors="replace") as out_f, \
         open(stderr_file, "w", encoding="utf-8", errors="replace") as err_f:
        proc = subprocess.Popen(cmd, stdout=out_f, stderr=err_f)
        try:
            exit_code = proc.wait(timeout=600)
        except subprocess.TimeoutExpired:
            proc.kill()
            exit_code = -999
            
    elapsed = time.time() - start_time
    print(f"Round {label} finished in {elapsed:.2f}s with ExitCode={exit_code}")
    
    # Save exit code file
    exit_file = os.path.join(work_dir, "exit.txt")
    with open(exit_file, "w", encoding="utf-8") as f:
        f.write(str(exit_code))
        
    # Read stdout summary
    with open(stdout_file, "r", encoding="utf-8", errors="replace") as f:
        stdout_text = f.read()
    for line in stdout_text.splitlines()[-15:]:
        print("  [stdout]", line)
        
    # Find generated evidence json files
    target_evidence_dir = os.path.join(EVIDENCE_ROOT, f"baseline-slowframe0" if slowframe_ms == 0 else f"inject-slowframe25")
    os.makedirs(target_evidence_dir, exist_ok=True)
    
    # Copy log, stdout, stderr, exit
    shutil.copy2(stdout_file, os.path.join(target_evidence_dir, "stdout.log"))
    shutil.copy2(stderr_file, os.path.join(target_evidence_dir, "stderr.log"))
    shutil.copy2(exit_file, os.path.join(target_evidence_dir, "exit.txt"))
    if os.path.exists(log_file):
        shutil.copy2(log_file, os.path.join(target_evidence_dir, "probe.log"))
        
    # Copy measurement json and csv files
    for root, dirs, files in os.walk(evidence_dir):
        for file in files:
            if file.endswith(".json") or file.endswith(".csv"):
                src_p = os.path.join(root, file)
                dst_p = os.path.join(target_evidence_dir, file)
                shutil.copy2(src_p, dst_p)
                print(f"  Copied evidence: {file} ({os.path.getsize(dst_p)} bytes)")
                
    return exit_code

if __name__ == "__main__":
    os.makedirs(TEMP_BASE, exist_ok=True)
    ec_base = run_round("baseline-slowframe0", 0)
    ec_inject = run_round("inject-slowframe25", 25)
    print(f"\nALL ROUNDS FINISHED: Baseline EC={ec_base}, Inject EC={ec_inject}")
