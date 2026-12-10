# Vivado 非工程模式项目模板

> 本文件是模板原始 README（原根目录 `README.md`），保留全部工具链细节；项目主页见根目录 [README.md](../README.md)。文中路径描述以项目根为基准。

用 VS Code 任务驱动 Vivado Tcl 脚本的 Verilog / SystemVerilog 模板。日常开发不使用
Vivado GUI 工程（`.xpr`）：综合、布局、布线、比特流和仿真全部由 `scripts/` 下的脚本在
`vivado -mode batch` 中执行。只有交付打包时会从 `src/` 现造一份 GUI 工程放进 `REPORT/`。

- **人**：先看「快速开始」和「VS Code 任务」。
- **agent**：先看「目录职责」「配置」「约定与不变量」；项目差异只改配置，不改脚本。

## 快速开始

1. **复制模板**（两种方式任选）：
   - 新项目独立历史：复制目录时排除 `.git`，然后 `git init -b main`；
   - 保留模板历史：连同 `.git` 一起复制，然后 `git checkout -b <项目名>`。
   - `EXAMPLE/`、`build/`、`sim/` 产物都在 `.gitignore` 中；文件复制会带上它们，
     `git clone` / `git archive` 不会。
2. 修改 `scripts/config.tcl` 顶部的 `TOP`、`PART`、`TB_TOP`、`TB_FILE`。
3. 写入真实的 `src/rtl`、`src/testbench`、`src/constraints`。
   **模板自带的 `top.v` 和 `tb_top.sv` 只有注释、没有 `module`**，首次构建/仿真会报
   module not found，这是空模板的预期状态。
4. 运行 `Build: Build to Bitstream` 或 `pwsh scripts/build/build.ps1`。
5. 运行 `Simulation: Run Tests` 或 `pwsh scripts/sim/run_tb.ps1`。

## 目录职责

```
PROJECT/
├── .vscode/
│   └── tasks.json                  VS Code 任务定义
├── scripts/                        模板级脚本（换项目可整体复用）
│   ├── config.tcl                  唯一项目配置入口
│   ├── ip_defs.tcl                 长期 IP 定义（由 config.tcl source）
│   ├── STARTOVER.ps1               清理菜单（Build / Simulation / Report / All）
│   ├── lib/
│   │   └── terminal_menu.ps1       终端单选菜单（TB 选择 / 比特流选择共用）
│   ├── build/
│   │   ├── build.ps1               构建编排：ip → synth → place → route → bitstream；烧录选择菜单
│   │   ├── synth.tcl               综合
│   │   ├── place.tcl               布局
│   │   ├── route.tcl               布线
│   │   ├── bitstream.tcl           比特流
│   │   ├── program.tcl             下载到器件
│   │   ├── ip.tcl                  IP 生成 / 更新 / 参数查询
│   │   ├── gen_ip.ps1              ip.tcl 的命令行包装
│   │   └── ip_wizard.ps1           IP 终端向导
│   ├── sim/
│   │   ├── sim.tcl                 多 TB 仿真运行器
│   │   ├── run_tb.ps1              运行全部或指定 TB
│   │   ├── select_tb.ps1           TB 选择菜单
│   │   └── open_wave.ps1           打开波形
│   ├── report/
│   │   ├── render_report.ps1       Markdown → HTML / PDF
│   │   ├── pack_report.ps1         交付打包
│   │   ├── make_gui_project.tcl    生成交付用 .xpr
│   │   ├── pandoc-*.lua            pandoc 过滤器
│   │   ├── report-fonts.tex        PDF 字体配置
│   │   ├── float-preamble.tex      PDF 前导文件
│   │   └── one-light.theme         PDF 代码高亮配色
│   └── diagrams/
│       ├── generate_svgs.ps1           报告插图（端口 / 综合 / 实现网表图）
│       ├── teros-module-diagram.cjs    端口图
│       └── netlistsvg-xilinx-skin.svg  Xilinx 单元符号
├── src/
│   ├── rtl/                        RTL（config.tcl 只扫顶层 .v / .sv）
│   ├── testbench/                  测试平台（只扫顶层，一文件一 TB）
│   ├── constraints/                引脚与时序约束（默认 top.xdc）
│   ├── blackbox/                   可选：手写黑盒 stub（只进 Yosys 图，不参与综合）
│   └── ip/                         IP：<实例名>/<实例名>.xci
├── build/                          构建产物（.gitignore 忽略）
│   ├── checkpoints/                synth / place / route 的 dcp
│   ├── reports/                    资源、时序、功耗、DRC 报告
│   ├── bitstream/                  .bit
│   ├── temp/                       中间产物与 Vivado/Yosys 运行时文件
│   └── logs/                       各阶段 log / journal
├── sim/                            仿真产物（忽略）
│   ├── logs/                       每 TB 的 xvlog/xvhdl/xelab/xsim 日志 + summary
│   ├── run/<TB>/                   每 TB 独立运行目录
│   ├── temp/                       log_wave 与波形入口的临时 tcl
│   └── waves/<TB>.wdb              每 TB 波形库（.wcfg 为手动保存的布局）
├── LabReport/
│   ├── *.md                        报告源（渲染任务发现顶层 .md）
│   ├── *.html / *.pdf              渲染产物（忽略）
│   └── resource/
│       ├── css/                    三个 HTML 主题
│       └── image/                  报告插图（忽略）
├── REPORT/                         交付打包产物（忽略）
├── EXAMPLE/                        参考示例（整个目录忽略）
│   ├── code/                       示例 RTL / TB / 约束
│   └── report/                     示例报告与素材
├── .gitignore
└── README.md
```

