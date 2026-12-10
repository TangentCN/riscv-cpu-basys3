set SCRIPT_DIR [file dirname [file normalize [info script]]]
# 先存项目根：config.tcl 会重新定义 SCRIPT_DIR。
set PROJECT_ROOT [file normalize [file join $SCRIPT_DIR ../..]]
source [file join $SCRIPT_DIR .. config.tcl]

# 可选：-tclargs <bitfile> 覆盖 config.tcl 的 BIT_FILE。
# build.ps1 -OnlyProgram 的菜单会把选中的路径传进来；不传时仍用默认 BIT_FILE。
if {[info exists argv] && [llength $argv] > 0} {
    if {[llength $argv] > 1} {
        error "program.tcl accepts at most one argument: <bitfile>"
    }
    # config.tcl 末尾会 cd 到 build/temp；相对路径按项目根解析，而不是当前目录。
    set arg [lindex $argv 0]
    if {[file pathtype $arg] eq "absolute"} {
        set BIT_FILE [file normalize $arg]
    } else {
        set BIT_FILE [file normalize [file join $PROJECT_ROOT $arg]]
    }
    if {[string tolower [file extension $BIT_FILE]] ne ".bit"} {
        error "Not a .bit file: $BIT_FILE"
    }
}

# 检查比特流是否存在
if {![file exists $BIT_FILE]} {
    error "Bitstream not found: $BIT_FILE"
}
puts "Bitstream: $BIT_FILE"

# 连接器件
open_hw_manager
connect_hw_server

set targets [get_hw_targets]

if {[llength $targets] != 1} {
    puts "Available hardware targets:"
    puts $targets
    error "Expected exactly one hardware target. Select it explicitly."
}

set target [lindex $targets 0]
current_hw_target $target
open_hw_target

set devices [get_hw_devices]

if {[llength $devices] != 1} {
    puts "Available FPGA devices:"
    puts $devices
    error "Expected exactly one FPGA device. Select it explicitly."
}

set device [lindex $devices 0]
current_hw_device $device

puts "Selected device: $device"

# 编程器件
set_property PROGRAM.FILE $BIT_FILE $device
program_hw_devices $device
puts "FPGA programming completed."

# 关闭连接
close_hw_target
disconnect_hw_server
close_hw_manager
