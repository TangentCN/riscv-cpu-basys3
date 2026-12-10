# 05 验证计划

验证分四层：模块 → 核心 → 程序 → 板级。每层都必须自检、可重复、失败非零退出；以 Python ISS 的轨迹作为程序级黄金参考（ISS 可选，但推荐）。

## 1 测试平台清单

| TB（文件名=模块名） | DUT | 覆盖 | 通过标记 |
| --- | --- | --- | --- |
| `tb_alu.sv` | `rv32_alu` | ADD/SUB/AND/OR/XOR/SLT/SLTU/SLL/SRL/SRA、有符号/无符号、移位 0/31、溢出、zero | `TEST_RESULT: PASS tb_alu` |
| `tb_regfile.sv` | `rv32_regfile` | x0 恒 0、写后读、双端口读、写使能、复位 | `TEST_RESULT: PASS tb_regfile` |
| `tb_imm_gen.sv` | `rv32_imm_gen` | I/S/B/U/J 拼接、符号扩展、B/J 偏移、负立即数 | `TEST_RESULT: PASS tb_imm_gen` |
| `tb_decoder.sv` | `rv32_decoder` | 48 条指令译码、控制信号、非法指令 | `TEST_RESULT: PASS tb_decoder` |
| `tb_branch.sv` | `rv32_branch` | BEQ/BNE/BLT/BGE/BLTU/BGEU、边界值、signed/unsigned | `TEST_RESULT: PASS tb_branch` |
| `tb_lsu.sv` | `rv32_lsu` | LB/LH/LW/LBU/LHU/SB/SH/SW、对齐、字节使能、符号/零扩展 | `TEST_RESULT: PASS tb_lsu` |
| `tb_uart_tx.sv` | `uart_tx` | 115200 分频、8N1、LSB first、start/ready、空闲高 | `TEST_RESULT: PASS tb_uart_tx` |
| `tb_mmio.sv` | `rv32_bus` | DMEM/UART/LED/HALT 译码、未映射、读写、字节使能 | `TEST_RESULT: PASS tb_mmio` |
| `tb_core_single.sv` | `rv32_core_single` | 48 条指令定向、复位、x0、停机、非法、C 程序 | `TEST_RESULT: PASS tb_core_single` |
| `tb_core_pipe.sv` | `rv32_core_pipe` | 同左 + RAW/load-use/分支/JALR/x0/停机 | `TEST_RESULT: PASS tb_core_pipe` |
| `tb_top.sv` | `top` | 板级集成：复位、UART、LED、HALT；`BYPASS_CLK=1` 时钟直通 | `TEST_RESULT: PASS tb_top` |

- 一文件一 TB，文件名=模块名；`TB_EXCLUDE` 只用于辅助模型，不用于正式 TB。
- 每个 TB 必须 `$finish` 或看门狗；无 `TEST_RESULT` 即 FAIL。
- 仿真时长在 `scripts/config.tcl` 的 `SIM_MAX_RUN_TIME` 设置；C 程序/UART 输出需要 50–100 ms，按需调大。
- UART TB 把分频参数化（仿真用短分频），上板固定 434；不要用长 UART 时间拖慢回归。
- 核心 TB 的指令定向测试可用层次化引用改写 `program_rom/program_ram` 的 `mem`（仅仿真），或使用专用测试镜像；C 程序用生成的镜像。不要为测试改 RTL 默认值。

## 2 指令覆盖矩阵

| 组 | 指令 | 覆盖用例 | TB |
| --- | --- | --- | --- |
| U 型（2） | LUI、AUIPC | 立即数高低位、PC 相对、负立即数 | decoder/core |
| 跳转（2） | JAL、JALR | 正/负偏移、rd=ra/x0、JALR 最低位清零 | core/pipe |
| 分支（6） | BEQ、BNE、BLT、BGE、BLTU、BGEU | taken/not、相等/不等、有符号边界、无符号边界 | branch/core |
| 加载（5） | LB、LH、LW、LBU、LHU | 对齐地址、正/负值、符号/零扩展 | lsu/core |
| 存储（3） | SB、SH、SW | 字节使能、相邻字节不被破坏、对齐 | lsu/core |
| OP-IMM（9） | ADDI、SLTI、SLTIU、XORI、ORI、ANDI、SLLI、SRLI、SRAI | 正值/负值、移位 0/31、算术右移符号 | alu/core |
| OP（10） | ADD、SUB、SLL、SLT、SLTU、XOR、SRL、SRA、OR、AND | 溢出、signed/unsigned、移位量低 5 位 | alu/core |
| SYSTEM/FENCE（3） | FENCE、ECALL、EBREAK | FENCE 当 NOP；ECALL/EBREAK 停机/退出码 | core |
| M（8） | MUL、MULH、MULHSU、MULHU、DIV、DIVU、REM、REMU | 正/负、除零、溢出、高低半积 | alu/core |

