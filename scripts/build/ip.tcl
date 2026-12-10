# ===========================================================================
# ip.tcl —— 生成 / 更新 IP 核（模板级脚本）
#
# 非工程模式下 IP 以 .xci 为源：create_ip 指定 VLNV → set_property CONFIG.*
# 配参数 → generate_target all 产出综合/仿真文件。本脚本把这套流程参数化，
# 支持 config.tcl 登记与命令行临时指定两种用法，可反复运行（幂等）。
#
# 用法：
#   1) 按 ip_defs.tcl（config.tcl 会自动 source）生成：
#        vivado -mode batch -source scripts/build/ip.tcl
#      或 pwsh scripts/build/gen_ip.ps1
#
#   2) 临时生成（不写进配置文件）：
#        pwsh scripts/build/gen_ip.ps1 -Name fifo_0 -Recipe fifo \
#            -Config "Input_Data_Width 32 Input_Depth 2048"
#        pwsh scripts/build/gen_ip.ps1 -Name my_ip \
#            -Vlnv xilinx.com:ip:mult_gen:12.0 -Config "PortAWidth 16 PortBWidth 16"
#
#   3) 生成并把定义保存到 scripts/ip_defs.tcl：在 2) 的基础上加 -Save
#
#   4) 查看预置配方与已生成 IP：
#        pwsh scripts/build/gen_ip.ps1 -List
#
#   5) 供终端向导使用的非交互查询（一般不用手工调用）：
#        -DumpRecipes                      逐行输出 RECIPE<TAB>name<TAB>vlnv
#        -DumpParams -Recipe <r>|-Vlnv <v> 创建临时实例并输出 PARAM<TAB>key<TAB>value
#        -DumpXci                          与 -DumpParams 同用，额外输出探针 XCI 路径
#
# 约定：
#   - IP 目录为 $IP_DIR/<例化名>/<例化名>.xci；synth.tcl / sim.tcl 自动读取
#     $IP_DIR 下所有 .xci，不需要在别处再登记文件列表。
#   - 已存在的 .xci 用 read_ip 打开后按当前配置重新 set_property 并
#     generate_target，因此改参数后重跑本脚本即可。
#   - 换版本 / 同一实例名换 IP 类型不会自动删目录，脚本会报错并提示手动处理。
# ===========================================================================

set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]


# ===== 预置配方 =====
#
# 只列经过 Vivado 2025.2 实测可设置、可生成的最小参数集，其余交给 IP 默认值。
# vlnv 省略版本号，运行时从 IP 目录里取该 IP 的最新版本。
set IP_RECIPES [dict create \
    clk_wiz [dict create \
        vlnv xilinx.com:ip:clk_wiz \
        config [dict create \
            PRIM_IN_FREQ 100.000 \
            CLKOUT1_REQUESTED_OUT_FREQ 100.000 \
            USE_LOCKED true \
            USE_RESET true]] \
    fifo [dict create \
        vlnv xilinx.com:ip:fifo_generator \
        config [dict create \
            INTERFACE_TYPE Native \
            Fifo_Implementation Common_Clock_Block_RAM \
            Input_Data_Width 18 \
            Input_Depth 1024 \
            Output_Data_Width 18 \
            Output_Depth 1024 \
            Data_Count false \
            Reset_Pin true]] \
    bram [dict create \
        vlnv xilinx.com:ip:blk_mem_gen \
        config [dict create \
            Memory_Type Single_Port_RAM \
            Write_Width_A 8 \
            Write_Depth_A 1024 \
            Read_Width_A 8 \
            Operating_Mode_A WRITE_FIRST \
            Enable_A Use_ENA_Pin]] \
    mult [dict create \
        vlnv xilinx.com:ip:mult_gen \
        config [dict create \
            PortAWidth 8 \
            PortBWidth 8 \
            PortAType Unsigned \
            PortBType Unsigned \
            Multiplier_Construction Use_LUTs \
            Use_Custom_Output_Width false]] \
    ila [dict create \
        vlnv xilinx.com:ip:ila \
        config [dict create \
            C_NUM_OF_PROBES 1 \
            C_PROBE0_WIDTH 1 \
            C_DATA_DEPTH 1024 \
            C_TRIGIN_EN false \
            C_EN_STRG_QUAL 0]] \
]


# ===== 命令行参数 =====
#
# 只解析 -tclargs 后面的内容；选项区分大小写。
set CLI_LIST 0
set CLI_NAME ""
set CLI_VLNV ""
set CLI_RECIPE ""
set CLI_CONFIG ""
set CLI_DUMP_RECIPES 0
set CLI_DUMP_PARAMS 0
set CLI_DUMP_XCI 0
set CLI_SAVE 0