## 配置

### `scripts/config.tcl`

项目差异的唯一入口。至少改这四个：

| 变量 | 含义 | 默认值 |
| --- | --- | --- |
| `TOP` | 顶层**模块名** | `top_module` |
| `PART` | 器件型号 | `xc7a35tcpg236-1` |
| `TB_TOP` | 仿真顶层**模块名** | `tb_top_module` |
| `TB_FILE` | 测试平台**文件路径** | `$TESTBENCH_DIR/tb_top.sv` |

仿真相关的可选变量：

| 变量 | 含义 | 默认值 |
| --- | --- | --- |
| `TB_EXCLUDE` | 不参与仿真的辅助文件名根 | 空 |
| `TB_NAME_OVERRIDES` | 文件名根 → 实际模块名（dict） | 空 |
| `TB_RUN_LIST` | 默认运行的 TB；留空 = 自动发现全部 | 空 |
| `SIM_MAX_RUN_TIME` | 单个 TB 的硬仿真上限 | `1 ms` |
| `SIM_EXTRA_V_FILES` | 只参与仿真的额外 Verilog 文件（Tcl list） | 空 |

- **模块名 ≠ 文件名**：`TOP` / `TB_TOP` 是模块名，`TB_FILE` / `XDC_FILE` 是路径。
- 模板不预设构建变体。需要多套实现时复制项目；若坚持在同一项目里做，只能把
  `synth.tcl` 的 `-generic` 作为模板之外的例外修改。
- `Report: Package Submission` 会在建 GUI 工程前核对 `TOP` / `TB_TOP` 是否真的声明了同名
  `module`（Vivado 的 `set_property top` 写错名字不会报错）。

### IP 定义

`config.tcl` 里 `IP_DEFS` 默认为空，`IP_DEFS_FILE` 默认指向 `scripts/ip_defs.tcl`；
文件存在时会 `source` 它。每个条目是一个 dict：

```tcl
set IP_DEFS [list \
    [dict create name clk_wiz_0 recipe clk_wiz config [dict create \
        PRIM_IN_FREQ 50.000 CLKOUT1_REQUESTED_OUT_FREQ 100.000]] \
    [dict create name fifo_0 vlnv xilinx.com:ip:fifo_generator config [dict create \
        Input_Data_Width 32 Input_Depth 2048]] \
]
```

