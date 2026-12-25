#!/usr/bin/env bash
# Apply Xiaomi HyperOS 4.1 kernel ports (cmillet + perf_helper + KMI-safe configs)
# onto a OnePlus 12 (SM8650 / 6.1 GKI) kernel common tree.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
KERNEL_DIR="${1:-}"

if [[ -z "${KERNEL_DIR}" || ! -f "${KERNEL_DIR}/Makefile" ]]; then
  echo "Usage: $0 <path-to-kernel-common-tree>" >&2
  exit 1
fi

echo "[*] Target kernel tree: ${KERNEL_DIR}"
echo "[*] Kernel version:"
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL) =' "${KERNEL_DIR}/Makefile"

# 1. Install cmillet (HyperOS 4 Millet freezer monitor, 6.1-adapted)
echo "[*] Installing drivers/millet (cmillet for Linux 6.1)..."
rm -rf "${KERNEL_DIR}/drivers/millet"
cp -r "${ROOT_DIR}/drivers/millet" "${KERNEL_DIR}/drivers/millet"

if ! grep -q 'drivers/millet/Kconfig' "${KERNEL_DIR}/drivers/Kconfig"; then
  python3 - "${KERNEL_DIR}/drivers/Kconfig" << 'PY'
import sys
p = sys.argv[1]
txt = open(p, 'r', encoding='utf-8').read()
anchor = '\nendmenu\n'
assert anchor in txt, "endmenu not found in drivers/Kconfig"
idx = txt.rfind(anchor)
txt = txt[:idx] + '\nsource "drivers/millet/Kconfig"\n' + txt[idx:]
open(p, 'w', encoding='utf-8').write(txt)
PY
fi

if ! grep -q 'CONFIG_MILLET' "${KERNEL_DIR}/drivers/Makefile"; then
  printf '\nobj-$(CONFIG_MILLET)\t\t+= millet/\n' >> "${KERNEL_DIR}/drivers/Makefile"
fi

# 2. Install Xiaomi perf_helper (Performance_BoostFramework / mimd / global_reclaim)
echo "[*] Installing drivers/misc/perf_helper (Xiaomi HyperOS mimd)..."
rm -rf "${KERNEL_DIR}/drivers/misc/perf_helper"
cp -r "${ROOT_DIR}/drivers/perf_helper" "${KERNEL_DIR}/drivers/misc/perf_helper"

if ! grep -q 'drivers/misc/perf_helper/Kconfig' "${KERNEL_DIR}/drivers/misc/Kconfig"; then
  python3 - "${KERNEL_DIR}/drivers/misc/Kconfig" << 'PY'
import sys
p = sys.argv[1]
txt = open(p, 'r', encoding='utf-8').read()
anchor = '\nendmenu\n'
assert anchor in txt, "endmenu not found in drivers/misc/Kconfig"
idx = txt.rfind(anchor)
txt = txt[:idx] + '\nsource "drivers/misc/perf_helper/Kconfig"\n' + txt[idx:]
open(p, 'w', encoding='utf-8').write(txt)
PY
fi

if ! grep -q 'CONFIG_PERF_HELPER' "${KERNEL_DIR}/drivers/misc/Makefile"; then
  printf '\nobj-$(CONFIG_PERF_HELPER)\t+= perf_helper/\n' >> "${KERNEL_DIR}/drivers/misc/Makefile"
fi

# 3. Merge HyperOS 4.1 KMI-safe defconfig fragment into gki_defconfig
DEFCONFIG="${KERNEL_DIR}/arch/arm64/configs/gki_defconfig"
FRAGMENT="${ROOT_DIR}/configs/hyperos_op12_6.1.fragment"

echo "[*] Merging ${FRAGMENT} into ${DEFCONFIG}..."
python3 - "${DEFCONFIG}" "${FRAGMENT}" << 'PY'
import re, sys

defconfig_path, frag_path = sys.argv[1], sys.argv[2]
base_lines = open(defconfig_path, 'r', encoding='utf-8').read().splitlines()
frag_lines = open(frag_path, 'r', encoding='utf-8').read().splitlines()

# Extract config keys controlled by fragment
key_re = re.compile(r'^(?:#\s*)?(CONFIG_[A-Za-z0-9_]+)(?:=| is not set)')
frag_keys = set()
clean_frag = []
for line in frag_lines:
    s = line.strip()
    if not s or (s.startswith('#') and not s.startswith('# CONFIG_')):
        continue
    m = key_re.match(s)
    if m:
        frag_keys.add(m.group(1))
    clean_frag.append(s)

# Safety guard: ensure CONFIG_BPF_STREAM_PARSER is never enabled (breaks OP12 6.1.141 bluetooth.ko CRC)
frag_keys.add('CONFIG_BPF_STREAM_PARSER')

filtered_base = []
for line in base_lines:
    m = key_re.match(line.strip())
    if m and m.group(1) in frag_keys:
        continue
    filtered_base.append(line)

filtered_base.append('')
filtered_base.append('# --- HyperOS 4.1 + Xiaomi Optimizations (OP12 6.1 KMI-safe) ---')
filtered_base.extend(clean_frag)
filtered_base.append('# CONFIG_BPF_STREAM_PARSER is not set')

open(defconfig_path, 'w', encoding='utf-8').write('\n'.join(filtered_base) + '\n')
PY

echo "[+] Successfully applied Xiaomi HyperOS 4.1 kernel port!"