set argv_index 0
while {$argv_index < [llength $argv]} {
    set arg [lindex $argv $argv_index]
    switch -- $arg {
        -List {
            set CLI_LIST 1
            incr argv_index
        }
        -DumpRecipes {
            set CLI_DUMP_RECIPES 1
            incr argv_index
        }
        -DumpParams {
            set CLI_DUMP_PARAMS 1
            incr argv_index
        }
        -DumpXci {
            set CLI_DUMP_XCI 1
            incr argv_index
        }
        -Save {
            set CLI_SAVE 1
            incr argv_index
        }
        -Name - -Vlnv - -Recipe - -Config {
            incr argv_index
            if {$argv_index >= [llength $argv]} {
                error "Option $arg requires a value"
            }
            switch -- $arg {
                -Name   { set CLI_NAME   [lindex $argv $argv_index] }
                -Vlnv   { set CLI_VLNV   [lindex $argv $argv_index] }
                -Recipe { set CLI_RECIPE [lindex $argv $argv_index] }
                -Config { set CLI_CONFIG [lindex $argv $argv_index] }
            }
            incr argv_index
        }
        default {
            error "Unknown option '$arg'. Available: -List -Name -Vlnv -Recipe -Config -DumpRecipes -DumpParams -DumpXci -Save"
        }
    }
}


# ===== -DumpRecipes：供终端向导解析，不启动工程 =====
if {$CLI_DUMP_RECIPES} {
    dict for {recipe_name recipe_def} $IP_RECIPES {
        puts "RECIPE\t$recipe_name\t[dict get $recipe_def vlnv]"
    }
    exit 0
}


# ===== -List：不启动工程，直接列配方 =====
if {$CLI_LIST} {
    puts ""
    puts "Preset recipes (config overrides any of them):"
    dict for {recipe_name recipe_def} $IP_RECIPES {
        puts "  $recipe_name  ([dict get $recipe_def vlnv])"
        puts "    config: [dict get $recipe_def config]"
    }
    puts ""
    puts "Generated IP ($IP_DIR):"
    if {[llength $IP_XCI_FILES] == 0} {
        puts "  (none)"
    } else {
        foreach xci $IP_XCI_FILES { puts "  $xci" }
    }
    puts ""
    exit 0
}


# ===== 参数整理 =====

# 把 "KEY VALUE KEY VALUE" 形式的字符串解析成 dict；允许写 CONFIG.KEY
proc ip_parse_config {text} {
    if {[llength $text] % 2 != 0} {
        error "Config must be KEY VALUE pairs, e.g. -Config {Input_Data_Width 32 Input_Depth 2048}"
    }
    set cfg [dict create]
    foreach {key value} $text {
        if {[string match "CONFIG.*" $key]} {
            set key [string range $key 7 end]
        }
        dict set cfg $key $value
    }
    return $cfg
}

# 查找已保存的同名定义；没有则返回空 dict。
proc ip_find_saved_def {name} {
    global IP_DEFS
    foreach def $IP_DEFS {
        if {[dict exists $def name] && [dict get $def name] eq $name} {
            return $def
        }
    }
    return [dict create]
}

# 把 recipe / vlnv / config 合并成统一的定义 dict。
# saved_def 非空时先继承它保存的 config，再由 cfg 覆盖：同一实例名重新配置时
# 不丢上次的参数，也避免定义文件与已有 xci 静默分叉。
proc ip_build_def {name recipe vlnv cfg {saved_def {}}} {
    if {$name eq ""} {
        error "IP definition is missing 'name'"
    }
    if {![regexp {^[A-Za-z_][A-Za-z0-9_]*$} $name]} {
        error "IP instance name '$name' is not a valid Verilog identifier"
    }

    set merged [dict create]
    set overrides [dict create]
    set base_vlnv ""

    if {$recipe ne ""} {
        if {![dict exists $::IP_RECIPES $recipe]} {
            error "Unknown recipe '$recipe'. Available: [join [lsort [dict keys $::IP_RECIPES]] {, }]"
        }
        set recipe_def [dict get $::IP_RECIPES $recipe]
        set base_vlnv [dict get $recipe_def vlnv]
        set merged [dict get $recipe_def config]
    }
    if {$vlnv ne ""} {
        set base_vlnv $vlnv
    }
    if {$base_vlnv eq ""} {
        error "IP '$name' has neither vlnv nor recipe"
    }

    if {[dict size $saved_def] > 0 && [dict exists $saved_def config]} {
        dict for {key value} [dict get $saved_def config] {
            dict set merged $key $value
            dict set overrides $key $value
        }
    }
    dict for {key value} $cfg {
        dict set merged $key $value
        dict set overrides $key $value
    }

    return [dict create name $name recipe $recipe vlnv $base_vlnv \
        vlnv_input $vlnv config $merged overrides $overrides]
}

