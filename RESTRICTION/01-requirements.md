# 01 功能需求与验收指标

本文件把“最终能运行 GCC 编译的 C 程序”和“落在 Basys3 资源内”两条原始需求，展开成可验证的 FR/NFR。每条需求都必须能在仿真或板上复现；没有证据的需求视为未完成。

## 1 功能需求（FR）

### FR-01 RV32IM 指令执行

- 实现 RV32I 基础 40 条（含 FENCE、ECALL、EBREAK）+ M 扩展 8 条乘除指令。
- `FENCE` 视为 NOP；`ECALL`/`EBREAK` 作为停机/退出约定，不实现特权模式陷阱。
- 未实现指令（A/C/F/D、CSR、FENCE.I 等）必须**停机并报错**，不能静默执行或产生 X。
- `x0` 恒为 0；PC 低两位恒为 0；所有指令固定 32 位、无延迟槽。
- 验收：48 条指令逐条定向测试通过；`x0` 写入被忽略；非法指令进入停机状态。

### FR-02 运行 GCC 编译的 C 程序

- 使用 WSL Debian 的 `riscv64-unknown-elf-gcc 14.2.0`，`-march=rv32im -mabi=ilp32`。
- Freestanding 模式：`-nostdlib -nostartfiles -ffreestanding -fno-builtin`，自写 `crt0.S`、链接脚本、`memcpy/memset`、UART `putc/puts`。
- 至少 3 个 C 程序在 RTL 仿真和板上运行：
  1. `hello`：初始化 + 字符串输出；
  2. `fib`：循环/递归（递归需栈）+ 整数运算；
  3. `sort` 或 `string`：数组/指针/循环/比较，输出校验和或排序结果。
- 不要求 newlib、`printf`、`malloc`、文件系统、操作系统。
- 验收：GCC 编译/链接通过；ISS 与 RTL 仿真的 UART 输出、最终寄存器、关键内存逐项一致；板上 UART 输出与 `programs/<name>/expected_uart.txt` 逐字节一致。
- 分阶段：RTL 仿真 3 个程序全过；G1 板上 hello；最终交付前 3 个都上板。

### FR-03 UART 输出

- 115200 baud、8N1、无流控；FPGA 发送引脚 A18（`uart_txd`），接收 B18（`uart_rxd`）可选。
- MMIO：`0xFFFF_0000` 写发送字节；`0xFFFF_0004` 读状态（bit0=可发送）。
- 至少一个 C 程序通过 UART 输出可读文本；停机时输出 `DONE` 或错误信息。
- 验收：`tb_uart_tx` 位宽/波特率正确；板上串口助手收到与期望文件一致的内容。

### FR-04 LED 状态

- MMIO：`0xFFFF_0008` 读写 16 位 LED 寄存器；复位值 0。
- 软件约定：`LED[0]` 运行/停机，`LED[15:1]` 为退出码或程序结果；具体由运行时统一写入。
- 验收：`tb_mmio` 写入/读回正确；板上复位后 LED 全灭，运行/停机状态可区分。

### FR-05 复位、停机与退出

- 复位：BTNC（U18，按下为高）经同步后复位 CPU；复位向量 `0x0000_0000`；复位释放后从第一条指令开始。
- 停机：`EBREAK`/`ECALL` 或写 `0xFFFF_000C` 非零值进入停机；停机后 PC 不再前进，LED 显示退出码，UART 输出结束标记。
- 验收：`tb_core_*` 的复位/停机用例通过；板上按键复位可重复运行；停机后无继续写内存/UART。

### FR-06 单周期实现（M2 保底）

- 在一个时钟周期内完成取指、译码、读寄存器、执行、访存、写回（存储器为异步读）。
- 支持 FR-01～FR-05；目标 50 MHz；若单周期 50 MHz 不收敛，G1 允许 25 MHz 保底（记录在 `PROJECT.md`）；流水线最终必须 50 MHz；生成比特流并上板。
- 验收：单周期全量回归 PASS；`build.ps1` 生成 `.bit`；板上 3 个 C 程序均能正确输出，至少 1 个做完整视频演示。

### FR-07 五级流水线（M4，门禁 G1 后执行）

- IF/ID/EX/MEM/WB 五级；EX/MEM、MEM/WB 转发；load-use 停顿 1 拍；分支/JAL/JALR 在 EX 解决并冲刷。
- 支持与单周期相同的 ISA、C 程序、MMIO；不得引入功能回归。
- 验收：流水线全量回归 PASS；同一 C 程序输出与单周期/ISS 一致；冒险定向测试通过；50 MHz WNS ≥ 0。

### FR-08 验证与回归

