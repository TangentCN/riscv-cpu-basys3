# 07 两周路线图

基线：2026-12-10（周四）起两周，至 2026-12-24。若实际课程 DDL 不同，按比例平移日期，但门禁顺序不变。目标不是“把所有功能做完”，而是**先保证单周期 + GCC C + UART/LED 可交付，再用门禁决定是否投入流水线**。

## 1 日历与里程碑

| 日期（2026） | 里程碑 | 主要交付 | 负责人 |
| --- | --- | --- | --- |
| 12-10 | M0 规格/仓库 | `RESTRICTION/`、`PROJECT.md`、公开 GitHub 仓库上线 | 双方 |
| 12-11～12-12 | M1 工具链闭环 | WSL GCC hello、crt0/link.ld/runtime、ELF→镜像、ISS 骨架 | B |
| 12-13～12-14 | M2 单周期 RV32I | ALU/regfile/decoder/imm/branch/lsu + TB、单周期数据通路、UART/LED MMIO | A/B |
| 12-15～12-16 | M3 RV32IM + C | GCC C（hello/fib/sort）、ISS 对比、单周期上板；G1 通过后 tag `v0.1` | A/B |
| 12-17 | **G1 门禁** | 单周期 + GCC C + UART/LED 板上通过？ | 双方 |
| 12-18～12-20 | M4 五级流水线 | 流水线级寄存器、转发、load-use、分支冲刷 + 冒险 TB | A |
| 12-21～12-22 | M5 流水线上板 | 50 MHz 时序收敛、上板回归；tag `v0.2` | A/B |
| 12-23 | M6 报告/交付 | 图、波形、报告、演示视频、`REPORT/` 打包 | B |
| 12-24 | 最终验收 | 全量回归、提交；tag `v1.0` | 双方 |

> 12-10 的 M0 就是本仓库的规格/仓库交付；RTL 从 12-11 开始。

## 2 门禁

### G1（12-17）：单周期保底门禁

必须同时满足：

1. 单周期核心 48 条指令定向 TB 全 PASS；
2. 至少 1 个 GCC C 程序（hello）在 RTL 仿真和板上 UART 输出正确（G1 只卡 hello；FR-02 最终要求 3 个程序都在板上输出正确）；
3. LED 运行/停机状态可观察；
4. `build.ps1` 生成 `.bit`；50 MHz 目标（单周期允许 25 MHz 保底并记录）；资源在预算内；
5. `sim_summary.log` 无 FAIL。

**未通过**：取消五级流水线，12-18～12-22 转为单周期稳定、更多 C 程序、UART RX/调试增强、报告；流水线只作为报告中的设计分析。不得为了流水线牺牲单周期交付。

### G2（12-22）：流水线门禁

必须同时满足：

1. 流水线 48 条指令 + RAW/load-use/分支/JALR/x0/停机用例全 PASS；
2. 至少 hello/fib 两个 C 程序输出与单周期/ISS 一致；
3. 流水线 `.bit` 在 50 MHz 下时序收敛、上板可运行；
4. 无单周期功能回归。

**未通过**：提交单周期 `v0.1`；报告中说明流水线完成度、失败现象与原因。若已接近完成，可保留 12-22 半天做最后修复，但不得影响 12-23 报告。

## 3 两人分工

| 角色 | 主要任务 | 说明 |
| --- | --- | --- |
| A：core RTL | T-05、T-06、T-10、T-11 | ALU/regfile/decoder/数据通路/流水线/冒险 |
| B：平台/验证 | T-03、T-04、T-07、T-08、T-09、T-12 | GCC/crt0/镜像、ISS、UART/LED/MMIO、C 程序、上板、报告 |
| 共同 | T-01、T-02、T-13 | 规格、仓库、集成、最终验收 |

- 每天结束同步一次：今天完成了什么、明天卡在哪、是否需要对方接口变更。
- 接口变更必须在当天 PR/Issue 里写明，不能“口头改完就算”。
- B 的 T-03/T-07 是 A 的 T-06 前置；A 先按 `03` 的接口写核心，B 按同一接口实现总线/外设，减少等待。

## 4 风险与回退

| 风险 | 触发信号 | 回退 |
| --- | --- | --- |
| GCC freestanding 启动/链接复杂 | hello 链接失败、`_start` 不执行 | 先跑汇编 hello；用 `objdump` 检查 `_start`/`sp`/`gp`；必要时把 runtime 缩到最小 |
| WSL 路径/换行/引号 | 构建脚本找不到文件/CRLF 报错 | 统一 `wsl.exe -d Debian -e bash -lc` + `wslpath`；路径加引号；`WSL_UTF8=1`；`.gitattributes` 固定 LF |
| 程序镜像进不了综合 | 综合找不到 `program_rom`/`program_ram` | 生成 `.v` 初始化模块（本计划采用）；确认在 `src/rtl` 顶层、`V_FILES` 扫到；不要用 `$readmemh` 相对路径 |
| 单周期 50 MHz 不收敛 | WNS < 0 | 先降 25 MHz 保 G1；或把 IMEM/DMEM 改同步读并调整周期；流水线后再冲 50 MHz |
| 8 KB LUTRAM 资源/布线压力 | utilization 超预算/布线拥塞 | 降到 4 KB 或换 BRAM（同步读，改取指时序）；先保功能 |
| UART 乱码/无输出 | 串口收到乱码/空 | 检查 50 MHz、分频 434、A18、8N1、共地；用 TB 先验位宽 |
| TB 漏跑/误判 | `sim_summary.log` 缺 TB/无标记 | 一文件一 TB、文件名=模块名、`TEST_RESULT`+`$finish`；新增后跑一次全量 |
| 两周范围过大 | G1 前单周期未跑通 | 严格执行 G1 回退；砍流水线、UART RX、额外程序；保报告与交付 |
| GitHub 大文件/密钥 | push 慢/仓库大 | `git status --ignored`、`git count-objects`；`build/sim/REFs/EXAMPLE/REPORT` 不入库 |
| 报告/视频时间不足 | 12-23 仍在修 RTL | 开发时同步存波形/截图/资源报告；报告模板提前搭好 |

## 5 交付节奏

- `v0.1-single-cycle`：G1 通过后打 tag；这是保底提交版本。
- `v0.2-pipeline`：G2 通过后打 tag；若 G2 未通过，不创建该 tag。
- `v1.0-submission`：最终交付包完成后打 tag。
- 每个 tag 对应 `PROJECT.md` 的状态/提交历史更新；交付包按课程要求命名 `荣誉课作业N_学号_姓名`。

## 6 每周检查清单

**第 1 周结束（12-17）**

- [ ] `RESTRICTION` 文档与代码一致；接口已冻结。
- [ ] WSL GCC 能编译 hello；`program_rom/ram.v` 生成并被综合。
- [ ] 单周期 48 条指令 TB PASS；`sim_summary.log` 无 FAIL。
- [ ] 板上 hello 串口输出正确；LED 状态可读。
- [ ] `build.ps1` 成功；timing/资源报告归档。
- [ ] G1 结论写入 `PROJECT.md`。

**第 2 周结束（12-24）**

- [ ] 流水线（若继续）全量回归无 FAIL；G2 结论记录。
- [ ] 3 个 C 程序在板上输出均与期望一致；至少 1 个做完整视频演示。
- [ ] 报告/图/视频/交付包完成；`REPORT/` 不提交。
- [ ] `PROJECT.md` 状态、提交历史、下一步更新。
- [ ] 最终 tag `v1.0-submission`；交付包上传 elearning。
