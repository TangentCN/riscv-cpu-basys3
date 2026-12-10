set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]

# 确认上一个阶段已经完成
if {![file exists $PLACE_DCP]} {
    error "Placement checkpoint not found: $PLACE_DCP"
}

# 恢复布局后的设计
open_checkpoint $PLACE_DCP

# 执行布线
route_design

# 保存布线后的设计
write_checkpoint -force $ROUTE_DCP

# 生成时序和资源报告
report_timing_summary -file $BUILD_REPORT_DIR/post_route_timing.rpt
report_clock_utilization -file $BUILD_REPORT_DIR/post_route_clock_utilization.rpt
report_utilization -file $BUILD_REPORT_DIR/post_route_utilization.rpt
report_power -file $BUILD_REPORT_DIR/post_route_power.rpt
report_drc -file $BUILD_REPORT_DIR/post_route_drc.rpt
puts "Routing stage completed."