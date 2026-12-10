# 03 微架构规格

本文件定义单周期核心与五级流水线核心的模块划分、接口、控制信号和冒险规则。两种实现共享 ALU、寄存器堆、译码器、立即数生成、访存和存储器；板级顶层通过 `localparam USE_PIPELINE` 选择核心，避免维护两套板级代码。

## 1 总体结构

```
top (板级)
├── clk_wiz_0        100 MHz -> 50 MHz
├── reset_sync       BTNC -> 同步复位
├── rv32_core_single 或 rv32_core_pipe  （USE_PIPELINE 选择）
│   ├── program_rom  IMEM 8 KB（生成）
│   ├── program_ram  DMEM 8 KB（生成）
│   └── rv32_bus     DMEM/MMIO 地址译码
├── uart_tx          115200 8N1，TX A18
└── led_reg          16 位 LED
```

- 单周期：一条指令一个周期完成取指→写回；IMEM/DMEM 异步读、DMEM 同步写。
- 五级：IF/ID/EX/MEM/WB；EX/MEM、MEM/WB 转发；load-use 停顿 1 拍；分支/JAL/JALR 在 EX 冲刷。
- 两种核心的对外接口相同，`top` 只换核心实例；TB 可直接例化核心，绕过 `clk_wiz`。

## 2 模块清单与接口

| 文件 | 模块 | 主要端口 | 职责 |
| --- | --- | --- | --- |
| `top.v` | `top` | `clk, rst, uart_rxd, uart_txd, led[15:0]`；参数 `BYPASS_CLK`（0=clk_wiz，1=仿真直通） | 板级顶层：时钟/复位/核心/外设 |
| `rv32_core_single.v` | `rv32_core_single` | `clk, rst, imem_addr, imem_rdata, dmem_addr, dmem_wdata, dmem_we, dmem_byte_en, dmem_re, dmem_rdata, halt, exit_code` | 单周期 CPU |
| `rv32_core_pipe.v` | `rv32_core_pipe` | 同上 | 五级流水线 CPU |
| `rv32_alu.v` | `rv32_alu` | `a, b, alu_op -> y, zero` | 32 位算术/逻辑/比较/移位 |
| `rv32_regfile.v` | `rv32_regfile` | `clk, we, rs1, rs2, rd, wdata -> rdata1, rdata2` | 32×32 寄存器堆，x0 恒 0 |
| `rv32_decoder.v` | `rv32_decoder` | `instr -> ctrl, imm_type, rs1, rs2, rd, opcode/funct` | 译码与控制信号 |
| `rv32_imm_gen.v` | `rv32_imm_gen` | `instr, imm_type -> imm` | I/S/B/U/J 立即数 |
| `rv32_branch.v` | `rv32_branch` | `rs1, rs2, br_op -> taken` | 分支比较 |
| `rv32_lsu.v` | `rv32_lsu` | `addr, wdata, size, we -> addr_aligned, wdata_ext, byte_en` | 访存对齐/字节使能/符号扩展 |
| `rv32_bus.v` | `rv32_bus` | `addr, wdata, we, byte_en[3:0], re -> rdata, mmio_hit, uart_we, led_we, halt_we` | DMEM/MMIO 译码；DMEM 基址减法与字地址切片 |
| `rv32_hazard.v` | `rv32_hazard` | pipeline regs -> stall, flush | load-use 停顿、分支/停机冲刷 |
| `rv32_forward.v` | `rv32_forward` | EX/MEM、MEM/WB、ID/EX -> fwd_sel | 转发选择 |
| `program_rom.v` | `program_rom` | `addr[10:0]（字地址） -> dout[31:0]` | 生成：IMEM 初始化 |
| `program_ram.v` | `program_ram` | `clk, we[3:0], addr[10:0]（字地址）, wdata -> rdata` | 生成：DMEM 初始化/读写；按字节使能写 |
| `uart_tx.v` | `uart_tx` | `clk, rst, data, start -> ready, txd` | 115200 8N1 发送 |
| `led_reg.v` | `led_reg` | `clk, rst, we, wdata -> led` | 16 位 LED 寄存器 |
| `reset_sync.v` | `reset_sync` | `clk, arst -> srst` | 2FF 复位同步 |