set IP_DEFS_RESOLVED {}

if {$CLI_DUMP_PARAMS} {
    # -DumpParams 不需要实例名；具体处理放在 ip_resolve_vlnv 定义之后。
} elseif {$CLI_NAME ne ""} {
    set cli_cfg [dict create]
    if {$CLI_CONFIG ne ""} {
        set cli_cfg [ip_parse_config $CLI_CONFIG]
    }
    set saved_def [ip_find_saved_def $CLI_NAME]
    lappend IP_DEFS_RESOLVED [ip_build_def $CLI_NAME $CLI_RECIPE $CLI_VLNV $cli_cfg $saved_def]
} else {
    if {$CLI_VLNV ne "" || $CLI_RECIPE ne "" || $CLI_CONFIG ne ""} {
        error "-Vlnv / -Recipe / -Config must be used together with -Name"
    }
    foreach def $IP_DEFS {
        set name ""
        set recipe ""
        set vlnv ""
        set cfg [dict create]
        if {[dict exists $def name]}   { set name   [dict get $def name] }
        if {[dict exists $def recipe]} { set recipe [dict get $def recipe] }
        if {[dict exists $def vlnv]}   { set vlnv   [dict get $def vlnv] }
        if {[dict exists $def config]} { set cfg    [dict get $def config] }
        lappend IP_DEFS_RESOLVED [ip_build_def $name $recipe $vlnv $cfg]
    }
}

if {$CLI_SAVE && !$CLI_DUMP_PARAMS && $CLI_NAME eq ""} {
    error "-Save requires -Name"
}

if {!$CLI_DUMP_PARAMS && [llength $IP_DEFS_RESOLVED] == 0} {
    puts "\[IP\] No IP defined (scripts/ip_defs.tcl is empty), nothing to generate."
    puts "\[IP\] Run 'pwsh scripts/build/ip_wizard.ps1' to configure one, or use -List / -Name."
    exit 0
}


# ===== 解析 VLNV =====

# 只有三段（无版本）时，从 Vivado 的 IP catalog 取最新版本；四段则原样返回。
# 需要先有工程上下文，get_ipdefs 才能工作，所以本函数只在 create_project 之后调用。
proc ip_resolve_vlnv {vlnv} {
    global PART
    set parts [split $vlnv :]
    if {[llength $parts] == 4} {
        return $vlnv
    }
    if {[llength $parts] != 3} {
        error "VLNV must be vendor:library:name[:version], got '$vlnv'"
    }

    lassign $parts vendor library name
    set best_def ""
    set best_version ""

    foreach candidate [get_ipdefs -filter "NAME == $name"] {
        lassign [split $candidate :] d_vendor d_library d_name d_version
        if {$d_vendor ne $vendor || $d_library ne $library || $d_name ne $name} {
            continue
        }
        if {$best_version eq "" || [package vcompare $d_version $best_version] > 0} {
            set best_def $candidate
            set best_version $d_version
        }
    }
    if {$best_def eq ""} {
        error "IP '$vlnv' not found in the catalog for part $PART"
    }
    return $best_def
}


# 短哈希：探针名带上 VLNV + 配置，避免复用上一次配置留下的旧 XCI。
proc ip_short_hash {text} {
    set hash 2166136261
    foreach ch [split $text ""] {
        set hash [expr {(($hash ^ [scan $ch %c]) * 16777619) & 0xFFFFFFFF}]
    }
    return [format %08x $hash]
}


