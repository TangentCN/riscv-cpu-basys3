# ===========================================================================
# ip_defs.tcl —— 长期 IP 定义（由终端向导 scripts/build/ip_wizard.ps1 维护）
#
# 本文件存在时，config.tcl 会 source 它，所以这里的 IP_DEFS 是最终生效值。
# 可以手工编辑，也可以运行：
#     pwsh scripts/build/ip_wizard.ps1
#
# 每个条目是一个 dict：
#   name      例化名（Verilog 模块名），RTL 里例化它
#   recipe    预置配方（clk_wiz / fifo / bram / mult / ila）
#   vlnv      VLNV（与 recipe 二选一；省略版本号时取最新版）
#   config    CONFIG 参数 dict（覆盖配方默认值）
# ===========================================================================
set IP_DEFS [list]
