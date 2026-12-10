# 06 开发任务一览（WBS）

两周双人。A = core RTL，B = 平台/验证；T-01/T-02/T-13 共同。估时为**人日**，含自测；ISS（T-04）是加速器，可在 G1 后补，但建议与 T-03 并行。

## 1 任务表

| ID | 任务 | 依赖 | 负责人 | 交付物 | DoD（完成定义） | 估时 |
| --- | --- | --- | --- | --- | --- | --- |
| T-01 | 规格冻结 | — | 双方 | `RESTRICTION/` 九份文档、`PROJECT.md` | 决策表无悬空项；FR/NFR 可验收；任务/路线图与两周排期一致 | 0.5 |
| T-02 | 仓库/协作基建 | T-01 | B | `.gitignore`、`.gitattributes`、`README.md`、`CONTRIBUTING.md`、PR 模板、GitHub 公开仓库 | 仓库可 clone；忽略规则正确；协作者可 push；CI 暂不跑 Vivado | 0.5 |
| T-03 | WSL GCC 工具链 | T-02 | B | `tools/program_build/`：GCC 调用、ELF→IMEM/DMEM、生成模板；`programs/common/`：`crt0.S`、`link.ld`、`runtime.c`；生成 `src/rtl/program_rom.v`/`program_ram.v` | `hello` 编译/链接；`objdump` 无 CSR/压缩指令；生成文件可被 `V_FILES` 扫到；路径含空格可用 | 1.5 |
| T-04 | Python ISS | T-03 | B | `tools/iss/`：RV32IM 解释器、MMIO、UART/LED/HALT、CLI、pytest | 48 条指令单测；hello/fib 轨迹；与 RTL 同一镜像；`uv run pytest` 通过 | 1.5 |
| T-05 | 运算/寄存器/译码模块 | T-01 | A | `rv32_alu.v`、`rv32_regfile.v`、`rv32_imm_gen.v`、`rv32_decoder.v`、`rv32_branch.v`、`rv32_lsu.v` + TB | 各模块 TB PASS；端口/控制信号冻结；与 `03-microarchitecture.md` 一致 | 1.5 |
| T-06 | 单周期核心 | T-05 | A | `rv32_core_single.v`、`top.v`（先 `USE_PIPELINE=0`）、`tb_core_single.sv` | 48 条指令定向 PASS；复位/x0/停机/非法 PASS；hello C 程序仿真通过；接口冻结 | 1.5 |
| T-07 | 存储器/MMIO/UART/LED | T-01 | B | `program_rom.v`/`program_ram.v` 模板、`rv32_bus.v`、`uart_tx.v`、`led_reg.v`、`reset_sync.v` + TB | `tb_mmio`/`tb_uart_tx` PASS；存储映射与 `04` 一致；UART 115200 分频正确 | 1.0 |
| T-08 | C 程序 + ISS 对比 | T-03/T-06/T-07 | B | `programs/hello`、`fib`、`sort`（或 `string`）+ `expected_uart.txt` + 核心 TB 比对 | 3 个程序编译/链接；ISS 与 RTL UART/寄存器/内存一致；无 64 位依赖 | 1.0 |
| T-09 | 单周期上板 | T-06/T-07/T-08 | A/B | `build.ps1` 全流程、`.bit`、timing/utilization/DRC 报告 | **G1**：单周期 + GCC C + UART/LED 板上通过；50 MHz 目标（单周期允许 25 MHz 保底并记录）；资源在预算内 | 0.5 |
| T-10 | 五级流水线 | T-06/T-09 | A | `rv32_core_pipe.v`、`rv32_hazard.v`、`rv32_forward.v`、`tb_core_pipe.sv` | 48 条指令 + RAW/load-use/分支/JALR/x0/停机 PASS；C 程序输出与单周期一致 | 2.0 |
| T-11 | 流水线上板 | T-10 | A/B | 流水线 `.bit`、回归日志、timing/资源报告 | **G2**：流水线仿真/上板通过；无功能回归；50 MHz WNS ≥ 0；tag `v0.2` | 0.5 |
| T-12 | 报告/图/视频/打包 | T-09/T-11 | B | `LabReport/实验报告.md`、图、波形、演示视频、`REPORT/` 交付包 | 报告含要求章节；视频从拨码上电开始；交付包命名/格式符合课程要求 | 1.0 |
| T-13 | 最终验收/提交 | T-12 | 双方 | 全量回归、tags、提交记录 | 所有 TB PASS；G1/G2 结论记录；`PROJECT.md` 状态/提交历史更新；交付包上传 | 0.5 |

## 2 关键路径与并行

- 关键路径：`T-03 → T-06 → T-08 → T-09(G1) → T-10 → T-11(G2) → T-12 → T-13`。
- 可并行：`T-04` 与 `T-05/T-06`；`T-07` 与 `T-05/T-06`；`T-08` 在 `T-03/T-06/T-07` 后。
- 接口冻结：`T-05` 结束冻结模块端口/控制信号；`T-06` 结束冻结核心↔总线接口。之后只允许“新增端口不改语义”，并在 PR 中说明。
- 如果 `T-04` 滞后，不阻塞 G1；先用 C 程序自检，ISS 后补。

## 3 任务卡模板

每个任务在 PR/Issue 中至少写：

```
T-xx 标题
- 目标：
- 输入/依赖：
- 交付物（文件/命令/报告）：
- 验证命令与结果：
- 风险/未决问题：
```

## 4 完成定义（DoD）通用项

- 代码：符合 `08-engineering-rules.md`；无 X/latch/组合环；注释中文。
- 测试：新增/修改功能有对应 TB；`TEST_RESULT: PASS`；失败非零退出。
- 文档：相关 `RESTRICTION` 文档/`PROJECT.md` 已更新；接口/映射变化有记录。
- 构建：`build.ps1`/`run_tb.ps1` 可复现；日志/产物路径正确。
- 提交：中文提交信息；关联 `T-xx`；不提交 `build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/`。

## 5 里程碑映射

| 里程碑 | 包含任务 | 门禁 |
| --- | --- | --- |
| M0 规格/仓库 | T-01/T-02 | 文档与仓库上线 |
| M1 工具链闭环 | T-03/T-04 | hello 可编译、ISS 可跑 |
| M2 单周期 RV32I | T-05/T-06/T-07 | 48 条指令 PASS |
| M3 RV32IM + C + 上板 | T-08/T-09 | **G1** |
| M4 五级流水线 | T-10 | 冒险用例 PASS |
| M5 流水线上板 | T-11 | **G2** |
| M6 报告/交付 | T-12/T-13 | 交付包完成 |
