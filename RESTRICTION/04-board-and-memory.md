# 04 板级、外设与存储映射

目标板：Digilent Basys 3，器件 `xc7a35tcpg236-1`，板载 100 MHz 时钟、16 位 LED、4 位按键、USB-UART（FT2232HQ 通道 B）。本项目只用 **时钟、BTNC 复位、16 位 LED、UART TX**；UART RX 可选。

## 1 顶层端口

| 端口 | 方向 | 位宽 | 说明 |
| --- | --- | --- | --- |
| `clk` | in | 1 | 板载 100 MHz |
| `rst` | in | 1 | BTNC，按下为高，高有效 |
| `uart_txd` | out | 1 | FPGA → PC，接 A18 |
| `uart_rxd` | in | 1 | PC → FPGA，接 B18（可选；不用时接 1） |
| `led` | out | 16 | 16 位 LED |

## 2 引脚约束（`src/constraints/top.xdc`）

| 信号 | 引脚 | IOSTANDARD | 说明 |
| --- | --- | --- | --- |
| `clk` | W5 | LVCMOS33 | 100 MHz；`create_clock -period 10.000` |
| `rst` | U18 | LVCMOS33 | BTNC，按下为高 |
| `uart_txd` | A18 | LVCMOS33 | FPGA 发送 → FT2232HQ |
| `uart_rxd` | B18 | LVCMOS33 | FPGA 接收；加 `PULLTYPE PULLUP`，`set_false_path` |
| `led[0]` | U16 | LVCMOS33 | |
| `led[1]` | E19 | LVCMOS33 | |
| `led[2]` | U19 | LVCMOS33 | |
| `led[3]` | V19 | LVCMOS33 | |
| `led[4]` | W18 | LVCMOS33 | |
| `led[5]` | U15 | LVCMOS33 | |
| `led[6]` | U14 | LVCMOS33 | |
| `led[7]` | V14 | LVCMOS33 | |
| `led[8]` | V13 | LVCMOS33 | |
| `led[9]` | V3 | LVCMOS33 | |
| `led[10]` | W3 | LVCMOS33 | |
| `led[11]` | U3 | LVCMOS33 | |
| `led[12]` | P3 | LVCMOS33 | |
| `led[13]` | N3 | LVCMOS33 | |
| `led[14]` | P1 | LVCMOS33 | |
| `led[15]` | L1 | LVCMOS33 | |

> A18/B18 方向已按本机 `vga_display` 工程 XDC 核对：B18 = FPGA 接收，A18 = FPGA 发送。不要照抄网上把 UART 写成 D4/C4 的旧约束。

## 3 时钟与复位

- 输入 100 MHz；`clk_wiz_0` 配置：`PRIM_IN_FREQ=100.000`、`CLKOUT1_REQUESTED_OUT_FREQ=50.000`、`USE_LOCKED=true`、`USE_RESET=true`。
- `cpu_clk` = 50 MHz 目标（G1 可回退 25 MHz）；所有 CPU/外设时序逻辑用 `cpu_clk`。
- 仿真旁路：`top #(.BYPASS_CLK(1))` 用 TB 的 50 MHz `clk` 直通；综合默认 0，用 `clk_wiz`。
- 50 MHz 为目标；G1 单周期允许 25 MHz 保底（见 07）。25 MHz 时 `CLKOUT1_REQUESTED_OUT_FREQ=25.000`，UART 分频 217。
- `reset_sync`：`rst` 经 2FF 同步到 `cpu_clk`，与 `clk_wiz_0.locked` 一起形成同步复位；`locked=0` 时保持复位。
- 不在 RTL 里用计数器分频产生 `cpu_clk`；统一用 `clk_wiz`，避免门控时钟/时序约束问题。
- XDC 只约束输入 `clk` 的 100 MHz；`clk_wiz` 输出时钟约束由 IP 自带。

## 4 UART

| 项 | 值 |
| --- | --- |
| 格式 | 115200 baud，8N1，无流控 |
| 参考时钟 | 50 MHz `cpu_clk` |
| 分频 | `50_000_000 / 115200 ≈ 434`（实际 115207 baud，误差 0.006%） |
| TX | A18；空闲高；起始位低；LSB first |
| RX | B18 可选；2FF 同步后采样；未实现时接 1 |
| MMIO | `0xFFFF_0000` 写数据；`0xFFFF_0004` 读状态（bit0=ready） |
| 中断 | 无；软件轮询 ready |