> 所有 RTL 平铺在 `src/rtl` 顶层；文件名=模块名；生成文件 `program_rom.v`/`program_ram.v` 也在此目录。
>
> **地址单位**：核心/bus 用 32 位**字节地址**；`program_rom.addr = imem_addr[12:2]`，`program_ram.addr = (dmem_addr - 0x0001_0000)[12:2]`。8 KB = 2048 字，故字地址 11 位；不要把字节地址直接接 `addr[10:0]`。

## 3 单周期核心

### 3.1 数据通路

```
pc -> imem_addr -> program_rom -> instr
instr -> decoder/imm_gen -> rs1/rs2/rd/imm/ctrl
regfile[rs1], regfile[rs2] -> ALU(a=rs1 或 pc, b=rs2 或 imm)
ALU -> dmem_addr / branch target
dmem_rdata 或 ALU 或 pc+4 -> wb_data -> regfile[rd]
pc + 4 或 branch/jump target -> pc_next
```

- 取指与访存都用异步读存储器；DMEM 写在上沿完成。
- SB/SH 通过 `byte_en[3:0]` 写字节/半字，SW 为 `4'b1111`；DMEM 按字节使能写，不整字覆盖。
- 分支/JAL/JALR 在组合逻辑中算出 `pc_next`，下一上沿更新 PC。
- `EBREAK/ECALL/HALT` 置 `halt`，PC 冻结，LED 显示退出码（编码见 04 §5）。

### 3.2 控制信号

| 信号 | 含义 |
| --- | --- |
| `reg_write` | 写 rd |
| `mem_read` / `mem_write` | 读/写数据存储器或 MMIO |
| `alu_src_a` | 0=rs1，1=pc（AUIPC） |
| `alu_src_b` | 0=rs2，1=imm |
| `alu_op[3:0]` | ADD/SUB/AND/OR/XOR/SLT/SLTU/SLL/SRL/SRA/... |
| `wb_sel[1:0]` | 0=ALU，1=MEM，2=PC+4 |
| `branch_op[2:0]` | BEQ/BNE/BLT/BGE/BLTU/BGEU |
| `jump` / `jalr` | JAL/JALR |
| `mem_size[1:0]` / `mem_unsigned` | LB/LH/LW/LBU/LHU、SB/SH/SW |
| `halt` | ECALL/EBREAK/非法指令/HALT MMIO |

非法指令：decoder 输出 `illegal`，核心进入停机并置 `CODE_ILLEGAL`（见 04 §5）。

## 4 五级流水线核心

### 4.1 流水级

| 级 | 主要工作 | 级寄存器 |
| --- | --- | --- |
| IF | PC、IMEM 异步读、PC+4 | IF/ID：instr、pc、pc+4 |
| ID | 译码、读寄存器、立即数、控制信号 | ID/EX：ctrl、rs1/rs2 值、rd、imm、pc |
| EX | ALU、分支/JAL/JALR 解析、转发 | EX/MEM：alu_y、rs2 值、rd、ctrl、pc+4 |
| MEM | DMEM/MMIO 读写 | MEM/WB：mem_rdata、alu_y、rd、ctrl |
| WB | 写寄存器堆 | — |

### 4.2 转发与冒险

