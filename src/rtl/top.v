// ===========================================================================
// 顶层模块占位
//
// 本文件要定义的模块名是 top_module，必须与 scripts/config.tcl 里的
//     set TOP top_module
// 一致。synth.tcl 用 synth_design -top $TOP 指定综合顶层，对不上就会在
// "Build: Synthesize" 这一步报 module not found。
//
// 改名时：模块名和 config.tcl 的 TOP 要一起改。
// 改文件名不要紧：config.tcl 用 glob 扫 src/rtl 下所有 .v / .sv，
//                 文件名随便起；新项目的 RTL 都放进 src/rtl 即可。
// ===========================================================================
