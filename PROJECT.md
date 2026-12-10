# RISC-V CPU 项目（Basys 3 / RV32IM）

## 1 项目目标

在 Digilent Basys 3（`xc7a35tcpg236-1`）上实现 32 位 RISC-V CPU：

- **硬需求 1**：最终能运行 GCC 编译的 freestanding C 程序；
- **硬需求 2**：完整落在 Basys 3 资源内（50 MHz、WNS ≥ 0、资源留余量）；
- **交付**：单周期保底，五级流水线按门禁升级；UART + LED 演示；实验报告/视频/交付包。

规格、任务、路线图以 `RESTRICTION/` 为唯一来源；本文件只做项目管理与状态跟踪。

## 2 技术栈与工具

- 目标器件：`xc7a35tcpg236-1`，Basys 3，板载 100 MHz。
- RTL：Verilog-2001；TB：SystemVerilog。
- 综合/实现：Vivado 2025.2，非工程模式，`pwsh scripts/build/build.ps1`。
- 仿真：Vivado xsim，`pwsh scripts/sim/run_tb.ps1`。
- 编译器：WSL Debian `riscv64-unknown-elf-gcc 14.2.0`，`rv32im/ilp32` multilib。
- 主机端：PowerShell 7、Python 3.13 + uv（ISS/工具脚本）。
- 版本控制：git；公开 GitHub 仓库；`build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/` 不入库。

## 3 目录要点

```
RESTRICTION/        规格、任务、路线图、工程规则
docs/               模板说明（原 README）、参考资料
src/rtl/            RTL 平铺；top.v 板级顶层；program_rom/ram.v 生成
src/testbench/      TB 平铺；一文件一 TB，文件名=模块名
src/constraints/    top.xdc（Basys3 引脚/时钟）
src/ip/             clk_wiz_0（只跟踪 .xci）
tools/              GCC 调用、crt0/link.ld/runtime、ELF→镜像、Python ISS
programs/           C/汇编程序、expected_uart.txt
scripts/            Vivado 模板脚本（项目差异只改 config.tcl/ip_defs.tcl）
LabReport/          报告源与素材（渲染产物/图片不入库）
```

## 4 已确认的重大决策

| 项目 | 决策 | 理由 |
| --- | --- | --- |
| ISA | RV32IM（40+8） | GCC `-march=rv32im` 直接生成硬件乘除，避免 libgcc 软乘除；不引入 CSR/异常/压缩 |
| C 运行时 | Freestanding + 自写最小运行时 | 不链接 newlib；crt0 + UART putc/puts + memcpy/memset；可控、内存小 |
| 工具链 | WSL Debian RISC-V GCC | 本机已装 14.2.0，rv32im/ilp32；无需 Windows 原生 xPack |
| 微架构 | 先单周期，再五级流水线 | 两周双人必须有保底；单周期模块可复用；G1 门禁决定流水线 |
| 外设 | 仅 UART + LED | 用户选择；复位用 BTNC；不做开关/数码管/VGA |
| 时钟/存储 | 50 MHz 目标（G1 单周期可 25 MHz 保底）；IMEM/DMEM 各 8 KB | clk_wiz 从 100 MHz 分频；异步读 LUTRAM 便于单周期 |
| 程序加载 | 综合时固化 | 生成 `program_rom.v`/`program_ram.v`，避免 `$readmemh` 工作目录问题 |
| 验证 | 自检 TB + 可选 Python ISS | TB 是硬门槛；ISS 作为程序级黄金模型/CI 加速器 |
| 协作 | 公开仓库 + gh + PR | 两人协作；`main` 采用 PR 流程（建议分支保护）；课程提交前可转私有 |
| 许可证 | 暂不添加 | 课程作业保留所有权利；后续需要再定 |

## 5 架构摘要

