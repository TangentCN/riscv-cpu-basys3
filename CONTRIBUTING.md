# 远程协作流程

本仓库两人协作，公开仓库；`main` 采用 PR 流程（建议开启分支保护）。所有改动走 feature 分支 + PR；`main` 始终保持可构建/可仿真的状态（RTL 实现后）。

## 1 环境准备

| 依赖 | 版本/说明 |
| --- | --- |
| Vivado | 2025.2，`vivado` 在 PATH |
| PowerShell | 7.x（`pwsh`） |
| Git | 2.5x；Git Credential Manager 已配置 |
| WSL | Debian；`riscv64-unknown-elf-gcc 14.2.0`（`rv32im/ilp32`） |
| Python | 3.13 + `uv`（ISS/工具脚本） |
| 其他 | pandoc、xelatex、node（报告/图，按需） |

首次：

```powershell
git clone https://github.com/TangentCN/riscv-cpu-basys3.git
cd riscv-cpu-basys3
git config user.name  "<你的名字>"
git config user.email "<你的邮箱>"
# 工具链自检（RTL 实现后）
pwsh scripts/sim/run_tb.ps1
```

- WSL 调用统一用 `wsl.exe -d Debian -e bash -lc '...'`；路径含空格要加引号；脚本里设 `$env:WSL_UTF8='1'`。
- Windows 换行交给 `.gitattributes`，不要手动 `autocrlf` 改仓库文件。

## 2 分支模型

- `main`：不直接 push，只接受 PR（约定；建议开启分支保护）。
- `feat/T-xx-短描述`：新功能；`fix/T-xx-短描述`：修 bug；`docs/短描述`：文档；`test/短描述`：测试。
- 一个 PR 对应一个任务/一个相对独立的功能；不要把“重构 + 新功能 + 文档”混在一个 PR。
- 合并方式：squash merge；合并后删除分支。

## 3 日常流程

```powershell
git switch main
git pull --ff-only
git switch -c feat/T-06-single-cycle-core

# 开发 + 本地验证
pwsh scripts/sim/run_tb.ps1 -Tb tb_core_single
pwsh scripts/build/build.ps1        # 涉及 RTL 时

git add -A
git commit -m "feat(core): 实现单周期 RV32I 数据通路" -m "关联 T-06；tb_core_single PASS。"
git push -u origin feat/T-06-single-cycle-core
```

然后在 GitHub 开 PR，填模板，贴验证结果。

## 4 提交信息

格式：

```
<type>(<scope>): <中文摘要>

<正文：为什么改、改了什么、验证命令/结果>
关联：T-xx
```

- `type`：`feat` / `fix` / `docs` / `test` / `build` / `chore`。
- `scope`：`isa`、`alu`、`core`、`pipe`、`mem`、`uart`、`led`、`tool`、`docs`、`repo` 等。
- 一次提交只做一件事；不要提交生成产物/大文件。
- 提交信息中文；代码标识符英文。

## 5 PR 与评审

PR 必须包含：

1. 变更摘要与关联任务 `T-xx`；
2. 验证命令与结果（`run_tb.ps1`/`build.ps1`/ISS 输出）；
3. 影响范围（ISA/接口/存储映射/时序/资源）；
4. 检查清单（见 `.github/pull_request_template.md`）。

评审至少 1 人；重点看：

- 是否符合 `RESTRICTION/01/02/03/04`；
- TB 是否覆盖新行为、是否 `TEST_RESULT` PASS；
- 是否引入 X/latch/组合环/未映射地址/非对齐漏洞；
- 是否改了模板脚本（应只改 `config.tcl`/`ip_defs.tcl`）；
- 是否提交了 `build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/`、密钥/大文件。

## 6 冲突处理

```powershell
git switch feat/T-xx-...
git fetch origin
git rebase origin/main
# 解决冲突后
pwsh scripts/sim/run_tb.ps1
git push --force-with-lease
```

- 禁止 `git push --force` 到 `main`。
- 冲突涉及 RTL 接口时，先对齐 `RESTRICTION/03` 再改代码。
- 冲突解决后必须重跑受影响 TB；不能只看编译通过。

## 7 产物、密钥与大文件

**永不提交**：`build/`、`sim/`、`REFs/`、`EXAMPLE/`、`REPORT/`、`*.bit`、`*.dcp`、`*.wdb`、`*.elf`、`*.o`、`*.map`、波形、`REFs` 下的 PDF、`.env`、token、私钥。

- 需要共享比特流/大文件：走 GitHub Releases，不入库。
- 提交前检查：

```powershell
git status --short
git status --ignored --short | Select-Object -First 40
git count-objects -vH
```

## 8 发布与交付

| Tag | 时机 | 内容 |
| --- | --- | --- |
| `v0.1-single-cycle` | G1 通过 | 单周期 + GCC C + UART/LED 上板 |
| `v0.2-pipeline` | G2 通过 | 五级流水线上板 |
| `v1.0-submission` | 最终交付 | 报告/视频/交付包完成 |

- 交付包按课程要求命名 `荣誉课作业N_学号_姓名`，rar/zip/7z；`REPORT/` 不入库。
- 每个 tag 更新 `PROJECT.md` 的“当前完成状况/提交历史”。

## 9 常见问题

| 现象 | 处理 |
| --- | --- |
| `vivado` 找不到 | 安装 Vivado 2025.2 并把 `bin` 加入 PATH |
| WSL 命令找不到文件 | 用 `wslpath` 转路径；含空格加引号；设 `WSL_UTF8=1` |
| 仿真报 no TEST_RESULT | TB 未打印标记或未 `$finish`；按 `05-verification.md` 修 |
| 仿真超时 | 调 `SIM_MAX_RUN_TIME`；TB 内缩短 UART 分频/程序规模 |
| 综合找不到 `program_rom` | 确认生成文件在 `src/rtl` 顶层；`config.tcl` 的 `V_FILES` 能扫到 |
| 仓库 push 很慢 | 检查是否误提交 `build/`/`REFs/`/大文件；用 `git rm --cached` 后重提交 |

## 10 与全局约定

- 项目差异只改 `scripts/config.tcl`/`scripts/ip_defs.tcl`；模板脚本是资产。
- RTL 平铺 `src/rtl`；TB 平铺 `src/testbench`；子目录不会被构建/仿真发现。
- 每个 TB 必须 `TEST_RESULT` + `$finish`；失败非零退出。
- 编码 UTF-8；注释/文档中文；提交信息中文。