字段：`name`（RTL 里的例化名）、`recipe` 或 `vlnv`（二选一）、`config`（`CONFIG` 参数）。
`vlnv` 写三段时取 Vivado IP catalog 的最新版本，写四段则用指定版本。详见「IP 核」。

## VS Code 任务

| 任务 | 作用 |
| --- | --- |
| `Build: Build to Bitstream` | 有 IP 定义时先跑 ip，再 synth / place / route / bitstream；默认生成任务（`Ctrl+Shift+B`） |
| `Build: Program Device` | 从 `build/bitstream/` 选一个 `.bit` 下载（↑/↓ + Enter；先跑 `Build: Build to Bitstream`） |
| `IP: Generate` | 按 `ip_defs.tcl` 生成 / 更新 IP |
| `IP: Configure` | 终端向导：选 IP、看/改参数、生成并写入 `ip_defs.tcl` |
| `Simulation: Run Tests` | 自动发现并跑全部 TB；无头，汇总到 `sim/logs/sim_summary.log` |
| `Simulation: Run and View Selected Test` | 菜单选一个 TB，运行后自动打开波形；本次未产生新波形库则跳过 |
| `Simulation: View Selected Wave` | 菜单反复打开波形；看过的项按查看顺序下移淡化但仍可选，全部看过一轮后恢复；只有 Exit（或 Esc）退出 |
| `Report: Generate Diagrams` | 生成端口图、综合网表图和实现网表图 |
| `Report: Render Markdown` | 选主题，把 `LabReport/` 顶层 `.md` 渲染成 HTML / PDF |
| `Report: Package Submission` | 按交付格式组装到 `REPORT/` |
| `Clean: Start Over` | 菜单选 Build / Simulation / Report / All / Exit，列清单并要 Y 确认 |

`Program Device` 要求恰好一个硬件目标和一个 FPGA 器件。

### 命令行入口

| 命令 | 用途 |
| --- | --- |
| `pwsh scripts/build/build.ps1 [-OnlyProgram] [-BitFile <路径>] [-ListBitstreams]` | 构建 / 选择或指定比特流下载 / 只列出比特流 |
| `pwsh scripts/build/gen_ip.ps1 [选项]` | 生成、查询、保存 IP 定义 |
| `pwsh scripts/build/ip_wizard.ps1` | IP 交互向导 |
| `pwsh scripts/sim/run_tb.ps1 [-Tb <模块名>]` | 跑全部 TB 或指定 TB |
| `pwsh scripts/sim/select_tb.ps1 -Action Run\|RunAndView\|Open` | 只运行 / 运行并看波形 / 只看波形 |
| `pwsh scripts/report/render_report.ps1 [选项]` | 渲染 Markdown |
| `pwsh scripts/report/pack_report.ps1` | 打包交付 |
| `pwsh scripts/diagrams/generate_svgs.ps1` | 生成报告插图（端口 / 综合 / 实现网表图） |
| `pwsh scripts/STARTOVER.ps1` | 清理（仅交互菜单，不接受参数） |

## 构建

`scripts/build/build.ps1` 的顺序是 `ip → synth → place → route → bitstream`：

- `ip` 阶段由 `build.ps1` 检查 `ip_defs.tcl` 非注释行里的 `[dict create` 决定；用其他写法
  定义 IP 不会触发该阶段（`.xci` 仍会被综合/仿真读取）。
- `synth.tcl` 先 `set_part`，再 `read_ip` / `synth_ip`，最后 `synth_design`。
- `place.tcl` / `route.tcl` / `bitstream.tcl` 都会检查上一步的 dcp，不能跳步。
- 产物：`build/checkpoints/*.dcp`、`build/reports/*.rpt`、`build/bitstream/<TOP>.bit`。
- 日志：`build/logs/{ip,synth,place,route,bitstream,program}.log` 与 `.jou`。
- 下载需要有且只有一个硬件目标和器件；`-OnlyProgram` 只跑 program 阶段。
- `-OnlyProgram` 不带 `-BitFile` 时列出 `build/bitstream/` 下的 `.bit` 供选择：
  ↑/↓ 移动、Enter 确认、Esc 取消；只有一个候选时直接使用；非交互环境回退为输入编号。
