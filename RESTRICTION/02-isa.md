# 02 ISA 规格：RV32IM 子集

本 CPU 实现 **RV32I 基础整数指令集 v2.1 + M 扩展 v2.0**，不实现 Zicsr、A、C、F、D、V。`FENCE` 作为 NOP；`ECALL`/`EBREAK` 作为停机/退出约定；不实现特权模式、陷阱和 CSR。该组合足以运行 GCC `-march=rv32im -mabi=ilp32` 生成的 freestanding C 程序。

## 1 合规声明

| 项 | 决定 |
| --- | --- |
| XLEN | 32 |
| 基础 ISA | RV32I v2.1：40 条唯一指令（含 FENCE/ECALL/EBREAK） |
| 扩展 | M v2.0：MUL/MULH/MULHSU/MULHU/DIV/DIVU/REM/REMU |
| 未实现 | Zicsr、Zifencei、A、C、F、D、V、Zicntr、Zihpm、特权模式 |
| 内存 | 小端；指令/数据分开（Harvard）；仅支持自然对齐访问 |
| 指令长度 | 固定 32 位；无压缩指令；PC 低两位恒 0 |
| 异常 | 不实现陷阱；非法指令/未映射地址/非对齐访问 → 停机报错 |
| Profile | 不声明完整 RVI20U32 合规（不要求 FENCE.TSO 等） |

## 2 寄存器模型

| 寄存器 | ABI 名 | 用途 | 复位值 |
| --- | --- | --- | --- |
| x0 | zero | 恒 0，写入忽略 | 0 |
| x1 | ra | 返回地址 | 未定义 |
| x2 | sp | 栈指针 | 由 crt0 设为 `0x0001_2000` |
| x3 | gp | 全局指针 | 由 crt0 设为 `__global_pointer$` |
| x4 | tp | 线程指针 | 未使用 |
| x5–x7 | t0–t2 | 临时寄存器 | 未定义 |
| x8 | s0/fp | 保存寄存器/帧指针 | 未定义 |
| x9 | s1 | 保存寄存器 | 未定义 |
| x10–x17 | a0–a7 | 参数/返回值；a7 兼作退出码 | 未定义 |
| x18–x27 | s2–s11 | 保存寄存器 | 未定义 |
| x28–x31 | t3–t6 | 临时寄存器 | 未定义 |
| pc | — | 程序计数器 | `0x0000_0000` |

- 所有寄存器 32 位；x0 硬连线 0，任何写 x0 的指令不改变状态。
- 复位后寄存器值不保证为 0；软件（crt0）不得依赖未初始化寄存器。

## 3 指令格式

32 位指令，字段位置固定：

| 格式 | 31:25 | 24:20 | 19:15 | 14:12 | 11:7 | 6:0 |
| --- | --- | --- | --- | --- | --- | --- |
| R | funct7 | rs2 | rs1 | funct3 | rd | opcode |
| I | imm[11:0] | | rs1 | funct3 | rd | opcode |
| S | imm[11:5] | rs2 | rs1 | funct3 | imm[4:0] | opcode |
| B | imm[12\|10:5] | rs2 | rs1 | funct3 | imm[4:1\|11] | opcode |
| U | imm[31:12] | | | | rd | opcode |
| J | imm[20\|10:1\|11\|19:12] | | | | rd | opcode |

立即数拼接：

- I：`imm = {{20{inst[31]}}, inst[31:20]}`
- S：`imm = {{20{inst[31]}}, inst[31:25], inst[11:7]}`
- B：`imm = {{19{inst[31]}}, inst[31], inst[7], inst[30:25], inst[11:8], 1'b0}`
- U：`imm = {inst[31:12], 12'b0}`
- J：`imm = {{11{inst[31]}}, inst[31], inst[19:12], inst[20], inst[30:21], 1'b0}`

## 4 指令表

### 4.1 RV32I（40 条）