- 48 条全覆盖；每条至少 1 个定向用例，关键指令至少覆盖边界值。
- 未实现指令（A/C/F/D/CSR/FENCE.I）用非法指令用例验证“停机报错”，不要求执行。
- 覆盖率以“指令 × 用例”表 + TB 日志为准，不依赖代码覆盖率工具。

## 3 C 程序测试

| 程序 | 覆盖 | 期望输出 | 验收 |
| --- | --- | --- | --- |
| `hello` | crt0、UART、字符串、停机 | `HELLO RV32IM` + `DONE 0` | ISS/RTL/上板逐字节一致 |
| `fib` | 循环、递归、栈、乘加、比较 | 前 N 项斐波那契 + 校验和 | 同上；最终寄存器/内存一致 |
| `sort` | 数组、指针、循环、分支、乘除 | 排序结果 + 校验和 | 同上 |
| `string`（可选） | 字符/字节访存、字符串比较 | 长度/比较结果 | 同上 |

- 每个程序目录含 `main.c`、`expected_uart.txt`；共享 `crt0.S`、`link.ld`、`runtime.c` 放 `programs/common/`。
- 期望输出由 ISS 生成或人工确认后固化；RTL TB 读取同一文件比对。
- G1 最低要求 hello；FR-02 最终要求 3 个程序都在板上输出正确。
- 程序大小必须 < IMEM 8 KB、数据/栈 < DMEM 8 KB；超限先简化程序，不改硬件指标。

## 4 冒险与控制测试（流水线）

| 用例 | 场景 | 期望 |
| --- | --- | --- |
| RAW-EX | `add x1,...; add x2,x1,...` | EX/MEM 转发，结果正确 |
| RAW-MEM | 间隔 2 条依赖 | MEM/WB 转发，结果正确 |
| load-use | `lw x1,0(x2); add x3,x1,x1` | 停顿 1 拍，结果正确，无重复写 |
| store-data | `lw x1; sw x1` | store data 转发正确 |
| branch-taken | 条件成立 | 冲刷 IF/ID、ID/EX，目标正确 |
| branch-not | 条件不成立 | 不冲刷，顺序执行 |
| JAL/JALR | 正/负偏移、rd 写入 | 目标/返回地址正确，JALR 最低位清零 |
| x0 | 写 x0、依赖 x0 | x0 恒 0，转发不污染 |
| halt-flush | EBREAK/ECALL | 后续指令不提交，PC 冻结 |
| illegal | 未实现编码 | 停机，LED 显示 `CODE_ILLEGAL`（见 04 §5） |

## 5 断言与检查

- 架构状态（PC、x1–x31、关键 DMEM 字、UART 字节流）无 X/Z。
- PC 低两位为 0；取指地址在 IMEM 范围；数据地址在 DMEM/MMIO 范围。
- x0 恒 0；rd=x0 的写不改变状态。
- 停机后 PC 冻结，不再有新的 UART/LED/HALT 写。
- 每个 TB 有超时；超时即 FAIL，不能因 xsim exit 0 判 PASS。
- UART 输出逐字节比对；TB 打印首个不匹配的偏移/期望/实际。

## 6 回归命令

```powershell
# 全部 TB（自动发现）
pwsh scripts/sim/run_tb.ps1

# 单个 TB
pwsh scripts/sim/run_tb.ps1 -Tb tb_alu
pwsh scripts/sim/run_tb.ps1 -Tb tb_core_single
pwsh scripts/sim/run_tb.ps1 -Tb tb_core_pipe

# ISS（若 T-04 已落地）
uv run pytest tools/iss/tests
```

- 结果汇总在 `sim/logs/sim_summary.log`；任一 FAIL，`run_tb.ps1` 非零退出。
- 波形在 `sim/waves/<TB>.wdb`；报告截图从 `Simulation: Run and View Selected Test` 获取。

## 7 通过标准与证据

| 层级 | 通过标准 | 证据 |
| --- | --- | --- |
| 模块 | 每个 TB PASS；关键边界值覆盖 | `sim/logs/<TB>_xsim.log` |
| 核心 | 48 条指令 PASS；复位/停机/非法 PASS；C 程序输出一致 | `tb_core_*` 日志、ISS 轨迹 |
| 程序 | 3 个 C 程序在 ISS/RTL/板上输出一致 | `expected_uart.txt`、串口日志 |
| 流水线 | 同左 + 冒险用例 PASS，无功能回归 | `tb_core_pipe` 日志 |
| 板级 | 比特流生成；WNS ≥ 0；DRC 0 error；串口/LED 演示成功 | timing/DRC/资源报告、视频 |

## 8 报告素材

- 每个模块/核心的 TB 波形（关键信号：PC、instr、rs1/rs2、alu_y、mem_addr、wb_data、halt）。
- 指令覆盖矩阵截图/表格；`sim_summary.log`。
- C 程序串口输出截图；上板照片/视频（从拨码上电开始）。
- 综合/实现资源与 timing 报告；Yosys/netlistsvg 生成的模块图。
