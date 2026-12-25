#!/usr/bin/env bash
# Merge upstream Google ACK android14-6.1-lts into the OnePlus 12 6.1 common tree.
# Uses ACK (rather than raw kernel.org LTS) to preserve Android GKI 6.1 KMI ABI
# compatibility with OnePlus 12 stock vendor_dlkm modules.

set -euo pipefail

KERNEL_DIR="${1:-}"
ACK_BRANCH="${2:-android14-6.1-lts}"
ACK_URL="${3:-https://android.googlesource.com/kernel/common}"

if [[ -z "${KERNEL_DIR}" || ! -d "${KERNEL_DIR}/.git" ]]; then
  echo "Usage: $0 <path-to-kernel-common-git-tree> [ack-branch] [ack-url]" >&2
  exit 1
fi

cd "${KERNEL_DIR}"

echo "[*] Current kernel version before upstream update:"
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL) =' Makefile

git config user.name "${GIT_AUTHOR_NAME:-HyperOS-OP12-Builder}"
git config user.email "${GIT_AUTHOR_EMAIL:-builder@localhost}"

echo "[*] Fetching ${ACK_BRANCH} from ${ACK_URL}..."
if ! git remote get-url ack-upstream >/dev/null 2>&1; then
  git remote add ack-upstream "${ACK_URL}"
fi
git fetch --depth=200 ack-upstream "${ACK_BRANCH}"

UPSTREAM_VER="$(git show FETCH_HEAD:Makefile | grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL) =' | awk '{print $3}' | paste -sd. -)"
CURRENT_VER="$(grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL) =' Makefile | awk '{print $3}' | paste -sd. -)"
echo "[*] Current: ${CURRENT_VER} -> Upstream ACK (${ACK_BRANCH}): ${UPSTREAM_VER}"

if [[ "${CURRENT_VER}" == "${UPSTREAM_VER}" ]]; then
  echo "[*] Already at ${CURRENT_VER}, skipping merge."
  exit 0
fi

# Merge keeping OPLUS vendor customizations on conflict (-X ours) so stock OP12
# hardware hooks/OPLUS_FEATURE_* macros stay intact while pulling upstream 6.1.x fixes.
echo "[*] Merging FETCH_HEAD (strategy: recursive -X ours, preserving OPLUS hooks)..."
if ! git merge --no-edit --allow-unrelated-histories -X ours FETCH_HEAD; then
  echo "[!] Merge encountered delete/modify conflicts; auto-resolving by keeping OPLUS tree state..."
  for f in $(git diff --name-only --diff-filter=U); do
    if git ls-files -u "$f" | awk '{print $3}' | grep -q '^2$'; then
      git checkout --ours "$f" && git add "$f"
    else
      git rm -f "$f"
    fi
  done
  git commit --no-edit
fi

# Always take upstream SUBLEVEL in Makefile if -X ours kept the old SUBLEVEL
UPSTREAM_SUBLEVEL="$(git show FETCH_HEAD:Makefile | awk -F'= ' '/^SUBLEVEL =/{print $2}')"
if [[ -n "${UPSTREAM_SUBLEVEL}" ]]; then
  sed -i.bak "s/^SUBLEVEL = .*/SUBLEVEL = ${UPSTREAM_SUBLEVEL}/" Makefile && rm -f Makefile.bak
  if ! git diff --quiet Makefile; then
    git add Makefile
    git commit -m "Makefile: bump SUBLEVEL to 6.1.${UPSTREAM_SUBLEVEL} (ACK ${ACK_BRANCH})"
  fi
fi

echo "[+] Updated kernel version:"
grep -E '^(VERSION|PATCHLEVEL|SUBLEVEL) =' Makefile
