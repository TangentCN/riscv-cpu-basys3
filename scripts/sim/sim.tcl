# sim.tcl —— 通用多测试平台仿真运行器（模板级脚本）
#
# 行为：
#   - 自动发现 $TESTBENCH_DIR 下的 .v/.sv 测试平台（约定见 config.tcl）；
#   - 默认跑全部；TB_RUN_LIST 可改默认集合；
#   - vivado ... -source scripts/sim/sim.tcl -tclargs <tb1> <tb2> 只跑指定 TB；
#   - 每个 TB 独立 run 目录、快照、波形和日志；
#   - TB 用 "TEST_RESULT: PASS <name>" / "TEST_RESULT: FAIL <name> ..." 标记结果；
#     每个 TB 必须打印标记，缺失即 FAIL（run 上限触发的 exit 0 不能当作通过）；
#   - 最后写 sim/logs/sim_summary.log 并打印汇总；有失败则 error。
#
# 本脚本不包含任何项目专属的 TB 名/模块名；换项目只改 config.tcl。
# 新增 TB 只需按"一文件一 TB、文件名=模块名"的约定放进 src/testbench。

set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]

# Xilinx 原语（INV / AND2 / NAND2B1 / AND2B1 / AND3B2 / AND4 ...）属于 unisims 库，
# 仿真时必须链接 unisims_ver 并带上 glbl 模块，否则 xelab 报 "Module <INV> not found"。
set GLBL_FILE [file join $::env(XILINX_VIVADO) data verilog src glbl.v]

# ===== 0. IP 仿真源 =====
#
# 非工程模式没有 project fileset，这里建一个不落盘的内存工程，只为用
# read_ip / generate_target / get_files 拿到 IP 的仿真源与 include 目录。
# 纯 RTL 项目（IP_XCI_FILES 为空）完全不受影响。
set IP_SIM_FILES    {}
set IP_VHDL_FILES   {}
set IP_INCLUDE_DIRS {}

if {[llength $IP_XCI_FILES] > 0} {
    create_project -in_memory -part $PART -force
    foreach xci $IP_XCI_FILES {
        read_ip $xci
    }
    generate_target simulation [get_ips]

    foreach ip [get_ips] {
        lappend IP_INCLUDE_DIRS [get_property IP_DIR $ip]
        foreach f [get_files -of_objects $ip -compile_order sources -used_in simulation] {
            switch -- [string tolower [file extension $f]] {
                .v - .sv { lappend IP_SIM_FILES $f }
                .vhd - .vhdl {
                    # VHDL 的编译顺序有意义，去重但不要排序
                    if {[lsearch -exact $IP_VHDL_FILES $f] < 0} {
                        lappend IP_VHDL_FILES $f
                    }
                }
            }
        }
    }
    set IP_SIM_FILES    [lsort -unique $IP_SIM_FILES]
    set IP_INCLUDE_DIRS [lsort -unique $IP_INCLUDE_DIRS]

    # IP 的 VHDL 仿真模型通常由 sim/ 下的包装体和 hdl/ 下的库实现组成；
    # 库实现由 Vivado 安装的预编译 IP 库（xsim.ini）提供，这里只编包装体。
    # 若某个 IP 没有 sim/ 子目录，则退回编译全部 VHDL 文件。
    set vhdl_wrappers {}
    foreach f $IP_VHDL_FILES {
        if {[string match "*/sim/*" [string map {\\ /} $f]]} {
            lappend vhdl_wrappers $f
        }
    }
    if {[llength $vhdl_wrappers] > 0} {
        set IP_VHDL_FILES $vhdl_wrappers
    }

    puts "\[SIM\] IP simulation files: [llength $IP_SIM_FILES] Verilog, [llength $IP_VHDL_FILES] VHDL"
}

file mkdir $SIM_LOG_DIR $SIM_WAVE_DIR $SIM_TEMP_DIR $SIM_RUN_BASE_DIR


# ===== 1. 发现测试平台 =====

set TB_ENTRIES {}

foreach pattern {*.v *.sv} {
    foreach tb_file [lsort [glob -nocomplain [file join $TESTBENCH_DIR $pattern]]] {
        set tb_root [file rootname [file tail $tb_file]]

        if {[lsearch -exact $TB_EXCLUDE $tb_root] >= 0} {
            continue
        }

        if {[file normalize $tb_file] eq [file normalize $TB_FILE]} {
            set tb_module $TB_TOP
        } elseif {[dict exists $TB_NAME_OVERRIDES $tb_root]} {
            set tb_module [dict get $TB_NAME_OVERRIDES $tb_root]
        } else {
            set tb_module $tb_root
        }

        lappend TB_ENTRIES [list $tb_module $tb_file]
    }
}

# TB_FILE 不在 TESTBENCH_DIR 顶层时也补进来（默认模板不会，但约定允许）
set tb_top_found 0
foreach entry $TB_ENTRIES {
    if {[lindex $entry 0] eq $TB_TOP} {
        set tb_top_found 1
        break
    }
}
if {!$tb_top_found} {
    if {![file isfile $TB_FILE]} {
        error "Testbench top file not found: $TB_FILE"
    }
    lappend TB_ENTRIES [list $TB_TOP $TB_FILE]
}