- **转发**：EX 的 rs1/rs2 可来自 EX/MEM（优先）或 MEM/WB；store data 也走同一转发。
- **load-use**：`ID/EX.mem_read && (ID/EX.rd == IF/ID.rs1 || == IF/ID.rs2)` → 停顿 1 拍：PC 和 IF/ID 保持，ID/EX 插入 bubble。
- **控制冒险**：分支/JAL/JALR 在 EX 解析；taken 时冲刷 IF/ID、ID/EX，PC 写目标。预测“不跳”。
- **JALR**：目标 `(rs1 + imm) & ~1`；`rd = pc+4`。
- **x0**：rd=x0 不写；转发不把 x0 当源（读恒 0）。
- **停机**：EBREAK/ECALL/HALT 在 EX 或 MEM 检测；冻结 PC、冲刷后续、置 `halt`；LED 写退出码。

### 4.3 时序假设

- 所有寄存器 posedge `cpu_clk`；同步高有效复位。
- IMEM/DMEM 异步读：地址在当拍有效，数据同拍返回；DMEM 写在上沿。
- 单周期关键路径 = IMEM 读 + 译码 + 寄存器读 + ALU + DMEM 读 + WB mux；50 MHz 不收敛时降 25 MHz 或改流水线。
- 流水线每级组合路径明显短于单周期；目标 50 MHz。

## 5 存储器与总线

- `program_rom`：2048×32，异步读；`initial` 由生成文件写入程序镜像。
- `program_ram`：2048×32，异步读、同步写；`we[3:0]` 为字节使能；`initial` 写入 `.rodata/.data`，其余为 0。
- `rv32_bus`：地址译码：
  - DMEM 命中 → `(addr - 0x0001_0000)[12:2]` 读写 `program_ram`，转发 `byte_en`；
  - `0xFFFF_0000/4/8/C` → UART/LED/HALT（整字写）；
  - 其他 → `bus_error`，核心停机。
- MMIO 读组合返回；写在上沿生效；UART `ready` 由 `uart_tx` 提供。
- 取指只走 `program_rom`；数据访问不得进入 IMEM 区域（未映射 → 停机）。

## 6 时钟与复位

- 板载 100 MHz（W5）→ `clk_wiz_0` 输出 50 MHz `cpu_clk`；`locked` 参与复位。
- 仿真旁路：`top #(.BYPASS_CLK(1))` 直接用 TB 的 `clk`（50 MHz），跳过 `clk_wiz`；综合默认 `BYPASS_CLK=0`，仍用 IP。
- `rst`（BTNC，U18，按下为高）→ 2FF 同步 → 同步高有效复位；所有时序逻辑用 `cpu_clk`。
- 复位释放后 PC=0；UART 空闲；LED=0；寄存器不保证清零。
- UART RX（若实现）是异步输入，先 2FF 同步再采样；TX 与 CPU 同域。

## 7 设计不变量

1. `x0 == 0`，写 x0 无效。
2. PC 低两位恒 0；所有指令 32 位；无延迟槽。
3. 单周期每拍最多一条指令；流水线最多 5 条在飞。
4. 不实现陷阱/CSR/中断；`FENCE` NOP；`ECALL/EBREAK` 停机。
5. 数据访问自然对齐；非对齐/未映射 → 停机报错。
6. 停机是终态：PC 冻结，不再发起新访存。
7. core 内不用厂商原语；存储器用 `reg` 数组推断；板级可用 `clk_wiz` IP。
8. 单周期与流水线共享模块接口；`top` 只切换核心实例，不改外设/存储映射。

## 8 单周期与流水线的复用/差异

| 项 | 单周期 | 五级流水线 |
| --- | --- | --- |
| 复用 | ALU、regfile、decoder、imm_gen、branch、lsu、bus、memories | 同左 |
| 新增 | — | IF/ID、ID/EX、EX/MEM、MEM/WB、hazard、forward |
| 控制 | 单组组合控制 | 控制信号随流水级寄存器传递 |
| 分支 | 当拍算出 pc_next | EX 解析 + 冲刷 |
| 目标 | M2 保底、G1 | M4 加分、G2 |
| 顶层 | `USE_PIPELINE=0` | `USE_PIPELINE=1` |
