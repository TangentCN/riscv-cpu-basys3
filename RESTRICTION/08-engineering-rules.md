# 08 工程约束与编码规范

本文件是“怎么写”的硬规则；违反时 PR 不合并。项目差异只改 `scripts/config.tcl` 与 `scripts/ip_defs.tcl`，模板脚本本身视为不可改资产。

## 1 语言与文件

| 项 | 规则 |
| --- | --- |
| RTL | Verilog-2001（`.v`），可综合子集；不使用 SystemVerilog 语法 |
| TB | SystemVerilog（`.sv`）；可用 `always_ff`/`logic`/`task automatic` |
| 编码 | UTF-8；注释/文档中文；标识符英文 |
| 换行 | 仓库默认 LF；`.ps1/.bat/.cmd` CRLF（见 `.gitattributes`） |
| 目录 | RTL 平铺 `src/rtl` 顶层；TB 平铺 `src/testbench` 顶层；子目录不会被构建/仿真发现 |
| 文件 | 一文件一模块；文件名 = 模块名（生成文件 `program_rom.v`/`program_ram.v` 例外，模块名同文件名） |

## 2 命名

- 模块：`rv32_<功能>`（如 `rv32_alu`）；板级 `top`；TB `tb_<dut>`。
- 信号：`snake_case`；低有效用 `_n` 后缀（本项目统一高有效复位，尽量不用 `_n`）。
- 参数/常量：`UPPER_CASE`；`localparam` 用于状态/宽度。
- 时钟/复位：`clk`、`rst`；流水线级寄存器用 `if_id_*`、`id_ex_*` 等前缀。
- 不用无意义缩写（`a`、`b`、`tmp1` 只允许在极短局部表达式；寄存器/端口必须有语义名）。

## 3 时序与复位

- 单时钟域 `cpu_clk`（50 MHz 目标；G1 单周期回退 25 MHz 时同步改 `clk_wiz` 与 UART 分频）；所有时序逻辑 `always @(posedge clk)`。
- 同步、高有效复位；复位分支写在 `always` 最前。
- 不在 RTL 里用 `#delay`、门控时钟、组合逻辑产生时钟；时钟用 `clk_wiz`。
- 组合逻辑用 `always @*` + 完整赋值，或 `assign`；禁止推断 latch。
- 寄存器堆/存储器：异步读、同步写；不要在同一 `always` 里混用阻塞/非阻塞。
- 跨时钟域只允许 UART RX（若实现）：2FF 同步 + 单 bit；其他一律同域。

## 4 RTL 规则

- core 内禁止 Xilinx 原语（`BUFG`、`RAMB36`、`DSP48` 等）；存储器用 `reg` 数组推断，时钟用 IP。
- 所有输出有默认值；`case` 必须有 `default`；状态机用 `localparam` 编码。
- 不对 `x0` 写入；不对未映射地址读写；非对齐访问必须停机报错。
- 除法/取余按 RISC-V 语义处理除零/溢出（见 `02-isa.md`）。
- 模块头注释写：功能、端口、时序（几拍）、复位值、不变量。
- 不使用 `initial` 于普通逻辑（生成存储器初始化文件除外）；FPGA 上电状态不依赖 `initial`。

## 5 测试平台规则

- 一文件一 TB；文件名 = 模块名；`src/testbench` 顶层；新增 TB 不需要改 config。
- 必须打印 `TEST_RESULT: PASS <name>` 或 `TEST_RESULT: FAIL <name> (...)`；缺失即 FAIL。
- 必须 `$finish` 或有看门狗；长仿真在 TB 内参数化，不要改 RTL 默认值。
- 每个 TB 有超时；失败打印首个不匹配的期望/实际/时间。
- UART/长程序 TB 用短分频或直接监测 MMIO；上板参数固定。
- 不使用 `$random` 作为唯一验证；随机测试必须配参考模型/自检。

## 6 配置与脚本

- `scripts/config.tcl`：`TOP`、`PART`、`TB_TOP`、`TB_FILE`、`SIM_MAX_RUN_TIME` 等项目差异只在这里改。
- `scripts/ip_defs.tcl`：`clk_wiz_0` 等 IP 定义只在这里改。
- 不改 `scripts/build/*.tcl`、`scripts/sim/*.tcl`、`select_tb.ps1`、`pack_report.ps1` 等模板脚本；确需改动时，在 PR 中说明原因并同步 `docs/vivado-template.md`。
- 新增 RTL 文件名不需要登记；新增 TB 不需要登记（除非命名不符合约定，用 `TB_EXCLUDE`/`TB_NAME_OVERRIDES`）。
- 生成文件 `program_rom.v`/`program_ram.v` 由 `tools/program_build` 产出，纳入版本控制；换程序后重新生成并提交。

## 7 工具链

- WSL：`wsl.exe -d Debian -e bash -lc '...'`；路径用 `wslpath` 转换；含空格路径必须加引号；脚本设 `$env:WSL_UTF8='1'`。
- GCC：`riscv64-unknown-elf-gcc 14.2.0`；`-march=rv32im -mabi=ilp32`；freestanding flags 见 `02-isa.md`。
- 不提交 `*.elf`、`*.o`、`*.map`、`*.bin`、中间 hex；提交 `src/rtl/program_rom.v`/`program_ram.v` 和 `programs/*/expected_uart.txt`。
- 不在 Windows 原生环境假设有 RISC-V GCC；统一走 WSL。

## 8 Git 与协作

- `main` 只接受 PR（约定；建议开启分支保护）：不直接 push；feature 分支 + PR；至少 1 人 review；squash merge。
- 分支：`feat/T-xx-描述`、`fix/T-xx-描述`、`docs/描述`、`test/描述`。
- 提交：`<type>(<scope>): <中文摘要>`；type `feat/fix/docs/test/build/chore`；正文引用 `T-xx`；一次提交一件事。
- 禁止提交：`build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/`、`.env`、token、私钥、波形/比特流大文件。
- 共享比特流/大文件走 GitHub Releases，不入库。
- 详细流程见 `CONTRIBUTING.md`。

## 9 评审清单（PR 用）

- [ ] 符合对应 `FR/NFR` 与 `02/03/04` 规格；接口变更已记录。
- [ ] 新增/修改功能有 TB；`TEST_RESULT` PASS；`sim_summary.log` 无 FAIL。
- [ ] 无 X/latch/组合环；无未映射地址/非对齐漏洞；x0/PC 对齐正确。
- [ ] `build.ps1` 可复现；timing/资源在预算内（涉及 RTL 时）。
- [ ] 注释/命名/文件位置符合本文件；中文提交信息；无产物入库。
- [ ] `PROJECT.md`/`RESTRICTION` 相关文档已同步。

## 10 禁止事项

- 用“先跑通再说”绕过 `TEST_RESULT`/超时/失败退出。
- 在 RTL 里写 `#delay`、`initial` 初始化普通寄存器、或用 GUI 工程绕过脚本。
- 把 `src/rtl` 拆成子目录（构建/仿真/打包不会发现；图脚本却会看到，造成假象）。
- 直接改模板脚本适配单个模块；项目差异只进 `config.tcl`/`ip_defs.tcl`。
- 提交 `REFs/`、`EXAMPLE/`、`build/`、`sim/`、`REPORT/` 或任何密钥。
