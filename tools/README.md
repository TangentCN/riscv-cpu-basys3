# tools —— 工具链与验证辅助

本目录放“让 GCC 程序变成 FPGA 能加载的镜像”以及独立验证所需的脚本。**当前只有约定，具体实现从 T-03/T-04 开始。**

## 计划结构

```
tools/
├── program_build/
│   ├── build_program.ps1     Windows 入口：调 WSL GCC，生成镜像
│   ├── build_program.sh      WSL 内实际构建脚本
│   ├── elf2mem.py            ELF/objcopy 输出 → IMEM/DMEM 字数组
│   ├── templates/
│   │   ├── program_rom.v.tpl
│   │   └── program_ram.v.tpl
│   └── README.md
└── iss/
    ├── rv32iss.py            RV32IM 解释器（MMIO/UART/LED/HALT）
    ├── tests/                pytest：指令语义、程序轨迹
    └── README.md
```

共享运行时/链接脚本建议放 `programs/common/`：

```
programs/common/
├── crt0.S        _start：sp/gp、清零 bss、call main、写 LED、停机
├── link.ld       IMEM 0x00000000 / DMEM 0x00010000
└── runtime.c     uart_putc/puts/puthex、memcpy/memset、退出
```

## 构建流程（目标）

1. `build_program.ps1 -Program hello`：
   - 把项目路径转成 WSL 路径（`wslpath`）；
   - 调 `build_program.sh`，用 `riscv64-unknown-elf-gcc` 编译 `programs/hello/main.c` + `programs/common/*`；
   - `objcopy -O verilog` 输出地址化镜像；
   - `elf2mem.py` 按 IMEM/DMEM 地址拆分，生成 `src/rtl/program_rom.v`、`src/rtl/program_ram.v`；
   - 生成 `programs/hello/expected_uart.txt`（由 ISS 或程序自检输出）。
2. `pwsh scripts/build/build.ps1` 综合时自动读取生成的 `.v`（在 `src/rtl` 顶层，`V_FILES` 会扫到）。
3. `pwsh scripts/sim/run_tb.ps1 -Tb tb_core_single` 用同一镜像仿真。

## 约定

- GCC：`riscv64-unknown-elf-gcc 14.2.0`，`-march=rv32im -mabi=ilp32`；flags 见 `RESTRICTION/02-isa.md`。
- WSL 调用：`wsl.exe -d Debian -e bash -lc '...'`；路径含空格加引号；`$env:WSL_UTF8='1'`。
- 生成文件纳入版本控制：`src/rtl/program_rom.v`、`program_ram.v`、`programs/*/expected_uart.txt`。
- 中间产物不提交：`*.elf`、`*.o`、`*.map`、`programs/**/build/`。
- 不依赖 Windows 原生 RISC-V GCC；不要写死绝对路径，用脚本推出项目根。

## 验收

- `hello` 能编译/链接；`objdump` 中无 CSR/压缩指令/64 位辅助调用。
- `program_rom.v`/`program_ram.v` 被 `config.tcl` 的 `V_FILES` 扫到，综合能读到。
- ISS 与 RTL 用同一镜像，UART 输出/最终寄存器/关键内存一致。
