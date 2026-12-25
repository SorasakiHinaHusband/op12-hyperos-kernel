# OnePlus 12 (SM8650) HyperOS 4.1 Kernel Port & Builder

基于一加 12 官方 Android 16 / **6.1.141** OSS 内核树（`OnePlusOSS/android_kernel_common_oneplus_sm8650`, `oneplus/sm8650_b_16.0.0_oneplus12`），移植小米 HyperOS 4.1 可跨平台使用的核心内核特性，并支持一键追更 Google ACK `android14-6.1-lts` 上游小版本，同时严格保持 **GKI 6.1 KMI 符号兼容**（不破坏一加原厂蓝牙、Wi-Fi、基带、相机与快充模块）。

## 已移植的小米 HyperOS 特性与优化

1. **HyperOS 4 墓碑内核源码级实现 (`drivers/millet/`)**
   - 基于 [`lhf1a/cmillet`](https://github.com/lhf1a/cmillet)（原生对接 HyperOS 4 `libmillet_comm.so` / `millet_monitor` / `GreezeManagerServiceNative`，Netlink 协议号 31，涵盖 `SIG`、`BINDER`、`BINDER_STAT`、`PKG`、`HANDSHK`）。
   - **已完整适配 Linux 6.1 GKI API**：
     - 修复 `millet_binder.c` 中 `android_vh_binder_preset` 在 6.1 下的三参数签名差异。
     - 修复 `millet_pkg.c` 中 `__inet_lookup_skb` / `__inet6_lookup_skb` 在 6.1 下需传入 `&tcp_hashinfo` 并引入 `<net/tcp.h>` 的差异。
   - 仅依赖 GKI Vendor Hooks 与标准 Netfilter，**零侵入核心 `binder.c` / `signal.c`**，随内核 built-in 编译，升级 6.1.x 版本后不再受预编译 `.ko` 的 KMI 绑定限制。

2. **小米性能与内存管理框架 (`drivers/perf_helper/`)**
   - 移植自小米同代 6.1 开源内核（`MiCode/Xiaomi_Kernel_OpenSource`, `uke-v-oss` 的 `Performance_BoostFramework`）。
   - 提供 HyperOS 4.1 `mimd` / `mi_perf` 所需核心接口：
     - `/proc/global_reclaim`（异步全局内存回收线程 `g_reclaim_thread`）
     - `/proc/perflock_records`、`/proc/perflock_exception`、`/proc/mimdlog`
     - `/proc/kswapd_pid`、`/proc/kcompactd_pid`、`/proc/kdamond_cpuset`
     - `/sys/module/perf_helper/mimd/`（`mimdtrigger`、`mimdnotifier`、`dump_set`）
     - `memcg` 的 `reclaim_once` 与 `process_fg`（配合 `android_vh_tune_scan_type` 保护前台进程内存）
   - **已顺手修复小米原厂源码中的多个隐患**：
     - 修复 built-in (`CONFIG_PERF_HELPER=y`) 时访问 `THIS_MODULE->mkobj.kobj` 导致空指针 Panic 的问题（安全回退查找 `module_kset` / `kernel_kobj`）。
     - 修复 `android_vh_tune_scan_type` 中 `strncmp` 逻辑反转、`mimd_show` 索引笔误、`kdamond_input_parse` 释放 `strsep` 修改后指针导致堆损坏、`printk` 格式符类型不匹配等 bug。

3. **HyperOS 4.1 内存、网络与编译器调优 (`configs/hyperos_op12_6.1.fragment`)**
   - 开启 **DAMON**（`DAMON_RECLAIM`、`DAMON_LRU_SORT`、`DAMON_SYSFS`），与 `perf_helper` 的 `/proc/kdamond_cpuset` 联动，已验证零核心结构体 ABI 变更。
   - 保留 **MGLRU**、**F2FS LZ4/ZSTD 压缩**、**ZRAM LZ4/ZSTD**，开启 **TCP BBR + FQ** 拥塞控制与 **ThinLTO** 编译优化。
   - **KMI 避坑保护**：显式禁用 `CONFIG_BPF_STREAM_PARSER`，避免破坏 `sk_filter_trim_cap` CRC 导致一加 12 原厂 `bluetooth.ko` 加载失败。

4. **内核上游 6.1.x 版本升级 (`scripts/update_upstream_6.1.sh`)**
   - 支持合并 Google 官方 ACK `android14-6.1-lts`（比直接合 kernel.org 主线更能维持 Android GKI KMI 稳定），冲突时自动保留 OPLUS 硬件与私有钩子。

---

## 使用方法

### 方式一：GitHub Actions 一键云编译（推荐，适合 macOS / 无 Linux 编译机）

1. 在 GitHub 创建一个新仓库，将本目录推送上去：
   ```bash
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
2. 打开仓库的 **Actions** -> **Build OnePlus 12 HyperOS 4.1 Kernel (6.1 GKI)** -> 点击 **Run workflow**。
3. 可选参数：
   - `update_upstream`: 是否自动合入最新 `android14-6.1-lts`（默认 `true`）
   - `enable_ksun`: 是否同时集成 KernelSU-Next（默认 `false`）
   - `localversion`: 自定义内核后缀（默认 `-HyperOS4`）
4. 编译完成后直接在 Actions Artifacts 下载 `AnyKernel3_OP12_HyperOS4_*.zip` 刷入即可。

### 方式二：Linux 本机手动移植与编译

```bash
# 1. 拉取一加 12 官方 6.1.141 内核
git clone --depth=1 -b oneplus/sm8650_b_16.0.0_oneplus12 \
  https://github.com/OnePlusOSS/android_kernel_common_oneplus_sm8650.git kernel_common

# 2.（可选）追更 Google ACK android14-6.1-lts
./scripts/update_upstream_6.1.sh ./kernel_common android14-6.1-lts

# 3. 一键应用小米 HyperOS 4.1 移植补丁与 KMI 安全配置
./scripts/apply_xiaomi_port.sh ./kernel_common
```

> **刷机提示**：由于已将 `cmillet` 源码级编入内核，刷入本内核后可以移除之前从小米平板 7 搬运的预编译 `millet_*.ko` 模块，避免模块冲突；开机后执行 `cat /proc/millet_stat` 与 `ls /proc/global_reclaim /sys/module/perf_helper/mimd` 即可验证全部特性生效。
