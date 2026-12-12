//============================================================================
//  markham_board - Sun Electronics Markham / Strength & Skill / BanBam board for the Kangaroo core
//  Copyright (C) 2026 Rodimus
//  Based on MAME markham.cpp (Uki, BSD-3-Clause)
//
//  Based on MAME ikki.cpp (Uki, BSD-3-Clause)
//
//  Two Z80s at 4 MHz (20 MHz / 5), two SN76496, 8x8 tilemap with per-row scroll, 40 16x16 sprites, MB8841 protection
//  MCU (banbam / pettanp). Ikki / Farmers Rebellion: 2048 tiles, per-column scroll / mask PROM, 512 16x32 sprites
//  with punch-through. Everything runs on clk (10 MHz): CPU / PSG clock enables 4 of every 10 clocks, pixel = 5 MHz.
//  The board drives the dispatcher's pools: z80_0 main, z80_1 sub, mb88_0, sn_0 / sn_1, the packed ROM store (port A
//  main CPU, port B sub CPU), gfx_a (sprites, both ports), gfx_b (tiles, both ports), prot / mcu ROMs, the colour
//  PROMs, and RAM blocks pr 0 work RAM (B = hiscore), pr 1 videoram, pr 2 spriteram, pr 3 shared RAM, pr 4 line buffer,
//  pr 5-7 spriteram mirrors (the sprite scanner reads all 4 bytes of an entry per clock).
//  flags2: [0] MB8841 fitted, [2] Strength & Skill memory map (strnskil / guiness / banbam / pettanp), [3] Ikki map
//  (ikki / farmer); neither = Markham.
//============================================================================

module markham_board
(
    input  logic        clk,
    input  logic        reset,              // active low
    input  logic        pause,
    input  logic  [7:0] flags2,
    input  logic [47:0] in_ports,           // DSW1, DSW2, P1, P2, SYSTEM, -
    input  logic        crt_flip,
    input  logic  [3:0] h_center,
    input  logic  [2:0] v_center,

    output logic  [7:0] video_r, video_g, video_b,
    output logic        video_hsync, video_vsync, video_hblank, video_vblank,
    output logic        ce_pix,
    output logic signed [15:0] sound,

    input  logic [15:0] hs_address,
    input  logic  [7:0] hs_data_in,
    output logic  [7:0] hs_data_out,
    input  logic        hs_write,
    input  logic        hs_access,          // hiscore.v is reading / writing RAM (CPUs paused)

    output chip_pool_pkg::z80r_i_t     z80_0_i,
    input  chip_pool_pkg::z80r_o_t     z80_0_o,
    output chip_pool_pkg::z80r_i_t     z80_1_i,
    input  chip_pool_pkg::z80r_o_t     z80_1_o,
    output chip_pool_pkg::mb88_i_t     mb88_0_i,
    input  chip_pool_pkg::mb88_o_t     mb88_0_o,
    output chip_pool_pkg::sn76489_i_t  sn_0_i,
    input  chip_pool_pkg::sn76489_o_t  sn_0_o,
    output chip_pool_pkg::sn76489_i_t  sn_1_i,
    input  chip_pool_pkg::sn76489_o_t  sn_1_o,

    output logic [15:0] rom_a_a,            // packed store port A: maincpu at 0x0000
    input  logic  [7:0] rom_a_d,
    output logic [15:0] rom_b_a,            // packed store port B: subcpu at 0xA000
    input  logic  [7:0] rom_b_d,
    output logic [15:0] spr_a_a, spr_b_a,   // gfx_a: sprite planes 0x0000 / 0x2000 / 0x4000
    input  logic  [7:0] spr_a_d, spr_b_d,
    output logic [15:0] til_a_a, til_b_a,   // gfx_b: tile planes 0x0000 / 0x2000 / 0x4000
    input  logic  [7:0] til_a_d, til_b_d,
    output logic [11:0] prot_a,
    input  logic  [7:0] prot_d,
    output logic [10:0] mcu_a,
    input  logic  [7:0] mcu_d,
    output logic  [9:0] lut_a_a, lut_b_a,   // colour lookup PROM: 0x000 sprites, 0x200 tiles
    input  logic  [7:0] lut_a_d, lut_b_d,
    output logic  [7:0] pal_a,              // R / G / B PROMs
    input  logic  [7:0] pal_r, pal_g, pal_b,
    output logic  [8:0] scr_a,              // scroll control PROM (S&S, per line) / video attribute PROM (Ikki, A + B)
    input  logic  [7:0] scr_d,
    output logic  [8:0] scr_b_a,
    input  logic  [7:0] scr_b_d,

    output ram_pool_pkg::pram_i_t [8:0] pr_i,
    input  ram_pool_pkg::pram_o_t [8:0] pr_o
);

wire ss  = flags2[2];                       // Strength & Skill map
wire ik  = flags2[3];                       // Ikki map
wire ssk = ss | ik;                         // the maps Strength & Skill and Ikki share (ROM to 9FFF, shared RAM C800, sub)
wire mcu = flags2[0];