set TB_MAP [dict create]
foreach entry $TB_ENTRIES {
    lassign $entry tb_module tb_file
    if {[dict exists $TB_MAP $tb_module]} {
        error "Duplicate testbench module '$tb_module': [dict get $TB_MAP $tb_module] and $tb_file"
    }
    dict set TB_MAP $tb_module $tb_file
}

set ALL_TB_MODULES [lsort [dict keys $TB_MAP]]
if {[llength $ALL_TB_MODULES] == 0} {
    error "No testbench found in $TESTBENCH_DIR"
}

puts "\[SIM\] Available TBs: [join $ALL_TB_MODULES {, }]"


# ===== 2. 选择要跑的 TB =====

if {[llength $argv] > 0} {
    set tb_selection $argv
} elseif {[llength $TB_RUN_LIST] > 0} {
    set tb_selection $TB_RUN_LIST
} else {
    set tb_selection $ALL_TB_MODULES
}

foreach tb_module $tb_selection {
    if {![dict exists $TB_MAP $tb_module]} {
        error "Unknown testbench '$tb_module'. Available: [join $ALL_TB_MODULES {, }]"
    }
}

set TB_SELECTED {}
foreach tb_module $tb_selection {
    if {[lsearch -exact $TB_SELECTED $tb_module] < 0} {
        lappend TB_SELECTED $tb_module
    }
}


# ===== 3. 逐个 TB 编译、elaborate、运行 =====

set RESULTS {}
set FAILURES {}