| 指令 | 类型 | opcode | funct3 | funct7/imm | 语义 |
| --- | --- | --- | --- | --- | --- |
| LUI rd, imm | U | 0110111 | — | imm[31:12] | `rd = imm << 12` |
| AUIPC rd, imm | U | 0010111 | — | imm[31:12] | `rd = pc + (imm << 12)` |
| JAL rd, off | J | 1101111 | — | J-imm | `rd = pc+4; pc += off` |
| JALR rd, rs1, off | I | 1100111 | 000 | I-imm | `rd = pc+4; pc = (rs1+off)&~1` |
| BEQ rs1, rs2, off | B | 1100011 | 000 | B-imm | `if rs1==rs2: pc += off` |
| BNE rs1, rs2, off | B | 1100011 | 001 | B-imm | `if rs1!=rs2: pc += off` |
| BLT rs1, rs2, off | B | 1100011 | 100 | B-imm | `if $signed(rs1)<$signed(rs2): pc += off` |
| BGE rs1, rs2, off | B | 1100011 | 101 | B-imm | `if $signed(rs1)>=$signed(rs2): pc += off` |
| BLTU rs1, rs2, off | B | 1100011 | 110 | B-imm | `if rs1<rs2 (unsigned): pc += off` |
| BGEU rs1, rs2, off | B | 1100011 | 111 | B-imm | `if rs1>=rs2 (unsigned): pc += off` |
| LB rd, off(rs1) | I | 0000011 | 000 | I-imm | `rd = sext(mem8[rs1+off])` |
| LH rd, off(rs1) | I | 0000011 | 001 | I-imm | `rd = sext(mem16[rs1+off])` |
| LW rd, off(rs1) | I | 0000011 | 010 | I-imm | `rd = mem32[rs1+off]` |
| LBU rd, off(rs1) | I | 0000011 | 100 | I-imm | `rd = zext(mem8[rs1+off])` |
| LHU rd, off(rs1) | I | 0000011 | 101 | I-imm | `rd = zext(mem16[rs1+off])` |
| SB rs2, off(rs1) | S | 0100011 | 000 | S-imm | `mem8[rs1+off] = rs2[7:0]` |
| SH rs2, off(rs1) | S | 0100011 | 001 | S-imm | `mem16[rs1+off] = rs2[15:0]` |
| SW rs2, off(rs1) | S | 0100011 | 010 | S-imm | `mem32[rs1+off] = rs2` |
| ADDI rd, rs1, imm | I | 0010011 | 000 | I-imm | `rd = rs1 + imm` |
| SLTI rd, rs1, imm | I | 0010011 | 010 | I-imm | `rd = ($signed(rs1) < $signed(imm))` |
| SLTIU rd, rs1, imm | I | 0010011 | 011 | I-imm | `rd = (rs1 < unsigned(imm))` |
| XORI rd, rs1, imm | I | 0010011 | 100 | I-imm | `rd = rs1 ^ imm` |
| ORI rd, rs1, imm | I | 0010011 | 110 | I-imm | `rd = rs1 \| imm` |
| ANDI rd, rs1, imm | I | 0010011 | 111 | I-imm | `rd = rs1 & imm` |
| SLLI rd, rs1, shamt | I | 0010011 | 001 | imm[11:5]=0000000 | `rd = rs1 << shamt[4:0]` |
| SRLI rd, rs1, shamt | I | 0010011 | 101 | imm[11:5]=0000000 | `rd = rs1 >> shamt[4:0]` |
| SRAI rd, rs1, shamt | I | 0010011 | 101 | imm[11:5]=0100000 | `rd = $signed(rs1) >>> shamt[4:0]` |
| ADD rd, rs1, rs2 | R | 0110011 | 000 | 0000000 | `rd = rs1 + rs2` |
| SUB rd, rs1, rs2 | R | 0110011 | 000 | 0100000 | `rd = rs1 - rs2` |
| SLL rd, rs1, rs2 | R | 0110011 | 001 | 0000000 | `rd = rs1 << rs2[4:0]` |
| SLT rd, rs1, rs2 | R | 0110011 | 010 | 0000000 | `rd = ($signed(rs1) < $signed(rs2))` |
| SLTU rd, rs1, rs2 | R | 0110011 | 011 | 0000000 | `rd = (rs1 < rs2)` |
| XOR rd, rs1, rs2 | R | 0110011 | 100 | 0000000 | `rd = rs1 ^ rs2` |
| SRL rd, rs1, rs2 | R | 0110011 | 101 | 0000000 | `rd = rs1 >> rs2[4:0]` |
| SRA rd, rs1, rs2 | R | 0110011 | 101 | 0100000 | `rd = $signed(rs1) >>> rs2[4:0]` |
| OR rd, rs1, rs2 | R | 0110011 | 110 | 0000000 | `rd = rs1 \| rs2` |
| AND rd, rs1, rs2 | R | 0110011 | 111 | 0000000 | `rd = rs1 & rs2` |
| FENCE | I | 0001111 | 000 | fm/pred/succ | NOP（单核、无缓存） |
| ECALL | I | 1110011 | 000 | imm=0 | 停机；a7 为退出码 |
| EBREAK | I | 1110011 | 000 | imm=1 | 停机；a7 为退出码 |

