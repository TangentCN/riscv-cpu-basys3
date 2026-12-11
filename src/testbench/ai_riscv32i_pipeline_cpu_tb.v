//====================================================================
// 文件 : riscv32i_pipeline_cpu_tb.v
// 功能 : 五级流水线 RV32I CPU 测试平台
//
// 自测程序预期结果 :
//   x1 = 5, x2 = 10, x3 = 15, x4 = 15, x5 = 30, x6 = 15
//   mem[0] = 15, mem[1] (地址4) = 30
//====================================================================
`timescale 1ns / 1ps

module riscv32i_pipeline_cpu_tb;

    reg         clk = 0;
    reg         rst = 1;
    wire [31:0] pc;
    wire [31:0] instruction;
    wire [31:0] wb_data;
    wire [ 4:0] wb_rd;
    wire        wb_reg_write;

    // 被测模块
    riscv32i_pipeline_cpu uut (
        .clk         (clk),
        .rst         (rst),
        .pc          (pc),
        .instruction (instruction),
        .wb_data     (wb_data),
        .wb_rd       (wb_rd),
        .wb_reg_write(wb_reg_write)
    );

    // 时钟 : 周期 10ns
    always #5 clk = ~clk;

    // 打印写回过程
    always @(posedge clk) begin
        if (wb_reg_write && wb_rd != 5'd0)
            $display("[%0t] WB: x%0d <= %0d", $time, wb_rd, $signed(wb_data));
    end

    initial begin
        $dumpfile("riscv32i_pipeline_cpu.vcd");
        $dumpvars(0, riscv32i_pipeline_cpu_tb);

        rst = 1;
        #20 rst = 0;

        // 运行足够长时间 (程序 11 条指令 + 流水线填充 + 15 次循环 + 停机)
        #2000;

        // 检查结果
        $display("-------------------- 结果 --------------------");
        $display("x1 = %0d (期望 5)",  $signed(uut.u_rf.regs[1]));
        $display("x2 = %0d (期望 10)", $signed(uut.u_rf.regs[2]));
        $display("x3 = %0d (期望 15)", $signed(uut.u_rf.regs[3]));
        $display("x4 = %0d (期望 15)", $signed(uut.u_rf.regs[4]));
        $display("x5 = %0d (期望 30)", $signed(uut.u_rf.regs[5]));
        $display("x6 = %0d (期望 15)", $signed(uut.u_rf.regs[6]));
        $display("mem[0] = %0d (期望 15)", $signed(uut.u_dmem.mem[0]));
        $display("mem[1] = %0d (期望 30)", $signed(uut.u_dmem.mem[1]));

        // 自动判定
        if (uut.u_rf.regs[1] == 5  && uut.u_rf.regs[2] == 10 &&
            uut.u_rf.regs[3] == 15 && uut.u_rf.regs[4] == 15 &&
            uut.u_rf.regs[5] == 30 && uut.u_rf.regs[6] == 15 &&
            uut.u_dmem.mem[0] == 15 && uut.u_dmem.mem[1] == 30)
            $display(">>> 测试通过 <<<");
        else
            $display(">>> 测试失败 <<<");

        $finish;
    end

endmodule