- `-BitFile` 可写绝对路径或相对项目根的路径，找不到时再按 `build/bitstream/` 解析。
  `-ListBitstreams` 只列出候选，不连接硬件。
- 选择菜单与 `select_tb.ps1` 共用 `scripts/lib/terminal_menu.ps1`，两处外观和行为一致。

## 仿真

`scripts/sim/sim.tcl` 自动发现并运行测试平台：

- `src/testbench/` 下每个 `.v/.sv` 是一个 TB，**文件名（去扩展名）= 模块名**；
  `TB_FILE` 文件例外，其模块名是 `TB_TOP`。
- 用 `TB_EXCLUDE` 排除辅助文件，`TB_NAME_OVERRIDES` 处理文件名与模块名不一致的情况，
  `TB_RUN_LIST` 指定默认运行集合。
- 每个 TB 必须打印 `TEST_RESULT: PASS <name>` 或 `TEST_RESULT: FAIL <name> (...)`；
  没有标记即判 FAIL。每个 TB 必须有 `$finish` 或看门狗。
- 每个 TB 有独立的 `sim/run/<TB>/`、`sim/logs/` 日志和 `sim/waves/<TB>.wdb`。
- `SIM_EXTRA_V_FILES` 里的文件只追加到 `xvlog` 的 Verilog 列表，不参与综合；
  用于历史阶段 DUT、行为级 IP 模型或测试专用辅助模块。
- RTL 直接例化 Xilinx 原语时，`sim.tcl` 会自动加入 `glbl.v`，并在 `xelab` 时链接
  `unisims_ver`，把 `glbl` 作为额外顶层。
- 缩短仿真请在 TB 里用参数覆盖，不要改 RTL 默认值。

**IP 的仿真源**：`sim.tcl` 建一个内存工程，用 `get_files -compile_order` 收集 IP 仿真源；
include 目录来自 `get_property IP_DIR`。Verilog / SystemVerilog 交给 `xvlog`；VHDL 行为模型
交给 `xvhdl`，只编 IP 的 `sim/` 包装体（没有 `sim/` 子目录时回退编译全部 VHDL），内部库由
Vivado 安装的预编译 IP 库（`xsim.ini`）提供。因此生成 IP 的 Vivado 版本应与仿真版本一致。
最后统一 `xelab`，额外链接 `xpm`。

## IP 核

IP 以 `.xci` 为源，放在 `src/ip/<实例名>/<实例名>.xci`。综合与仿真会自动读取 `src/ip`
下所有 `.xci`，不需要维护文件列表。

### 配置方式

**终端向导**（推荐）：

```powershell
pwsh scripts/build/ip_wizard.ps1
```

选 IP（配方或手动 VLNV）→ 起实例名 → 参数浏览器 → 确认生成并写入 `scripts/ip_defs.tcl`。
浏览器默认只列当前**适用**参数并编号；`a` 看全部、`e` 仅适用、`f` 过滤；输入编号或参数名
修改，`*` 标记已改，`q` / 回车结束。未启用参数在全部视图里标 `[off]`，可以设置但可能不生效。
适用状态基于当前配方/默认配置；切换顶层参数后，可先用 `a` 查看全部。参数全集取 `PARAM` 行
（Vivado 当前 IP 对象上的全部 `CONFIG.*`）；探针 XCI 的 `component_parameters` 只用于补充
`enabled` 状态。`a` 是真正的全部，接口/VIP 参数通常标 `[off]`。对应任务 `IP: Configure`。

**手工/脚本**：编辑 `scripts/ip_defs.tcl`，然后运行 `IP: Generate` 或：

```powershell
pwsh scripts/build/gen_ip.ps1
```

**临时生成**（不保存）：

