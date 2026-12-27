// ============================================================================
// mist_fe_core.sv — RV32IMF, MULTI-CYCLE core. "MIST-FE" is an autonomous
// floating-point embedded processor core: a deterministic FSM extended with the
// single-precision F extension: `mist_fe_fpu` for arithmetic, `mist_fe_fdivsqrt`
// for division and square root, a 32-entry f-register file and a local FCSR (frm/fflags).
//
//   FETCH -> EXEC -> { alu/branch/jump/store/csr/system/FP-move -> FETCH
//                      load/FLW -> LOAD -> FETCH
//                      muldiv   -> MD   -> FETCH
//                      FP arithmetic -> FP1 -> FP2 -> FETCH
//                      FDIV/FSQRT -> FDIV -> FETCH }
//
// FLW/FSW reuse the integer load/store datapath but source/sink the f-register
// file. Misaligned data accesses are completed in hardware as two beats
// (S_LOAD2 / S_STORE2), so they never trap; misaligned atomics do, and so does a
// jump or taken branch to a target with bit 1 set (IALIGN = 32).
// ============================================================================
`include "mist_fe_pkg.sv"

module mist_fe_core
  import mist_fe_pkg::*;
  import mist_fe_fpu_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   imem_addr,
  input  logic [XLEN-1:0]   imem_rdata,
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,
  input  logic              irq_timer,
  input  logic              irq_soft,
  input  logic              irq_ext,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  // ---- RISC-V external debug (tie haltreq / ar_valid = 0 if no DM) ---------
  input  logic              dbg_haltreq,
  input  logic              dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_ar_valid,
  input  logic              dbg_ar_write,
  input  logic              dbg_ar_csr,      // 1 = CSR, 0 = register (GPR/FPR)
  input  logic [11:0]       dbg_ar_regno,
  input  logic [XLEN-1:0]   dbg_ar_wdata,
  output logic [XLEN-1:0]   dbg_ar_rdata,
  output logic              dbg_ar_done
`ifdef RISCV_FORMAL
  ,
  // RISC-V Formal Interface (base RVFI — x-reg / control view; FP-reg writes are
  // an RVF extension channel, out of scope here). Sampled when rvfi_valid=1.
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata
`endif
);
  typedef enum logic [3:0] { S_FETCH, S_EXEC, S_LOAD, S_MD, S_FDIV, S_LOAD2, S_STORE2, S_HALTED,
                             S_AMO_LD, S_AMO_ST, S_FP1, S_FP2 } state_e;
  state_e state;

  // ---- debug-mode state (RISC-V external debug) ----------------------------
  logic            dbg_mode;        // 1 = halted in debug mode
  logic [XLEN-1:0] dpc;             // debug PC (0x7b1)
  logic [XLEN-1:0] dscratch0;       // 0x7b2
  logic            dcsr_ebreakm;    // dcsr.ebreakm (0x7b0[15])
  logic            dcsr_step;       // dcsr.step    (0x7b0[2])
  logic [2:0]      dcsr_cause;      // dcsr.cause   (0x7b0[8:6]): 1=ebreak,3=haltreq,4=step
  logic            dbg_ar_busy;     // an Access-Register op is being serviced
  logic            step_pending;    // resumed with step=1
  logic            step_seen;       // the single stepped instruction committed
  assign dbg_halted = (state == S_HALTED);
  // FPR vs GPR: abstract regno 0x1000-0x101f = GPR, 0x1020-0x103f = FPR (bit5)
  wire             dbg_is_fpr = !dbg_ar_csr && dbg_ar_regno[5];

  logic [XLEN-1:0] pc, instr;
  assign imem_addr = pc;

  // ---- instruction fields --------------------------------------------------
  wire [6:0]  opcode = instr[6:0];
  wire [2:0]  funct3 = instr[14:12];
  wire [6:0]  funct7 = instr[31:25];
  wire [4:0]  rs1    = instr[19:15];
  wire [4:0]  rs2    = instr[24:20];
  wire [4:0]  rs3    = instr[31:27];   // fused multiply-add third source
  wire [4:0]  rd     = instr[11:7];
  wire [4:0]  shamt_i   = instr[24:20];
  wire [11:0] sys_imm12 = instr[31:20];

  // immediate generator (shared leaf cell)
  logic [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j, id_imm;
  mist_fe_immgen u_imm (.instr(instr),
    .imm_i(imm_i), .imm_s(imm_s), .imm_b(imm_b), .imm_u(imm_u), .imm_j(imm_j));

  localparam logic [6:0] OP_LOADFP  = 7'b0000111;
  localparam logic [6:0] OP_STOREFP = 7'b0100111;
  localparam logic [6:0] OP_FP      = 7'b1010011;
  localparam logic [6:0] OP_MADD    = 7'b1000011;   // FMADD.S
  localparam logic [6:0] OP_MSUB    = 7'b1000111;   // FMSUB.S
  localparam logic [6:0] OP_NMSUB   = 7'b1001011;   // FNMSUB.S
  localparam logic [6:0] OP_NMADD   = 7'b1001111;   // FNMADD.S

  // ---- debug abstract-access port stealing ---------------------------------
  // While halted, a debug Access-Register op borrows the idle regfile ports.
  wire             dbg_do     = dbg_mode && dbg_ar_valid && !dbg_ar_busy;
  wire             dbg_gpr_we = dbg_do && dbg_ar_write && !dbg_ar_csr && !dbg_ar_regno[5];
  wire             dbg_fpr_we = dbg_do && dbg_ar_write && dbg_is_fpr;

  // ---- x-register file -----------------------------------------------------
  logic [XLEN-1:0] rdata1, rdata2;
  logic            rf_we;
  logic [XLEN-1:0] wb_value;
  wire  [4:0]      rf_ra1 = (dbg_mode && dbg_ar_valid && !dbg_ar_csr && !dbg_ar_regno[5])
                            ? dbg_ar_regno[4:0] : rs1;
  wire  [4:0]      rf_wa  = dbg_gpr_we ? dbg_ar_regno[4:0] : rd;
  wire  [XLEN-1:0] rf_wd  = dbg_gpr_we ? dbg_ar_wdata      : wb_value;
  wire             rf_we_eff = dbg_gpr_we | rf_we;
  mist_fe_regfile #(.WRITE_FIRST(0)) u_rf (
    .clk(clk), .ra1(rf_ra1), .ra2(rs2), .rd1(rdata1), .rd2(rdata2),
    .we(rf_we_eff), .wa(rf_wa), .wd(rf_wd)
  );

  // ---- f-register file -----------------------------------------------------
  logic [XLEN-1:0] frdata1, frdata2, frdata3;
  logic            ff_we;
  logic [XLEN-1:0] f_wb;
  wire  [4:0]      frf_ra1 = (dbg_mode && dbg_ar_valid && dbg_is_fpr)
                             ? dbg_ar_regno[4:0] : rs1;
  wire  [4:0]      frf_wa  = dbg_fpr_we ? dbg_ar_regno[4:0] : rd;
  wire  [XLEN-1:0] frf_wd  = dbg_fpr_we ? dbg_ar_wdata      : f_wb;
  wire             ff_we_eff = dbg_fpr_we | ff_we;
  mist_fe_fregfile u_frf (
    .clk(clk), .ra1(frf_ra1), .ra2(rs2), .ra3(rs3),
    .rd1(frdata1), .rd2(frdata2), .rd3(frdata3),
    .we(ff_we_eff), .wa(frf_wa), .wd(frf_wd)
  );

  // ---- decode --------------------------------------------------------------
  alu_op_e   d_alu_op;  br_op_e  d_br_op;  md_op_e d_md_op;  wb_sel_e d_wb_sel;
  logic d_use_pc, d_use_imm, d_reg_we, d_mem_re, d_mem_we, d_mem_unsigned;
  logic [1:0] d_mem_width;
  logic d_is_branch, d_is_jal, d_is_jalr, d_is_md, d_is_csr;
  logic d_is_ecall, d_is_ebreak, d_is_mret, d_illegal, d_uses_rs2;
  // FP decode
  logic       d_is_fp, d_is_flw, d_is_fsw;
  logic       d_fp_wb_f, d_fp_wb_x, d_fp_use_xrs1, d_fp_rawmv;
  logic [4:0] d_fp_op;
  logic       d_is_fds, d_fds_sqrt;   // iterative FDIV.S / FSQRT.S
  logic       d_fp_has_rm;            // funct3 encodes a rounding mode (rounding ops only)

  always_comb begin
    d_alu_op=ALU_ADD; d_br_op=BR_NONE; d_md_op=MD_MUL; d_wb_sel=WB_ALU;
    d_use_pc=0; d_use_imm=1; d_reg_we=0; d_mem_re=0; d_mem_we=0;
    d_mem_width=2'd2; d_mem_unsigned=0; d_is_branch=0; d_is_jal=0; d_is_jalr=0;
    d_is_md=0; d_is_csr=0; d_is_ecall=0; d_is_ebreak=0; d_is_mret=0;
    d_illegal=0; d_uses_rs2=0; id_imm=imm_i;
    d_is_fp=0; d_is_flw=0; d_is_fsw=0; d_fp_wb_f=0; d_fp_wb_x=0;
    d_fp_use_xrs1=0; d_fp_rawmv=0; d_fp_op=FSGNJ;                // moves: an operation without flags
    d_is_fds=0; d_fds_sqrt=0;
    d_fp_has_rm=0;
    unique case (opcode)
      OP_LUI:   begin d_alu_op=ALU_PASS_B; id_imm=imm_u; d_reg_we=1; end
      OP_AUIPC: begin d_alu_op=ALU_ADD; d_use_pc=1; id_imm=imm_u; d_reg_we=1; end
      OP_JAL:   begin d_is_jal=1; d_wb_sel=WB_PC4; d_reg_we=1; id_imm=imm_j; end
      OP_JALR:  begin d_is_jalr=1; d_wb_sel=WB_PC4; d_reg_we=1; id_imm=imm_i;
                      if (funct3!=3'b000) d_illegal=1; end
      OP_BRANCH: begin
        d_is_branch=1; id_imm=imm_b; d_uses_rs2=1;
        unique case (funct3)
          3'b000:d_br_op=BR_EQ; 3'b001:d_br_op=BR_NE; 3'b100:d_br_op=BR_LT;
          3'b101:d_br_op=BR_GE; 3'b110:d_br_op=BR_LTU; 3'b111:d_br_op=BR_GEU;
          default:d_illegal=1;
        endcase
      end
      OP_LOAD: begin
        d_mem_re=1; d_reg_we=1; d_wb_sel=WB_MEM; id_imm=imm_i; d_alu_op=ALU_ADD;
        unique case (funct3)
          3'b000:begin d_mem_width=2'd0; d_mem_unsigned=0; end
          3'b001:begin d_mem_width=2'd1; d_mem_unsigned=0; end
          3'b010:begin d_mem_width=2'd2; d_mem_unsigned=0; end
          3'b100:begin d_mem_width=2'd0; d_mem_unsigned=1; end
          3'b101:begin d_mem_width=2'd1; d_mem_unsigned=1; end
          default:d_illegal=1;
        endcase
      end
      OP_STORE: begin
        d_mem_we=1; id_imm=imm_s; d_alu_op=ALU_ADD; d_uses_rs2=1;
        unique case (funct3)
          3'b000:d_mem_width=2'd0; 3'b001:d_mem_width=2'd1; 3'b010:d_mem_width=2'd2;
          default:d_illegal=1;
        endcase
      end
      OP_LOADFP: begin   // FLW
        if (funct3==3'b010) begin
          d_mem_re=1; d_is_flw=1; id_imm=imm_i; d_alu_op=ALU_ADD; d_mem_width=2'd2;
        end else d_illegal=1;
      end
      OP_STOREFP: begin  // FSW
        if (funct3==3'b010) begin
          d_mem_we=1; d_is_fsw=1; id_imm=imm_s; d_alu_op=ALU_ADD; d_mem_width=2'd2;
        end else d_illegal=1;
      end
      // fused multiply-add family (funct2 = instr[26:25] = 00 -> single). rs3 =
      // instr[31:27] reads the f-regfile's 3rd port.
      OP_MADD:  begin d_is_fp=1; d_fp_wb_f=1; d_fp_op=FMADD;  d_fp_has_rm=1; if (instr[26:25]!=2'b00) d_illegal=1; end
      OP_MSUB:  begin d_is_fp=1; d_fp_wb_f=1; d_fp_op=FMSUB;  d_fp_has_rm=1; if (instr[26:25]!=2'b00) d_illegal=1; end
      OP_NMSUB: begin d_is_fp=1; d_fp_wb_f=1; d_fp_op=FNMSUB; d_fp_has_rm=1; if (instr[26:25]!=2'b00) d_illegal=1; end
      OP_NMADD: begin d_is_fp=1; d_fp_wb_f=1; d_fp_op=FNMADD; d_fp_has_rm=1; if (instr[26:25]!=2'b00) d_illegal=1; end
      OP_FP: begin
        d_is_fp=1;
        unique case (funct7)
          7'b0000000: begin d_fp_op=FADD;  d_fp_wb_f=1; d_fp_has_rm=1; end
          7'b0000100: begin d_fp_op=FSUB;  d_fp_wb_f=1; d_fp_has_rm=1; end
          7'b0001000: begin d_fp_op=FMUL;  d_fp_wb_f=1; d_fp_has_rm=1; end
          7'b0001100: begin d_fp_op=FDIV;  d_fp_wb_f=1; d_is_fds=1; d_fp_has_rm=1; end
          7'b0101100: begin d_fp_op=FSQRT; d_fp_wb_f=1; d_is_fds=1; d_fds_sqrt=1; d_fp_has_rm=1; if (rs2!=5'd0) d_illegal=1; end
          7'b0010000: begin d_fp_wb_f=1;   // FSGNJ[N/X].S
            unique case (funct3)
              3'b000:d_fp_op=FSGNJ; 3'b001:d_fp_op=FSGNJN; 3'b010:d_fp_op=FSGNJX;
              default:d_illegal=1;
            endcase end
          7'b0010100: begin d_fp_wb_f=1;   // FMIN/FMAX.S
            unique case (funct3)
              3'b000:d_fp_op=FMIN; 3'b001:d_fp_op=FMAX; default:d_illegal=1;
            endcase end
          7'b1100000: begin d_fp_wb_x=1; d_reg_we=1; d_fp_has_rm=1;   // FCVT.W.S / FCVT.WU.S
            unique case (rs2)
              5'd0:d_fp_op=FCVT_WS; 5'd1:d_fp_op=FCVT_WUS; default:d_illegal=1;
            endcase end
          7'b1101000: begin d_fp_wb_f=1; d_fp_use_xrs1=1; d_fp_has_rm=1;  // FCVT.S.W / FCVT.S.WU
            unique case (rs2)
              5'd0:d_fp_op=FCVT_SW; 5'd1:d_fp_op=FCVT_SWU; default:d_illegal=1;
            endcase end
          7'b1110000: begin d_fp_wb_x=1; d_reg_we=1;   // FMV.X.W / FCLASS.S
            unique case (funct3)
              3'b000:begin d_fp_rawmv=1; if (rs2!=5'd0) d_illegal=1; end            // FMV.X.W: x = frs1 bits
              3'b001:begin d_fp_op=FCLASS; if (rs2!=5'd0) d_illegal=1; end          // FCLASS.S
              default:d_illegal=1;
            endcase end
          7'b1111000: begin d_fp_wb_f=1; d_fp_use_xrs1=1; d_fp_rawmv=1;
                            if (funct3!=3'b000 || rs2!=5'd0) d_illegal=1; end  // FMV.W.X: f = xrs1 bits
          7'b1010000: begin d_fp_wb_x=1; d_reg_we=1;   // FEQ/FLT/FLE.S
            unique case (funct3)
              3'b010:d_fp_op=FEQ; 3'b001:d_fp_op=FLT; 3'b000:d_fp_op=FLE;
              default:d_illegal=1;
            endcase end
          default: d_illegal=1;
        endcase
      end
      OP_OPIMM: begin
        d_reg_we=1; id_imm=imm_i;
        unique case (funct3)
          3'b000:d_alu_op=ALU_ADD; 3'b010:d_alu_op=ALU_SLT; 3'b011:d_alu_op=ALU_SLTU;
          3'b100:d_alu_op=ALU_XOR; 3'b110:d_alu_op=ALU_OR;  3'b111:d_alu_op=ALU_AND;
          3'b001:begin d_alu_op=ALU_SLL; if(funct7!=0)d_illegal=1; id_imm={27'b0,shamt_i}; end
          3'b101:begin id_imm={27'b0,shamt_i};
                       if(funct7==7'b0000000)d_alu_op=ALU_SRL;
                       else if(funct7==7'b0100000)d_alu_op=ALU_SRA;
                       else d_illegal=1; end
          default:d_illegal=1;
        endcase
      end
      OP_OP: begin
        d_reg_we=1; d_use_imm=0; d_uses_rs2=1;
        if (funct7==7'b0000001) begin
          d_is_md=1; d_wb_sel=WB_MD;
          unique case (funct3)
            3'b000:d_md_op=MD_MUL; 3'b001:d_md_op=MD_MULH; 3'b010:d_md_op=MD_MULHSU;
            3'b011:d_md_op=MD_MULHU; 3'b100:d_md_op=MD_DIV; 3'b101:d_md_op=MD_DIVU;
            3'b110:d_md_op=MD_REM; 3'b111:d_md_op=MD_REMU; default:d_illegal=1;
          endcase
        end else begin
          unique case (funct3)
            3'b000:d_alu_op=alu_op_e'((funct7==7'b0100000)?ALU_SUB:ALU_ADD);
            3'b001:d_alu_op=ALU_SLL; 3'b010:d_alu_op=ALU_SLT; 3'b011:d_alu_op=ALU_SLTU;
            3'b100:d_alu_op=ALU_XOR;
            3'b101:d_alu_op=alu_op_e'((funct7==7'b0100000)?ALU_SRA:ALU_SRL);
            3'b110:d_alu_op=ALU_OR; 3'b111:d_alu_op=ALU_AND; default:d_illegal=1;
          endcase
          if (funct7!=7'b0000000 && !(funct7==7'b0100000 && (funct3==3'b000 || funct3==3'b101))) d_illegal=1;
        end
      end
      OP_SYSTEM: begin
        if (funct3==3'b000) begin
          unique case (sys_imm12)
            12'h000:d_is_ecall=1; 12'h001:d_is_ebreak=1; 12'h302:d_is_mret=1;
            12'h105:;                                    // WFI: completes at once
            default:d_illegal=1;
          endcase
          if (rs1!=5'd0 || rd!=5'd0) begin d_illegal=1; d_is_ecall=0; d_is_ebreak=0; d_is_mret=0; end
        end else if (funct3==3'b100) d_illegal=1;
        else begin d_is_csr=1; d_reg_we=1; d_wb_sel=WB_CSR; end
      end
      OP_FENCE: if (funct3[2:1]!=2'b00) d_illegal=1;      // FENCE and FENCE.I need no action here
      default: d_illegal=1;
    endcase
  end

  // ---- integer datapath ----------------------------------------------------
  wire [XLEN-1:0] alu_a = d_use_pc  ? pc     : rdata1;
  wire [XLEN-1:0] alu_b = d_use_imm ? id_imm : rdata2;
  logic [XLEN-1:0] alu_y;
  mist_fe_alu u_alu (.op(d_alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

  logic br_taken;
  mist_fe_branch u_br (.br_op(d_br_op), .a(rdata1), .b(rdata2), .taken(br_taken));

  logic md_busy, md_done; logic [XLEN-1:0] md_result;
  mist_fe_muldiv u_md (
    .clk(clk), .rst(rst), .start(state==S_EXEC && d_is_md),
    .op(d_md_op), .a(rdata1), .b(rdata2),
    .busy(md_busy), .done(md_done), .result(md_result)
  );

  // ---- rounding-mode resolution (RV32F) ------------------------------------
  // instr[14:12] is the static rm; 111 = DYN -> use frm CSR. Reserved modes
  // (101/110, or DYN with a reserved frm) make a rounding op illegal.
  wire [2:0] inst_rm = funct3;
  wire [2:0] eff_rm  = (inst_rm==3'b111) ? frm : inst_rm;
  wire fp_rm_illegal = d_fp_has_rm &&
                       ((eff_rm==3'b101) | (eff_rm==3'b110) | (eff_rm==3'b111));

  // ---- FPU -----------------------------------------------------------------
  wire [XLEN-1:0] fpu_a = d_fp_use_xrs1 ? rdata1 : frdata1;
  wire [XLEN-1:0] fpu_y;
  wire [4:0]      fpu_flags;
  mist_fe_fpu u_fpu (                   // FDIV/FSQRT handled by the iterative unit
    .clk(clk), .op_i(fpu_op_e'(d_fp_op)), .rm_i(eff_rm), .a_i(fpu_a), .b_i(frdata2), .c_i(frdata3), .y(fpu_y), .flags(fpu_flags)
  );

  wire d_is_fpu = d_is_fp && !d_is_fds && !d_fp_rawmv;   // three cycles: S_EXEC, S_FP1, S_FP2

  // ---- iterative FDIV.S / FSQRT.S (multi-cycle, synthesizable) --------------
  wire         fds_busy, fds_done;
  wire [XLEN-1:0] fds_y;
  wire [4:0]   fds_flags;
  mist_fe_fdivsqrt u_fds (
    .clk(clk), .rst(rst),
    .start(state==S_EXEC && d_is_fds && !ex_trap),
    .is_sqrt(d_fds_sqrt), .rm(eff_rm), .a(frdata1), .b(frdata2),
    .busy(fds_busy), .done(fds_done), .y(fds_y), .flags(fds_flags)
  );

  // ---- CSR + local FCSR ----------------------------------------------------
  wire  [1:0]      csr_fn = funct3[1:0];
  wire             csr_imm_mode = funct3[2];
  wire  [XLEN-1:0] csr_src = csr_imm_mode ? {27'b0, rs1} : rdata1;
  logic [XLEN-1:0] csr_rdata;        // from mist_fe_csr
  logic            csr_exists, fs_off;
  logic [XLEN-1:0] csr_rdata_eff;    // muxes fcsr regs over mist_fe_csr
  logic [XLEN-1:0] csr_wval;

  logic [4:0] fflags; logic [2:0] frm;
  wire is_fcsr_addr = (sys_imm12==12'h001)||(sys_imm12==12'h002)||(sys_imm12==12'h003);
  always_comb unique case (sys_imm12)
    12'h001: csr_rdata_eff = {27'b0, fflags};
    12'h002: csr_rdata_eff = {29'b0, frm};
    12'h003: csr_rdata_eff = {24'b0, frm, fflags};
    default: csr_rdata_eff = csr_rdata;
  endcase
  always_comb unique case (csr_fn)
    2'b01:  csr_wval = csr_src;
    2'b10:  csr_wval = csr_rdata_eff |  csr_src;
    2'b11:  csr_wval = csr_rdata_eff & ~csr_src;
    default: csr_wval = csr_rdata_eff;
  endcase
  wire csr_do_write = d_is_csr && !((csr_fn != 2'b01) && (rs1==5'd0));

  // ---- debug CSR access (dpc/dcsr/dscratch0 + fcsr are local; rest via file) --
  wire dbg_csr_local = (dbg_ar_regno==12'h7b0)||(dbg_ar_regno==12'h7b1)||(dbg_ar_regno==12'h7b2)||
                       (dbg_ar_regno==12'h001)||(dbg_ar_regno==12'h002)||(dbg_ar_regno==12'h003);
  wire dbg_csr_we    = dbg_do && dbg_ar_write && dbg_ar_csr && !dbg_csr_local;
  wire [11:0]      csr_addr_eff  = dbg_mode ? dbg_ar_regno : sys_imm12;
  // dcsr: xdebugver=4, ebreakm, cause[8:6], step, prv=M(3)
  wire [XLEN-1:0]  dcsr_val = {4'd4, 12'd0, dcsr_ebreakm, 6'd0,
                               dcsr_cause, 3'd0, dcsr_step, 2'b11};
  assign dbg_ar_rdata = dbg_is_fpr           ? frdata1    :  // FPR (frf_ra1 = regno)
                        !dbg_ar_csr          ? rdata1     :  // GPR (rf_ra1 = regno)
                        (dbg_ar_regno==12'h7b0) ? dcsr_val :
                        (dbg_ar_regno==12'h7b1) ? dpc      :
                        (dbg_ar_regno==12'h7b2) ? dscratch0:
                        (dbg_ar_regno==12'h001) ? {27'b0, fflags}      :
                        (dbg_ar_regno==12'h002) ? {29'b0, frm}         :
                        (dbg_ar_regno==12'h003) ? {24'b0, frm, fflags} :
                        csr_rdata;                              // CSR (addr = regno)

  // EBREAK enters debug mode instead of trapping when dcsr.ebreakm is set.
  wire ebreak_to_debug = (state==S_EXEC) && d_is_ebreak && dcsr_ebreakm && !dbg_mode;

  // ---- RV32 'A' (atomics) inline decode + read-modify-write datapath --------
  // AMO opcode 0101111, funct3=010 (word). funct5 = instr[31:27]. Address = rs1
  // (word-aligned). S_AMO_LD reads M[rs1] into amo_t; S_AMO_ST writes op(amo_t,rs2)
  // and rd gets the original amo_t. LR arms a reservation; SC stores iff it matches.
  wire        is_amo     = (opcode==7'b0101111) && (funct3==3'b010);
  wire [4:0]  amo_f5     = instr[31:27];
  wire        is_lr      = is_amo && (amo_f5==5'b00010);   // LR.W
  wire        is_sc      = is_amo && (amo_f5==5'b00011);   // SC.W
  wire        is_amo_rmw = is_amo && !is_lr && !is_sc;      // AMO<op>.W
  wire        amo_valid  = is_amo &&
      ((amo_f5==5'b00010 && rs2==5'd0) ||                   // LR.W (rs2 must be 0)
       (amo_f5==5'b00011) || (amo_f5==5'b00001) ||          // SC / SWAP
       (amo_f5==5'b00000) || (amo_f5==5'b00100) ||          // ADD / XOR
       (amo_f5==5'b01100) || (amo_f5==5'b01000) ||          // AND / OR
       (amo_f5==5'b10000) || (amo_f5==5'b10100) ||          // MIN / MAX
       (amo_f5==5'b11000) || (amo_f5==5'b11100));           // MINU / MAXU
  logic [XLEN-1:0] amo_t;                                   // captured original word (= rd)
  logic [XLEN-1:0] amo_res;                                 // op(amo_t, rs2) to store back
  always_comb unique case (amo_f5)
    5'b00001: amo_res = rdata2;                                              // SWAP
    5'b00000: amo_res = amo_t + rdata2;                                      // ADD
    5'b00100: amo_res = amo_t ^ rdata2;                                      // XOR
    5'b01100: amo_res = amo_t & rdata2;                                      // AND
    5'b01000: amo_res = amo_t | rdata2;                                      // OR
    5'b10000: amo_res = ($signed(amo_t) < $signed(rdata2)) ? amo_t : rdata2; // MIN
    5'b10100: amo_res = ($signed(amo_t) > $signed(rdata2)) ? amo_t : rdata2; // MAX
    5'b11000: amo_res = (amo_t < rdata2) ? amo_t : rdata2;                   // MINU
    5'b11100: amo_res = (amo_t > rdata2) ? amo_t : rdata2;                   // MAXU
    default:  amo_res = rdata2;
  endcase
  logic            resv_valid;
  logic [XLEN-1:0] resv_addr;
  wire             sc_ok = resv_valid && (resv_addr == {rdata1[XLEN-1:2],2'b00});
  // an AMO that touches memory (LR / AMO<op> / SC-success) runs its beats; an SC
  // that fails its reservation resolves in S_EXEC with no memory access (rd=1).
  wire             amo_mem_ex = (state==S_EXEC) && amo_valid && !ex_trap &&
                                (is_lr || is_amo_rmw || (is_sc && sc_ok));
  wire [31:0]      amo_wdata  = is_sc ? rdata2 : amo_res;

  // a valid AMO is flagged illegal by the base decoder (unknown opcode) — undo it
  // CSR access: the CSR must exist, and one with address bits 11:10 = 11 is read-only.
  // With mstatus.FS = Off, FP instructions and accesses to fcsr are illegal.
  wire csr_illegal = d_is_csr && (!(csr_exists || is_fcsr_addr) || (csr_do_write && (&sys_imm12[11:10])) ||
                                  (is_fcsr_addr && fs_off));
  wire illegal_i = (d_illegal && !amo_valid) | fp_rm_illegal | csr_illegal |
                   ((d_is_fp | d_is_flw | d_is_fsw) & fs_off);
  // LR, SC and AMO need a word-aligned address
  wire amo_mis = amo_valid && (rdata1[1:0] != 2'b00);
  // IALIGN = 32 (no C extension): a jump/branch to a target whose bit 1 is set
  // raises instruction-address-misaligned on the control-transfer instruction
  // itself, before rd is written (JALR already masks bit 0).
  wire [XLEN-1:0] jalr_t    = (rdata1 + id_imm) & ~32'd1;
  wire [XLEN-1:0] cf_target = d_is_jalr ? jalr_t : (pc + id_imm);
  wire            cf_taken  = d_is_jal | d_is_jalr | (d_is_branch & br_taken);
  wire            misfetch  = cf_taken & cf_target[1];
  wire ex_trap = (state==S_EXEC) && (illegal_i | amo_mis | misfetch | d_is_ecall | (d_is_ebreak & ~dcsr_ebreakm));
  wire [3:0] ex_cause = illegal_i ? CAUSE_ILLEGAL :
                        amo_mis   ? (is_lr ? 4'd4 : 4'd6) :
                        misfetch  ? CAUSE_MISFETCH :
                        d_is_ecall ? CAUSE_ECALL_M : CAUSE_BREAKPOINT;
  logic [XLEN-1:0] mtvec_w, mepc_w;
  logic [XLEN-1:0] seq_next;
  wire             irq_req;
  wire [3:0]       irq_cause;

  wire commit = (state==S_EXEC && !d_mem_re && !d_is_md && !d_mem_we && !d_is_fds
                              && !d_is_fpu && !amo_mem_ex) ||         // (SC-fail commits here, rd=1)
                ex_trap ||                               // a trap ends any instruction in EXEC
                (state==S_EXEC && d_mem_we && !mis) ||   // aligned store commits in EXEC
                (state==S_LOAD && !mis) ||               // aligned load commits in LOAD
                (state==S_LOAD2) ||
                (state==S_STORE2) ||
                (state==S_MD && md_done) ||
                (state==S_FDIV && fds_done) ||
                (state==S_FP2) ||
                (state==S_AMO_LD && is_lr) ||            // LR.W: load-only
                (state==S_AMO_ST);                        // AMO<op> / SC-success

  wire take_irq = commit && irq_req && !ex_trap && !d_is_mret && !d_is_csr;

  mist_fe_csr #(.FPU(1'b1), .MISA_VAL((32'b01<<30)|(1<<8)|(1<<12)|(1<<5)|(1<<0))) u_csr (  // RV32IMAF
    .clk(clk), .rst(rst),
    .csr_addr(csr_addr_eff), .csr_rdata(csr_rdata), .csr_exists(csr_exists),
    .fs_dirty(fs_dirty), .fs_off(fs_off),
    .csr_we(dbg_mode ? dbg_csr_we
                     : (commit && csr_do_write && !ex_trap && !is_fcsr_addr)),
    .csr_wdata(dbg_mode ? dbg_ar_wdata : csr_wval),
    .trap_set((commit && ex_trap) || take_irq),
    .trap_cause(ex_trap ? ex_cause : irq_cause),
    .trap_interrupt(take_irq),
    .trap_epc(ex_trap ? pc : seq_next),
    .trap_tval(illegal_i ? instr : amo_mis ? rdata1 : misfetch ? cf_target : 32'b0),
    .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext),
    .mret(commit && d_is_mret), .retire(commit && !ex_trap),
    .mtvec_o(mtvec_w), .mepc_o(mepc_w),
    .irq_req(irq_req), .irq_cause(irq_cause)
  );

  // the f registers or fcsr change: mstatus.FS becomes Dirty
  wire [4:0] fp_flags = (state==S_FDIV) ? fds_flags : fpu_flags;
  wire fs_dirty = commit && !ex_trap && (ff_we || (csr_do_write && is_fcsr_addr) ||
                                         (d_is_fp && (|(fp_flags & ~fflags))));
  // FCSR update: a debug write wins, then an explicit csrw, else FP ops accrue.
  wire dbg_fcsr_we = dbg_do && dbg_ar_write && dbg_ar_csr;
  always_ff @(posedge clk) begin
    if (rst) begin fflags <= 5'd0; frm <= 3'd0; end
    else if (dbg_fcsr_we && dbg_ar_regno==12'h001) fflags <= dbg_ar_wdata[4:0];
    else if (dbg_fcsr_we && dbg_ar_regno==12'h002) frm    <= dbg_ar_wdata[2:0];
    else if (dbg_fcsr_we && dbg_ar_regno==12'h003) begin
      fflags <= dbg_ar_wdata[4:0]; frm <= dbg_ar_wdata[7:5];
    end
    else if (commit && csr_do_write && !ex_trap && sys_imm12==12'h001) fflags <= csr_wval[4:0];
    else if (commit && csr_do_write && !ex_trap && sys_imm12==12'h002) frm    <= csr_wval[2:0];
    else if (commit && csr_do_write && !ex_trap && sys_imm12==12'h003) begin
      fflags <= csr_wval[4:0]; frm <= csr_wval[7:5];
    end
    else if (commit && d_is_fp && !ex_trap)
      fflags <= fflags | fp_flags;
  end

  // ---- memory ports (unified shift path; misaligned = two beats) -----------
  wire [1:0] aoff = alu_y[1:0];
  // a misaligned access crosses a word boundary: word at off!=0, or half at off=3
  wire mis = (d_mem_width==2'd2 && aoff!=2'b00) || (d_mem_width==2'd1 && aoff==2'b11);
  wire is_store_ex = (state==S_EXEC) && d_mem_we && !ex_trap;
  logic [31:0] ld_w0;                       // first word captured for a misaligned load

  wire amo_mem = (state==S_AMO_LD) || (state==S_AMO_ST);
  assign dmem_addr = amo_mem ? {rdata1[XLEN-1:2],2'b00}
                   : (state==S_LOAD2 || state==S_STORE2)
                       ? ({alu_y[XLEN-1:2],2'b00} + 32'd4) : {alu_y[XLEN-1:2],2'b00};
  assign dmem_re   = (state==S_LOAD) || (state==S_LOAD2) || (state==S_AMO_LD);
  assign dmem_we   = is_store_ex || (state==S_STORE2) || (state==S_AMO_ST);

  // store data: FSW sources the f-register file
  wire [XLEN-1:0] st_src = d_is_fsw ? frdata2 : rdata2;
  wire [31:0] st_val = (d_mem_width==2'd0) ? {24'b0, st_src[7:0]} :
                       (d_mem_width==2'd1) ? {16'b0, st_src[15:0]} : st_src;
  wire [63:0] st_sh  = {32'b0, st_val} << {aoff, 3'b000};
  wire [7:0]  be8    = (((d_mem_width==2'd0)?8'h01:(d_mem_width==2'd1)?8'h03:8'h0F)) << aoff;
  assign dmem_be     = (state==S_AMO_ST) ? 4'b1111 :
                       (state==S_STORE2) ? be8[7:4] : (is_store_ex ? be8[3:0] : 4'b0000);
  assign dmem_wdata  = (state==S_AMO_ST) ? amo_wdata :
                       (state==S_STORE2) ? st_sh[63:32] : st_sh[31:0];

  // load assembly: {word1,word0} >> aoff*8, then width-extract
  wire [63:0] ld_comb = (state==S_LOAD2) ? {dmem_rdata, ld_w0} : {32'b0, dmem_rdata};
  wire [63:0] ld_sh   = ld_comb >> {aoff, 3'b000};
  wire [7:0]  lb = ld_sh[7:0]; wire [15:0] lh = ld_sh[15:0]; wire [31:0] lw = ld_sh[31:0];
  wire [XLEN-1:0] load_data =
      (d_mem_width==2'd0) ? (d_mem_unsigned ? {24'b0,lb} : {{24{lb[7]}},lb}) :
      (d_mem_width==2'd1) ? (d_mem_unsigned ? {16'b0,lh} : {{16{lh[15]}},lh}) : lw;

  // ---- x writeback ---------------------------------------------------------
  always_comb begin
    if      (state==S_AMO_LD)  wb_value = dmem_rdata;                 // LR.W: loaded word
    else if (state==S_AMO_ST)  wb_value = is_sc ? 32'd0 : amo_t;      // SC ok=0 / AMO<op>=orig
    else if (state==S_EXEC && is_sc) wb_value = 32'd1;                // SC fail -> 1
    else if (state==S_LOAD || state==S_LOAD2) wb_value = load_data;  // integer load (not FLW)
    else if (state==S_MD)     wb_value = md_result;
    else if (d_fp_wb_x)       wb_value = d_fp_rawmv ? frdata1 : fpu_y;  // FMV.X.W / cmp / cvt / class
    else unique case (d_wb_sel)
      WB_PC4 : wb_value = pc + 32'd4;
      WB_CSR : wb_value = csr_rdata_eff;
      WB_MD  : wb_value = md_result;
      default: wb_value = alu_y;
    endcase
  end
  assign rf_we = commit && (d_reg_we || amo_valid) && !ex_trap && (rd != 5'd0);

  // ---- f writeback ---------------------------------------------------------
  always_comb begin
    if (state==S_LOAD || state==S_LOAD2) f_wb = load_data;  // FLW (2nd beat if misaligned)
    else if (state==S_FDIV)     f_wb = fds_y;         // iterative FDIV/FSQRT
    else if (d_fp_rawmv)        f_wb = rdata1;        // FMV.W.X
    else                        f_wb = fpu_y;         // arith / FCVT.S.W
  end
  assign ff_we = commit && !ex_trap &&
                 ((state==S_EXEC && d_fp_wb_f && !d_is_fds && !d_is_fpu) ||
                  (state==S_FP2 && d_fp_wb_f) ||
                  (state==S_FDIV) ||
                  ((state==S_LOAD || state==S_LOAD2) && d_is_flw));

  // ---- next PC -------------------------------------------------------------
  always_comb begin
    seq_next = pc + 32'd4;
    if (commit) begin
      if      (ex_trap)                 seq_next = mtvec_w;
      else if (d_is_mret)               seq_next = mepc_w;
      else if (d_is_jal)                seq_next = pc + id_imm;
      else if (d_is_jalr)               seq_next = jalr_t;
      else if (d_is_branch && br_taken) seq_next = pc + id_imm;
    end
  end
  wire [XLEN-1:0] next_pc = take_irq ? mtvec_w : seq_next;

  // ---- FSM -----------------------------------------------------------------
  always_ff @(posedge clk) begin
    if (rst) begin
      state <= S_FETCH;
      pc    <= RESET_PC;
      instr <= 32'h0000_0013;
      dbg_mode <= 1'b0; dpc <= '0; dscratch0 <= '0;
      dcsr_ebreakm <= 1'b0; dcsr_step <= 1'b0; dcsr_cause <= 3'd0;
      dbg_ar_busy <= 1'b0; dbg_ar_done <= 1'b0;
      step_pending <= 1'b0; step_seen <= 1'b0;
      resv_valid <= 1'b0;
    end else begin
      // ---- debug Access-Register servicing (while halted) ------------------
      dbg_ar_done <= 1'b0;
      if (dbg_do) begin
        dbg_ar_busy <= 1'b1;
        dbg_ar_done <= 1'b1;
        if (dbg_ar_write && dbg_ar_csr) unique case (dbg_ar_regno)
          12'h7b0: begin dcsr_ebreakm <= dbg_ar_wdata[15]; dcsr_step <= dbg_ar_wdata[2]; end
          12'h7b1: dpc       <= dbg_ar_wdata;
          12'h7b2: dscratch0 <= dbg_ar_wdata;
          default: ;
        endcase
      end
      if (!dbg_ar_valid) dbg_ar_busy <= 1'b0;
      // record that the single stepped instruction has retired
      if (commit && !dbg_mode && step_pending) step_seen <= 1'b1;

      unique case (state)
        S_FETCH: begin
          if (dbg_haltreq && !dbg_mode) begin            // external halt request
            dpc <= pc; dcsr_cause <= 3'd3; dbg_mode <= 1'b1; state <= S_HALTED;
          end else if (step_pending && step_seen) begin  // single-step complete
            dpc <= pc; dcsr_cause <= 3'd4; dbg_mode <= 1'b1; state <= S_HALTED;
            step_pending <= 1'b0; step_seen <= 1'b0;
          end else begin
            instr <= imem_rdata; state <= S_EXEC;
          end
        end
        S_EXEC: begin
          if      (ebreak_to_debug) begin                // EBREAK with dcsr.ebreakm
            dpc <= pc; dcsr_cause <= 3'd1; dbg_mode <= 1'b1; state <= S_HALTED;
          end
          else if (amo_mem_ex)                  state <= S_AMO_LD;  // LR/AMO<op>/SC-ok: RMW
          else if (d_mem_re && !ex_trap)        state <= S_LOAD;
          else if (d_is_md  && !ex_trap)        state <= S_MD;
          else if (d_is_fds && !ex_trap)        state <= S_FDIV;
          else if (d_is_fpu && !ex_trap)        state <= S_FP1;
          else if (d_mem_we && !ex_trap && mis) state <= S_STORE2;  // misaligned store: 2nd beat
          else begin
            // SC-fail / plain store / trap all drop any live reservation
            if (amo_valid && is_sc)                     resv_valid <= 1'b0;
            else if (d_mem_we && !ex_trap)              resv_valid <= 1'b0;
            else if (commit && (ex_trap || take_irq))   resv_valid <= 1'b0;
            pc <= next_pc; state <= S_FETCH;                        // ALU/branch/aligned store
          end
        end
        S_LOAD: begin
          if (mis) begin ld_w0 <= dmem_rdata; state <= S_LOAD2; end // capture beat0, fetch beat1
          else     begin pc <= next_pc; state <= S_FETCH; end
        end
        S_LOAD2:  begin pc <= next_pc; state <= S_FETCH; end
        S_STORE2: begin pc <= next_pc; state <= S_FETCH; end
        S_AMO_LD: begin
          amo_t <= dmem_rdata;                                     // capture the original word
          if (is_lr) begin                                         // LR.W: arm reservation, done
            resv_valid <= 1'b1; resv_addr <= {rdata1[XLEN-1:2],2'b00};
            pc <= next_pc; state <= S_FETCH;
          end else state <= S_AMO_ST;                              // AMO<op> / SC-ok: write beat
        end
        S_AMO_ST: begin
          if (is_sc) resv_valid <= 1'b0;                           // SC-success consumes it
          pc <= next_pc; state <= S_FETCH;
        end
        S_MD:   if (md_done)  begin pc <= next_pc; state <= S_FETCH; end
        S_FP1:  state <= S_FP2;
        S_FP2:  begin pc <= next_pc; state <= S_FETCH; end
        S_FDIV: if (fds_done) begin pc <= next_pc; state <= S_FETCH; end
        S_HALTED: if (dbg_resumereq) begin               // resume from debug mode
          dbg_mode <= 1'b0; pc <= dpc; state <= S_FETCH;
          step_pending <= dcsr_step; step_seen <= 1'b0;
        end
        default: state <= S_FETCH;
      endcase
    end
  end

  // ---- retire trace --------------------------------------------------------
  assign retire_valid  = commit;
  assign retire_pc     = pc;
  assign retire_instr  = instr;
  assign retire_rd_we  = rf_we;
  assign retire_rd     = rd;
  assign retire_rd_val = wb_value;

  // ---- RISC-V Formal Interface --------------------------------------------
`ifdef RISCV_FORMAL
  logic [63:0] rvfi_order_r;
  logic        rvfi_intr_r;      // next retire is the first instr of a handler
  always_ff @(posedge clk) begin
    if (rst) begin
      rvfi_order_r <= 64'd0; rvfi_intr_r <= 1'b0;
    end else if (commit) begin
      rvfi_order_r <= rvfi_order_r + 64'd1;
      rvfi_intr_r  <= ex_trap | take_irq;
    end
  end
  assign rvfi_valid     = commit;
  assign rvfi_order     = rvfi_order_r;
  assign rvfi_insn      = instr;
  assign rvfi_trap      = ex_trap;
  assign rvfi_halt      = 1'b0;
  assign rvfi_intr      = rvfi_intr_r;
  assign rvfi_mode      = 2'b11;              // M-mode only
  assign rvfi_ixl       = 2'b01;              // XLEN = 32
  assign rvfi_rs1_addr  = rs1;
  assign rvfi_rs2_addr  = d_uses_rs2 ? rs2 : 5'd0;
  assign rvfi_rs1_rdata = rdata1;
  assign rvfi_rs2_rdata = d_uses_rs2 ? rdata2 : 32'd0;
  assign rvfi_rd_addr   = rf_we ? rd : 5'd0;      // x-reg writes only
  assign rvfi_rd_wdata  = rf_we ? wb_value : 32'd0;
  assign rvfi_pc_rdata  = pc;
  assign rvfi_pc_wdata  = next_pc;
  assign rvfi_mem_addr  = {alu_y[XLEN-1:2], 2'b00};
  assign rvfi_mem_rmask = d_mem_re ? be8[3:0] : 4'd0;
  assign rvfi_mem_wmask = d_mem_we ? dmem_be  : 4'd0;
  assign rvfi_mem_rdata = dmem_rdata;
  assign rvfi_mem_wdata = dmem_wdata;
`endif
endmodule
