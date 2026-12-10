# make_gui_project.tcl —— 从 src/ 生成一个能用 project 模式打开的 Vivado GUI 工程。
#
# 本项目走的是非工程模式(scripts/build/*.tcl 直接调 synth_design),交付时没有 .xpr。
# 但作业要求里的提交格式是以 GUI 工程为骨架的(工程名.xpr + 工程名.srcs/...),而且
# 老师可能就想用 project 模式打开看代码。这个脚本负责把那份工程现造出来。
#
# 只在 scripts/report/pack_report.ps1 里被调用,不单独跑 —— 它写出的是交付产物,不是工作流的一部分。
#
# 产物:
#   REPORT/<项目名>/<项目名>.xpr
#   REPORT/<项目名>/<项目名>.srcs/sources_1/new/*.v     ← RTL
#   REPORT/<项目名>/<项目名>.srcs/sources_1/new/*.xci   ← IP（有的话）
#   REPORT/<项目名>/<项目名>.srcs/sim_1/new/*.sv        ← testbench
#   REPORT/<项目名>/<项目名>.srcs/constrs_1/new/*.xdc   ← 引脚约束
#
# 三个关键处理:
#
# 1) 所有"能不能建"的判断都在 create_project 之前做完。
#    create_project 一跑起来就会建出目录骨架,之后再 error 退出,交付里就留下一个
#    没有源文件、没有 top 的空 .xpr —— 老师双击打得开,里面什么都没有。
#
# 2) 先把源文件拷进 .srcs/<fileset>/new/,再 add_files。
#    .xpr 里记的是 $PSRCDIR/... 这种项目内相对路径,交付解压到任何位置都能打开;
#    若直接 add_files 引用项目外的 src/rtl,路径会变成 $PPRDIR/../../src/rtl/...,
#    老师解压到别处就是一堆断链。拷贝只针对盘点出来、确实要加进工程的文件,
#    目录里的杂物(.md、编辑器临时文件之类)不会跟着进交付。
#
# 3) 建完就删掉 Vivado 自动生成的 .cache/ .hw/ .ip_user_files/。
#    它们只是空骨架,打开工程时 Vivado 会自己重建,留在交付里纯属噪声。
#
# 工程名取项目文件夹名,不写死 —— 换项目直接复制 scripts/ 过去就行。

set SCRIPT_DIR [file dirname [file normalize [info script]]]
source [file join $SCRIPT_DIR .. config.tcl]

set PROJECT_NAME [file tail $PROJECT_DIR]
set REPORT_ROOT  [file join $PROJECT_DIR REPORT]
set PROJ_DIR     [file join $REPORT_ROOT $PROJECT_NAME]
set SRCS_DIR     [file join $PROJ_DIR ${PROJECT_NAME}.srcs]


# 按扩展名盘点目录里要交付的文件。目录不存在或一个都没匹配到都返回空表,
# 由调用方决定这算不算致命。
# 不用 glob 直接展开目录内容,是为了把"拷进去的"和"加进工程的"限定成同一批文件。
proc Collect-SourceFiles {directory patterns} {
    if {![file isdirectory $directory]} {
        return {}
    }
    set found {}
    foreach pattern $patterns {
        foreach candidate [lsort [glob -nocomplain [file join $directory $pattern]]] {
            if {[file isfile $candidate]} {
                lappend found $candidate
            }
        }
    }
    return $found
}

# 判断某个源文件里是否声明了指定模块。
# 存在的理由:Vivado 的 set_property top 不校验名字是否存在,写错了也静默通过、
# 退出码还是 0。而 config.tcl 的 TOP / TB_TOP 是复制到新项目时最容易忘记改的地方,
# 所以这里自己核一遍。
proc File-DeclaresModule {filePath moduleName} {
    set handle [open $filePath r]
    set content [read $handle]
    close $handle

    # 模式必须用花括号分片拼,不能写成 "\\mmodule\\s+$moduleName\\M":
    # Tcl 在双引号里碰见它不认识的转义序列(\m、\M)会把反斜杠吃掉,模式会退化成
    # mmodules+top_moduleM,结果连正确名字都匹配不上。花括号不做替换,反斜杠原样保留。
    set pattern {\mmodule\s+}
    append pattern $moduleName
    append pattern {\M}
    return [regexp $pattern $content]
}