foreach tb_module $TB_SELECTED {
    set tb_file   [dict get $TB_MAP $tb_module]
    set run_dir   [file join $SIM_RUN_BASE_DIR $tb_module]
    set snapshot  "${tb_module}_snapshot"
    set wdb_file  [file join $SIM_WAVE_DIR "${tb_module}.wdb"]
    set log_prefix [file join $SIM_LOG_DIR $tb_module]
    set wave_tcl  [file join $SIM_TEMP_DIR "${tb_module}_log_wave.tcl"]

    puts ""
    puts "=================================================================="
    puts "\[SIM\] Running $tb_module"
    puts "       file : $tb_file"
    puts "       run  : $run_dir"
    puts "=================================================================="

    file mkdir $run_dir
    file mkdir $SIM_LOG_DIR
    file mkdir $SIM_WAVE_DIR
    file mkdir $SIM_TEMP_DIR

    set tb_status "PASS"
    set tb_reason ""

    set old_pwd [pwd]
    cd $run_dir

    # --- 3.1 编译 RTL ---
    set rtl_ok 1
    set rtl_compile_files $V_FILES
    # 可选：config.tcl 里的 SIM_EXTRA_V_FILES 只参与仿真，不进综合。
    if {[info exists SIM_EXTRA_V_FILES]} {
        set rtl_compile_files [concat $rtl_compile_files $SIM_EXTRA_V_FILES]
    }
    if {[file isfile $GLBL_FILE]} {
        lappend rtl_compile_files $GLBL_FILE
    }
    if {[llength $rtl_compile_files] > 0} {
        if {[catch {exec xvlog -log "${log_prefix}_xvlog.log" {*}$rtl_compile_files 2>@1} msg]} {
            set rtl_ok 0
            set tb_status "FAIL"
            set tb_reason "RTL xvlog failed: $msg"
        }
    }
    if {$rtl_ok && [llength $SV_FILES] > 0} {
        if {[catch {exec xvlog -sv -log "${log_prefix}_xvlog_sv.log" {*}$SV_FILES 2>@1} msg]} {
            set rtl_ok 0
            set tb_status "FAIL"
            set tb_reason "RTL xvlog -sv failed: $msg"
        }
    }

    # --- 3.1b 编译 IP 仿真源 ---
    if {$rtl_ok && [llength $IP_SIM_FILES] > 0} {
        set ip_v  {}
        set ip_sv {}
        foreach f $IP_SIM_FILES {
            if {[string tolower [file extension $f]] eq ".sv"} {
                lappend ip_sv $f
            } else {
                lappend ip_v $f
            }
        }
        set ip_inc {}
        foreach d $IP_INCLUDE_DIRS { lappend ip_inc -i $d }

        if {[llength $ip_v] > 0} {
            if {[catch {exec xvlog -log "${log_prefix}_xvlog_ip.log" {*}$ip_inc {*}$ip_v 2>@1} msg]} {
                set rtl_ok 0
                set tb_status "FAIL"
                set tb_reason "IP xvlog failed: $msg"
            }
        }
        if {$rtl_ok && [llength $ip_sv] > 0} {
            if {[catch {exec xvlog -sv -log "${log_prefix}_xvlog_ip_sv.log" {*}$ip_inc {*}$ip_sv 2>@1} msg]} {
                set rtl_ok 0
                set tb_status "FAIL"
                set tb_reason "IP xvlog -sv failed: $msg"
            }
        }
    }

    # --- 3.1c 编译 VHDL IP 仿真源（部分 IP 只提供 VHDL 行为模型） ---
    if {$rtl_ok && [llength $IP_VHDL_FILES] > 0} {
        if {[catch {exec xvhdl -log "${log_prefix}_xvhdl_ip.log" {*}$IP_VHDL_FILES 2>@1} msg]} {
            set rtl_ok 0
            set tb_status "FAIL"
            set tb_reason "IP xvhdl failed: $msg"
        }
    }

    # --- 3.2 编译 TB ---
    if {$rtl_ok} {
        set tb_cmd [list xvlog]
        if {[string tolower [file extension $tb_file]] eq ".sv"} {
            lappend tb_cmd -sv
        }
        lappend tb_cmd -log "${log_prefix}_tb_compile.log" $tb_file
        if {[catch {exec {*}$tb_cmd 2>@1} msg]} {
            set rtl_ok 0
            set tb_status "FAIL"
            set tb_reason "TB compile failed: $msg"
        }
    }

    # --- 3.3 elaborate ---
    if {$rtl_ok} {
        set elab_tops [list $tb_module]
        if {[file isfile $GLBL_FILE]} {
            lappend elab_tops glbl
        }
        if {[catch {exec xelab \
                -L unisims_ver \
                -L xpm \
                -log "${log_prefix}_xelab.log" \
                -debug typical \
                -timescale 1ns/1ps \
                {*}$elab_tops -s $snapshot 2>@1} msg]} {
            set rtl_ok 0
            set tb_status "FAIL"
            set tb_reason "xelab failed: $msg"
        }
    }

    # --- 3.4 运行仿真 ---
    if {$rtl_ok} {
        set fh [open $wave_tcl w]
        puts $fh "log_wave -recursive *"
        puts $fh "run $SIM_MAX_RUN_TIME"
        puts $fh "exit 0"
        close $fh

        set xsim_ok 1
        if {[catch {exec xsim $snapshot \
                -log "${log_prefix}_xsim.log" \
                -tclbatch $wave_tcl \
                -wdb $wdb_file 2>@1} msg]} {
            set xsim_ok 0
        }

        # --- 3.5 结果判定：标记优先，退出码兜底 ---
        set log_text ""
        set xsim_log "${log_prefix}_xsim.log"
        if {[file isfile $xsim_log]} {
            set fh [open $xsim_log r]
            append log_text [read $fh]
            close $fh
        }
        append log_text "\n$msg\n"

        if {[string first "TEST_RESULT: FAIL" $log_text] >= 0} {
            set tb_status "FAIL"
            set tb_reason "TEST_RESULT: FAIL"
        } elseif {[string first "TEST_RESULT: PASS" $log_text] >= 0} {
            if {!$xsim_ok} {
                set tb_status "FAIL"
                set tb_reason "TEST_RESULT: PASS but xsim exited nonzero"
            }
        } elseif {!$xsim_ok} {
            set tb_status "FAIL"
            set tb_reason "xsim exited nonzero without a TEST_RESULT marker"
        } else {
            set tb_status "FAIL"
            set tb_reason "no TEST_RESULT marker"
        }
    }

    cd $old_pwd

    set tb_reason [string map {"\n" " " "\r" " "} $tb_reason]
    if {$tb_status eq "PASS"} {
        lappend RESULTS [list $tb_module "PASS" ""]
        puts "\[SIM\] $tb_module : PASS"
    } else {
        lappend RESULTS [list $tb_module "FAIL" $tb_reason]
        lappend FAILURES $tb_module
        puts "\[SIM\] $tb_module : FAIL ($tb_reason)"
    }
}


# ===== 4. 汇总 =====

set summary_file [file join $SIM_LOG_DIR "sim_summary.log"]
set fh [open $summary_file w]
set total  [llength $RESULTS]
set passed [expr {$total - [llength $FAILURES]}]
puts $fh "Simulation summary ([clock format [clock seconds] -format {%Y-%m-%d %H:%M:%S}])"
puts $fh "Passed: $passed / $total"
foreach result $RESULTS {
    lassign $result tb_module tb_status tb_reason
    if {$tb_status eq "PASS"} {
        puts $fh "  PASS  $tb_module"
    } else {
        puts $fh "  FAIL  $tb_module  ($tb_reason)"
    }
}
close $fh

puts ""
puts "=================================================================="
puts "\[SIM\] Summary: $passed / $total passed"
foreach result $RESULTS {
    lassign $result tb_module tb_status tb_reason
    if {$tb_status eq "PASS"} {
        puts "\[SIM\]   PASS  $tb_module"
    } else {
        puts "\[SIM\]   FAIL  $tb_module  ($tb_reason)"
    }
}
puts "\[SIM\] Summary file: $summary_file"
puts "=================================================================="

if {[llength $FAILURES] > 0} {
    error "Simulation failed for: [join $FAILURES {, }]"
}
