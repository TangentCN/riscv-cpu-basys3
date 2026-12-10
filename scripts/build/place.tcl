set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]

# 确认上一个阶段已经完成
if {![file exists $SYNTH_DCP]} {
    error "Synthesis checkpoint not found: $SYNTH_DCP"
}

# 恢复综合后的设计
open_checkpoint $SYNTH_DCP

# 优化逻辑
opt_design
place_design
phys_opt_design

# 保存布局后的设计
write_checkpoint -force $PLACE_DCP

# 生成报告
report_utilization -file $BUILD_REPORT_DIR/post_place_utilization.rpt
report_timing_summary -file $BUILD_REPORT_DIR/post_place_timing.rpt
puts "Placement stage completed."