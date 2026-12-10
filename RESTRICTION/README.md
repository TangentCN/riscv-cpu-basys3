# RESTRICTION —— RISC-V CPU 项目约束与规格索引

本目录是 Basys3（xc7a35tcpg236-1）上 RV32IM CPU 的**唯一规格来源**。代码、测试平台、任务排期和报告口径都以本目录为准；实现细节可以讨论，但改变本目录的硬指标必须先改文档并说明理由。

- 基线日期：2026-12-10
- 目标：两周双人，单周期保底、五级流水线有门禁；最终能运行 GCC 编译的 C 程序并落在 Basys3 资源内。
- 相关目录：`REFs/`（RISC-V 官方 ISA 手册，本地不纳入版本控制）、`src/`（RTL/TB/约束）、`tools/`（工具链）、`programs/`（C/汇编程序）。

## 文档地图

| 文件 | 回答什么问题 | 主要读者 |
| --- | --- | --- |
| [01-requirements.md](01-requirements.md) | 做什么、做到什么程度算完成；功能/非功能需求与验收指标 | 全体 |
| [02-isa.md](02-isa.md) | 支持哪些指令、编码与语义、GCC 如何使用它 | RTL/验证 |
| [03-microarchitecture.md](03-microarchitecture.md) | 单周期与五级流水线怎么搭、模块接口与冒险规则 | RTL |
| [04-board-and-memory.md](04-board-and-memory.md) | Basys3 引脚、时钟、UART/LED、存储映射 | RTL/板级 |
| [05-verification.md](05-verification.md) | 怎么证明它是对的；TB、覆盖矩阵、通过标准 | 验证/全体 |
| [06-tasks.md](06-tasks.md) | 有哪些任务、依赖、负责人、DoD、估时 | 全体 |
| [07-roadmap.md](07-roadmap.md) | 两周怎么排、门禁与回退 | 全体 |
| [08-engineering-rules.md](08-engineering-rules.md) | 代码/文档/提交/工具的硬规则 | 全体 |

## 优先级

1. **课程任务书/老师要求**（若后续拿到）：与本文冲突时以任务书为准，并在本目录记录差异。
2. **本目录的硬指标**：FR/NFR、ISA 范围、存储映射、验收标准。
3. **实现便利**：命名、模块拆分、内部信号组织等可自由选择，但不得违反 1/2。

## 变更流程

1. 任何 ISA 范围、存储映射、外设、时钟、验收标准的变更，先改对应文档，写清“改什么/为什么/影响哪些任务”。
2. 变更涉及 `T-xx` 依赖时，同步更新 `06-tasks.md` 与 `07-roadmap.md`。
3. 变更提交信息用 `docs(restriction): ...`，并在 `PROJECT.md` 的“重大决策”表登记。
4. 不允许“代码先改、文档后补”绕过验收；如果时间紧，至少先在 PR 描述里写明差异，合并前补文档。

## 编号约定

| 前缀 | 含义 | 示例 |
| --- | --- | --- |
| `FR-xx` | 功能需求 | `FR-02` 运行 GCC C 程序 |
| `NFR-xx` | 非功能需求 | `NFR-01` 资源预算 |
| `T-xx` | 开发任务 | `T-06` 单周期数据通路 |
| `M-x` | 里程碑 | `M3` RV32IM + GCC C + 上板 |
| `G-x` | 门禁 | `G1` 单周期保底门禁 |

## 当前基线（2026-12-10）

- 仓库：空模板，尚未实现 CPU RTL；本目录与 `PROJECT.md` 为 M0 交付。
- 工具链：WSL Debian 的 `riscv64-unknown-elf-gcc 14.2.0`（`rv32im/ilp32` multilib）；Vivado 2025.2；PowerShell 7。
- 决策：RV32IM、Freestanding C、仅 UART + LED、50 MHz 目标（G1 单周期可 25 MHz 保底）、IMEM/DMEM 各 8 KB、单周期→五级流水线。
- 下一步：`T-03` WSL GCC 集成、`T-04` Python ISS、`T-05`/`T-06` 单周期核心。

## 参考

- 本地 ISA 手册：`REFs/isa-master/isa-master/`（不纳入 git；在线链接见 `docs/references.md`）
- 模板工具链说明：`docs/vivado-template.md`
- 项目管理：`PROJECT.md`
- 协作流程：`CONTRIBUTING.md`