```powershell
pwsh scripts/build/gen_ip.ps1 -Name fifo_0 -Recipe fifo -Config "Input_Data_Width 32 Input_Depth 2048"
pwsh scripts/build/gen_ip.ps1 -Name my_ip -Vlnv xilinx.com:ip:mult_gen:12.0 -Config "PortAWidth 16 PortBWidth 16"
```

加 `-Save` 会把定义合并写入 `scripts/ip_defs.tcl`；同名实例的旧参数保留，同名键被覆盖。
`-Config` 使用 IP 的 `CONFIG.*` 参数名，前缀可省略。查询：

```powershell
pwsh scripts/build/gen_ip.ps1 -List
pwsh scripts/build/gen_ip.ps1 -DumpParams -Recipe fifo
```

### 预置配方

| 配方 | VLNV | 默认参数 |
| --- | --- | --- |
| `clk_wiz` | `xilinx.com:ip:clk_wiz`（最新版） | `PRIM_IN_FREQ 100.000`、`CLKOUT1_REQUESTED_OUT_FREQ 100.000`、`USE_LOCKED true`、`USE_RESET true` |
| `fifo` | `xilinx.com:ip:fifo_generator` | Native、Common_Clock_Block_RAM、18 bit × 1024 |
| `bram` | `xilinx.com:ip:blk_mem_gen` | Single_Port_RAM、8 bit × 1024、WRITE_FIRST |
| `mult` | `xilinx.com:ip:mult_gen` | 8 × 8 无符号、LUT 实现 |
| `ila` | `xilinx.com:ip:ila` | 1 probe × 1 bit、深度 1024 |

配方只给最小参数集，其余用 IP 默认值；`config` 可覆盖任意参数。

### 行为与限制

- **幂等**：已存在的 `.xci` 会被 `read_ip` 打开，再 `set_property` + `generate_target all -force`。
  `-force` 保证 IP 配置或初始化文件内容变化时派生产物（BRAM 初值、约束等）真的刷新。
- **不自动删文件**：同一实例名换 IP 或换版本时，脚本报错并提示先手动删除
  `src/ip/<实例名>/`。
- **版本控制**：只有 `.xci` 进版本控制；`.v` / `.vh` / `.xdc` / `.veo` / `.dcp` / `doc/`
  等派生产物由 `.gitignore` 忽略，构建前会重新生成。
- **综合**：`synth.tcl` 先 `set_part` 再 `read_ip`；非工程模式不先设器件会导致 IP 器件
  不匹配。随后 `synth_ip` 做 OOC 综合，`synth_design` 链接 DCP。
- **仿真**：见上一节的 Verilog / VHDL 说明。
- **时钟约束**：IP 自带的 in-context 约束作用于 IP 实例；顶层输入时钟仍由
  `src/constraints/top.xdc` 约束，两者不重复。
- **交付**：`make_gui_project.tcl` 会把 `src/ip` 下的 `.xci` 一并加入 GUI 工程。

## 报告与交付

### 生成图

`Report: Generate Diagrams` 调用 `scripts/diagrams/generate_svgs.ps1`，生成报告插图：

- **端口图**：`src/rtl` 下每个 `.v/.sv` 一张，由 `teros-module-diagram.cjs` 生成；
- **综合网表图**：`TOP` 一张，Yosys 保留层次后交给 netlistsvg；
- **实现网表图**：从 `build/checkpoints/post_route.dcp` 导出布线后网表，顶层扁平一张，每个子模块内部各一张。

输出在 `LabReport/resource/image/`。实现网表图需要先跑过 route（读取
`build/checkpoints/post_route.dcp`）；不存在时只跳过这一组，不影响端口图与综合图。
图反映最近一次 route 的结果，改 RTL 后要重新构建再生成。
综合图会把 `src/ip/<实例名>/<实例名>_stub.v` 和 `src/blackbox/` 下的 `.v/.sv` 以 Yosys
黑盒读入；后者用于 XPM、厂商原语等手写 stub，随仓库跟踪（`src/ip` 的派生产物被忽略）。
与 `.xci` 同名的 stub 缺失时给出警告，RTL 与黑盒模块重名时在喂给 Yosys 前报错。
依赖 `yowasp-yosys`、`netlistsvg`、`node`。未收录的 Xilinx 单元类型会提示补
`scripts/diagrams/netlistsvg-xilinx-skin.svg`。