# ===== -DumpParams：创建临时实例，导出全部 CONFIG 参数 =====
#
# 只写 build/temp/ip_wizard/，不碰 src/ip；向导据此展示参数表。
if {$CLI_DUMP_PARAMS} {
    if {$CLI_RECIPE eq "" && $CLI_VLNV eq ""} {
        error "-DumpParams requires -Recipe or -Vlnv"
    }

    set probe_cfg [dict create]
    set probe_vlnv ""

    if {$CLI_RECIPE ne ""} {
        if {![dict exists $IP_RECIPES $CLI_RECIPE]} {
            error "Unknown recipe '$CLI_RECIPE'. Available: [join [lsort [dict keys $IP_RECIPES]] {, }]"
        }
        set recipe_def [dict get $IP_RECIPES $CLI_RECIPE]
        set probe_vlnv [dict get $recipe_def vlnv]
        set probe_cfg [dict get $recipe_def config]
    }
    if {$CLI_VLNV ne ""} {
        set probe_vlnv $CLI_VLNV
    }

    # 同一实例名已有定义时，把保存的参数作为当前值展示；只在来源一致时继承，
    # 避免把另一个 IP 的参数套到当前 IP 上。
    if {$CLI_NAME ne ""} {
        set saved_def [ip_find_saved_def $CLI_NAME]
        if {[dict size $saved_def] > 0 && [dict exists $saved_def config]} {
            set same_source 0
            if {$CLI_RECIPE ne "" && [dict exists $saved_def recipe] &&
                [dict get $saved_def recipe] eq $CLI_RECIPE} {
                set same_source 1
            }
            if {$CLI_VLNV ne "" && [dict exists $saved_def vlnv] &&
                [dict get $saved_def vlnv] eq $CLI_VLNV} {
                set same_source 1
            }
            if {$same_source} {
                dict for {key value} [dict get $saved_def config] {
                    dict set probe_cfg $key $value
                }
            }
        }
    }

    if {$CLI_CONFIG ne ""} {
        dict for {key value} [ip_parse_config $CLI_CONFIG] {
            dict set probe_cfg $key $value
        }
    }

    create_project -in_memory -part $PART -force
    set resolved_vlnv [ip_resolve_vlnv $probe_vlnv]
    lassign [split $resolved_vlnv :] vendor library ip_name version

    set probe_key "$resolved_vlnv|$probe_cfg"
    set probe_name "ip_probe_${ip_name}_[string map {. _} $version]_[ip_short_hash $probe_key]"
    set probe_root [file join $BUILD_TEMP_DIR ip_wizard]
    file mkdir $probe_root

    # create_ip -dir D 会在 D/<module_name>/ 下建实例，所以 xci 比 -dir 多一层。
    set probe_xci [file join $probe_root $probe_name ${probe_name}.xci]
    if {[file exists $probe_xci]} {
        read_ip $probe_xci
    } else {
        create_ip -name $ip_name -vendor $vendor -library $library -version $version \
            -module_name $probe_name -dir $probe_root
    }
    set probe_ip [get_ips $probe_name]

    if {[dict size $probe_cfg] > 0} {
        set props {}
        dict for {key value} $probe_cfg {
            lappend props "CONFIG.$key" $value
        }
        set_property -dict $props $probe_ip
    }

    puts "DUMP_IPNAME\t$ip_name"
    puts "DUMP_VLNV\t$resolved_vlnv"
    if {$CLI_DUMP_XCI} {
        puts "DUMP_XCI\t$probe_xci"
    }
    foreach prop [lsort [list_property $probe_ip]] {
        if {[string match "CONFIG.*" $prop]} {
            puts "PARAM\t[string range $prop 7 end]\t[get_property $prop $probe_ip]"
        }
    }
    exit 0
}


# ===== 生成 =====

proc ip_generate {def} {
    global IP_DIR

    set name [dict get $def name]
    set vlnv [ip_resolve_vlnv [dict get $def vlnv]]
    lassign [split $vlnv :] vendor library ip_name version

    set xci [file join $IP_DIR $name ${name}.xci]

    if {[file exists $xci]} {
        read_ip $xci
        if {[llength [get_ips -quiet $name]] == 0} {
            error "IP '$name' not found after read_ip (xci: $xci)"
        }
        set ip [get_ips $name]

        # 同一实例名只允许对应同一个 IP；换版本/换类型必须手动清理旧目录。
        if {![catch {get_property IPDEF $ip} existing_vlnv]} {
            if {$existing_vlnv ne $vlnv} {
                error "IP '$name' already exists with VLNV $existing_vlnv, but the configuration asks for $vlnv. Delete $IP_DIR/$name manually, then regenerate."
            }
        }
        puts "\[IP\] Update $name ($vlnv)"
    } else {
        file mkdir $IP_DIR
        puts "\[IP\] Create $name ($vlnv)"
        create_ip -name $ip_name -vendor $vendor -library $library -version $version \
            -module_name $name -dir $IP_DIR
        set ip [get_ips $name]
    }

    set cfg [dict get $def config]
    if {[dict size $cfg] > 0} {
        set props {}
        dict for {key value} $cfg {
            if {![string match "CONFIG.*" $key]} {
                set key "CONFIG.$key"
            }
            lappend props $key $value
        }
        set_property -dict $props $ip
        puts "\[IP\]   config: $props"
    }

    # -force：IP 配置或初始化文件内容变化时，Vivado 可能仍认为产物是最新的；
    # 强制重新生成，保证 BRAM 初值、约束等派生产物真的刷新。
    generate_target all $ip -force

    set generated_dir [get_property IP_DIR $ip]
    puts "\[IP\]   output: $generated_dir"

    set veo [file join $generated_dir ${name}.veo]
    if {[file exists $veo]} {
        puts "\[IP\]   instantiation template: $veo"
    }
}


