# 参考资料

本地 `REFs/` 不纳入版本控制（约 26.6 MB，含 RISC-V 官方 ISA 手册中英文版）。远程协作者可用下面的在线链接；本机保留 `REFs/isa-master/isa-master/` 作为离线副本。

## RISC-V ISA

| 资料 | 链接/位置 |
| --- | --- |
| RISC-V 非特权指令集（卷一，英文 ratified） | <https://github.com/riscv/riscv-isa-manual/releases> |
| RISC-V 特权指令集（卷二，英文） | 同上 |
| 中文正式版（RISC-V 工委会） | <https://gitee.com/riscv-ei/riscv-isa-manual> |
| RV32I 章节（Chapter 2） | 本地 `REFs/.../The RISC-V Instruction Set Manual Volume I/` |
| M 扩展（Chapter 13） | 同上 |
| 完整 opcode map（Chapter 34） | 同上 |
| RISC-V Profiles（RVI20U32 等） | 本地 `REFs/.../RISC-V Profiles/RISC-V-profiles.pdf` |
| RISC-V 术语中英文对照 | 本地 `REFs/.../RISC-V术语库/` |
| psABI（ABI/调用约定/伪指令） | <https://github.com/riscv-non-isa/riscv-elf-psabi-doc> |

## Basys 3 / Vivado

| 资料 | 链接 |
| --- | --- |
| Basys 3 Master XDC（官方引脚） | <https://github.com/Digilent/digilent-xdc/blob/master/Basys-3-Master.xdc> |
| Basys 3 参考手册 | <https://digilent.com/reference/programmable-logic/basys-3/reference-manual> |
| Vivado 2025.2 文档 | <https://docs.amd.com/> |
| UG901 综合 / UG904 实现 / UG906 时序 | <https://docs.amd.com/> |
| XPM 宏（UG974） | <https://docs.amd.com/> |

## 工具链

| 资料 | 说明 |
| --- | --- |
| WSL Debian `riscv64-unknown-elf-gcc` | 本机 14.2.0；`-march=rv32im -mabi=ilp32`；`objcopy/objdump/readelf` |
| GNU Binutils `objcopy -O verilog` | ELF → 地址化 Verilog 镜像，用于生成 `program_rom.v`/`program_ram.v` |
| RISC-V GCC 选项 | `-mcmodel=medlow`、`-msmall-data-limit=0`、`-mno-relax`、`-nostdlib`、`-ffreestanding` |
| Python/uv | ISS、ELF 解析、测试脚本 |

## 本项目文档

- `RESTRICTION/02-isa.md`：ISA 子集、编码、GCC flags、REFs 页码
- `RESTRICTION/04-board-and-memory.md`：引脚/存储映射
- `docs/vivado-template.md`：Vivado 非工程模式模板说明
- `LabReport/resource/实验报告要求.md`：课程交付要求

> 本仓库不复制官方手册正文；引用时以官方版本为准。中文版个别翻译有误（如 `m-st-ext` 的 “Division Operations”），规范语义以英文版为准。