### 4.2 M 扩展（8 条，opcode 0110011，funct7=0000001）

| 指令 | funct3 | 语义 |
| --- | --- | --- |
| MUL rd, rs1, rs2 | 000 | `rd = (rs1 * rs2)[31:0]` |
| MULH rd, rs1, rs2 | 001 | `rd = (signed(rs1) * signed(rs2))[63:32]` |
| MULHSU rd, rs1, rs2 | 010 | `rd = (signed(rs1) * unsigned(rs2))[63:32]` |
| MULHU rd, rs1, rs2 | 011 | `rd = (unsigned(rs1) * unsigned(rs2))[63:32]` |
| DIV rd, rs1, rs2 | 100 | 有符号除；除零=−1；溢出=`rs1` |
| DIVU rd, rs1, rs2 | 101 | 无符号除；除零=`0xFFFF_FFFF` |
| REM rd, rs1, rs2 | 110 | 有符号余；除零=`rs1`；溢出=0 |
| REMU rd, rs1, rs2 | 111 | 无符号余；除零=`rs1` |

## 5 GCC 会用到的伪指令

GCC/汇编器在 `-march=rv32im` 下可能生成下列伪指令；CPU 只需实现其展开后的真实指令。

| 伪指令 | 展开 |
| --- | --- |
| `nop` | `addi x0, x0, 0` |
| `li rd, imm` | `lui` + `addi`（或单条 `addi`） |
| `la rd, sym` | `auipc` + `addi`（`-mno-relax` 下） |
| `mv rd, rs` | `addi rd, rs, 0` |
| `not rd, rs` | `xori rd, rs, -1` |
| `neg rd, rs` | `sub rd, x0, rs` |
| `seqz/snez/sltz/sgtz` | `sltiu/sltu/slt/slt` + x0 |
| `beqz/bnez` | `beq/bne rs, x0, off` |
| `blez/bgez/bltz/bgtz` | `blez = bge x0,rs`；`bgez = bge rs,x0`；`bltz = blt rs,x0`；`bgtz = blt x0,rs` |
| `j off` | `jal x0, off` |
| `jr rs` | `jalr x0, rs, 0` |
| `ret` | `jalr x0, x1, 0` |
| `call off` | `auipc x1, hi; jalr x1, lo(x1)` |
| `tail off` | `auipc x6, hi; jalr x0, lo(x6)` |

`CSRR/CSRW` 等 CSR 伪指令**不支持**；出现即非法指令停机。

## 6 内存模型与地址映射

- 小端；按字节寻址；取指只访问 IMEM，数据访问只访问 DMEM/MMIO。
- 自然对齐：`LH/LHU/SH` 地址 2 字节对齐，`LW/SW` 4 字节对齐；非对齐访问 → 停机报错。
- 取指地址 4 字节对齐；PC 低两位恒 0。

| 区域 | 地址范围 | 大小 | 访问 | 说明 |
| --- | --- | --- | --- | --- |
| IMEM | `0x0000_0000`–`0x0000_1FFF` | 8 KB / 2048 字 | 取指只读 | 复位向量/程序镜像 |
| DMEM | `0x0001_0000`–`0x0001_1FFF` | 8 KB / 2048 字 | 读写 | `.rodata/.data/.bss`、栈 |
| UART TX | `0xFFFF_0000` | 4 B | 写 | 写低 8 位发送 |
| UART 状态 | `0xFFFF_0004` | 4 B | 读 | bit0=1 可发送 |
| LED | `0xFFFF_0008` | 4 B | 读写 | 低 16 位 |
| HALT | `0xFFFF_000C` | 4 B | 写 | 写非零进入停机，值为退出码 |
| 未映射 | 其他 | — | — | 停机报错 |