# ===== 1/3 盘点并校验,全部通过才动手 =====

set rtl_files    [Collect-SourceFiles $RTL_DIR         {*.v *.sv}]
set tb_files     [Collect-SourceFiles $TESTBENCH_DIR   {*.v *.sv}]
set constr_files [Collect-SourceFiles $CONSTRAINTS_DIR {*.xdc}]
set ip_files     $IP_XCI_FILES

if {[llength $rtl_files] == 0} {
    error "No RTL source file (*.v, *.sv) found in $RTL_DIR"
}
if {[llength $constr_files] == 0} {
    error "No constraints file (*.xdc) found in $CONSTRAINTS_DIR"
}
if {[llength $IP_DEFS] > 0 && [llength $ip_files] == 0} {
    error "IP definitions exist but no .xci found under $IP_DIR; run scripts/build/ip.tcl first."
}
if {[llength $tb_files] == 0} {
    puts "    note: no testbench file (*.v, *.sv) in $TESTBENCH_DIR; sim_1 will be left empty"
}

set top_found 0
foreach source_file $rtl_files {
    if {[File-DeclaresModule $source_file $TOP]} {
        set top_found 1
        break
    }
}
if {!$top_found} {
    error "TOP '$TOP' (from config.tcl) is not declared as a module by any file in $RTL_DIR"
}

if {[llength $tb_files] > 0} {
    set tb_top_found 0
    foreach source_file $tb_files {
        if {[File-DeclaresModule $source_file $TB_TOP]} {
            set tb_top_found 1
            break
        }
    }
    if {!$tb_top_found} {
        error "TB_TOP '$TB_TOP' (from config.tcl) is not declared as a module by any file in $TESTBENCH_DIR"
    }
}


# ===== 2/3 建工程,把源文件放进对应的 fileset =====

file mkdir $PROJ_DIR

puts "==> Creating GUI project: $PROJ_DIR\\${PROJECT_NAME}.xpr"
create_project -force $PROJECT_NAME $PROJ_DIR -part $PART

foreach spec [list \
         [list $rtl_files    $RTL_DIR         sources_1] \
         [list $ip_files     $IP_DIR          sources_1] \
         [list $tb_files     $TESTBENCH_DIR   sim_1] \
         [list $constr_files $CONSTRAINTS_DIR constrs_1]] {
    lassign $spec files from_dir fileset
    if {[llength $files] == 0} {
        continue
    }

    set dest_dir [file join $SRCS_DIR $fileset new]
    file mkdir $dest_dir

    set placed {}
    foreach source_file $files {
        set target [file join $dest_dir [file tail $source_file]]
        file copy -force $source_file $target
        lappend placed $target
    }

    add_files -fileset $fileset -norecurse $placed
    puts "    $fileset <- $from_dir ([llength $placed] file(s))"
}

set_property top $TOP [get_filesets sources_1]
puts "    sources_1 top = $TOP"
update_compile_order -fileset sources_1

if {[llength $tb_files] > 0} {
    set_property top $TB_TOP [get_filesets sim_1]
    puts "    sim_1     top = $TB_TOP"
}

close_project


# ===== 3/3 清掉 Vivado 的空骨架目录 =====

foreach suffix {cache hw ip_user_files runs sim} {
    set skeleton [file join $PROJ_DIR ${PROJECT_NAME}.$suffix]
    if {[file exists $skeleton]} {
        file delete -force $skeleton
        puts "    removed skeleton: ${PROJECT_NAME}.$suffix"
    }
}

puts "GUI project ready: [file join $PROJ_DIR ${PROJECT_NAME}.xpr]"
