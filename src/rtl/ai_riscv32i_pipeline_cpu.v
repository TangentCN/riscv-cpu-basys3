//====================================================================
//  文件    : riscv32i_pipeline_cpu.v
//  功能    : 五级流水线 RISC-V RV32I 处理器 (顶层模块 + 各子模块)
//
//  流水线结构 (经典五级) :
//     IF  (取指)  ->  ID  (译码)  ->  EX  (执行)  ->  MEM (访存)  ->  WB (写回)
//
//  已处理的数据相关问题 (Hazard) :
//   1. 数据转发 (Forwarding)   : EX/MEM 与 MEM/WB 的结果直接旁路回 EX 级
//   2. 加载-使用冒险 (Load-Use) : 检测到后插入一拍气泡 (stall)
//   3. 控制冒险 (Branch/Jump)  : 在 EX 级解析跳转, 刷掉 IF/ID 与 ID/EX 两级
//
//  支持的指令 (RV32I 基本整数指令集) :
//   - R 型  : add, sub, sll, slt, sltu, xor, srl, sra, or, and
//   - I 型  : addi, slti, sltiu, xori, ori, andi, slli, srli, srai
//   - 访存  : lb, lh, lw, lbu, lhu, sb, sh, sw
//   - 分支  : beq, bne, blt, bge, bltu, bgeu
//   - 跳转  : jal, jalr
//   - 立即数: lui, auipc
//
//  模块清单 :
//   [1] riscv32i_pipeline_cpu  顶层模块, 连接五级流水线
//   [2] program_counter        程序计数器 PC 寄存器
//   [3] instruction_memory     指令存储器 (只读, 内置测试程序)
//   [4] if_id_reg              IF/ID 级间寄存器
//   [5] register_file          寄存器堆 (32 个 32 位通用寄存器)
//   [6] immediate_generator    立即数生成器 (I/S/B/U/J 五种格式)
//   [7] control_unit           主控制单元 (译码产生控制信号)
//   [8] id_ex_reg              ID/EX 级间寄存器
//   [9] alu_control            ALU 控制单元 (由 ALUOp/funct3/funct7 译码)
//  [10] forwarding_unit        数据转发单元
//  [11] alu                    算术逻辑单元
//  [12] branch_unit            分支条件判断单元
//  [13] hazard_detection_unit  冒险检测单元 (加载-使用冲突)
//  [14] ex_mem_reg             EX/MEM 级间寄存器
//  [15] data_memory            数据存储器 (字节/半字/字读写)
//  [16] mem_wb_reg             MEM/WB 级间寄存器
//====================================================================
// 指令手动输入到instruction_memory模块
// 待改动：UART传输；结果上板显示
`timescale 1ns / 1ps


//====================================================================
// [1] 顶层模块 : 连接五级流水线的所有子模块
//====================================================================
module riscv32i_pipeline_cpu (
    input         clk,          // 时钟
    input         rst,          // 同步复位 (高有效)
    output [31:0] pc,           // 调试输出 : 当前程序计数器 (取指地址)
    output [31:0] instruction,  // 调试输出 : 当前取出的指令
    output [31:0] wb_data,      // 调试输出 : 写回数据
    output [ 4:0] wb_rd,        // 调试输出 : 写回目标寄存器号
    output        wb_reg_write  // 调试输出 : 写回使能
);

    // ---------------- 中间信号声明 ----------------
    wire        stall;          // 暂停信号 (加载-使用冒险)
    wire        flush;          // 冲刷信号 (分支/跳转成功)
    wire        pc_write;       // PC 写使能

    // ================= 取指级 IF =================
    wire [31:0] pc_plus_4 = pc + 32'd4;
    wire [31:0] next_pc;

    // [2] 程序计数器
    program_counter u_pc (
        .clk     (clk),
        .rst     (rst),
        .write_en(pc_write),
        .next_pc (next_pc),
        .pc      (pc)
    );

    // [3] 指令存储器
    wire [31:0] instr;
    instruction_memory u_imem (
        .addr (pc),
        .instr(instr)
    );
    assign instruction = instr;

    // [4] IF/ID 级间寄存器 (带暂停与冲刷)
    wire [31:0] if_id_pc;
    wire [31:0] if_id_instr;
    if_id_reg u_if_id (
        .clk(clk), .rst(rst),
        .stall(stall), .flush(flush),
        .pc_in(pc), .instr_in(instr),
        .pc_out(if_id_pc), .instr_out(if_id_instr)
    );

    // ================= 译码级 ID =================
    wire [4:0] if_id_rs1      = if_id_instr[19:15];
    wire [4:0] if_id_rs2      = if_id_instr[24:20];
    wire [4:0] if_id_rd       = if_id_instr[11:7];
    wire [2:0] if_id_funct3   = if_id_instr[14:12];
    wire       if_id_funct7_5 = if_id_instr[30];

    // [5] 寄存器堆
    wire [31:0] rd1, rd2;
    register_file u_rf (
        .clk(clk), .rst(rst),
        .rs1(if_id_rs1), .rs2(if_id_rs2),
        .rd(wb_rd), .wdata(wb_data), .reg_write(wb_reg_write),
        .rd1(rd1), .rd2(rd2)
    );

    // [6] 立即数生成器
    wire [31:0] imm;
    immediate_generator u_imm_gen (
        .instr(if_id_instr),
        .imm  (imm)
    );

    // [7] 主控制单元
    wire        id_reg_write, id_alu_src, id_mem_write, id_mem_read, id_mem_to_reg;
    wire        id_branch, id_jump, id_jalr, id_auipc, id_lui;
    wire [ 1:0] id_alu_op;
    wire        id_rs1_read, id_rs2_read;
    control_unit u_ctrl (
        .opcode    (if_id_instr[6:0]),
        .reg_write (id_reg_write),
        .alu_src   (id_alu_src),
        .mem_write (id_mem_write),
        .mem_read  (id_mem_read),
        .mem_to_reg(id_mem_to_reg),
        .branch    (id_branch),
        .jump      (id_jump),
        .jalr      (id_jalr),
        .auipc     (id_auipc),
        .lui       (id_lui),
        .alu_op    (id_alu_op),
        .rs1_read  (id_rs1_read),
        .rs2_read  (id_rs2_read)
    );

    // [8] ID/EX 级间寄存器 (带气泡/冲刷)
    wire [31:0] ex_pc, ex_rd1, ex_rd2, ex_imm;
    wire [ 2:0] ex_funct3;
    wire [ 4:0] ex_rs1, ex_rs2, ex_rd;
    wire        ex_funct7_5;
    wire        ex_reg_write, ex_mem_write, ex_mem_read, ex_mem_to_reg;
    wire        ex_branch, ex_jump, ex_jalr, ex_auipc, ex_lui, ex_alu_src;
    wire [ 1:0] ex_alu_op;

    id_ex_reg u_id_ex (
        .clk(clk), .rst(rst),
        .flush(flush | stall),
        .pc_in(if_id_pc), .rd1_in(rd1), .rd2_in(rd2), .imm_in(imm),
        .funct3_in(if_id_funct3), .funct7_5_in(if_id_funct7_5),
        .rs1_in(if_id_rs1), .rs2_in(if_id_rs2), .rd_in(if_id_rd),
        .reg_write_in(id_reg_write), .mem_write_in(id_mem_write),
        .mem_read_in(id_mem_read), .mem_to_reg_in(id_mem_to_reg),
        .branch_in(id_branch), .jump_in(id_jump), .jalr_in(id_jalr),
        .auipc_in(id_auipc), .lui_in(id_lui), .alu_src_in(id_alu_src),
        .alu_op_in(id_alu_op),
        .pc(ex_pc), .rd1(ex_rd1), .rd2(ex_rd2), .imm(ex_imm),
        .funct3(ex_funct3), .funct7_5(ex_funct7_5),
        .rs1(ex_rs1), .rs2(ex_rs2), .rd(ex_rd),
        .reg_write(ex_reg_write), .mem_write(ex_mem_write),
        .mem_read(ex_mem_read), .mem_to_reg(ex_mem_to_reg),
        .branch(ex_branch), .jump(ex_jump), .jalr(ex_jalr),
        .auipc(ex_auipc), .lui(ex_lui), .alu_src(ex_alu_src),
        .alu_op(ex_alu_op)
    );

    // ================= 执行级 EX =================
    // [10] 数据转发单元
    wire [1:0] forward_a, forward_b;
    forwarding_unit u_fwd (
        .id_ex_rs1       (ex_rs1),
        .id_ex_rs2       (ex_rs2),
        .ex_mem_rd       (ex_mem_rd),
        .mem_wb_rd       (wb_rd),
        .ex_mem_reg_write(ex_mem_reg_write),
        .mem_wb_reg_write(wb_reg_write),
        .forward_a       (forward_a),
        .forward_b       (forward_b)
    );

    // 操作数 A/B 选择 (含转发)
    wire [31:0] fwd_a = (forward_a == 2'b10) ? ex_mem_wb_value :
                        (forward_a == 2'b01) ? wb_data : ex_rd1;
    wire [31:0] fwd_b = (forward_b == 2'b10) ? ex_mem_wb_value :
                        (forward_b == 2'b01) ? wb_data : ex_rd2;

    wire [31:0] alu_a = (ex_auipc || ex_jump) ? ex_pc : fwd_a;
    wire [31:0] alu_b = ex_alu_src ? ex_imm : fwd_b;

    // [9] ALU 控制单元
    wire [3:0] alu_ctrl;
    alu_control u_alu_ctrl (
        .alu_op   (ex_alu_op),
        .funct3   (ex_funct3),
        .funct7_5 (ex_funct7_5),
        .alu_ctrl (alu_ctrl)
    );

    // [11] 算术逻辑单元
    wire [31:0] alu_raw;
    alu u_alu (
        .a     (alu_a),
        .b     (alu_b),
        .ctrl  (alu_ctrl),
        .result(alu_raw)
    );

    // lui 直接输出立即数; 否则输出 ALU 结果
    wire [31:0] ex_result    = ex_lui ? alu_b : alu_raw;
    // 跳转类指令写回的是 PC+4 (链接地址)
    wire [31:0] ex_pc_plus_4 = ex_pc + 32'd4;
    wire [31:0] ex_wb_value  = (ex_jump || ex_jalr) ? ex_pc_plus_4 : ex_result;

    // [12] 分支判断单元
    wire branch_taken;
    branch_unit u_branch (
        .funct3(ex_funct3),
        .a     (fwd_a),
        .b     (fwd_b),
        .taken (branch_taken)
    );
    wire do_branch = ex_branch && branch_taken;

    // 跳转目标地址
    wire [31:0] branch_target = ex_pc + ex_imm;              // B 型 / J 型
    wire [31:0] jump_target   = ex_pc + ex_imm;              // J 型
    wire [31:0] jalr_target   = (fwd_a + ex_imm) & ~32'h1;   // I 型 (最低位清零)

    assign flush = do_branch || ex_jump || ex_jalr;
    assign next_pc = do_branch ? branch_target :
                     ex_jump    ? jump_target   :
                     ex_jalr    ? jalr_target   :
                                  pc_plus_4;

    // [13] 冒险检测单元 (加载-使用)
    hazard_detection_unit u_hazard (
        .id_ex_mem_read(ex_mem_read),
        .id_ex_rd      (ex_rd),
        .if_id_rs1     (if_id_rs1),
        .if_id_rs2     (if_id_rs2),
        .if_id_rs1_read(id_rs1_read),
        .if_id_rs2_read(id_rs2_read),
        .stall         (stall)
    );

    // 冲刷时一定写 PC (写入跳转目标); 暂停时不写 PC
    assign pc_write = flush || ~stall;

    // [14] EX/MEM 级间寄存器
    wire        ex_mem_reg_write, ex_mem_mem_write, ex_mem_mem_read, ex_mem_mem_to_reg;
    wire [31:0] ex_mem_alu_result, ex_mem_wb_value, ex_mem_write_data;
    wire [ 2:0] ex_mem_funct3;
    wire [ 4:0] ex_mem_rd;

    ex_mem_reg u_ex_mem (
        .clk(clk), .rst(rst),
        .reg_write_in(ex_reg_write), .mem_write_in(ex_mem_write),
        .mem_read_in(ex_mem_read), .mem_to_reg_in(ex_mem_to_reg),
        .alu_result_in(ex_result), .wb_value_in(ex_wb_value),
        .write_data_in(fwd_b),
        .funct3_in(ex_funct3), .rd_in(ex_rd),
        .reg_write(ex_mem_reg_write), .mem_write(ex_mem_mem_write),
        .mem_read(ex_mem_mem_read), .mem_to_reg(ex_mem_mem_to_reg),
        .alu_result(ex_mem_alu_result), .wb_value(ex_mem_wb_value),
        .write_data(ex_mem_write_data),
        .funct3(ex_mem_funct3), .rd(ex_mem_rd)
    );

    // ================= 访存级 MEM =================
    // [15] 数据存储器
    wire [31:0] mem_rdata;
    data_memory u_dmem (
        .clk      (clk),
        .mem_write(ex_mem_mem_write),
        .mem_read (ex_mem_mem_read),
        .addr     (ex_mem_alu_result),
        .wdata    (ex_mem_write_data),
        .funct3   (ex_mem_funct3),
        .rdata    (mem_rdata)
    );

    // 写回数据选择 : 访存类取存储器数据, 其余取 ALU/跳转结果
    wire [31:0] mem_wb_data_in = ex_mem_mem_to_reg ? mem_rdata : ex_mem_wb_value;

    // [16] MEM/WB 级间寄存器
    mem_wb_reg u_mem_wb (
        .clk(clk), .rst(rst),
        .reg_write_in(ex_mem_reg_write),
        .wb_data_in(mem_wb_data_in),
        .rd_in(ex_mem_rd),
        .reg_write(wb_reg_write),
        .wb_data(wb_data),
        .rd(wb_rd)
    );

endmodule


//====================================================================
// [2] 程序计数器 PC 寄存器
//  功能 : 保存当前取指地址; 受写使能控制, 暂停时不更新, 跳转时载入新地址
//====================================================================
module program_counter (
    input         clk,
    input         rst,
    input         write_en,   // 写使能 (暂停时为 0)
    input  [31:0] next_pc,
    output reg [31:0] pc
);
    always @(posedge clk) begin
        if (rst)
            pc <= 32'd0;
        else if (write_en)
            pc <= next_pc;
    end
endmodule


//====================================================================
// [3] 指令存储器 (只读)
//  功能 : 按字地址读取 32 位指令; 内置一段自测程序 (仅用于仿真,
//          FPGA 综合时应替换为 $readmemh 初始化或 BRAM)
//====================================================================
module instruction_memory (
    input  [31:0] addr,
    output [31:0] instr
);
    reg [31:0] mem [0:255];
    integer i;

    initial begin
        // 默认填充 NOP (addi x0, x0, 0)
        for (i = 0; i < 256; i = i + 1) mem[i] = 32'h00000013;

        // ---------- 自测程序 ----------
        // 0 : x1 = 5
        mem[0]  = 32'h00500093;   // addi x1, x0, 5
        // 4 : x2 = 10
        mem[1]  = 32'h00A00113;   // addi x2, x0, 10
        // 8 : x3 = x1 + x2 = 15
        mem[2]  = 32'h002081B3;   // add  x3, x1, x2
        // 12: mem[0] = 15
        mem[3]  = 32'h00302023;   // sw   x3, 0(x0)
        // 16: x4 = mem[0] = 15
        mem[4]  = 32'h00002203;   // lw   x4, 0(x0)
        // 20: x5 = x4 + x4 = 30   (紧接 lw, 触发加载-使用暂停)
        mem[5]  = 32'h004202B3;   // add  x5, x4, x4
        // 24: x6 = 0
        mem[6]  = 32'h00000313;   // addi x6, x0, 0
        // 28: x6 = x6 + 1        (循环体)
        mem[7]  = 32'h00130313;   // addi x6, x6, 1
        // 32: 若 x6 != 15 则跳回 28 (触发数据转发与分支)
        mem[8]  = 32'hFE331EE3;   // bne  x6, x3, -4
        // 36: mem[4] = 30
        mem[9]  = 32'h00502223;   // sw   x5, 4(x0)
        // 40: 自跳转停机
        mem[10] = 32'h0000006F;   // jal  x0, 0
    end

    assign instr = mem[addr[9:2]];
endmodule


//====================================================================
// [4] IF/ID 级间寄存器
//  功能 : 寄存取指结果 (PC 与指令); 支持暂停(保持)与冲刷(置 NOP)
//====================================================================
module if_id_reg (
    input         clk,
    input         rst,
    input         stall,     // 暂停 : 保持原值
    input         flush,     // 冲刷 : 置为 NOP
    input  [31:0] pc_in,
    input  [31:0] instr_in,
    output reg [31:0] pc_out,
    output reg [31:0] instr_out
);
    always @(posedge clk) begin
        if (rst || flush) begin
            pc_out    <= 32'd0;
            instr_out <= 32'h00000013;   // NOP (addi x0, x0, 0)
        end else if (!stall) begin
            pc_out    <= pc_in;
            instr_out <= instr_in;
        end
        // stall 且非 flush : 保持原值不变
    end
endmodule


//====================================================================
// [5] 寄存器堆
//  功能 : 32 个 32 位通用寄存器; x0 恒为 0; 两读一写;
//         在时钟下降沿写回 (模拟"前半拍写、后半拍读", 解决 WB->ID 同拍相关)
//====================================================================
module register_file (
    input         clk,
    input         rst,
    input  [ 4:0] rs1,       // 读地址 1
    input  [ 4:0] rs2,       // 读地址 2
    input  [ 4:0] rd,        // 写地址
    input  [31:0] wdata,     // 写数据
    input         reg_write, // 写使能
    output [31:0] rd1,       // 读数据 1
    output [31:0] rd2        // 读数据 2
);
    reg [31:0] regs [0:31];
    integer i;

    // 组合读 : x0 恒为 0
    assign rd1 = (rs1 == 5'd0) ? 32'd0 : regs[rs1];
    assign rd2 = (rs2 == 5'd0) ? 32'd0 : regs[rs2];

    // 下降沿写 : 使本周期后半拍即可读到新值, 避免 WB 与 ID 同拍写后读冒险
    always @(negedge clk) begin
        if (rst) begin
            for (i = 0; i < 32; i = i + 1) regs[i] <= 32'd0;
        end else if (reg_write && rd != 5'd0) begin
            regs[rd] <= wdata;
        end
    end
endmodule


//====================================================================
// [6] 立即数生成器
//  功能 : 根据指令操作码把指令中的立即数字段扩展成 32 位
//         (支持 I/S/B/U/J 五种格式)
//====================================================================
module immediate_generator (
    input  [31:0] instr,
    output reg [31:0] imm
);
    always @(*) begin
        case (instr[6:0])
            // I 型 : op-imm / load / jalr
            7'b0010011, 7'b0000011, 7'b1100111:
                imm = {{20{instr[31]}}, instr[31:20]};
            // S 型 : store
            7'b0100011:
                imm = {{20{instr[31]}}, instr[31:25], instr[11:7]};
            // B 型 : branch
            7'b1100011:
                imm = {{19{instr[31]}}, instr[31], instr[7],
                       instr[30:25], instr[11:8], 1'b0};
            // U 型 : lui / auipc
            7'b0110111, 7'b0010111:
                imm = {instr[31:12], 12'b0};
            // J 型 : jal
            7'b1101111:
                imm = {{11{instr[31]}}, instr[31], instr[19:12],
                       instr[20], instr[30:21], 1'b0};
            default:
                imm = 32'b0;
        endcase
    end
endmodule


//====================================================================
// [7] 主控制单元
//  功能 : 根据操作码译码, 产生各级所需的控制信号
//====================================================================
module control_unit (
    input  [6:0] opcode,
    output reg   reg_write,   // 写回寄存器堆使能
    output reg   alu_src,     // ALU 操作数 B 选择 (0=寄存器, 1=立即数)
    output reg   mem_write,   // 数据存储器写使能
    output reg   mem_read,    // 数据存储器读使能
    output reg   mem_to_reg,  // 写回数据选择 (0=ALU, 1=存储器)
    output reg   branch,      // 条件分支指令
    output reg   jump,        // jal 指令
    output reg   jalr,        // jalr 指令
    output reg   auipc,       // auipc 指令
    output reg   lui,         // lui 指令
    output reg [1:0] alu_op,  // ALU 操作类型编码
    output reg   rs1_read,    // 本指令是否读 rs1 (用于冒险检测)
    output reg   rs2_read     // 本指令是否读 rs2 (用于冒险检测)
);
    // 操作码定义
    localparam [6:0] LUI    = 7'b0110111;
    localparam [6:0] AUIPC  = 7'b0010111;
    localparam [6:0] JAL    = 7'b1101111;
    localparam [6:0] JALR   = 7'b1100111;
    localparam [6:0] BRANCH = 7'b1100011;
    localparam [6:0] LOAD   = 7'b0000011;
    localparam [6:0] STORE  = 7'b0100011;
    localparam [6:0] OPIMM  = 7'b0010011;
    localparam [6:0] OP     = 7'b0110011;

    always @(*) begin
        // 默认值 (相当于 NOP)
        reg_write=0; alu_src=0; mem_write=0; mem_read=0; mem_to_reg=0;
        branch=0; jump=0; jalr=0; auipc=0; lui=0; alu_op=2'b00;
        rs1_read=0; rs2_read=0;

        case (opcode)
            LUI: begin
                lui=1; reg_write=1; alu_src=1;
            end
            AUIPC: begin
                auipc=1; reg_write=1; alu_src=1; alu_op=2'b01;
            end
            JAL: begin
                jump=1; reg_write=1; alu_src=1; alu_op=2'b01;
            end
            JALR: begin
                jalr=1; reg_write=1; alu_src=1; alu_op=2'b01; rs1_read=1;
            end
            BRANCH: begin
                branch=1; alu_op=2'b01; rs1_read=1; rs2_read=1;
            end
            LOAD: begin
                mem_read=1; reg_write=1; mem_to_reg=1;
                alu_src=1; alu_op=2'b01; rs1_read=1;
            end
            STORE: begin
                mem_write=1; alu_src=1; alu_op=2'b01; rs1_read=1; rs2_read=1;
            end
            OPIMM: begin
                reg_write=1; alu_src=1; alu_op=2'b10; rs1_read=1;
            end
            OP: begin
                reg_write=1; alu_op=2'b00; rs1_read=1; rs2_read=1;
            end
            default: begin
                // 系统/栅栏等指令在此视为 NOP (不产生任何写操作)
            end
        endcase
    end
endmodule


//====================================================================
// [8] ID/EX 级间寄存器
//  功能 : 寄存译码结果与读出的操作数; flush 有效时插入气泡(全部清零)
//====================================================================
module id_ex_reg (
    input         clk,
    input         rst,
    input         flush,      // 气泡使能 (暂停或冲刷时置 1)
    input  [31:0] pc_in, rd1_in, rd2_in, imm_in,
    input  [ 2:0] funct3_in,
    input         funct7_5_in,
    input  [ 4:0] rs1_in, rs2_in, rd_in,
    input         reg_write_in, mem_write_in, mem_read_in, mem_to_reg_in,
    input         branch_in, jump_in, jalr_in, auipc_in, lui_in, alu_src_in,
    input  [ 1:0] alu_op_in,

    output reg [31:0] pc, rd1, rd2, imm,
    output reg [ 2:0] funct3,
    output reg        funct7_5,
    output reg [ 4:0] rs1, rs2, rd,
    output reg        reg_write, mem_write, mem_read, mem_to_reg,
    output reg        branch, jump, jalr, auipc, lui, alu_src,
    output reg [ 1:0] alu_op
);
    always @(posedge clk) begin
        if (rst || flush) begin
            pc <= 0; rd1 <= 0; rd2 <= 0; imm <= 0;
            funct3 <= 0; funct7_5 <= 0;
            rs1 <= 0; rs2 <= 0; rd <= 0;
            reg_write <= 0; mem_write <= 0; mem_read <= 0; mem_to_reg <= 0;
            branch <= 0; jump <= 0; jalr <= 0; auipc <= 0; lui <= 0; alu_src <= 0;
            alu_op <= 0;
        end else begin
            pc <= pc_in; rd1 <= rd1_in; rd2 <= rd2_in; imm <= imm_in;
            funct3 <= funct3_in; funct7_5 <= funct7_5_in;
            rs1 <= rs1_in; rs2 <= rs2_in; rd <= rd_in;
            reg_write <= reg_write_in; mem_write <= mem_write_in;
            mem_read <= mem_read_in; mem_to_reg <= mem_to_reg_in;
            branch <= branch_in; jump <= jump_in; jalr <= jalr_in;
            auipc <= auipc_in; lui <= lui_in; alu_src <= alu_src_in;
            alu_op <= alu_op_in;
        end
    end
endmodule


//====================================================================
// [9] ALU 控制单元
//  功能 : 由 ALUOp、funct3、funct7[5] 译码出 4 位 ALU 操作码
//====================================================================
module alu_control (
    input  [1:0] alu_op,     // 00=R型  01=加(地址)  10=I型
    input  [2:0] funct3,
    input        funct7_5,   // funct7 第 5 位 (区分 sub/add, sra/srl)
    output reg [3:0] alu_ctrl
);
    localparam [3:0] ADD = 4'b0000, SUB = 4'b0001, SLL = 4'b0010,
                     SLT = 4'b0011, SLTU= 4'b0100, XOR = 4'b0101,
                     SRL = 4'b0110, SRA = 4'b0111, OR  = 4'b1000,
                     AND = 4'b1001;

    always @(*) begin
        case (alu_op)
            2'b00: begin   // R 型 : 由 funct3 + funct7 译码
                case (funct3)
                    3'b000: alu_ctrl = funct7_5 ? SUB : ADD;
                    3'b001: alu_ctrl = SLL;
                    3'b010: alu_ctrl = SLT;
                    3'b011: alu_ctrl = SLTU;
                    3'b100: alu_ctrl = XOR;
                    3'b101: alu_ctrl = funct7_5 ? SRA : SRL;
                    3'b110: alu_ctrl = OR;
                    3'b111: alu_ctrl = AND;
                    default: alu_ctrl = ADD;
                endcase
            end
            2'b01: begin   // 地址计算 (load/store/auipc/jal/jalr) : 恒为加法
                alu_ctrl = ADD;
            end
            2'b10: begin   // I 型 : 由 funct3 + funct7[5] 译码
                case (funct3)
                    3'b000: alu_ctrl = ADD;
                    3'b001: alu_ctrl = SLL;
                    3'b010: alu_ctrl = SLT;
                    3'b011: alu_ctrl = SLTU;
                    3'b100: alu_ctrl = XOR;
                    3'b101: alu_ctrl = funct7_5 ? SRA : SRL;
                    3'b110: alu_ctrl = OR;
                    3'b111: alu_ctrl = AND;
                    default: alu_ctrl = ADD;
                endcase
            end
            default: alu_ctrl = ADD;
        endcase
    end
endmodule


//====================================================================
// [10] 数据转发单元
//  功能 : 检测 EX 级操作数与后面级(EX/MEM、MEM/WB)写回寄存器是否冲突,
//         产生转发选择信号 (EX/MEM 优先于 MEM/WB)
//====================================================================
module forwarding_unit (
    input  [4:0] id_ex_rs1,        // EX 级 rs1
    input  [4:0] id_ex_rs2,        // EX 级 rs2
    input  [4:0] ex_mem_rd,        // MEM 级写回寄存器号
    input  [4:0] mem_wb_rd,        // WB 级写回寄存器号
    input        ex_mem_reg_write, // MEM 级是否写回
    input        mem_wb_reg_write, // WB 级是否写回
    output reg [1:0] forward_a,    // 00=无转发 10=EX/MEM 01=MEM/WB
    output reg [1:0] forward_b
);
    always @(*) begin
        // 操作数 A 的转发
        if (ex_mem_reg_write && ex_mem_rd != 5'd0 && ex_mem_rd == id_ex_rs1)
            forward_a = 2'b10;
        else if (mem_wb_reg_write && mem_wb_rd != 5'd0 && mem_wb_rd == id_ex_rs1)
            forward_a = 2'b01;
        else
            forward_a = 2'b00;

        // 操作数 B 的转发
        if (ex_mem_reg_write && ex_mem_rd != 5'd0 && ex_mem_rd == id_ex_rs2)
            forward_b = 2'b10;
        else if (mem_wb_reg_write && mem_wb_rd != 5'd0 && mem_wb_rd == id_ex_rs2)
            forward_b = 2'b01;
        else
            forward_b = 2'b00;
    end
endmodule


//====================================================================
// [11] 算术逻辑单元 ALU
//  功能 : 完成算术/逻辑/移位运算
//====================================================================
module alu (
    input  [31:0] a,
    input  [31:0] b,
    input  [ 3:0] ctrl,
    output reg [31:0] result
);
    wire [4:0] shamt = b[4:0];

    always @(*) begin
        case (ctrl)
            4'b0000: result = a + b;                              // ADD
            4'b0001: result = a - b;                              // SUB
            4'b0010: result = a << shamt;                         // SLL
            4'b0011: result = ($signed(a) < $signed(b)) ? 1 : 0;  // SLT
            4'b0100: result = (a < b) ? 1 : 0;                    // SLTU
            4'b0101: result = a ^ b;                              // XOR
            4'b0110: result = a >> shamt;                         // SRL
            4'b0111: result = $signed(a) >>> shamt;               // SRA
            4'b1000: result = a | b;                              // OR
            4'b1001: result = a & b;                              // AND
            default: result = a + b;
        endcase
    end
endmodule


//====================================================================
// [12] 分支判断单元
//  功能 : 根据 funct3 判断条件分支是否满足
//====================================================================
module branch_unit (
    input  [2:0] funct3,
    input  [31:0] a,
    input  [31:0] b,
    output reg    taken
);
    always @(*) begin
        case (funct3)
            3'b000: taken = (a == b);                      // beq
            3'b001: taken = (a != b);                      // bne
            3'b100: taken = ($signed(a) <  $signed(b));    // blt
            3'b101: taken = ($signed(a) >= $signed(b));    // bge
            3'b110: taken = (a <  b);                      // bltu
            3'b111: taken = (a >= b);                      // bgeu
            default: taken = 1'b0;
        endcase
    end
endmodule


//====================================================================
// [13] 冒险检测单元 (加载-使用)
//  功能 : 若 EX 级为 load 指令, 且 ID 级指令读取该 load 的目标寄存器,
//         则产生暂停信号, 插入一拍气泡
//====================================================================
module hazard_detection_unit (
    input        id_ex_mem_read,   // EX 级是否为 load
    input  [4:0] id_ex_rd,         // EX 级目标寄存器
    input  [4:0] if_id_rs1,        // ID 级 rs1
    input  [4:0] if_id_rs2,        // ID 级 rs2
    input        if_id_rs1_read,   // ID 级是否读 rs1
    input        if_id_rs2_read,   // ID 级是否读 rs2
    output       stall
);
    assign stall = id_ex_mem_read && (id_ex_rd != 5'd0) &&
                   ((if_id_rs1_read && (if_id_rs1 == id_ex_rd)) ||
                    (if_id_rs2_read && (if_id_rs2 == id_ex_rd)));
endmodule


//====================================================================
// [14] EX/MEM 级间寄存器
//  功能 : 寄存执行结果、访存地址、写数据与访存控制信号
//====================================================================
module ex_mem_reg (
    input         clk,
    input         rst,
    input         reg_write_in, mem_write_in, mem_read_in, mem_to_reg_in,
    input  [31:0] alu_result_in,   // 访存地址 (rs1 + imm)
    input  [31:0] wb_value_in,     // 写回候选值 (ALU 结果或 PC+4)
    input  [31:0] write_data_in,   // 存储数据 (转发后的 rs2)
    input  [ 2:0] funct3_in,
    input  [ 4:0] rd_in,

    output reg        reg_write, mem_write, mem_read, mem_to_reg,
    output reg [31:0] alu_result, wb_value, write_data,
    output reg [ 2:0] funct3,
    output reg [ 4:0] rd
);
    always @(posedge clk) begin
        if (rst) begin
            reg_write <= 0; mem_write <= 0; mem_read <= 0; mem_to_reg <= 0;
            alu_result <= 0; wb_value <= 0; write_data <= 0;
            funct3 <= 0; rd <= 0;
        end else begin
            reg_write <= reg_write_in; mem_write <= mem_write_in;
            mem_read <= mem_read_in; mem_to_reg <= mem_to_reg_in;
            alu_result <= alu_result_in; wb_value <= wb_value_in;
            write_data <= write_data_in;
            funct3 <= funct3_in; rd <= rd_in;
        end
    end
endmodule


//====================================================================
// [15] 数据存储器
//  功能 : 支持字节(lb/sb)、半字(lh/lhu/sh)、字(lw/sw)的读写
//====================================================================
module data_memory (
    input         clk,
    input         mem_write,
    input         mem_read,
    input  [31:0] addr,
    input  [31:0] wdata,
    input  [ 2:0] funct3,
    output reg [31:0] rdata
);
    reg [31:0] mem [0:255];
    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1) mem[i] = 32'h0;
    end

    // ---------- 写 (按字节/半字/字) ----------
    always @(posedge clk) begin
        if (mem_write) begin
            case (funct3)
                3'b000:   // sb
                    case (addr[1:0])
                        2'b00: mem[addr[9:2]][7:0]   <= wdata[7:0];
                        2'b01: mem[addr[9:2]][15:8]  <= wdata[7:0];
                        2'b10: mem[addr[9:2]][23:16] <= wdata[7:0];
                        2'b11: mem[addr[9:2]][31:24] <= wdata[7:0];
                    endcase
                3'b001:   // sh
                    if (addr[1]) mem[addr[9:2]][31:16] <= wdata[15:0];
                    else         mem[addr[9:2]][15:0]  <= wdata[15:0];
                3'b010:   // sw
                    mem[addr[9:2]] <= wdata;
                default: ;
            endcase
        end
    end

    // ---------- 读 (带符号/零扩展) ----------
    always @(*) begin
        case (funct3)
            3'b000:   // lb
                case (addr[1:0])
                    2'b00: rdata = {{24{mem[addr[9:2]][7]}},  mem[addr[9:2]][7:0]};
                    2'b01: rdata = {{24{mem[addr[9:2]][15]}}, mem[addr[9:2]][15:8]};
                    2'b10: rdata = {{24{mem[addr[9:2]][23]}}, mem[addr[9:2]][23:16]};
                    2'b11: rdata = {{24{mem[addr[9:2]][31]}}, mem[addr[9:2]][31:24]};
                endcase
            3'b001:   // lh
                if (addr[1]) rdata = {{16{mem[addr[9:2]][31]}}, mem[addr[9:2]][31:16]};
                else         rdata = {{16{mem[addr[9:2]][15]}}, mem[addr[9:2]][15:0]};
            3'b010:   // lw
                rdata = mem[addr[9:2]];
            3'b100:   // lbu
                case (addr[1:0])
                    2'b00: rdata = {24'h0, mem[addr[9:2]][7:0]};
                    2'b01: rdata = {24'h0, mem[addr[9:2]][15:8]};
                    2'b10: rdata = {24'h0, mem[addr[9:2]][23:16]};
                    2'b11: rdata = {24'h0, mem[addr[9:2]][31:24]};
                endcase
            3'b101:   // lhu
                if (addr[1]) rdata = {16'h0, mem[addr[9:2]][31:16]};
                else         rdata = {16'h0, mem[addr[9:2]][15:0]};
            default:
                rdata = 32'h0;
        endcase
    end
endmodule


//====================================================================
// [16] MEM/WB 级间寄存器
//  功能 : 寄存写回数据与写回寄存器号
//====================================================================
module mem_wb_reg (
    input         clk,
    input         rst,
    input         reg_write_in,
    input  [31:0] wb_data_in,
    input  [ 4:0] rd_in,
    output reg        reg_write,
    output reg [31:0] wb_data,
    output reg [ 4:0] rd
);
    always @(posedge clk) begin
        if (rst) begin
            reg_write <= 0; wb_data <= 0; rd <= 0;
        end else begin
            reg_write <= reg_write_in; wb_data <= wb_data_in; rd <= rd_in;
        end
    end
endmodule