- 栈顶：`0x0001_2000`（DMEM 末尾）；栈向下增长。
- `gp`：链接脚本定义 `__global_pointer$`，crt0 写入 x3。
- `.text` 放 IMEM；`.rodata/.srodata/.data/.sdata/.bss/.sbss` 放 DMEM；`.data/.rodata` 初值由 `program_ram.v` 初始化，`.bss` 为零。

## 7 停机与错误语义

| 情况 | 行为 |
| --- | --- |
| `EBREAK`/`ECALL` | 停机；`a7[14:0]` 作为退出码；LED=`{code[14:0],1'b0}`；UART 输出 `DONE <code>`（若可用） |
| 写 HALT 非零 | 停机；写入值 `[14:0]` 作为退出码；LED 同上 |
| 非法指令 | 停机；LED 显示 `CODE_ILLEGAL`（见 04 §5）；UART 输出 `ERR ILLEGAL <pc>`（若可用） |
| 非对齐 load/store | 停机；LED 显示 `CODE_ALIGN`（见 04 §5）；UART 输出 `ERR ALIGN <pc>` |
| 未映射地址 | 停机；LED 显示 `CODE_ADDR`（见 04 §5）；UART 输出 `ERR ADDR <pc>` |
| 复位 | PC=0，LED=0，UART 空闲；寄存器不保证清零 |

> LED 编码由 `04-board-and-memory.md` §5 统一定义：`LED[0]=0` 表示停机，`LED[15:1]=code[14:0]`；所有错误码/退出码都是 15 位，左移一位写入。

## 8 GCC 编译与 ABI 约定

推荐命令（WSL Debian）：

```bash
riscv64-unknown-elf-gcc \
  -march=rv32im -mabi=ilp32 -mcmodel=medlow -msmall-data-limit=0 -mno-relax \
  -ffreestanding -fno-builtin -fno-pic -fno-pie -nostdlib -nostartfiles \
  -ffunction-sections -fdata-sections -O2 \
  -Wl,--gc-sections -Wl,--build-id=none -Wl,-T,link.ld -Wl,-Map,program.map \
  -o program.elf crt0.S main.c runtime.c
```

- 栈 16 字节对齐；`sp` 初始 `0x0001_2000`；`gp` 指向 `__global_pointer$`。
- 只使用 32 位 `int/long`（ilp32）；避免 `long long`/64 位除法，否则可能引入 libgcc 辅助函数。
- `memcpy/memset` 由 runtime 提供；`printf/malloc` 不提供。
- 输出 `program.elf` 后，用 `objcopy -O verilog`（或等价脚本）拆成 IMEM/DMEM 镜像，再生成 `src/rtl/program_rom.v`/`program_ram.v`。

## 9 参考章节（REFs）

| 主题 | 英文卷一 | 中文卷一 | 源文件 |
| --- | --- | --- | --- |
| RV32I 总章/寄存器 | Chapter 2, p40 | 第 2 章, p23 | `rv32.adoc` |
| 格式 R/I/S/U、B/J | 2.2–2.3, p42–43 | 2.2–2.3, p25–26 | `rv32.adoc` |
| 整数计算 | 2.4, p44 | 2.4, p27 | `rv32.adoc` |
| 控制转移 | 2.5, p47 | 2.5, p30 | `rv32.adoc` |
| 加载/存储 | 2.6, p50 | 2.6, p33 | `rv32.adoc` |
| FENCE | 2.7, p52 | 2.7, p35 | `rv32.adoc` |
| ECALL/EBREAK | 2.8, p53 | 2.8, p36 | `rv32.adoc` |
| M 扩展 | Chapter 13, p84 | 第 13 章, p57 | `m-st-ext.adoc` |
| 完整 opcode map | Chapter 34, p572 | 第 34 章, p432 | `rv-32-64g.adoc` |
| RVI20U32 Profile | Chapter 4.1, p11 | — | `RISC-V-profiles.pdf` |
| 特权/ECALL 语义 | Volume II 3.3.1, p56 | 卷二 3.3, p47 | `machine.adoc` |

> 本 CPU 不实现特权卷二定义的陷阱机制；ECALL/EBREAK 只作为本项目的停机约定，不声明特权合规。
