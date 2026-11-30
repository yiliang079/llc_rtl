# Last-Level Cache (LLC) RTL — SystemVerilog, AXI5, RTL to placed-and-routed netlist

A last-level cache sitting between an AXI5 slave port and an AXI5 DDR master, taken by
one person from architecture down to placed-and-routed netlist.

**Specification**
- 2 MB capacity, 16-way, 128 sets per bank, 4 banks (256 B line interleaving)
- 256 B lines split into two independently valid 128 B sectors; sector-granular fill
- PIPT addressing, no aliasing — a context switch needs no flush
- Front end: AXI5 slave. Back end: AXI5 master to DDR. 256-bit data, 48-bit physical address
- AXI5 atomics including FP32 FADD/FMIN/FMAX, same-ID ordering, cross-cacheline transactions
- QoS-weighted linefill priority, persistence levels, buffer mode, all configurable over APB

**Implementation results (28 nm library, tt/0.9 V/25 C)**
- Design Compiler: 65.6 k µm² of control logic (SRAM macros excluded), 82 k cells, 20 k flip-flops
- Setup closed at 500 MHz (2.0 ns clock, worst slack 0.00 ns) in pre-layout synthesis
- Post-route ICC2 reports at the same clock: setup -0.01 ns, hold -0.14 ns — not closed
- ICC2 place-and-route completed to a routed netlist with SPEF extraction; no GDS stream-out,
  DRC or LVS
- Timing was read from Design Compiler and ICC2 reports; PrimeTime was not used for sign-off

**Flow**
- Verification: UVM testbench on a Synopsys AXI VIP (24 directed/random cases), plus a
  Verilator smoke build that needs no commercial simulator
- Lint: SpyGlass (RTL lint + CDC) and VCS `vlogan` elaboration
- Synthesis: Design Compiler with SRAM black boxes; STA: Design Compiler and ICC2 timing
  reports; P&R: ICC2
- Full documentation (architecture, microarchitecture, verification plan, synthesis) in `docs/`

---
# Last Level Cache (LLC) RTL

面向 DDR 的 **Last Level Cache** SystemVerilog 实现。前后端均为 **AXI5**，按 PIPT、分 Bank、256B line / 128B sector 扇区缓存组织，并支持 AXI5 原子操作、FP32 原子、同 ID 保序、Cross-Cacheline 以及 QoS / 持久化 / Buffer 模式。

## 规格对照

| 特性 | 实现 |
| --- | --- |
| 层级 | LLC，下级直连 DDR（AXI5 master） |
| 地址映射 | PIPT，256B line 交错分 Bank |
| 容量 | `NUM_BANKS × 512KB`（默认 4×512KB = 2MB） |
| Line / Sector | 256B line，2×128B sector，独立 Valid/Dirty |
| Miss 填充 | 只填充被访问的 128B sector |
| 一致性 | 无别名；上下文切换无需 flush |
| 协议 | 前端 AXI5 slave，后端 AXI5 master |
| 原子 | AXI5 ATOP + FP32 FADD/FMIN/FMAX |
| QoS | Lightest Linefill 最低优先级 |
| 模式 | Persistence Level、Buffer Mode（APB 可配） |

## 目录

```
rtl/include/llc_pkg.sv     参数、地址函数、AXI5 ATOP 编码
rtl/*.sv                   可综合 RTL
tb/                        无 VIP 定向冒烟与 DDR 模型
tb_axi_vip/                新思 AXI VIP UVM TB（24 case）
docs/                      全部 HTML：设计 / 验证 / 综合（打开 docs/index.html）
lint/                      综合前：VCS vlogan + SpyGlass（说明 docs/12_lint.html）
syn/                       DC 脚本与 SRAM 黑盒（说明 docs/09；缺 .db 时先跑 12）
filelist.f                 综合/仿真文件列表
Makefile / sim.ps1         Verilator 构建
```

## 默认几何

- AXI 数据宽度 256b（32B / beat）→ 一个 sector = 4 beats，一条 line = 8 beats
- 16-way，128 sets / bank
- 物理地址 48b，ID 8b

地址（PIPT）：

```
[ tag | index | bank | sector | byte_in_sector ]
         7b      2b      1b           7b
```

Bank 按 256B line 交错，顺序流式访问打到不同 bank。

## 快速开始

需要 [Verilator](https://verilator.org/)（推荐 v5+）：

```bash
make sim
```

Windows PowerShell：

```powershell
.\sim.ps1
```

## 编程入口

APB CSR 基址由 SoC 映射。复位后 `CTRL=1`（cache 使能、write-back、Normal buffer）。

| 偏移 | 寄存器 | 说明 |
| --- | --- | --- |
| 0x00 | CTRL | [0] enable, [2:1] persist, [4:3] bufmode, [5] lightest_on_qos0 |
| 0x08 | INFO | banks / ways / line_off / sector_off |
| 0x10 / 0x14 | HITS / MISSES | 计数（软件清零写 STATUS） |

详见 [docs/06_programming_model.html](docs/06_programming_model.html)。

## 文档

用浏览器打开 **[docs/index.html](docs/index.html)**（侧栏导航，本地 `file://` 即可）。

1. [总体架构](docs/01_architecture.html)
2. [微架构与流水](docs/02_microarchitecture.html)
3. [接口信号](docs/03_interface.html)
4. [地址映射](docs/04_address_mapping.html)
5. [协议与原子操作](docs/05_protocol_atomics.html)
6. [编程模型](docs/06_programming_model.html)
7. [验证计划](docs/07_verification.html)（框图、scoreboard、24 case）
8. [SoC 集成](docs/08_integration.html)
9. [综合前检查](docs/12_lint.html)（看板 + 用法）
10. [DC 综合](docs/09_synthesis.html)（看板 + 用法）

## Design Compiler

需要 foundry `.db`（例如 TSMC 28HPCP `tcbn28hpcplusbwp7t40p140*.db`）才能当面积/时序有意义。第一次试跑（SRAM 黑盒 + 小规模 smoke，无库时用 gtech）：

```bash
bash syn/scripts/run_dc.sh
```

说明已并入 [docs/09_synthesis.html](docs/09_synthesis.html)。Tcl 内仍有逐行中文注释。

## 综合说明

- Tag / Data 阵列使用 `llc_sram_1rw`，ASIC 流程中替换为编译器 SRAM。
- 默认后端一次只发一个 DDR 事务；可用 MSHR 继续接收命中。
- 参数集中在 `llc_pkg.sv`，修改后需保持 `llc_top` 与 package 一致。