- 每个模块/核心/顶层都有自检 TB；每个 TB 打印 `TEST_RESULT: PASS <name>` 或 `TEST_RESULT: FAIL <name> (...)`，并以 `$finish` 结束。
- 提供指令覆盖矩阵、C 程序期望输出、冒险/控制测试；`sim/logs/sim_summary.log` 汇总。
- Python ISS 可选但推荐：跑同一程序镜像，输出寄存器/内存/UART 轨迹供 TB 比对。
- 验收：`Simulation: Run Tests` 全部 PASS；覆盖矩阵无空缺；ISS 与 RTL 的关键结果一致。

## 2 非功能需求（NFR）

| ID | 需求 | 指标/验收 |
| --- | --- | --- |
| NFR-01 | Basys3 资源预算 | LUT ≤ 50%、FF ≤ 40%、BRAM ≤ 50%、DSP ≤ 50%（以 Vivado utilization 报告为准，LUT 含 LUTRAM） |
| NFR-02 | 时序 | 50 MHz 为目标；G1 单周期允许 25 MHz 保底（记录），G2/最终验收必须 50 MHz 下 WNS ≥ 0、TNS = 0、WHS ≥ 0；`All user specified timing constraints are met` |
| NFR-03 | 可综合性 | 无 latch、无组合环、RTL 中无 `#delay`；单时钟域；同步高有效复位；core 内不用厂商原语 |
| NFR-04 | 可验证性 | 每个 TB 自检、无 X、确定性、有超时；失败必须非零退出 |
| NFR-05 | 可维护性 | `src/rtl` 平铺、一文件一模块、命名规范、中文注释、模块头说明接口/时序 |
| NFR-06 | 编码与协作 | UTF-8；默认 LF；提交信息中文；只改 `config.tcl`/`ip_defs.tcl` 适配项目；产物不入库 |

## 3 验收矩阵

| 需求 | 验收方法 | 通过标准 | 证据 |
| --- | --- | --- | --- |
| FR-01 | 48 条指令定向 TB + 非法指令用例 | 全部 PASS；x0/PC 对齐/非法停机正确 | `sim/logs/*_xsim.log`、覆盖矩阵 |
| FR-02 | 3 个 C 程序：GCC 编译 → ISS → RTL 仿真 → 上板 | 输出/寄存器/内存一致；板上逐字节一致 | `programs/*/expected_uart.txt`、UART 日志 |
| FR-03 | `tb_uart_tx` + 板上串口 | 115200 8N1；位宽/停止位正确；文本可读 | 波形、串口截图/日志 |
| FR-04 | `tb_mmio` + 板上 LED | 写入/读回正确；复位 0；状态可区分 | 波形、上板照片/视频 |
| FR-05 | 复位/停机 TB + 板上按键 | 从 0 开始；停机后 PC 冻结；LED 退出码 | 波形、演示视频 |
| FR-06 | 单周期全量回归 + `build.ps1` | 全 PASS；`.bit` 生成；WNS ≥ 0 | `sim_summary.log`、timing/bitstream |
| FR-07 | 流水线全量回归 + 冒险 TB + 上板 | 无回归；输出一致；WNS ≥ 0 | 同上 |
| FR-08 | `Simulation: Run Tests` + ISS 测试 | 全 PASS；覆盖矩阵无空缺 | `sim_summary.log`、ISS 日志 |

## 4 明确的非目标

- 操作系统、Linux、MMU、用户态/特权态切换、中断/异常向量、CSR（Zicsr）。
- newlib/libc、`printf`、`malloc`、文件系统、动态链接。
- A/C/F/D/V 扩展、原子指令、压缩指令、浮点。
- 多核、缓存、乱序、分支预测、超标量。
- 开关/按键/数码管/VGA/音频等未选外设；UART 只做 TX（RX 可选）。
- 完整 RVI20U32 Profile 合规（不要求 FENCE.TSO、Zicntr 等）。
- 形式验证、覆盖率工具链、GitHub Actions 跑 Vivado。

## 5 交付物

| 交付物 | 位置 | 说明 |
| --- | --- | --- |
| 规格/任务/路线图 | `RESTRICTION/` | 本目录 |
| RTL | `src/rtl/` | 平铺；`top.v` 为板级顶层 |
| TB | `src/testbench/` | 一文件一 TB，文件名=模块名 |
| 约束 | `src/constraints/top.xdc` | Basys3 引脚/时钟 |
| 程序与工具 | `programs/`、`tools/` | C/汇编、crt0、链接脚本、镜像生成、ISS |
| 比特流 | `build/bitstream/<TOP>.bit` | 不提交，交付时打包 |
| 报告/视频/交付包 | `LabReport/`、`REPORT/` | 按课程要求；`REPORT/` 不提交 |

## 6 课程交付提醒

按 `LabReport/resource/实验报告要求.md`：报告需包含实验要求、实现思路、模块结构、核心代码、仿真结果、结果分析、心得；演示视频从开发板上电开始录制并配语音/字幕；交付包命名 `荣誉课作业N_学号_姓名`，格式 rar/zip/7z。最终学号/姓名在 T-12 提供。
