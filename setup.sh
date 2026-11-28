#!/usr/bin/env bash
# LLC RTL — Synopsys tool / VIP environment
# Usage (bash):  source /home/ray/ic/LLC/setup.sh
#
# Required for tb_axi_vip: VCS + UVM-1.2 + VC VIP AMBA AXI (svt_axi).

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  echo "ERROR: source this file, do not execute it:" >&2
  echo "  source $0" >&2
  exit 1
fi

_llc_prepend_path() {
  local d="$1"
  [[ -d "$d" ]] || return 0
  case ":$PATH:" in
    *":$d:"*) ;;
    *) PATH="$d:$PATH" ;;
  esac
}

# --- tools (this WSL image) -------------------------------------------------
export VCS_HOME="${VCS_HOME:-/opt/Synopsys/vcs/V-2023.12-SP1}"
export CSO_HOME="${CSO_HOME:-$VCS_HOME/cso}"
export VERDI_HOME="${VERDI_HOME:-/opt/Synopsys/verdi/V-2023.12-SP2}"
export NOVAS_HOME="${NOVAS_HOME:-$VERDI_HOME}"
export SCL_HOME="${SCL_HOME:-/opt/Synopsys/scl/2024.06}"
export DC_HOME="${DC_HOME:-/opt/Synopsys/syn/V-2023.12-SP1}"
export ICC_HOME="${ICC_HOME:-/opt/Synopsys/icc/V-2023.12-SP3}"
export ICC2_HOME="${ICC2_HOME:-/opt/Synopsys/syn/V-2023.12-SP1/icc2}"
export PT_HOME="${PT_HOME:-/opt/Synopsys/prime/V-2023.12-SP2}"
export SPYGLASS_HOME="${SPYGLASS_HOME:-/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME}"
export JASPER_HOME="${JASPER_HOME:-/opt/Cadence/jasper_2025.09}"
export UVM_HOME="${UVM_HOME:-$VCS_HOME/etc/uvm-1.2}"
export VCS_ARCH_OVERRIDE="${VCS_ARCH_OVERRIDE:-linux}"

# VC VIP AMBA AXI V-2023.09 (latest must be a Linux symlink; sources at /home/ray/ic/amba_2023)
export DESIGNWARE_HOME="${DESIGNWARE_HOME:-/opt/Synopsys/vip}"

# License
export LM_LICENSE_FILE="${LM_LICENSE_FILE:-27000@DESKTOP-ACC5DTS}"
export SNPSLMD_LICENSE_FILE="${SNPSLMD_LICENSE_FILE:-$LM_LICENSE_FILE}"
# JasperGold: Cadence license is CDS_LIC_FILE, not Synopsys 27000.
# ~/.bashrc already sources this; pull it in when setup.sh is used alone.
if [[ -f /home/ray/ic/setup_jasper.sh ]]; then
  JASPER_SETUP_QUIET=1
  # shellcheck source=/home/ray/ic/setup_jasper.sh
  source /home/ray/ic/setup_jasper.sh
fi

# Verdi PLI for VCS
_verdi_pli="$VERDI_HOME/share/PLI/VCS/LINUX64"
if [[ -d "$_verdi_pli" ]]; then
  case ":${LD_LIBRARY_PATH:-}:" in
    *":$_verdi_pli:"*) ;;
    *) export LD_LIBRARY_PATH="${_verdi_pli}${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" ;;
  esac
fi

_llc_prepend_path "$VCS_HOME/bin"
_llc_prepend_path "$VERDI_HOME/bin"
_llc_prepend_path "$SCL_HOME/linux64/bin"
_llc_prepend_path "$DC_HOME/bin"
_llc_prepend_path "$ICC_HOME/bin"
_llc_prepend_path "$ICC2_HOME/bin"
_llc_prepend_path "$PT_HOME/bin"
_llc_prepend_path "$SPYGLASS_HOME/bin"
_llc_prepend_path "$JASPER_HOME/bin"
_llc_prepend_path "$DESIGNWARE_HOME/bin"
export PATH

# Filelist produced by dw_vip_setup -add axi_system_env_svt -svtb
_llc_root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export LLC_HOME="$_llc_root"
export VIP_IMPORT="${VIP_IMPORT:-$_llc_root/tb_axi_vip/vip_import}"

if [[ -z "${VIP_FILELIST:-}" ]]; then
  if [[ -f "$_llc_root/tb_axi_vip/vip_local.f" ]]; then
    export VIP_FILELIST="$_llc_root/tb_axi_vip/vip_local.f"
  fi
fi

echo "LLC EDA env:"
echo "  VCS_HOME         = $VCS_HOME"
echo "  UVM_HOME         = $UVM_HOME"
echo "  VERDI_HOME       = $VERDI_HOME"
echo "  PT_HOME          = $PT_HOME"
echo "  JASPER_HOME      = $JASPER_HOME"
echo "  DESIGNWARE_HOME  = $DESIGNWARE_HOME"
echo "  VIP_IMPORT       = $VIP_IMPORT"
echo "  VIP_FILELIST     = ${VIP_FILELIST:-<not set>}"
echo "  LM_LICENSE_FILE  = $LM_LICENSE_FILE"

_ok=1
command -v vcs >/dev/null || { echo "ERROR: vcs not on PATH" >&2; _ok=0; }
[[ -x "$DESIGNWARE_HOME/bin/dw_vip_setup" ]] || { echo "ERROR: dw_vip_setup missing under DESIGNWARE_HOME" >&2; _ok=0; }
[[ -L "$DESIGNWARE_HOME/vip/svt/amba_svt/latest" ]] || { echo "ERROR: amba_svt/latest is not a symlink" >&2; _ok=0; }
[[ -d "$UVM_HOME" ]] || { echo "ERROR: UVM_HOME not a directory" >&2; _ok=0; }

if [[ "$_ok" -eq 1 ]]; then
  echo "  checks: vcs / DESIGNWARE_HOME / UVM_HOME OK"
else
  echo "  checks: FAILED" >&2
fi
unset _ok _llc_root _verdi_pli f
unset -f _llc_prepend_path
