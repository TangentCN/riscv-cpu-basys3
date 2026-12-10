set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]

# 确认上一个阶段已经完成
if {![file exists $ROUTE_DCP]} {
    error "Routed checkpoint not found: $ROUTE_DCP"
}

# 打开布线完成的设计
open_checkpoint $ROUTE_DCP

# 再次检查设计规则
report_drc -file [file join $BUILD_REPORT_DIR final_drc.rpt]

# 生成比特流
write_bitstream -force $BIT_FILE
puts "Bitstream generation completed: $BIT_FILE"