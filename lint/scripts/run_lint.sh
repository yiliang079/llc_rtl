#!/usr/bin/env bash
# =============================================================================
# 文件：lint/scripts/run_lint.sh
# 作用：综合前标准检查：VCS vlogan（语法/elaborable）+ SpyGlass lint/CDC。
# 用法（仓库根目录）：
#   source setup.sh
#   bash lint/scripts/run_lint.sh
# 说明与本次报告：docs/12_lint.html
# =============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
WORK="$ROOT/lint/work"
RPT="$ROOT/lint/reports"
LOG="$ROOT/lint/logs"
FL="$ROOT/lint/spyglass/filelist.f"

if ! command -v vlogan >/dev/null 2>&1 || [[ -z "${SPYGLASS_HOME:-}" ]]; then
  # Allow `make spyglass` without a prior interactive source.
  if [[ -f "$ROOT/setup.sh" ]]; then
    # shellcheck disable=SC1091
    source "$ROOT/setup.sh"
  fi
fi

mkdir -p "$WORK/vcs" "$RPT" "$LOG"

abs_filelist() {
  # vlogan/sg 都从 work 子目录跑，把相对仓库根的路径换成绝对路径。
  awk -v root="$ROOT" '
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*$/ { next }
    { print root "/" $0 }
  ' "$FL"
}

echo "============================================================"
echo " 1/2  VCS vlogan  (syntax + SV elaborable)"
echo "============================================================"
if ! command -v vlogan >/dev/null 2>&1; then
  echo "ERROR: vlogan not in PATH. source setup.sh first."
  exit 1
fi

(
  cd "$WORK/vcs"
  abs_filelist > filelist.abs.f
  vlogan -full64 -sverilog -nc -timescale=1ns/1ps \
    +incdir+"$ROOT/rtl/include" +incdir+"$ROOT/rtl" \
    +define+SYNTHESIS \
    -f filelist.abs.f \
    -l "$LOG/vlogan.log"
)

echo "============================================================"
echo " 2/2  SpyGlass  lint_rtl / adv_lint_struct / clock_reset"
echo "============================================================"
if ! command -v sg_shell >/dev/null 2>&1; then
  echo "ERROR: sg_shell not in PATH. source setup.sh first."
  exit 1
fi
if [[ -z "${SPYGLASS_HOME:-}" ]]; then
  echo "ERROR: SPYGLASS_HOME is empty."
  exit 1
fi

(
  cd "$WORK"
  sg_shell -tcl "$ROOT/lint/spyglass/run_sg.tcl" \
    2>&1 | tee "$LOG/spyglass.log"
)

# Per-rule tally from moresimple (skip header noise).
tally="$RPT/rule_tally.txt"
{
  echo "# SpyGlass rule tally  $(date -Iseconds)"
  echo "# Columns: count  severity  rule  files(sample)"
  echo
  for f in "$RPT"/*.moresimple.rpt; do
    [[ -f "$f" ]] || continue
    echo "## $(basename "$f")"
    awk '
      $1 ~ /^\[[0-9A-Za-z]+\]$/ {
        sev = ""
        for (i = 2; i <= NF; i++) {
          if ($i == "Fatal" || $i == "Error" || $i == "Warning" || $i == "Info" ||
              $i == "SynthesisError" || $i == "SynthesisWarning") {
            sev = $i
            break
          }
        }
        if (sev != "") {
          key = sev "\t" $2
          n[key]++
        }
      }
      END {
        for (k in n) printf "  %5d  %s\n", n[k], k
      }
    ' "$f" | sort -k2,2 -k3,3
    echo
  done
} > "$tally"

echo "============================================================"
echo " Lint flow finished."
echo "   VCS log     : $LOG/vlogan.log"
echo "   SpyGlass log: $LOG/spyglass.log"
echo "   Reports     : $RPT"
echo "   Rule tally  : $tally"
echo " How to read   : docs/12_lint.html#dash"
echo "============================================================"
