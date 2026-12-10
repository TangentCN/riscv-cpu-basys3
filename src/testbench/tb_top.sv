// ===========================================================================
// 测试平台占位
//
// 本文件要定义的模块名是 tb_top_module，必须与 scripts/config.tcl 里的
//     set TB_TOP tb_top_module
// 一致。sim.tcl 用 xelab ... $TB_TOP 指定仿真顶层，对不上就会在
// "Simulation: Run Simulation" 这一步报错。
//
// 改名时：模块名和 config.tcl 的 TB_TOP 要一起改。
// 改文件名时：config.tcl 的 TB_FILE 要同步改成新路径 —— sim.tcl 直接拿
//             TB_FILE 去 xvlog，文件不存在会当场报错。
// ===========================================================================
