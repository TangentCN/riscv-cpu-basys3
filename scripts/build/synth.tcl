set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]

# 非工程模式没有工程来承载器件设置。不先 set_part 的话，Vivado 会拿默认器件
# （实测 2025.2 是 xc7k70tfbv676-1）读取 IP，判定 IP 定制器件不匹配并把 IP
# 锁住，综合时报 "module '<ip>' not found"。
set_part $PART

# 检查并读取约束文件
if {![file exists $XDC_FILE]} {
    error "Constraint file not found: $XDC_FILE"
}
read_xdc $XDC_FILE

# RTL 文件列表(V_FILES / SV_FILES)由 config.tcl 统一定义
if {[llength $V_FILES] == 0 && [llength $SV_FILES] == 0} {
    error "No RTL source files found in $RTL_DIR"
}

# 读取 RTL 文件
foreach f $V_FILES {
    read_verilog $f
}
foreach f $SV_FILES {
    read_verilog -sv $f
}

# 读取 IP 核（.xci 由 scripts/build/ip.tcl 生成，列表来自 config.tcl 的 IP_XCI_FILES）
if {[llength $IP_XCI_FILES] > 0} {
    foreach xci $IP_XCI_FILES {
        puts "\[SYNTH\] read_ip $xci"
        read_ip $xci
    }
    # 非工程模式下先对 IP 做 OOC 综合；随后 synth_design 会把生成的 DCP
    # 链接进顶层，并把 IP 自带的约束按 in-context 方式应用到对应实例上。
    synth_ip [get_ips]
}


# 运行综合
synth_design -top $TOP -part $PART

# 审计
puts "Top-level ports:"
puts [get_ports *]
puts "Number of cells:"
puts [llength [get_cells -hierarchical *]]

# 保存综合后的设计
write_checkpoint -force $SYNTH_DCP

# 生成报告
report_utilization -file $BUILD_REPORT_DIR/utilization_post_synth.rpt
puts "Synthesis completed."