### Markdown → HTML / PDF

`Report: Render Markdown` 调用 `scripts/report/render_report.ps1`：

- 自动发现 `LabReport/` 顶层所有 `.md`（空文件跳过），输出同名 `.html` / `.pdf`。
- HTML 用 `pandoc --standalone --embed-resources`，CSS 和图片内嵌，公式用 MathML。
- PDF 用 `pandoc + xelatex + ctexart`（找不到 xelatex 时回退 lualatex），A4、2.5 cm 页边距、
  11 pt；默认带目录、不自动编号。
  字体由 `scripts/report/report-fonts.tex` 指定，代码高亮默认 `scripts/report/one-light.theme`。
- 图片默认缩放到文本宽度；Markdown 里写 `{width=70%}` 可覆盖。PDF 中带标题的图片固定为
  `[H]`（`pandoc-float-here.lua`）。
- SVG 先用 Edge 无头转 PDF，再交给 LaTeX；没有 Edge 时回退 `rsvg-convert` / Inkscape。
- 输出先写临时文件，成功后原子替换；`.render_*` 不会进交付。
- 图片请放本地：`--embed-resources` 会尝试下载远程图片。

| 参数 | 作用 |
| --- | --- |
| `-Markdown <文件>` | 只渲染一个；相对路径先按当前目录、再按 `LabReport` 解析 |
| `-Theme one-light\|one-dark\|github-light` | HTML 主题 |
| `-HighlightStyle <主题或 .theme 文件>` | PDF 代码高亮 |
| `-NoPdf` / `-NoHtml` | 只出 HTML / 只出 PDF |
| `-NoToc` / `-NumberSections` | 去掉目录 / 打开自动章节编号 |

三个 HTML 主题在 `LabReport/resource/css/`；主题同时决定 HTML 字体、代码高亮和代码块底色。
PDF 高亮由 `-HighlightStyle` 控制，不受 HTML 主题影响。

### 打包交付

`Report: Package Submission` 调用 `scripts/report/pack_report.ps1`，把项目组装到 `REPORT/`：

- `REPORT/<项目名>/<项目名>.xpr` 与 `.srcs/`：从 `src/` 现造的 GUI 工程，包含 RTL、TB、
  约束和 `src/ip` 下的 `.xci`；
- `REPORT/<项目名>/supporting-data/`：插图、仿真波形与日志、实现报告、比特流（有就拷）；
- `REPORT/*.pdf`：`LabReport/` 顶层的报告 PDF。

先 render 再打包。打包前会核对 `TOP` / `TB_TOP` 是否在源码中声明；缺少必要素材会给出警告。

> 每次打包会先清空 `REPORT/` 再重建，不询问；不要把需要保留的文件放在 `REPORT/`。

## 清理

`Clean: Start Over` 是一个交互菜单，没有 `-Group` 参数：

| 选项 | 清理内容 |
| --- | --- |
| `Build` | `build/`、`.Xil/`、项目根游离文件、`LabReport/resource/image/*.svg` 与 `*.jpg` |
| `Simulation` | `sim/`、`LabReport/resource/image/*.png` |
| `Report` | `REPORT/` 整棵 |
| `All` | 以上三组 |
| `Exit` | 不做任何修改 |

有可删项时，选组后会先列出完整清单并要求输入 Y；直接回车取消。没有可删项时直接报告
已干净并补骨架。删除前会校验所有路径都在项目内，删除后补齐目录骨架。

`LabReport/resource/image/` 被 `.gitignore` 忽略，按扩展名删除后不可恢复；需要保留的素材
请另行备份。清理不会触碰 `src/`、`scripts/`、`.vscode/`、`.gitignore`、`README.md`、
`LabReport/*.md`、`LabReport/resource/css/` 和 `EXAMPLE/`。

