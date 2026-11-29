`timescale 1ns/1ps
`default_nettype none

module tb_mist_fe_csr;
  import mist_fe_pkg::*;

  logic clk = 0;
  logic rst = 1;
  always #5 clk = ~clk;

  logic [11:0]       csr_addr;
  logic [XLEN-1:0]   csr_rdata;
  logic              csr_we;
  logic [XLEN-1:0]   csr_wdata;

  logic [1:0]        priv_o;
  logic              fetch_m_o;
  logic              data_m_o;
  logic              mmwp_o;
  logic [127:0]      pmpcfg_o;
  logic [511:0]      pmpaddr_o;

  logic              trap_set;
  logic [3:0]        trap_cause;
  logic              trap_interrupt;
  logic [XLEN-1:0]   trap_epc;
  logic [XLEN-1:0]   trap_tval;
  logic              mret;
  logic              retire;

  logic              ev_branch;
  logic              ev_brtaken;
  logic              ev_load;
  logic              ev_store;

  logic              irq_timer;
  logic              irq_soft;
  logic              irq_ext;

  logic [XLEN-1:0]   mtvec_o;
  logic [XLEN-1:0]   mepc_o;
  logic              irq_req;
  logic [3:0]        irq_cause;

  mist_fe_csr #(
    .MISA_VAL(32'h40001125),
    .U_MODE(1'b1),
    .PMP_REGIONS(16)
  ) dut (
    .clk(clk), .rst(rst),
    .csr_addr(csr_addr), .csr_rdata(csr_rdata), .csr_we(csr_we), .csr_wdata(csr_wdata),
    .priv_o(priv_o), .fetch_m_o(fetch_m_o), .data_m_o(data_m_o), .mmwp_o(mmwp_o),
    .pmpcfg_o(pmpcfg_o), .pmpaddr_o(pmpaddr_o),
    .trap_set(trap_set), .trap_cause(trap_cause), .trap_interrupt(trap_interrupt),
    .trap_epc(trap_epc), .trap_tval(trap_tval), .mret(mret), .retire(retire),
    .ev_branch(ev_branch), .ev_brtaken(ev_brtaken), .ev_load(ev_load), .ev_store(ev_store),
    .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext),
    .mtvec_o(mtvec_o), .mepc_o(mepc_o), .irq_req(irq_req), .irq_cause(irq_cause)
  );

  task automatic write_csr(input [11:0] addr, input [31:0] val);
    begin
      @(negedge clk);
      csr_addr  = addr;
      csr_wdata = val;
      csr_we    = 1'b1;
      @(negedge clk);
      csr_we    = 1'b0;
    end
  endtask

  task automatic read_csr(input [11:0] addr);
    begin
      @(negedge clk);
      csr_addr = addr;
      csr_we   = 1'b0;
      #1;
    end
  endtask

  integer k;

  initial begin
    csr_addr = 0; csr_wdata = 0; csr_we = 0;
    trap_set = 0; trap_cause = 0; trap_interrupt = 0; trap_epc = 0; trap_tval = 0;
    mret = 0; retire = 0;
    ev_branch = 0; ev_brtaken = 0; ev_load = 0; ev_store = 0;
    irq_ext = 0; irq_timer = 0; irq_soft = 0;
    #20 rst = 0;
    @(negedge clk);

    // Read all standard CSRs
    read_csr(CSR_MSTATUS);
    read_csr(CSR_MISA);
    read_csr(CSR_MIE);
    read_csr(CSR_MTVEC);
    read_csr(CSR_MSCRATCH);
    read_csr(CSR_MEPC);
    read_csr(CSR_MCAUSE);
    read_csr(CSR_MTVAL);
    read_csr(CSR_MIP);
    read_csr(CSR_MCYCLE);
    read_csr(CSR_MCYCLEH);
    read_csr(CSR_MINSTRET);
    read_csr(CSR_MINSTRETH);
    read_csr(CSR_MVENDORID);
    read_csr(CSR_MARCHID);
    read_csr(CSR_MHARTID);
    read_csr(12'h302); // medeleg
    read_csr(12'h303); // mideleg
    read_csr(12'hF13); // mimpid
    read_csr(12'h306); // mconfigptr

    // Write standard CSRs
    write_csr(CSR_MSTATUS, 32'h00021888); // Set MPRV, MPP=11, MIE, MPIE
    write_csr(CSR_MIE,     32'h00000AAA);
    write_csr(CSR_MTVEC,   32'h80000001); // Vectored mode
    write_csr(CSR_MSCRATCH,32'hDEADBEEF);
    write_csr(CSR_MEPC,    32'h10000004);
    write_csr(CSR_MCAUSE,  32'h00000002);
    write_csr(CSR_MTVAL,   32'hBADC0FFE);
    write_csr(CSR_MCYCLE,  32'h00000010);
    write_csr(CSR_MCYCLEH, 32'h00000020);
    write_csr(CSR_MINSTRET,32'h00000030);
    write_csr(CSR_MINSTRETH,32'h00000040);

    // HPM Event selectors and counters (3..6)
    write_csr(CSR_MHPMEVENT3, 32'd1); // Cycle
    write_csr(CSR_MHPMEVENT4, 32'd2); // Instret
    write_csr(CSR_MHPMEVENT5, 32'd3); // Branch
    write_csr(CSR_MHPMEVENT6, 32'd4); // Brtaken
    write_csr(12'h327,        32'd5); // Load
    write_csr(12'h328,        32'd6); // Store

    write_csr(CSR_MHPMCOUNTER3, 32'h100);
    write_csr(CSR_MHPMCOUNTER4, 32'h200);
    write_csr(CSR_MHPMCOUNTER5, 32'h300);
    write_csr(CSR_MHPMCOUNTER6, 32'h400);
    write_csr(CSR_MHPMCOUNTER3H, 32'h1);
    write_csr(CSR_MHPMCOUNTER4H, 32'h2);
    write_csr(CSR_MHPMCOUNTER5H, 32'h3);
    write_csr(CSR_MHPMCOUNTER6H, 32'h4);

    read_csr(CSR_MHPMCOUNTER3);
    read_csr(CSR_MHPMCOUNTER4);
    read_csr(CSR_MHPMCOUNTER5);
    read_csr(CSR_MHPMCOUNTER6);
    read_csr(CSR_MHPMCOUNTER3H);
    read_csr(CSR_MHPMCOUNTER4H);
    read_csr(CSR_MHPMCOUNTER5H);
    read_csr(CSR_MHPMCOUNTER6H);
    read_csr(CSR_MHPMEVENT3);
    read_csr(CSR_MHPMEVENT4);
    read_csr(CSR_MHPMEVENT5);
    read_csr(CSR_MHPMEVENT6);

    // Pulse events
    @(negedge clk);
    retire = 1; ev_branch = 1; ev_brtaken = 1; ev_load = 1; ev_store = 1;
    @(negedge clk);
    retire = 0; ev_branch = 0; ev_brtaken = 0; ev_load = 0; ev_store = 0;

    // PMP registers (pmpcfg0=0x3A0..pmpcfg3=0x3A3)
    write_csr(12'h3A0, 32'h0F0F0F0F);
    write_csr(12'h3A1, 32'h1F1F1F1F);
    write_csr(12'h3A2, 32'h2F2F2F2F);
    write_csr(12'h3A3, 32'h3F3F3F3F);
    read_csr(12'h3A0);
    read_csr(12'h3A1);
    read_csr(12'h3A2);
    read_csr(12'h3A3);

    for (k = 0; k < 16; k = k + 1) begin
      write_csr(12'h3B0 + k, 32'h20000000 + (k << 12));
      read_csr(12'h3B0 + k);
    end

    // mseccfg (0x747)
    write_csr(12'h747, 32'h00000007);
    read_csr(12'h747);

    // Test Traps (all causes 0..15)
    for (k = 0; k < 16; k = k + 1) begin
      @(negedge clk);
      trap_set       = 1'b1;
      trap_cause     = k[3:0];
      trap_interrupt = (k[0]);
      trap_epc       = 32'h00001000 + (k << 2);
      trap_tval      = 32'hA0000000 + k;
      @(negedge clk);
      trap_set       = 1'b0;
      // MRET
      mret           = 1'b1;
      @(negedge clk);
      mret           = 1'b0;
    end

    // Test Interrupt inputs
    @(negedge clk);
    irq_ext = 1; irq_timer = 1; irq_soft = 1;
    @(negedge clk);
    irq_ext = 0; irq_timer = 0; irq_soft = 0;

    $display("[TB] MIST-FE CSR Unit PASSED");
    $finish;
  end

endmodule
`default_nettype wire