wire [7:0] dsw1 = in_ports[7:0], dsw2 = in_ports[15:8], p1 = in_ports[23:16], p2 = in_ports[31:24];
wire [7:0] sys_in = in_ports[39:32];

/////////////////////////////  clock enables  /////////////////////////////

reg [3:0] c10 = 4'd0;                       // 10 clocks = 20 MHz / 2: CPU 4 MHz at 0 / 3 / 5 / 8, pixel at even
always_ff @(posedge clk) c10 <= (c10 == 4'd9) ? 4'd0 : c10 + 4'd1;
wire ce4  = (c10 == 4'd0) | (c10 == 4'd3) | (c10 == 4'd5) | (c10 == 4'd8);
wire ce2  = (c10 == 4'd0) | (c10 == 4'd5);
wire c0   = ~c10[0];                        // pixel step: C0 (even), C1 (odd)
assign ce_pix = c0;

reg [3:0] c15 = 4'd0;                       // MB8841: 4 MHz / 6 = one machine cycle every 15 clocks
always_ff @(posedge clk) c15 <= (c15 == 4'd14) ? 4'd0 : c15 + 4'd1;

/////////////////////////////  video timing  /////////////////////////////

reg [8:0] hcnt = 9'd0, vcnt = 9'd0;         // 320 x 262 at 5 MHz; visible x 8-247, y 16-239
always_ff @(posedge clk) if (~c0) begin
    hcnt <= (hcnt == 9'd319) ? 9'd0 : hcnt + 9'd1;
    if (hcnt == 9'd319) vcnt <= (vcnt == 9'd261) ? 9'd0 : vcnt + 9'd1;
end
wire line_start = c0 & (hcnt == 9'd0);

reg game_flip = 1'b0;
wire flip = game_flip ^ crt_flip;

wire [8:0] hs_start = 9'd264 + {{5{h_center[3]}}, h_center};
wire [8:0] vs_start = 9'd244 + {{6{v_center[2]}}, v_center};
wire hblank = (hcnt < 9'd8) | (hcnt >= 9'd248);
wire vblank = (vcnt < 9'd16) | (vcnt >= 9'd240);
assign video_hblank = hblank, video_vblank = vblank;
assign video_hsync  = (hcnt >= hs_start) & (hcnt < hs_start + 9'd24);
assign video_vsync  = (vcnt >= vs_start) & (vcnt < vs_start + 9'd3);

/////////////////////////////  main CPU  /////////////////////////////

wire [15:0] ma = z80_0_o.a;
wire m_mreq = ~z80_0_o.mreq_n & z80_0_o.rfsh_n, m_rd = ~z80_0_o.rd_n, m_wr = ~z80_0_o.wr_n;
wire m_rom  = m_mreq & (ssk ? (ma < 16'hA000) : (ma < 16'h6000));
wire m_work = m_mreq & (ma[15:11] == 5'b11000);                         // C000-C7FF
wire m_spr  = m_mreq & ~ssk & (ma[15:11] == 5'b11001);                  // C800-CFFF (Markham)
wire m_vram = m_mreq & (ma[15:11] == 5'b11010);                         // D000-D7FF
wire m_shr  = m_mreq & (ssk ? (ma[15:11] == 5'b11001) : (ma[15:11] == 5'b11011));
wire m_io   = m_mreq & (ss ? (ma[15:4] == 12'hD80) : (ma[15:4] == 12'hE00));

reg  [7:0] xscroll0 = 8'd0, xscroll1 = 8'd0;
reg  [2:0] scroll_ctrl = 3'd0;
reg        irq_source = 1'b0;
reg  [7:0] mcu_latch = 8'd0;
reg        mcu_run = 1'b1;
wire [7:0] prot_r;

always_ff @(posedge clk) begin
    if (!reset) begin
        xscroll0 <= 8'd0; xscroll1 <= 8'd0; scroll_ctrl <= 3'd0; game_flip <= 1'b0; mcu_latch <= 8'd0; mcu_run <= 1'b1;
    end else if (m_io & m_wr) begin
        if (ss) case (ma[3:0])
            4'h8: begin scroll_ctrl <= z80_0_o.dout[7:5]; game_flip <= z80_0_o.dout[3]; end
            4'hA: xscroll0 <= z80_0_o.dout;
            4'hB: xscroll1 <= z80_0_o.dout;
            4'hC: mcu_run <= z80_0_o.dout != 8'd0;                    // protection reset: 00 = held, FF = run
            4'hD: mcu_latch <= z80_0_o.dout;
            default: ;
        endcase
        else if (ik) case (ma[3:0])
            4'h8: game_flip <= z80_0_o.dout[2];
            4'hA: xscroll0 <= z80_0_o.dout;                            // Ikki: scroll[0] (vertical), scroll[1] (horizontal)
            4'hB: xscroll1 <= z80_0_o.dout;
            default: ;
        endcase
        else case (ma[3:0])
            4'hC: xscroll0 <= z80_0_o.dout;
            4'hD: xscroll1 <= z80_0_o.dout;
            4'hE: game_flip <= z80_0_o.dout[0];
            default: ;
        endcase
    end
end

wire [7:0] io_ik = ma[3:0] == 4'h0 ? {6'd0, irq_source, 1'b0} : ma[3:0] == 4'h1 ? dsw1 : ma[3:0] == 4'h2 ? dsw2 :
                   ma[3:0] == 4'h3 ? sys_in : ma[3:0] == 4'h4 ? p1 : ma[3:0] == 4'h5 ? p2 : 8'h00;
wire [7:0] io_d = ik ? io_ik : ss ? (ma[3:0] == 4'h0 ? {7'd0, irq_source} :
                        ma[3:0] == 4'h1 ? dsw1 : ma[3:0] == 4'h2 ? dsw2 : ma[3:0] == 4'h3 ? sys_in :
                        ma[3:0] == 4'h4 ? p1 : ma[3:0] == 4'h5 ? p2 : (ma[3:0] == 4'h6 && mcu) ? prot_r : 8'h00) :
                       (ma[3:0] == 4'h0 ? dsw2 : ma[3:0] == 4'h1 ? dsw1 : ma[3:0] == 4'h2 ? p1 :
                        ma[3:0] == 4'h3 ? p2 : ma[3:0] == 4'h5 ? sys_in : 8'h00);

wire [7:0] m_shr_q, s_shr_q;
wire [7:0] vram_q_a = pr_o[1].a_q, spr_q_a = pr_o[2].a_q;
assign rom_a_a = ma;
assign z80_0_i.di = m_rom ? rom_a_d : m_work ? pr_o[0].a_q : m_spr ? spr_q_a : m_vram ? vram_q_a :
                    m_shr ? m_shr_q : m_io ? io_d : 8'h00;

/////////////////////////////  sub CPU  /////////////////////////////

wire [15:0] sa = z80_1_o.a;
wire s_mreq = ~z80_1_o.mreq_n & z80_1_o.rfsh_n, s_wr = ~z80_1_o.wr_n;
wire s_rom  = s_mreq & (sa < 16'h6000);
wire s_spr  = s_mreq & ssk & (sa[15:11] == 5'b11000);                   // C000-C7FF (Strength & Skill, Ikki)
wire s_shr  = s_mreq & (ssk ? (sa[15:11] == 5'b11001) : (sa[15:11] == 5'b10000));
wire s_sn1  = s_mreq & s_wr & (ssk ? (sa == 16'hD801) : (sa == 16'hC000));
wire s_sn2  = s_mreq & s_wr & (ssk ? (sa == 16'hD802) : (sa == 16'hC001));

// subcpu region at 0xA000; Markham's tvg2.6 (sub 0x4000) is loaded at 0x2000 (gen_mra.py ROM_MOVE)
wire [14:0] s_off = ssk ? sa[14:0] : {1'b0, sa[14] | sa[13], sa[12:0]};
assign rom_b_a = 16'hA000 + {1'b0, s_off};
assign z80_1_i.di = s_rom ? rom_b_d : s_spr ? spr_q_a : s_shr ? s_shr_q : 8'h00;

/////////////////////////////  interrupts  /////////////////////////////
// Markham: both CPUs at vblank (line 240). Strength & Skill: main at lines 109 and 240 (D800 bit 0 = 1 for the
// mid-screen one), sub at the same two lines (a 2x-frame timer in sync, #unverified). Ikki: lines 120 and 240, E000
// bit 1. Held until acknowledged.

reg m_irq = 1'b0, s_irq = 1'b0;
wire irq_line = line_start & (vcnt == 9'd240 || (ss && vcnt == 9'd109) || (ik && vcnt == 9'd120));
always_ff @(posedge clk) begin
    if (!reset) begin
        m_irq <= 1'b0; s_irq <= 1'b0; irq_source <= 1'b0;
    end else begin
        if (irq_line) begin m_irq <= 1'b1; s_irq <= 1'b1; irq_source <= vcnt != 9'd240; end
        if (~z80_0_o.m1_n & ~z80_0_o.iorq_n) m_irq <= 1'b0;
        if (~z80_1_o.m1_n & ~z80_1_o.iorq_n) s_irq <= 1'b0;
    end
end

assign z80_0_i.reset_n = reset; assign z80_0_i.ce = ce4 & ~pause; assign z80_0_i.wait_n = 1'b1;
assign z80_0_i.int_n = ~m_irq; assign z80_0_i.nmi_n = 1'b1;
assign z80_1_i.reset_n = reset; assign z80_1_i.ce = ce4 & ~pause; assign z80_1_i.wait_n = 1'b1;
assign z80_1_i.int_n = ~s_irq; assign z80_1_i.nmi_n = 1'b1;

/////////////////////////////  RAM pool  /////////////////////////////

// hiscore: work RAM C000-C7FF on pr 0 port B; videoram D000-D7FF (Ikki's top-score digits) on pr 1 port B while hiscore.v
// accesses (the tile fetch gives it up for those clocks). Region select registered with the address, as q is.
wire hs_vram = hs_address[15:11] == 5'b11010;
reg  hs_vram_r = 1'b0;
always_ff @(posedge clk) hs_vram_r <= hs_vram;
wire hs_vram_on = hs_access & hs_vram;

// pr 0: main work RAM (A), hiscore (B)
assign pr_i[0].a_addr = {5'd0, ma[10:0]}; assign pr_i[0].a_d = z80_0_o.dout; assign pr_i[0].a_we = m_work & m_wr;
assign pr_i[0].b_addr = {5'd0, hs_address[10:0]}; assign pr_i[0].b_d = hs_data_in; assign pr_i[0].b_we = hs_write & ~hs_vram;
assign hs_data_out = hs_vram_r ? pr_o[1].b_q : pr_o[0].b_q;

// pr 1: videoram, A = main CPU, B = tile fetch (vram_b_addr below)
wire [10:0] vram_b_addr;
assign pr_i[1].a_addr = {5'd0, ma[10:0]}; assign pr_i[1].a_d = z80_0_o.dout; assign pr_i[1].a_we = m_vram & m_wr;
assign pr_i[1].b_addr = {5'd0, hs_vram_on ? hs_address[10:0] : vram_b_addr};
assign pr_i[1].b_d = hs_data_in; assign pr_i[1].b_we = hs_vram_on & hs_write;

// pr 2: spriteram, A = the CPU that owns it (Markham main, Strength & Skill sub), B = sprite engine (spr_b_addr)
wire [10:0] spr_b_addr;
wire        spr_cpu_we = ssk ? (s_spr & s_wr) : (m_spr & m_wr);
wire [10:0] spr_cpu_a  = ssk ? sa[10:0] : ma[10:0];
wire  [7:0] spr_cpu_d  = ssk ? z80_1_o.dout : z80_0_o.dout;
assign pr_i[2].a_addr = {5'd0, spr_cpu_a}; assign pr_i[2].a_d = spr_cpu_d; assign pr_i[2].a_we = spr_cpu_we;
assign pr_i[2].b_addr = {5'd0, spr_b_addr}; assign pr_i[2].b_d = 8'd0; assign pr_i[2].b_we = 1'b0;

// cross-port collisions are undefined on Cyclone V: a port-B read of the address port A writes in that clock takes the
// written byte
// pr 5-7: spriteram mirrors (every CPU write goes to all four), B = sprite scanner bytes 1 / 2 / 3 of the entry
wire [10:0] spm_b_addr [3];
wire  [7:0] spm_q_b [3];
genvar mi;
generate for (mi = 0; mi < 3; mi = mi + 1) begin : g_mirror
    assign pr_i[5 + mi].a_addr = {5'd0, spr_cpu_a}; assign pr_i[5 + mi].a_d = spr_cpu_d;
    assign pr_i[5 + mi].a_we = spr_cpu_we;
    assign pr_i[5 + mi].b_addr = {5'd0, spm_b_addr[mi]}; assign pr_i[5 + mi].b_d = 8'd0; assign pr_i[5 + mi].b_we = 1'b0;
    reg m_col = 1'b0;
    always_ff @(posedge clk) m_col <= spr_cpu_we && (spr_cpu_a == spm_b_addr[mi]);
    assign spm_q_b[mi] = m_col ? spr_wd : pr_o[5 + mi].b_q;
end endgenerate

reg vram_col = 1'b0, spr_col = 1'b0;
reg [7:0] vram_wd, spr_wd;
always_ff @(posedge clk) begin
    vram_col <= (m_vram & m_wr) && (ma[10:0] == vram_b_addr); vram_wd <= z80_0_o.dout;
    spr_col  <= spr_cpu_we && (spr_cpu_a == spr_b_addr);      spr_wd  <= spr_cpu_d;
end
wire [7:0] vram_q_b = vram_col ? vram_wd : pr_o[1].b_q;
wire [7:0] spr_q_b  = spr_col  ? spr_wd  : pr_o[2].b_q;

// pr 3: shared RAM, both CPUs on port A in alternate clocks (no cross-port traffic)
reg slot = 1'b0;                            // 0 = main, 1 = sub
always_ff @(posedge clk) slot <= ~slot;
assign pr_i[3].a_addr = {5'd0, slot ? sa[10:0] : ma[10:0]};
assign pr_i[3].a_d    = slot ? z80_1_o.dout : z80_0_o.dout;
assign pr_i[3].a_we   = slot ? (s_shr & s_wr) : (m_shr & m_wr);
assign pr_i[3].b_addr = 16'd0; assign pr_i[3].b_d = 8'd0; assign pr_i[3].b_we = 1'b0;
reg [7:0] m_shr_r = 8'd0, s_shr_r = 8'd0;
always_ff @(posedge clk) if (slot) m_shr_r <= pr_o[3].a_q; else s_shr_r <= pr_o[3].a_q;
assign m_shr_q = m_shr_r, s_shr_q = s_shr_r;

// pr 4: sprite line buffer, 2 x 256 palette indexes (0 = transparent); A = sprite engine writes into the next line's
// half, B = scan-out reads and clears the current line's half (same port)
wire  [8:0] lb_a_addr, lb_b_addr;
wire  [7:0] lb_a_d;
wire        lb_a_we, lb_b_we;
assign pr_i[4].a_addr = {7'd0, lb_a_addr}; assign pr_i[4].a_d = lb_a_d; assign pr_i[4].a_we = lb_a_we;
assign pr_i[4].b_addr = {7'd0, lb_b_addr}; assign pr_i[4].b_d = 8'd0;   assign pr_i[4].b_we = lb_b_we;

genvar n;
generate for (n = 8; n < 9; n = n + 1) begin : g_unused
    assign pr_i[n] = '0;
end endgenerate

/////////////////////////////  tilemap scan-out  /////////////////////////////
// One pixel per step (C0, C1; hcnt = k during step k), fetched 4 pixels ahead (P = k + 4). Unflipped coordinates
// (flip = 180 degrees). A block address presented in a cycle is registered at its end; q is valid in the next cycle.
//   step k-1 C0 / C1 Ikki column attribute (port B)
//   step k   C0 videoram attr          C1 videoram code, attr arrives
//   step k+1 C0 tile planes 0 / 1      C1 tile plane 2, planes 0 / 1 arrive
//   step k+2 C0 colour lookup, line buffer read (plane 2 arrives)        C1 lookup arrives, line buffer clear
//   step k+3 C0 palette R / G / B      C1 RGB registered -> shown in step k+4, when hcnt = P
// Markham / S&S: 1024 tiles (code + attr[6:5]), planes 0x2000 apart, one scroll per tile row (set in the line before).
// Ikki: 2048 tiles (code + attr[7:5]), planes 0x4000 apart; attribute 02 columns scroll (x + scroll1 wrapping at 22
// columns = 176 px, y + scroll0 + 1), 00 / 0D columns draw over the sprites.

wire [8:0] fx  = hcnt + 9'd4;
wire [7:0] ux  = flip ? ~fx[7:0] : fx[7:0];
wire [7:0] uy  = flip ? ~vcnt[7:0] : vcnt[7:0];
reg  [7:0] row_scroll = 8'd0;

// per-line scroll, chosen in the previous line's blank for the next line's tile row
wire [8:0] vnext = (vcnt == 9'd261) ? 9'd0 : vcnt + 9'd1;
wire [7:0] uy_n  = flip ? ~vnext[7:0] : vnext[7:0];
assign scr_a = {1'b0, scroll_ctrl, uy_n[7:3]};
always_ff @(posedge clk) if (~c0 && hcnt == 9'd300) begin
    if (ss) row_scroll <= (scr_d == 8'd2) ? xscroll1 + 8'd1 : (scr_d == 8'd4) ? xscroll0 + 8'd1 : 8'd0;
    else    row_scroll <= (uy_n[7:3] > 5'd3 && uy_n[7:3] < 5'd16) ? xscroll0 : (uy_n[7:3] >= 5'd16) ? xscroll1 : 8'd0;
end

// Ikki column attribute: port B, one step ahead
wire [8:0] fx_n = hcnt + 9'd5;
wire [7:0] ux_n = flip ? ~fx_n[7:0] : fx_n[7:0];
assign scr_b_a = {4'b0000, ux_n[7:3]};
wire iks = ik & (scr_b_d == 8'h02);
wire ikm = ik & ((scr_b_d == 8'h00) | (scr_b_d == 8'h0D));
wire [8:0] ikx  = {1'b0, ux} + {1'b0, xscroll1};
wire [8:0] ikx2 = (ikx >= 9'd352) ? ikx - 9'd352 : (ikx >= 9'd176) ? ikx - 9'd176 : ikx;

wire [7:0] tx    = ik ? (iks ? ikx2[7:0] : ux) : ux + row_scroll;
wire [7:0] ty    = iks ? uy + xscroll0 + 8'd1 : uy;
wire [9:0] t_idx = {tx[7:3], ty[7:3]};      // TILEMAP_SCAN_COLS: col * 32 + row
reg  [9:0] t_idx1;
reg  [2:0] tb1, tb2, tb3, ty1, ty2;
reg  [7:0] ux1, ux2, ux3;
reg        h1, h2, h3;                      // line-buffer half travels with the pixel
reg        mk1, mk2, mk3, mk4;              // Ikki: tile over sprites
reg  [7:0] attr2, attr3;
reg  [7:0] pl0, pl1;
reg [13:0] trow_r;

assign vram_b_addr = c0 ? {t_idx, 1'b0} : {t_idx1, 1'b1};
always_ff @(posedge clk) begin
    if (c0) begin t_idx1 <= t_idx; tb1 <= tx[2:0]; ty1 <= ty[2:0]; ux1 <= ux; h1 <= vcnt[0]; mk1 <= ikm; end
    else begin
        attr2 <= vram_q_b;                                  // attr (read in C0)
        tb2 <= tb1; ty2 <= ty1; ux2 <= ux1; h2 <= h1; mk2 <= mk1;
        tb3 <= tb2; ux3 <= ux2; h3 <= h2; mk3 <= mk2; attr3 <= attr2;
        mk4 <= mk3;
    end
end

// step k+1: code arrives in C0; row byte = tile code * 8 + y
wire [13:0] trow = ik ? {attr2[7:5], vram_q_b, ty2} : {1'b0, attr2[6:5], vram_q_b, ty2};
always_ff @(posedge clk) if (c0) trow_r <= trow;
wire [15:0] tpl0 = ik ? {2'd0, trow}   : {3'd0, trow[12:0]};
wire [15:0] tpl1 = ik ? {2'd1, trow}   : {3'd1, trow[12:0]};
wire [15:0] tpl2 = ik ? {2'd2, trow_r} : {3'd2, trow_r[12:0]};
assign til_a_a = c0 ? tpl0 : tpl2;                          // C0 plane 0, C1 plane 2
assign til_b_a = tpl1;                                      // C0 plane 1
always_ff @(posedge clk) if (~c0) begin pl0 <= til_a_d; pl1 <= til_b_d; end

// step k+2 C0: planes 0 / 1 / 2 = pen bits 2 / 1 / 0; pixel n = bit n
wire [2:0] tpen = {pl0[tb3], pl1[tb3], til_a_d[tb3]};
wire [5:0] tcol = {attr3[7], attr3[4:0]};
assign lut_b_a  = {1'b1, tcol, tpen};
reg  [7:0] tile_ix, spr_ix;
assign lb_b_addr = {h3, ux3};
assign lb_b_we   = ~c0;                                   // clear in C1 what C0 read (same port)
always_ff @(posedge clk) if (~c0) begin tile_ix <= lut_b_d; spr_ix <= pr_o[4].b_q; end

// step k+3: palette
assign pal_a = (spr_ix != 8'd0 && !mk4) ? spr_ix : tile_ix;
reg  [3:0] r_o, g_o, b_o;
always_ff @(posedge clk) if (~c0) begin r_o <= pal_r[3:0]; g_o <= pal_g[3:0]; b_o <= pal_b[3:0]; end
assign video_r = (hblank | vblank) ? 8'd0 : {r_o, r_o};
assign video_g = (hblank | vblank) ? 8'd0 : {g_o, g_o};
assign video_b = (hblank | vblank) ? 8'd0 : {b_o, b_o};

/////////////////////////////  sprites  /////////////////////////////
// During line N the engine draws line N+1 into the other line-buffer half. Scanner: one entry per clock, its 4 bytes
// from spriteram (pr 2) and the mirrors (pr 5-7); hits go into a 16-entry queue in spriteram order. Drawer: per hit,
// 6 plane bytes, then 16 pixels through the colour lookup (0 = transparent).
//   Markham / S&S: entries 0x60-0xFF (40), 16x16, py = 240 - y, px = x - 2, code = byte 1, planes 0 / 0x2000 / 0x4000
//                  = pen bits 0 / 1 / 2, pixels 8-15 at +16.
//   Ikki: entries 0x000-0x7FF (512), 16x32, py = 224 - y, px = x, code = byte 2 bit 7 : byte 1 bits 7-1, planes
//         0 / 0x4000 / 0x8000 = pen bits 2 / 1 / 0, rows 16-31 at +32; lookup inverted, and a pen 7 that looks up 0
//         punches through (clears the line buffer: earlier sprites gone, the tiles show).
// A row whose 6 plane bytes are 0 with a transparent pen 0 draws nothing (pen 0 never punches through): the drawer
// skips it and remembers (code, row, colour) in a 4-entry cache the scanner checks, so parked entries (Ikki keeps
// unused ones at 0, all on lines 224-255) cost no drawer time.

wire [10:0] sp_base  = ik ? 11'h000 : 11'h060;
wire  [9:0] sp_last  = ik ? 10'd511 : 10'd39;
wire  [7:0] sp_y0    = ik ? 8'd224 : 8'd240;
wire  [5:0] sp_h     = ik ? 6'd32 : 6'd16;

// queue: row, code, colour, x
reg  [4:0] fq_row [16];
reg  [7:0] fq_code [16];
reg  [5:0] fq_col [16];
reg  [7:0] fq_x [16];
reg  [3:0] fq_wp, fq_rp;
reg  [4:0] fq_n;
wire       fq_push, fq_pop;

// blank-row cache
reg  [3:0] bc_v;
reg  [7:0] bc_code [4];
reg  [4:0] bc_row [4];
reg  [5:0] bc_col [4];
reg  [1:0] bc_wp;

// scanner
reg  [9:0] sc_i;
reg        sc_run, sc_v;
wire [10:0] sc_a = sp_base + {sc_i[8:0], 2'b00};
assign spr_b_addr    = sc_a;
assign spm_b_addr[0] = sc_a + 11'd1;
assign spm_b_addr[1] = sc_a + 11'd2;
assign spm_b_addr[2] = sc_a + 11'd3;
wire [7:0] sc_dy   = uy_n - (sp_y0 - spr_q_b);
wire [7:0] sc_code = ik ? {spm_q_b[1][7], spm_q_b[0][7:1]} : spm_q_b[0];
wire [5:0] sc_col  = spm_q_b[1][5:0];
wire       sc_hit  = sc_v & ({2'b00, sc_dy} < {4'b0000, sp_h});
wire [3:0] bc_m;
genvar bi;
generate for (bi = 0; bi < 4; bi = bi + 1) begin : g_bcm
    assign bc_m[bi] = bc_v[bi] & (bc_code[bi] == sc_code) & (bc_row[bi] == sc_dy[4:0]) & (bc_col[bi] == sc_col);
end endgenerate
assign fq_push = sc_hit & (bc_m == 4'd0);
wire   sc_go   = sc_run & (fq_n < 5'd14);

always_ff @(posedge clk) begin
    if (!reset) begin sc_run <= 1'b0; sc_v <= 1'b0; end
    else if (line_start) begin sc_i <= 10'd0; sc_run <= 1'b1; sc_v <= 1'b0; end
    else begin
        sc_v <= sc_go;
        if (sc_go) begin
            sc_i <= sc_i + 10'd1;
            if (sc_i == sp_last) sc_run <= 1'b0;
        end
    end
end

// drawer
typedef enum logic [3:0] { D_IDLE, D_G0, D_G1, D_G2, D_G3, D_CHK, D_D } dst_t;
dst_t dst = D_IDLE;
reg  [4:0] d_row;
reg  [7:0] scode, sx;
reg  [5:0] scol;
reg  [7:0] g0l, g1l, g2l, g0h, g1h, g2h;
reg  [4:0] si;
reg        wr_pend;
reg  [8:0] wr_x;
reg  [2:0] spen_d;

assign fq_pop = (dst == D_IDLE) & (fq_n != 5'd0) & ~line_start;

// plane byte for pen bit k, half h (i = Ikki layout, c = code, r = row)
function automatic [15:0] sga(input logic i, input logic [7:0] c, input logic [4:0] r, input logic [1:0] k, input logic h);
    sga = i ? {2'd2 - k, c, r[4], h, r[3:0]} : {1'b0, k, c, h, r[3:0]};
endfunction
always_comb begin
    case (dst)
        D_G0:    begin spr_a_a = sga(ik, scode, d_row, 2'd0, 1'b0); spr_b_a = sga(ik, scode, d_row, 2'd1, 1'b0); end
        D_G1:    begin spr_a_a = sga(ik, scode, d_row, 2'd2, 1'b0); spr_b_a = sga(ik, scode, d_row, 2'd0, 1'b1); end
        D_G2:    begin spr_a_a = sga(ik, scode, d_row, 2'd1, 1'b1); spr_b_a = sga(ik, scode, d_row, 2'd2, 1'b1); end
        default: begin spr_a_a = 16'd0;                             spr_b_a = 16'd0;                             end
    endcase
end

wire [3:0] pi   = si[3:0];
wire [7:0] gp0  = pi[3] ? g0h : g0l, gp1 = pi[3] ? g1h : g1l, gp2 = pi[3] ? g2h : g2l;
wire [2:0] spen = (dst == D_D) ? {gp2[pi[2:0]], gp1[pi[2:0]], gp0[pi[2:0]]} : 3'd0;   // D_CHK: pen 0
assign lut_a_a = {1'b0, scol, spen};
wire [8:0] px9  = ({1'b0, sx} - (ik ? 9'd0 : 9'd2)) & 9'h0FF;
wire [8:0] pxs  = (px9 > 9'd248) ? px9 - 9'd256 : px9;     // -7 .. 248
wire [7:0] lv   = lut_a_d ^ (ik ? 8'hFF : 8'h00);
wire       punch = ik & (spen_d == 3'd7) & (lv == 8'd0);
assign lb_a_addr = {vnext[0], wr_x[7:0]};
assign lb_a_d    = punch ? 8'd0 : lv;
assign lb_a_we   = wr_pend & ~wr_x[8] & ((lv != 8'd0) | punch);
wire       blank = ({g0l, g1l, g2l, g0h, g1h, g2h} == 48'd0);

always_ff @(posedge clk) begin
    wr_pend <= 1'b0;
    if (!reset) begin dst <= D_IDLE; bc_v <= 4'd0; bc_wp <= 2'd0; end
    else if (line_start) dst <= D_IDLE;
    else case (dst)
        D_IDLE: if (fq_pop) begin
                    d_row <= fq_row[fq_rp]; scode <= fq_code[fq_rp]; scol <= fq_col[fq_rp]; sx <= fq_x[fq_rp];
                    dst <= D_G0;
                end
        D_G0:   dst <= D_G1;
        D_G1:   begin g0l <= spr_a_d; g1l <= spr_b_d; dst <= D_G2; end
        D_G2:   begin g2l <= spr_a_d; g0h <= spr_b_d; dst <= D_G3; end
        D_G3:   begin g1h <= spr_a_d; g2h <= spr_b_d; si <= 5'd0; dst <= D_CHK; end
        D_CHK:  dst <= D_D;                                        // pen-0 lookup presented here, read at si = 0
        D_D:    begin
                    if (si == 5'd0 && blank && lv == 8'd0) begin   // all pen 0, transparent: nothing to draw
                        bc_v[bc_wp] <= 1'b1; bc_code[bc_wp] <= scode; bc_row[bc_wp] <= d_row; bc_col[bc_wp] <= scol;
                        bc_wp <= bc_wp + 2'd1;
                        dst <= D_IDLE;
                    end else begin
                        wr_pend <= ~si[4];
                        wr_x    <= pxs + {5'd0, si[3:0]};
                        spen_d  <= spen;
                        si      <= si + 5'd1;
                        if (si == 5'd16) dst <= D_IDLE;
                    end
                end
        default: dst <= D_IDLE;
    endcase
end

always_ff @(posedge clk) begin
    if (!reset || line_start) begin fq_wp <= 4'd0; fq_rp <= 4'd0; fq_n <= 5'd0; end
    else begin
        if (fq_push) begin
            fq_row[fq_wp] <= sc_dy[4:0]; fq_code[fq_wp] <= sc_code; fq_col[fq_wp] <= sc_col; fq_x[fq_wp] <= spm_q_b[2];
            fq_wp <= fq_wp + 4'd1;
        end
        if (fq_pop) fq_rp <= fq_rp + 4'd1;
        fq_n <= fq_n + {4'd0, fq_push} - {4'd0, fq_pop};
    end
end

/////////////////////////////  MB8841 (BanBam / Pettan Pyuu)  /////////////////////////////

wire [3:0] r0 = mb88_0_o.r_out[3:0], r1 = mb88_0_o.r_out[7:4], r2 = mb88_0_o.r_out[11:8], r3 = mb88_0_o.r_out[15:12];
wire [7:0] k_port = {r2, r1};
assign prot_a = {mb88_0_o.p, mb88_0_o.o};
assign mcu_a  = mb88_0_o.rom_a;
wire [3:0] k_in = ~r0[0] ? prot_d[3:0] :
                  ((~k_port[0] ? mcu_latch[7:4] : 4'h0) | (~k_port[1] ? mcu_latch[3:0] : 4'h0));
assign prot_r = {r3, r2[3:2], r0[3], r0[1]};

assign mb88_0_i.ena = (c15 == 4'd0) & ~pause; assign mb88_0_i.reset_n = reset & mcu & mcu_run;
assign mb88_0_i.k = k_in;
assign mb88_0_i.r_in = {r3, r2, r1, r0 & 4'b1011};       // R0 bit 2 low = external ROM mode
assign mb88_0_i.irq_n = 1'b1; assign mb88_0_i.tc_n = 1'b1; assign mb88_0_i.si_n = 1'b1; assign mb88_0_i.rom_d = mcu_d;

/////////////////////////////  sound  /////////////////////////////
// SN76496 x 2: sn1 at 4 MHz (Markham) / 2 MHz (Strength & Skill, Ikki), sn2 at 4 MHz; gains 0.2 / 1.0 (driver note),
// Ikki 0.75 / 0.75

assign sn_0_i.rst = ~reset; assign sn_0_i.ce = ssk ? ce2 : ce4; assign sn_0_i.wr_n = ~s_wr; assign sn_0_i.cs_n = ~s_sn1;
assign sn_0_i.din = z80_1_o.dout;
assign sn_1_i.rst = ~reset; assign sn_1_i.ce = ce4;           assign sn_1_i.wr_n = ~s_wr; assign sn_1_i.cs_n = ~s_sn2;
assign sn_1_i.din = z80_1_o.dout;

wire  [9:0] snd1 = sn_0_o.sound[9:0], snd2 = sn_1_o.sound[9:0];   // 0 .. 1020
wire [13:0] s1x  = snd1 * 4'd13;                                    // 0.2 of sn2's x16 = x3.25
wire [15:0] ik_mix = ({6'd0, snd1} + {6'd0, snd2}) * 16'd12;          // x 0.75 of x16
assign sound = ik ? $signed(ik_mix) : $signed({2'b00, snd2, 4'd0}) + $signed({4'b0000, s1x[13:2]});

endmodule