## 约定与不变量

- **单一配置来源**：`scripts/config.tcl` 负责 `TOP` / `PART` / `TB_*`；`scripts/ip_defs.tcl`
  负责 IP。其他脚本从这里读取，不重复硬编码项目名。
- **路径**：Tcl 脚本用 `[info script]`、PowerShell 脚本用 `$PSScriptRoot` 推出绝对路径；
  不要依赖调用时的当前目录。
- **源文件发现**：构建/仿真只扫描 `src/rtl`、`src/testbench` 顶层；子目录里的文件不会被
  `config.tcl` / `sim.tcl` / `select_tb.ps1` 发现。图生成脚本会递归扫描。
- **工作目录隔离**：Vivado 会在 `source` Tcl 之前把 `.Xil/`、`dfx_runtime.txt` 等写入当前
  目录。入口脚本先把工作目录固定到临时区：`build.ps1` / `gen_ip.ps1` / `ip_wizard.ps1` /
  `pack_report.ps1` / `generate_svgs.ps1` 用 `build/temp/`，`run_tb.ps1` 用 `sim/run/`。
  `config.tcl` 里的 `cd $BUILD_TEMP_DIR` 是手动运行时的第二道保险；`sim.tcl` 随后再
  `cd` 到 `sim/run/<TB>/`；Yosys 也从日志目录启动。
- **日志目录**：`vivado -log` / `-journal` 在 `source` 之前打开，目录必须先存在。入口脚本
  会创建 `build/logs/` 或 `sim/logs/`；手动跑 Tcl 时先建目录。
- **dcp 串联**：`place` / `route` / `bitstream` 依赖上一步的 dcp，不能跳步。
- **测试平台**：一文件一 TB、文件名=模块名、必须打印 `TEST_RESULT`、必须有 `$finish`。
- **编码**：源文件与文档统一 UTF-8；注释和文档用中文，Tcl 运行时输出用 ASCII，避免
  Windows 控制台代码页把中文打乱。
- **版本控制**：`build/`、`sim/` 产物、`REPORT/`、`LabReport` 渲染产物与图片、`EXAMPLE/`
  都被忽略；`src/ip` 只跟踪 `.xci`。
- **脚本是模板资产**：项目差异只进 `config.tcl` 与 `ip_defs.tcl`；不要在各脚本里写死
  模块名、TB 名或项目路径。

## 依赖

| 依赖 | 用途 |
| --- | --- |
| Vivado（`vivado` 在 PATH） | 构建、仿真（`xvlog` / `xvhdl` / `xelab` / `xsim`）、下载、GUI 工程与实现网表导出 |
| PowerShell 7（`pwsh`） | 所有 `.ps1` 入口 |
| pandoc | HTML / PDF 渲染 |
| TeX Live（xelatex 或 lualatex + ctex） | PDF 排版与中文字体；优先 xelatex |
| Microsoft Edge | SVG → PDF；找不到时回退 `rsvg-convert` / Inkscape |
| `yowasp-yosys` / `netlistsvg` / `node` | 图生成 |

模板在 Vivado 2025.2 + PowerShell 7 下验证；其他版本需自行确认 IP 与器件支持。

## 示例

`EXAMPLE/` 是纯参考，不接入构建、仿真或打包，整个目录被 `.gitignore` 忽略：

| 目录 | 内容 |
| --- | --- |
| `EXAMPLE/code/` | 示例 RTL、测试平台、Basys 3 引脚约束 |
| `EXAMPLE/report/` | 完整报告源、渲染产物与 `resource/` 素材，可对照报告写法 |

`EXAMPLE/code/` 的 XDC 与 RTL/TB 是独立参考，端口不一定对应；复制前先核对端口，不要把
示例 XDC 和示例 RTL 直接当作同一套设计综合。需要使用时，把文件复制到 `src/rtl`、
`src/testbench`、`src/constraints`，再改 `config.tcl`。
