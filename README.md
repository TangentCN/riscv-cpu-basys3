# RISC-V CPU（Basys 3 / RV32IM）

在 Digilent Basys 3（`xc7a35tcpg236-1`）上实现的 32 位 RISC-V CPU。目标不是“跑分”，而是**能运行 GCC 编译的 freestanding C 程序**，并完整落在 Basys 3 资源内。

- ISA：RV32IM（RV32I 40 条 + M 8 条）
- 微架构：单周期保底，五级流水线作为门禁后的升级
- 外设：UART 115200 8N1（TX A18）+ 16 位 LED；复位 BTNC
- 时钟/存储：50 MHz 目标（G1 单周期可 25 MHz 保底）；IMEM/DMEM 各 8 KB；MMIO 在 `0xFFFF_0000`
- 工具链：Vivado 2025.2 + PowerShell 7 + WSL Debian `riscv64-unknown-elf-gcc 14.2.0`
- 协作：公开 GitHub 仓库；分支 + PR；中文提交信息

> **当前状态（2026-12-10，M0）**：规格、任务与路线图已完成，仓库已改造；`src/rtl` 仍是空模板，CPU RTL 从 `T-05/T-06` 开始实现。现在直接跑 `build.ps1`/`run_tb.ps1` 会报 module not found，这是预期状态。

## 快速开始

```powershell
# 1. 克隆（或直接使用当前工作区）
git clone https://github.com/TangentCN/riscv-cpu-basys3.git
cd riscv-cpu-basys3

# 2. 依赖
#    Vivado 2025.2（vivado 在 PATH）
#    PowerShell 7（pwsh）
#    WSL Debian：riscv64-unknown-elf-gcc 14.2.0（rv32im/ilp32）
#    Python 3.13 + uv（ISS/工具脚本，后续任务使用）

# 3. 构建（RTL 实现后）
pwsh scripts/build/build.ps1

# 4. 仿真（RTL/TB 实现后）
pwsh scripts/sim/run_tb.ps1
pwsh scripts/sim/run_tb.ps1 -Tb tb_alu
```

- 模板工具链的完整说明见 [docs/vivado-template.md](docs/vivado-template.md)（原模板 README，保留全部脚本/目录/IP/报告细节）。
- 项目差异只改 `scripts/config.tcl` 与 `scripts/ip_defs.tcl`；`scripts/` 其余文件视为模板资产。

## 目录结构

```
RESTRICTION/        规格、任务、路线图、工程规则（唯一规格来源）
PROJECT.md          项目管理：技术栈、决策、状态、提交历史
CONTRIBUTING.md     远程协作流程、分支/提交/PR/评审
docs/               模板说明、参考资料
src/rtl/            RTL（平铺；top.v 为板级顶层）
src/testbench/      TB（一文件一 TB，文件名=模块名）
src/constraints/    top.xdc（Basys3 引脚/时钟）
src/ip/             clk_wiz_0 等 IP（只跟踪 .xci）
tools/              GCC 调用、crt0/链接脚本、ELF→镜像、Python ISS
programs/           C/汇编程序、expected_uart.txt
scripts/            Vivado 非工程模式构建/仿真/报告脚本（模板资产）
LabReport/          实验报告源与素材（渲染产物/图片不入库）
build/ sim/         构建/仿真产物（不入库）
REFs/ EXAMPLE/      本地参考资料/示例（不入库）
```

## 文档索引

| 文档 | 用途 |
| --- | --- |
| [RESTRICTION/README.md](RESTRICTION/README.md) | 规格索引与优先级 |
| [RESTRICTION/01-requirements.md](RESTRICTION/01-requirements.md) | 功能/非功能需求与验收指标 |
| [RESTRICTION/02-isa.md](RESTRICTION/02-isa.md) | RV32IM 指令、编码、GCC 约定 |
| [RESTRICTION/03-microarchitecture.md](RESTRICTION/03-microarchitecture.md) | 单周期/五级流水线、模块接口、冒险 |
| [RESTRICTION/04-board-and-memory.md](RESTRICTION/04-board-and-memory.md) | Basys3 引脚、UART/LED、存储映射 |
| [RESTRICTION/05-verification.md](RESTRICTION/05-verification.md) | TB、覆盖矩阵、通过标准 |
| [RESTRICTION/06-tasks.md](RESTRICTION/06-tasks.md) | WBS、依赖、负责人、DoD |
| [RESTRICTION/07-roadmap.md](RESTRICTION/07-roadmap.md) | 两周排期、G1/G2 门禁、回退 |
| [RESTRICTION/08-engineering-rules.md](RESTRICTION/08-engineering-rules.md) | 编码/工具/Git 硬规则 |
| [PROJECT.md](PROJECT.md) | 项目状态与提交历史 |
| [CONTRIBUTING.md](CONTRIBUTING.md) | 远程协作流程 |
| [docs/references.md](docs/references.md) | ISA 手册/Basys3/Vivado 在线参考 |

## 关键决策

| 项 | 决定 |
| --- | --- |
| ISA | RV32IM；FENCE NOP；ECALL/EBREAK 停机；不含 Zicsr/A/C/F/D |
| C 运行时 | Freestanding：`-march=rv32im -mabi=ilp32 -nostdlib -ffreestanding`；crt0 + UART putc/puts + memcpy/memset；无 printf/malloc |
| 程序加载 | GCC → ELF → `src/rtl/program_rom.v`/`program_ram.v` 初始化模块；综合时固化 |
| 微架构 | 先单周期，再五级流水线；G1 门禁决定是否继续 |
| 外设 | UART 115200（TX A18）+ LED；复位 BTNC |
| 时钟/存储 | 50 MHz；IMEM/DMEM 各 8 KB；MMIO `0xFFFF_0000` |

完整理由见 [RESTRICTION/README.md](RESTRICTION/README.md) 与 [PROJECT.md](PROJECT.md)。

## 参考

- RISC-V 非特权指令集（卷一）、特权指令集（卷二）：见 [docs/references.md](docs/references.md)
- Basys 3 Master XDC：<https://github.com/Digilent/digilent-xdc/blob/master/Basys-3-Master.xdc>
- Vivado 2025.2 文档：<https://docs.amd.com/>
- WSL RISC-V GCC：Debian 包 `gcc-riscv64-unknown-elf`（本机已装 14.2.0）

## 协作

- 公开仓库；`main` 采用 PR 流程（建议开启分支保护），feature 分支 + PR，至少 1 人 review，squash merge。
- 提交信息中文，格式见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 不提交 `build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/`、密钥/大文件。
- 两周排期与门禁见 [RESTRICTION/07-roadmap.md](RESTRICTION/07-roadmap.md)。