- `uart_tx` 在 `start` 时锁存 `data`，发送 10 位（起始+8 数据+停止），完成后 `ready=1`。
- 软件写 `0xFFFF_0000` 前必须轮询 `0xFFFF_0004[0]`；运行时可封装 `uart_putc`。
- 仿真 TB 可把分频参数化（例如 4）以缩短时间；上板固定 434。
- 若单周期 G1 回退到 25 MHz，UART 分频改为 217（25e6/115200≈217）；上板前重新核对。

## 5 LED

- MMIO `0xFFFF_0008` 读写 16 位；复位 0。
- 编码规则（运行时统一实现）：`LED[0]=0` 表示停机，`LED[15:1]=code[14:0]`；运行中 `LED[0]=1`。
- 停机时 runtime 写 `{code[14:0], 1'b0}`；运行中可写心跳/中间结果。
- 固定 code（15 位；左移一位后写入 LED[15:1]）：

| Code | 值 | 含义 |
| --- | --- | --- |
| `CODE_OK` | `0x0000` | 正常结束 |
| `CODE_ILLEGAL` | `0x6D5A` | 非法指令 |
| `CODE_ALIGN` | `0x5ADD` | 非对齐访存 |
| `CODE_ADDR` | `0x5AD0` | 未映射地址 |
| user | `a7[14:0]` / HALT 写入值 `[14:0]` | 程序退出码/结果 |

- LED 是纯软件寄存器，硬件不做心跳/闪烁，避免与程序结果冲突。

## 6 存储映射

| 区域 | 地址 | 大小 | 访问 | 说明 |
| --- | --- | --- | --- | --- |
| IMEM | `0x0000_0000`–`0x0000_1FFF` | 8 KB（2048×32） | 取指只读 | 复位向量 0；`program_rom.v` |
| DMEM | `0x0001_0000`–`0x0001_1FFF` | 8 KB（2048×32） | 读写 | `.rodata/.data/.bss`、栈；`program_ram.v` |
| UART TX | `0xFFFF_0000` | 4 B | 写 | 低 8 位发送 |
| UART 状态 | `0xFFFF_0004` | 4 B | 读 | bit0=ready |
| LED | `0xFFFF_0008` | 4 B | 读写 | 低 16 位 |
| HALT | `0xFFFF_000C` | 4 B | 写 | 非零 → 停机，值为退出码 |
| 其他 | — | — | — | 停机报错 |

- 栈顶 `0x0001_2000`；`sp` 由此向下增长。
- `.text` 在 IMEM；`.rodata/.data/.bss` 在 DMEM；`.data/.rodata` 初值由 `program_ram.v` 初始化，`.bss` 为零。
- 取指不访问 DMEM/MMIO；数据访问不访问 IMEM；越界/未映射 → 停机。

## 7 上板验收步骤

1. `pwsh scripts/build/build.ps1` 生成 `build/bitstream/top.bit`；确认 timing WNS ≥ 0、DRC 0 error。
2. `pwsh scripts/build/build.ps1 -OnlyProgram` 选择 `.bit` 下载。
3. 串口助手：COM 口（FT2232HQ 通道 B）、115200 8N1、无流控。
4. 按 BTNC 复位；观察 LED[0] 运行/停机，LED[15:1] 退出码。
5. 运行 `hello`/`fib`/`sort` 程序，比对串口输出与 `programs/<name>/expected_uart.txt`。
6. 记录资源/时序报告、串口截图、上板照片/视频，供 T-12 报告使用。

## 8 常见问题

| 现象 | 排查 |
| --- | --- |
| 串口乱码 | 波特率/时钟是否 50 MHz；分频是否 434；TX 是否 A18；共地/USB 线 |
| 无输出 | `uart_txd` 约束是否 A18；程序是否写 UART MMIO；ready 轮询是否死循环 |
| LED 全灭 | 程序是否运行；复位是否释放；`LED` MMIO 地址是否正确 |
| 综合后找不到 `program_rom` | 生成文件是否在 `src/rtl` 顶层；`config.tcl` 的 `V_FILES` 是否扫到 |
| 时序不收敛 | 先看单周期关键路径；降 25 MHz 或切流水线；检查 `clk_wiz` 约束 |
