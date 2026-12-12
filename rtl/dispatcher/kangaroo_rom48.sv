//============================================================================
//  kangaroo_rom48 - 48K dual-port ROM block (32K + 16K dpram_dc) for the dispatcher's graphics stores
//  Copyright (C) 2026 Rodimus
//
//  Port A reads and takes the index-0 load (a_we), port B reads. Addresses 0x0000-0xBFFF; same timing as one
//  dpram_dc (registered address, one clock to q).
//============================================================================

module kangaroo_rom48
(
    input  logic        clk,
    input  logic [15:0] a_addr,
    input  logic  [7:0] a_d,
    input  logic        a_we,
    output logic  [7:0] a_q,
    input  logic [15:0] b_addr,
    output logic  [7:0] b_q
);

wire [7:0] lo_a, lo_b, hi_a, hi_b;
reg        a_hi = 1'b0, b_hi = 1'b0;
always_ff @(posedge clk) begin a_hi <= a_addr[15]; b_hi <= b_addr[15]; end

dpram_dc #(.widthad_a(15)) lo
(
    .clock_a(clk), .address_a(a_addr[14:0]), .data_a(a_d), .wren_a(a_we & ~a_addr[15]), .q_a(lo_a),
    .clock_b(clk), .address_b(b_addr[14:0]), .data_b(8'd0), .wren_b(1'b0), .q_b(lo_b)
);
dpram_dc #(.widthad_a(14)) hi
(
    .clock_a(clk), .address_a(a_addr[13:0]), .data_a(a_d), .wren_a(a_we & a_addr[15]), .q_a(hi_a),
    .clock_b(clk), .address_b(b_addr[13:0]), .data_b(8'd0), .wren_b(1'b0), .q_b(hi_b)
);

assign a_q = a_hi ? hi_a : lo_a;
assign b_q = b_hi ? hi_b : lo_b;

endmodule