```
top: clk_wiz 50MHz + reset_sync + (rv32_core_single | rv32_core_pipe)
     + program_rom (IMEM 8KB) + program_ram (DMEM 8KB) + rv32_bus
     + uart_tx (A18, 115200) + led_reg (16bit)
```

- 单周期：取指→译码→读寄存器→ALU→访存→写回，一拍完成；异步读存储器。
- 五级：IF/ID/EX/MEM/WB；EX/MEM、MEM/WB 转发；load-use 停顿；分支/JAL/JALR 在 EX 冲刷。
- 存储映射：IMEM `0x0000_0000`，DMEM `0x0001_0000`，MMIO `0xFFFF_0000`。
- 详细接口/冒险见 `RESTRICTION/03-microarchitecture.md`。

## 6 任务与路线图

- 任务表：`RESTRICTION/06-tasks.md`（T-01..T-13，含依赖/负责人/DoD/估时）。
- 两周路线图：`RESTRICTION/07-roadmap.md`（M0..M6；G1=12-17 单周期保底；G2=12-21 流水线）。
- 两人分工：A=core RTL；B=平台/验证；T-01/T-02/T-13 共同。

## 7 当前完成状况（截至 2026-12-10，M0）

**已完成**

- `RESTRICTION/` 九份文档：需求/ISA/微架构/板级/验证/任务/路线图/工程规则/索引。
- `README.md` 重写；原模板说明移入 `docs/vivado-template.md`。
- `PROJECT.md`、`CONTRIBUTING.md`、`docs/references.md`、`tools/README.md`、`programs/README.md`、PR 模板。
- `.gitignore` 改造（`RESTRICTION/` 入库；`REFs/EXAMPLE/build/sim/REPORT` 忽略）；`.gitattributes`、`.editorconfig`。
- 公开 GitHub 仓库上线：<https://github.com/TangentCN/riscv-cpu-basys3>（见提交历史）。

**尚未开始**

- CPU RTL/TB、crt0/链接脚本、Python ISS、UART/LED 实现。
- 综合/实现/比特流/上板、报告/视频/交付包。

## 8 下一步

1. `T-03`：WSL GCC + crt0/link.ld/runtime + ELF→`program_rom.v`/`program_ram.v`；先跑通 hello。
2. `T-04`：Python ISS 骨架（可与 T-05/T-06 并行）。
3. `T-05`/`T-06`：ALU/regfile/decoder/imm/branch/lsu + 单周期核心；冻结接口。
4. `T-07`/`T-08`：MMIO/UART/LED + 3 个 C 程序；准备 G1。
5. 12-17 G1：未通过则砍流水线，保单周期交付。

## 9 风险与回退

| 风险 | 回退 |
| --- | --- |
| GCC freestanding 启动/链接 | 先汇编 hello，逐步加 C；`objdump` 核对 `_start/sp/gp` |
| WSL 路径/换行 | `wslpath` + 引号 + `WSL_UTF8=1`；`.gitattributes` 固定 LF |
| 程序镜像进不了综合 | 用生成的 `.v` 初始化模块，不用 `$readmemh` 相对路径 |
| 单周期 50 MHz 不收敛 | 先 25 MHz 保 G1；流水线后再冲 50 MHz |
| LUTRAM 资源/布线 | 8 KB→4 KB 或换 BRAM（同步读） |
| 两周范围过大 | 严格执行 G1 回退；砍流水线/额外程序，保报告与交付 |

## 10 提交历史

| 提交 | 日期 | 内容 |
| --- | --- | --- |
| 首次提交（哈希见 `git log`） | 2026-12-10 | M0：RESTRICTION 规格、仓库改造、GitHub 上线 |

> 每次提交后更新本表；提交信息格式见 `CONTRIBUTING.md`。

## 11 参考

- `RESTRICTION/` 全部文档
- `docs/references.md`（ISA 手册/Basys3/Vivado 在线链接）
- `docs/vivado-template.md`（模板工具链说明）
- `LabReport/resource/实验报告要求.md`（课程交付要求）
