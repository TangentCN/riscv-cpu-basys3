# programs —— 测试与演示程序

本目录放 GCC 编译的 freestanding C 程序和汇编测试。**当前只有约定，具体程序从 T-03/T-08 开始。**

## 目录约定

```
programs/
├── common/
│   ├── crt0.S        启动：sp/gp、清零 bss、call main、写 LED、停机
│   ├── link.ld       IMEM 0x00000000 / DMEM 0x00010000
│   └── runtime.c     uart_putc/puts/puthex、memcpy/memset、退出
├── hello/
│   ├── main.c
│   └── expected_uart.txt
├── fib/
│   ├── main.c
│   └── expected_uart.txt
├── sort/
│   ├── main.c
│   └── expected_uart.txt
└── string/            可选
    ├── main.c
    └── expected_uart.txt
```

- 每个程序目录只放应用代码 + 期望输出；共享运行时放 `programs/common/`。
- `expected_uart.txt` 是板上 UART 的**逐字节期望**（含换行），由 ISS 生成或人工确认后固化。
- 不在程序目录放 `.elf/.o/.map/.bin`；中间产物进 `programs/<name>/build/`（已被 `.gitignore` 忽略）。

## 构建（目标命令）

```powershell
pwsh tools/program_build/build_program.ps1 -Program hello
pwsh tools/program_build/build_program.ps1 -Program fib
pwsh tools/program_build/build_program.ps1 -Program sort
```

生成：

- `src/rtl/program_rom.v`：IMEM 初始化（`.text`）；
- `src/rtl/program_ram.v`：DMEM 初始化（`.rodata/.data；.bss` 为零）；
- `programs/<name>/expected_uart.txt`：期望输出。

> 一次只能固化一个程序；换程序后重新生成 `program_rom.v`/`program_ram.v` 并重新综合。

## C 程序约束

- 只使用 32 位 `int/long`；避免 `long long`/64 位除法（可能引入 libgcc 辅助函数）。
- 不使用 `printf/malloc`；用 `uart_puts`/`uart_puthex`/`uart_putdec`。
- 栈顶 `0x0001_2000`；程序/数据必须落在 IMEM/DMEM 各 8 KB 内。
- 对齐访问；不要故意触发非对齐/越界（这些是错误路径测试，不是普通程序）。
- 程序结束用 `return 0`（crt0 写 LED 并停机）；不要死循环。

## 验收

- GCC 编译/链接通过；`objdump` 检查无 CSR/压缩/未实现指令。
- ISS 与 RTL 仿真的 UART 输出、最终寄存器、关键内存一致。
- 板上串口输出与 `expected_uart.txt` 逐字节一致；LED 显示退出码。
