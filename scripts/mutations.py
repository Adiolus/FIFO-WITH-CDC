#!/usr/bin/env python3
"""Compile each fault separately and compare non-short-circuiting monitors."""
import os
from pathlib import Path
import re
import subprocess

root = Path(__file__).resolve().parents[1]
os.chdir(root)
out = Path(os.getenv("OUT_DIR", root / "build/mutations")).resolve()
out.mkdir(parents=True, exist_ok=True)
for fault in ("GOLDEN", "BINARY", "ONE_FF", "RAW", "LATE_FULL"):
    build = out / fault
    command = ["verilator", "--binary", "--timing", "--assert", "-j", "4",
               "--top-module", "tb_async_fifo", "--Mdir", str(build), "+define+FIFO_SVA"]
    if fault != "GOLDEN":
        command.append("+define+FIFO_MUT_" + fault)
    command += ["rtl/async_fifo.sv", "verification/fifo_properties.sv", "tb/tb_async_fifo.sv"]
    with (out / f"{fault}-build.log").open("w") as log:
        subprocess.run(command, stdout=log, stderr=subprocess.STDOUT, check=True)
    hits, scoreboard = set(), set()
    for ratio in range(4):
        result = subprocess.run([str(build / "Vtb_async_fifo"), "+SEED=17",
                                 f"+RATIO={ratio}", "+SHORT"], capture_output=True, text=True)
        log = result.stdout + result.stderr
        (out / f"{fault}-{ratio}.log").write_text(log)
        props = dict(re.findall(r"PROPERTY (\w+) failures_seen=([01])", log))
        scores = re.search(r"^SCORE (.*)$", log, re.M)
        if len(props) != 9 or not scores or "SUMMARY seed=17" not in log:
            raise SystemExit(f"{fault}/{ratio}: incomplete run, see {out}")
        hits.update(name for name, val in props.items() if val == "1")
        scoreboard.update(name for name, val in re.findall(r"(\w+)=([01])", scores[1]) if val == "1")
        if result.returncode and "SVA FAIL" not in log and "TB FAIL" not in log:
            raise SystemExit(f"{fault}/{ratio}: unexpected simulator failure")
        if fault == "GOLDEN" and (result.returncode or "PASS seed=17" not in log):
            raise SystemExit(f"golden control failed, see {out}")
    killed = bool(hits or scoreboard)
    print(f"{fault:10} {'KILLED' if killed else 'CLEAN':6} "
          f"SVA={','.join(sorted(hits)) or '-'} queue={','.join(sorted(scoreboard)) or '-'}", flush=True)
    if killed != (fault != "GOLDEN"):
        raise SystemExit(f"unexpected mutation result for {fault}")
