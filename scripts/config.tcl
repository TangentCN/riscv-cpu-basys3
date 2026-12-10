# ===========================================================================
# config.tcl —— 项目的唯一配置入口
#
# 复制模板后，通常只需要改本文件顶部的 TOP / PART / TB_TOP / TB_FILE。
# 其余脚本（sim.tcl、open_wave.ps1、generate_svgs.ps1、make_gui_project.tcl
# 等）都从这里读，不在脚本里重复硬编码项目值。
# ===========================================================================

# 定义顶层模块和器件型号
set TOP top_module
set PART xc7a35tcpg236-1
set TB_TOP tb_top_module

# 定义目录
set SCRIPT_DIR [file dirname [file normalize [info script]]]
set PROJECT_DIR [file normalize [file join $SCRIPT_DIR ..]]

set SRC_DIR $PROJECT_DIR/src
set RTL_DIR $SRC_DIR/rtl
set CONSTRAINTS_DIR $SRC_DIR/constraints
set TESTBENCH_DIR $SRC_DIR/testbench
# IP 核源码目录：每个 IP 一个子目录，<例化名>/<例化名>.xci
set IP_DIR $SRC_DIR/ip

set BUILD_DIR $PROJECT_DIR/build
set BUILD_CHECKPOINT_DIR $BUILD_DIR/checkpoints
set BUILD_REPORT_DIR $BUILD_DIR/reports
set BUILD_BITSTREAM_DIR $BUILD_DIR/bitstream
set BUILD_TEMP_DIR $BUILD_DIR/temp
set BUILD_LOG_DIR $BUILD_DIR/logs

set SIM_DIR $PROJECT_DIR/sim
set SIM_LOG_DIR $SIM_DIR/logs
# 每个 TB 一个子目录：sim/run/<模块名>/
set SIM_RUN_BASE_DIR $SIM_DIR/run
set SIM_WAVE_DIR $SIM_DIR/waves
# open_wave.ps1 和 sim.tcl 每次启动要写的临时 tcl 放这里，不放 build/temp ——
# 它属于仿真链，sim 分组的 STARTOVER 得能清到它。
set SIM_TEMP_DIR $SIM_DIR/temp


# 定义文件
set V_FILES  [lsort [glob -nocomplain [file join $RTL_DIR *.v]]]
set SV_FILES [lsort [glob -nocomplain [file join $RTL_DIR *.sv]]]

set XDC_FILE $CONSTRAINTS_DIR/top.xdc
set BIT_FILE $BUILD_BITSTREAM_DIR/${TOP}.bit
set SYNTH_DCP $BUILD_CHECKPOINT_DIR/post_synth.dcp
set PLACE_DCP $BUILD_CHECKPOINT_DIR/post_place.dcp
set ROUTE_DCP $BUILD_CHECKPOINT_DIR/post_route.dcp


set TB_FILE $TESTBENCH_DIR/tb_top.sv


# ===== IP 核 =====
#
# 长期 IP 定义放在 scripts/ip_defs.tcl（终端向导 ip_wizard.ps1 维护）；
# 下面先给空默认值，文件存在时以文件内容为准。
#
# IP 由 scripts/build/ip.tcl 生成，产物在 $IP_DIR/<例化名>/。
# synth.tcl 与 sim.tcl 会自动读取 $IP_DIR 下所有 .xci，不需要在这里登记文件。
#
# ip_defs.tcl 每项是一个 dict：
#   name      例化名（Verilog 模块名），RTL 里例化它
#   recipe    预置配方（可选）：clk_wiz / fifo / bram / mult / ila
#   vlnv      VLNV（可选，与 recipe 二选一；省略版本号时取 IP 目录里的最新版）
#   config    CONFIG 参数 dict（覆盖配方默认值）
set IP_DEFS {}
set IP_DEFS_FILE [file join $SCRIPT_DIR ip_defs.tcl]
if {[file exists $IP_DEFS_FILE]} {
    source $IP_DEFS_FILE
}

# 已生成的 IP（构建与仿真脚本都读这个列表）
set IP_XCI_FILES [lsort [glob -nocomplain [file join $IP_DIR * *.xci]]]


# ===== 仿真 TB 自动发现 =====
#
# 约定：src/testbench 下每个 .v/.sv 文件是一个测试平台，文件名（去扩展名）即
# 模块名；TB_FILE 例外，它的模块名是 TB_TOP。sim.tcl 按这个约定自动发现，新增
# TB 不需要改脚本（脚本本身保持项目无关，换项目只改本文件）。
#
# 不符合约定时用下面三个变量处理：
#   TB_EXCLUDE         不参与仿真的辅助文件（写文件名根，如 {tb_common}）
#   TB_NAME_OVERRIDES  文件名根 -> 实际模块名（dict）
#   TB_RUN_LIST        默认运行的 TB；留空表示自动发现的全部
#
# 单个 TB 的硬仿真上限，防止测试平台忘记 $finish 时批量脚本挂死。
# 需要在 TB 内写更长的仿真时，同步调大这个值。
set TB_EXCLUDE {}
set TB_NAME_OVERRIDES [dict create]
set TB_RUN_LIST {}
set SIM_MAX_RUN_TIME "1 ms"

# 可选：只参与仿真的额外 Verilog 文件（不参与综合）。sim.tcl 会把它们追加到
# xvlog 的 RTL 编译列表；未定义等价于空。
# 文件应放在 V_FILES 扫不到的位置（V_FILES 只 glob $RTL_DIR 顶层 *.v），否则会被
# 综合并在 xvlog 里重复编译。$TESTBENCH_DIR 的子目录不会被当作 TB 发现。
# 有 .xci 的 IP 已由 sim.tcl 自动加入仿真源，不要再在这里列同名模型。
# set SIM_EXTRA_V_FILES [list \
#     [file join $TESTBENCH_DIR models legacy_dut.v] \
#     [file join $TESTBENCH_DIR models my_ram_model.v] \
# ]

# 创建目录
file mkdir $BUILD_DIR $BUILD_CHECKPOINT_DIR $BUILD_REPORT_DIR $BUILD_BITSTREAM_DIR $BUILD_TEMP_DIR $BUILD_LOG_DIR $SIM_DIR $SIM_LOG_DIR $SIM_RUN_BASE_DIR $SIM_WAVE_DIR $SIM_TEMP_DIR $IP_DIR

# 兜底：把工作目录切到 build/temp。
#
# Vivado 的 -log / -journal 只管得住日志和 journal，它还会往"当前工作目录"写
# clockInfo.txt、dfx_runtime.txt、.Xil/ 这类运行时文件，而且其中一部分在 source
# 本文件之前就已经落盘了。因此各 .ps1 入口在启动 Vivado 时就把工作目录固定在
# 临时区（build 侧 build/temp、仿真侧 sim/run）；这里的 cd 是第二道保险，
# 覆盖"手动 vivado -source xxx.tcl"的情况。
#
# 本文件里所有路径都由 [info script] 推出的绝对路径拼成，换工作目录不会影响它们；
# -log / -journal 是命令行参数，在 source 本文件之前就已经打开了，也不受影响。
cd $BUILD_TEMP_DIR