# ===== 保存定义到 scripts/ip_defs.tcl =====

# 已有条目：按原样序列化（name / recipe / vlnv / config）
proc ip_serialize_stored_def {def} {
    set parts [list name [dict get $def name]]

    if {[dict exists $def recipe] && [dict get $def recipe] ne ""} {
        lappend parts recipe [dict get $def recipe]
    }
    if {[dict exists $def vlnv] && [dict get $def vlnv] ne ""} {
        lappend parts vlnv [dict get $def vlnv]
    }
    if {[dict exists $def config]} {
        set cfg [dict get $def config]
        if {[dict size $cfg] > 0} {
            lappend parts config $cfg
        }
    }
    return "\[dict create $parts\]"
}

# 命令行新建的条目：有配方时存配方（显式给过 vlnv 也一并存）+ 覆盖参数；
# 没有配方时存 VLNV + 参数。overrides 已包含继承下来的旧参数。
proc ip_serialize_cli_def {def} {
    set name [dict get $def name]
    set recipe [dict get $def recipe]
    set vlnv_input [dict get $def vlnv_input]
    set overrides [dict get $def overrides]

    set parts [list name $name]
    if {$recipe ne ""} {
        lappend parts recipe $recipe
    }
    if {$vlnv_input ne ""} {
        lappend parts vlnv $vlnv_input
    } elseif {$recipe eq ""} {
        lappend parts vlnv [dict get $def vlnv]
    }
    if {[dict size $overrides] > 0} {
        lappend parts config $overrides
    }
    return "\[dict create $parts\]"
}

proc ip_save_def {def} {
    global IP_DEFS IP_DEFS_FILE

    set name [dict get $def name]
    set entries {}
    set replaced 0

    foreach existing $IP_DEFS {
        if {[dict exists $existing name] && [dict get $existing name] eq $name} {
            lappend entries [ip_serialize_cli_def $def]
            set replaced 1
        } else {
            lappend entries [ip_serialize_stored_def $existing]
        }
    }
    if {!$replaced} {
        lappend entries [ip_serialize_cli_def $def]
    }

    set fh [open $IP_DEFS_FILE w]
    fconfigure $fh -encoding utf-8
    puts $fh "# ==========================================================================="
    puts $fh "# ip_defs.tcl -- persistent IP definitions"
    puts $fh "#"
    puts $fh "# Generated by scripts/build/ip_wizard.ps1 or ip.tcl -Save."
    puts $fh "# config.tcl sources this file when it exists."
    puts $fh "#"
    puts $fh "#   name    instance / module name used in RTL"
    puts $fh "#   recipe  preset recipe (clk_wiz / fifo / bram / mult / ila)"
    puts $fh "#   vlnv    IP VLNV, used when recipe is absent"
    puts $fh "#   config  CONFIG parameter dict (overrides recipe defaults)"
    puts $fh "# ==========================================================================="
    puts $fh "set IP_DEFS \[list \\"
    foreach entry $entries {
        puts $fh "    $entry \\"
    }
    puts $fh "\]"
    close $fh

    puts "\[IP\] Saved definition '$name' to $IP_DEFS_FILE"
}


# ip_resolve_vlnv 依赖 get_ipdefs，需要工程上下文；用内存工程，不落 .xpr。
create_project -in_memory -part $PART -force

foreach def $IP_DEFS_RESOLVED {
    ip_generate $def
}

if {$CLI_SAVE} {
    ip_save_def [lindex $IP_DEFS_RESOLVED 0]
}

set generated_xci [lsort [glob -nocomplain [file join $IP_DIR * *.xci]]]
puts ""
puts "\[IP\] Done. [llength $generated_xci] IP(s) in $IP_DIR:"
foreach xci $generated_xci { puts "\[IP\]   $xci" }
puts "\[IP\] Instantiate the module in RTL; synth.tcl / sim.tcl pick up .xci files automatically."
