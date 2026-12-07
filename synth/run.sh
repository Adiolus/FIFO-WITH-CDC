#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${LIBERTY:?Set LIBERTY to the Sky130 HD TT 25 C 1.80 V Liberty file}"
export LIBERTY=$(realpath "$LIBERTY")
mkdir -p synth/{build,logs}
for PROFILE in default small; do
    export PROFILE
    yosys -Q -T -c synth/synth.tcl >"synth/logs/$PROFILE-yosys.log" 2>&1
    sta -no_init -exit synth/timing.tcl >"synth/logs/$PROFILE-sta.log" 2>&1
    # Some OpenSTA releases print Tcl errors and still exit with status zero.
    if grep -Eq '^Error:|^Error ' "synth/logs/$PROFILE-sta.log"; then
        cat "synth/logs/$PROFILE-sta.log" >&2; exit 1
    fi
    for domain in wr_clk rd_clk; do
        grep -q "^Path Group: $domain$" "synth/logs/$PROFILE-sta.log"
    done
    grep -E '^Path Group:|slack \(MET\)|slack \(VIOLATED\)' "synth/logs/$PROFILE-sta.log"
done
