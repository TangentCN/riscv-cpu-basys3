## 变更摘要

<!-- 一句话说明改了什么、为什么。 -->

## 关联任务

<!-- 例如 T-06；没有任务就写“无”。 -->

## 影响范围

- [ ] ISA/指令语义（`RESTRICTION/02-isa.md`）
- [ ] 微架构/接口（`RESTRICTION/03-microarchitecture.md`）
- [ ] 板级/存储映射/外设（`RESTRICTION/04-board-and-memory.md`）
- [ ] 验证/TB（`RESTRICTION/05-verification.md`）
- [ ] 工具链/程序镜像（`tools/`、`programs/`）
- [ ] 仅文档/仓库配置

## 验证

```text
# 贴命令与结果，例如：
pwsh scripts/sim/run_tb.ps1 -Tb tb_core_single
# TEST_RESULT: PASS tb_core_single
```

- [ ] 受影响 TB 全部 PASS；`sim_summary.log` 无 FAIL
- [ ] 涉及 RTL 时 `build.ps1` 成功；timing/资源在预算内
- [ ] 生成/更新了必要的 `expected_uart.txt`/镜像
- [ ] 未提交 `build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/`、密钥/大文件

## 检查清单

- [ ] 符合对应 FR/NFR 与 02/03/04 规格；接口变更已记录
- [ ] 无 X/latch/组合环/未映射地址/非对齐漏洞；x0/PC 对齐正确
- [ ] 命名/注释/文件位置符合 `08-engineering-rules.md`
- [ ] 没有修改模板脚本（只改 `config.tcl`/`ip_defs.tcl`）
- [ ] `PROJECT.md`/`RESTRICTION` 相关文档已同步

## 备注

<!-- 风险、未决问题、需要 reviewer 重点看的地方。 -->
