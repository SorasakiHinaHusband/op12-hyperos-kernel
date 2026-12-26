#!/usr/bin/env bash
# Apply Xiaomi HyperOS 4.1 kernel ports (cmillet + perf_helper + OPLUS debloat + KMI-safe configs)
# onto a OnePlus 12 (SM8650 / 6.1 GKI) kernel common tree.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
KERNEL_DIR="${1:-}"
ENABLE_CMILLET="${ENABLE_CMILLET:-false}"

if [[ -z "${KERNEL_DIR}" || ! -f "${KERNEL_DIR}/Makefile" ]]; then
  echo "Usage: $0 <path-to-kernel-common-tree>" >&2
  exit 1
fi

echo "[*] Target kernel tree: ${KERNEL_DIR}"
echo "[*] Kernel version:"
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL) =' "${KERNEL_DIR}/Makefile"

# 0. Remove GKI protected exports list so stock vendor_boot / vendor_dlkm / millet_*.ko
#    modules (signed with OEM keys, not our build's ephemeral signing key) are not rejected
#    by CONFIG_MODULE_SIG_PROTECT during early boot.
echo "[*] Cleaning up android/abi_gki_protected_exports_*..."
rm -f "${KERNEL_DIR}"/android/abi_gki_protected_exports_* || true
if [[ -f "${KERNEL_DIR}/modules.bzl" ]]; then
  sed -i.bak 's/protected_modules = \[.*\]/protected_modules = []/' "${KERNEL_DIR}/modules.bzl" && rm -f "${KERNEL_DIR}/modules.bzl.bak"
fi

# 1. Apply OPLUS vendor module blacklisting patch (fixes oplus_security_guard bootloop & improves smoothness)
DEBLOAT_PATCH="${ROOT_DIR}/patches/0001-vendor-modules-debloat-6.1.patch"
if [[ -f "${DEBLOAT_PATCH}" ]]; then
  if ! grep -q 'DEBLOAT_VENDOR_MODULES' "${KERNEL_DIR}/arch/arm64/Kconfig"; then
    echo "[*] Applying OPLUS vendor module debloat patch..."
    patch -p1 -d "${KERNEL_DIR}" < "${DEBLOAT_PATCH}"
  else
    echo "[*] OPLUS vendor module debloat patch already applied, skipping."
  fi
fi

# 2. Install cmillet (HyperOS 4 Millet freezer monitor, 6.1-adapted)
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

# 3. Install Xiaomi perf_helper (Performance_BoostFramework / mimd / global_reclaim)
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

# 4. Merge HyperOS 4.1 KMI-safe defconfig fragment into gki_defconfig
DEFCONFIG="${KERNEL_DIR}/arch/arm64/configs/gki_defconfig"
FRAGMENT="${ROOT_DIR}/configs/hyperos_op12_6.1.fragment"

echo "[*] Merging ${FRAGMENT} into ${DEFCONFIG} (ENABLE_CMILLET=${ENABLE_CMILLET})..."
python3 - "${DEFCONFIG}" "${FRAGMENT}" "${ENABLE_CMILLET}" << 'PY'
import re, sys

defconfig_path, frag_path, enable_cmillet = sys.argv[1], sys.argv[2], sys.argv[3].lower() == 'true'
base_lines = open(defconfig_path, 'r', encoding='utf-8').read().splitlines()
frag_lines = open(frag_path, 'r', encoding='utf-8').read().splitlines()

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

if enable_cmillet:
    clean_frag = [l for l in clean_frag if 'CONFIG_MILLET' not in l]
    clean_frag.extend([
        'CONFIG_MILLET=y',
        'CONFIG_MILLET_NETLINK_PROTO=31',
        'CONFIG_MILLET_PKG_NETFILTER=y',
    ])
    frag_keys.update({'CONFIG_MILLET', 'CONFIG_MILLET_NETLINK_PROTO', 'CONFIG_MILLET_PKG_NETFILTER'})

# Safety guard: ensure CONFIG_BPF_STREAM_PARSER and CONFIG_PAGE_IDLE_FLAG are never enabled
frag_keys.update({'CONFIG_BPF_STREAM_PARSER', 'CONFIG_PAGE_IDLE_FLAG'})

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
