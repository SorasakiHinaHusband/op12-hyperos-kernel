#!/usr/bin/env bash
# Non-destructively inject Xiaomi HyperOS 4.1 kernel ports (perf_helper / mimd
# and optional cmillet) into a WildKernels-prepared OnePlus 12 6.1.141 tree.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
KERNEL_DIR="${1:-}"
ENABLE_CMILLET="${ENABLE_CMILLET:-false}"

if [[ -z "${KERNEL_DIR}" || ! -f "${KERNEL_DIR}/Makefile" ]]; then
  echo "Usage: $0 <path-to-kernel-common-tree>" >&2
  exit 1
fi

echo "[*] Injecting Xiaomi HyperOS 4.1 drivers into WildKernels OP12 tree: ${KERNEL_DIR}"

# 1. Install cmillet sources (enabled only when ENABLE_CMILLET=true)
rm -rf "${KERNEL_DIR}/drivers/millet"
cp -r "${ROOT_DIR}/drivers/millet" "${KERNEL_DIR}/drivers/millet"

if ! grep -q 'drivers/millet/Kconfig' "${KERNEL_DIR}/drivers/Kconfig"; then
  python3 - "${KERNEL_DIR}/drivers/Kconfig" << 'PY'
import sys
p = sys.argv[1]
txt = open(p, 'r', encoding='utf-8').read()
idx = txt.rfind('\nendmenu\n')
assert idx != -1
txt = txt[:idx] + '\nsource "drivers/millet/Kconfig"\n' + txt[idx:]
open(p, 'w', encoding='utf-8').write(txt)
PY
fi
if ! grep -q 'CONFIG_MILLET' "${KERNEL_DIR}/drivers/Makefile"; then
  printf '\nobj-$(CONFIG_MILLET)\t\t+= millet/\n' >> "${KERNEL_DIR}/drivers/Makefile"
fi

# 2. Install Xiaomi perf_helper (Performance_BoostFramework / mimd / global_reclaim)
rm -rf "${KERNEL_DIR}/drivers/misc/perf_helper"
cp -r "${ROOT_DIR}/drivers/perf_helper" "${KERNEL_DIR}/drivers/misc/perf_helper"

if ! grep -q 'drivers/misc/perf_helper/Kconfig' "${KERNEL_DIR}/drivers/misc/Kconfig"; then
  python3 - "${KERNEL_DIR}/drivers/misc/Kconfig" << 'PY'
import sys
p = sys.argv[1]
txt = open(p, 'r', encoding='utf-8').read()
idx = txt.rfind('\nendmenu\n')
assert idx != -1
txt = txt[:idx] + '\nsource "drivers/misc/perf_helper/Kconfig"\n' + txt[idx:]
open(p, 'w', encoding='utf-8').write(txt)
PY
fi
if ! grep -q 'CONFIG_PERF_HELPER' "${KERNEL_DIR}/drivers/misc/Makefile"; then
  printf '\nobj-$(CONFIG_PERF_HELPER)\t+= perf_helper/\n' >> "${KERNEL_DIR}/drivers/misc/Makefile"
fi

# 3. Append Xiaomi config entries without touching any WildKernels baseline configs
DEFCONFIG="${KERNEL_DIR}/arch/arm64/configs/gki_defconfig"
{
  echo ""
  echo "# --- Xiaomi HyperOS 4.1 Port (injected on top of WildKernels OP12) ---"
  echo "CONFIG_PERF_HELPER=m"
  if [[ "${ENABLE_CMILLET}" == "true" ]]; then
    echo "CONFIG_MILLET=y"
    echo "CONFIG_MILLET_NETLINK_PROTO=31"
    echo "CONFIG_MILLET_PKG_NETFILTER=y"
  else
    echo "# CONFIG_MILLET is not set"
  fi
} >> "${DEFCONFIG}"

echo "[+] Xiaomi HyperOS 4.1 port injected successfully (ENABLE_CMILLET=${ENABLE_CMILLET})!"
