//  Copyright (C) 2026 Rodimus
// Based on MAME kangaroo.cpp (Ville Laitinen, Aaron Giles, BSD-3-Clause)

module kangaroo_dispatcher
(
    input                reset,
    input                clk_10m,

    input          [7:0] variant,          // game-ID byte 0: 0 = Kangaroo board, 1 = Markham board
    input          [7:0] game_flags2,      // game-ID byte 3: [0] MB8841 fitted, [1] button 1 = Up (top level), [2] S&S map
    input         [47:0] in_ports,         // tools/gen_mra.py PORTS (Kangaroo DSW0 IN0 IN1 IN2; Markham DSW1 DSW2 P1 P2 SYSTEM)

    output               video_hsync, video_vsync,
    output               video_hblank, video_vblank,
    output               ce_pix,

    input          [3:0] h_center,
    input          [2:0] v_center,
    output         [7:0] video_r, video_g, video_b,

    output signed [15:0] sound_l,
    output signed [15:0] sound_r,

    input         [24:0] ioctl_addr,
    input          [7:0] ioctl_data,
    input                ioctl_wr0,        // ioctl_wr for index 0 (ROMs)

    input                pause,
    input                crt_flip,

    input         [15:0] hs_address,
    input          [7:0] hs_data_in,
    output         [7:0] hs_data_out,
    input                hs_write,
    input                hs_access           // hiscore.v accessing RAM (ram_intent_read | ram_intent_write)
);

// Boards (game-ID byte 0): 0 = Kangaroo (kangaroo.cpp), 1 = Markham / Strength & Skill / Ikki (markham.cpp, ikki.cpp)
wire is_kg = variant == 8'd0;
wire is_mk = variant == 8'd1;

// index 0 = tools/gen_mra.py REGIONS: 0x00000 maincpu, 0x0A000 audiocpu / subcpu (packed store); ROM_PARALLEL blocks:
// 0x10000 blitter / gfx1 / sprites (48K), 0x1C000 gfx2 / tiles (48K), 0x28000 prot (4K), 0x2A000 mcu, 0x2A800 proms
// (R, G, B, lookup), 0x2B000 scroll_prom / videoattr_proms (512)
wire        rom_wr  = ioctl_wr0 & (ioctl_addr[24:16] == 9'h000);                        // 0x00000-0x0FFFF
wire        gfxa_wr = ioctl_wr0 & (ioctl_addr >= 25'h10000) & (ioctl_addr < 25'h1C000);
wire        gfxb_wr = ioctl_wr0 & (ioctl_addr >= 25'h1C000) & (ioctl_addr < 25'h28000);
wire        prot_wr = ioctl_wr0 & (ioctl_addr[24:12] == 13'h0028);                      // 0x28000-0x28FFF
wire        mcu_wr  = ioctl_wr0 & (ioctl_addr[24:11] == 14'h0054);                      // 0x2A000-0x2A7FF
wire        palr_wr = ioctl_wr0 & (ioctl_addr[24:8] == 17'h002A8);
wire        palg_wr = ioctl_wr0 & (ioctl_addr[24:8] == 17'h002A9);
wire        palb_wr = ioctl_wr0 & (ioctl_addr[24:8] == 17'h002AA);
wire        lut_wr  = ioctl_wr0 & (ioctl_addr >= 25'h2AB00) & (ioctl_addr < 25'h2AF00);
wire        scr_wr  = ioctl_wr0 & (ioctl_addr[24:9] == 16'h0158);                     // 0x2B000-0x2B1FF
wire [15:0] gfxa_off = ioctl_addr[15:0];                                  // - 0x10000
wire [15:0] gfxb_off = ioctl_addr[15:0] - 16'hC000;                       // - 0x1C000
wire  [9:0] lut_off  = ioctl_addr[9:0] - 10'h300;                         // - 0x2AB00

wire mcu_present = game_flags2[0];
wire [7:0] dsw0 = in_ports[7:0];
wire [7:0] in0  = in_ports[15:8];
wire [7:0] in1  = in_ports[23:16];
wire [7:0] in2  = in_ports[31:24];

/////////////////////////////  Shared CPU / MCU / sound chip pool  /////////////////////////////
chip_pool_pkg::z80r_i_t z80_0_i, z80_1_i, kg_z80_0_i, kg_z80_1_i, mk_z80_0_i, mk_z80_1_i;
chip_pool_pkg::z80r_o_t z80_0_o, z80_1_o;
chip_pool_pkg::mb88_i_t mb88_0_i, kg_mb88_0_i, mk_mb88_0_i;
chip_pool_pkg::mb88_o_t mb88_0_o;
chip_pool_pkg::ay8910_i_t  ay_0_i;
chip_pool_pkg::ay8910_o_t  ay_0_o;
chip_pool_pkg::sn76489_i_t sn_0_i, sn_1_i;
chip_pool_pkg::sn76489_o_t sn_0_o, sn_1_o;

assign z80_0_i  = is_mk ? mk_z80_0_i  : kg_z80_0_i;
assign z80_1_i  = is_mk ? mk_z80_1_i  : kg_z80_1_i;
assign mb88_0_i = is_mk ? mk_mb88_0_i : kg_mb88_0_i;

t80sv_T80s #(.Mode(0), .T2Write(1), .IOWait(1)) z80_0
(
    .RESET_n(z80_0_i.reset_n), .CLK(clk_10m), .CEN(z80_0_i.ce), .INT_n(z80_0_i.int_n), .NMI_n(z80_0_i.nmi_n), .BUSRQ_n(1'b1),
    .M1_n(z80_0_o.m1_n), .MREQ_n(z80_0_o.mreq_n), .IORQ_n(z80_0_o.iorq_n), .RD_n(z80_0_o.rd_n), .WR_n(z80_0_o.wr_n),
    .RFSH_n(z80_0_o.rfsh_n), .A(z80_0_o.a), .DI(z80_0_i.di), .DO(z80_0_o.dout)
);

t80sv_T80s #(.Mode(0), .T2Write(1), .IOWait(1)) z80_1
(
    .RESET_n(z80_1_i.reset_n), .CLK(clk_10m), .CEN(z80_1_i.ce), .INT_n(z80_1_i.int_n), .NMI_n(z80_1_i.nmi_n), .BUSRQ_n(1'b1),
    .M1_n(z80_1_o.m1_n), .MREQ_n(z80_1_o.mreq_n), .IORQ_n(z80_1_o.iorq_n), .RD_n(z80_1_o.rd_n), .WR_n(z80_1_o.wr_n),
    .RFSH_n(z80_1_o.rfsh_n), .A(z80_1_o.a), .DI(z80_1_i.di), .DO(z80_1_o.dout)
);

wire [3:0] mcu_r0, mcu_r1, mcu_r2, mcu_r3, mcu_ol, mcu_oh;
assign mb88_0_o.r_out = {mcu_r3, mcu_r2, mcu_r1, mcu_r0};
assign mb88_0_o.o     = {mcu_oh, mcu_ol};
mb88sv mb88_0
(
    .clock(clk_10m), .ena(mb88_0_i.ena), .reset_n(mb88_0_i.reset_n), .ram_clr(1'b0),
    .r0_port_in(mb88_0_i.r_in[3:0]), .r1_port_in(mb88_0_i.r_in[7:4]), .r2_port_in(mb88_0_i.r_in[11:8]), .r3_port_in(mb88_0_i.r_in[15:12]),
    .r0_port_out(mcu_r0), .r1_port_out(mcu_r1), .r2_port_out(mcu_r2), .r3_port_out(mcu_r3),
    .k_port_in(mb88_0_i.k), .ol_port_out(mcu_ol), .oh_port_out(mcu_oh), .p_port_out(mb88_0_o.p), .o_wr(mb88_0_o.o_wr),
    .stby_n(1'b1), .tc_n(mb88_0_i.tc_n), .irq_n(mb88_0_i.irq_n), .sc_in_n(1'b1), .si_n(mb88_0_i.si_n),
    .sc_out_n(), .so_n(), .to_n(),
    .rom_addr(mb88_0_o.rom_a), .rom_data(mb88_0_i.rom_d)
);

// AY-3-8910 (Kangaroo), default output curve (legacy, 1 kOhm loads), no port read callbacks
ay8910sv_fleet #(.TYPE(0)) ay_0 (.clk(clk_10m), .i(ay_0_i), .o(ay_0_o));

// SN76496 x 2 (Markham board; VARIANT 2, the same RTL as VARIANT 1 = SN76489A)
sn76489sv #(.VARIANT(2)) sn_0
(
    .rst(sn_0_i.rst), .clk(clk_10m), .ce(sn_0_i.ce), .wr_n(sn_0_i.wr_n), .cs_n(sn_0_i.cs_n), .din(sn_0_i.din),
    .sound(sn_0_o.sound), .ready(sn_0_o.ready)
);
sn76489sv #(.VARIANT(2)) sn_1
(
    .rst(sn_1_i.rst), .clk(clk_10m), .ce(sn_1_i.ce), .wr_n(sn_1_i.wr_n), .cs_n(sn_1_i.cs_n), .din(sn_1_i.din),
    .sound(sn_1_o.sound), .ready(sn_1_o.ready)
);

/////////////////////////////  Shared ROM blocks  /////////////////////////////

wire [14:0] rom_main_a;
wire [11:0] snd_rom_a;
wire [13:0] blit_cpu_a, blitrom_a;
wire [10:0] mcu_prog_a, mcu_prot_a;
wire  [7:0] rom_a_q, rom_b_q, gfxa_a_q, gfxa_b_q, gfxb_a_q, gfxb_b_q, mcu_q, prot_q;
wire [15:0] mk_rom_a_a, mk_rom_b_a, mk_spr_a_a, mk_spr_b_a, mk_til_a_a, mk_til_b_a;
wire [11:0] mk_prot_a;
wire [10:0] mk_mcu_a;
wire  [9:0] mk_lut_a_a, mk_lut_b_a;
wire  [8:0] mk_scr_a, mk_scr_b_a;
wire  [7:0] mk_pal_a, pal_r_q, pal_g_q, pal_b_q, lut_a_q, lut_b_q, scr_q, scr_b_q;

// packed store (64K): port A = main CPU (maincpu at 0x0000) and the index-0 load, port B = sound / sub CPU (0xA000)
dpram_dc #(.widthad_a(16)) rom
(
    .clock_a(clk_10m), .address_a(rom_wr ? ioctl_addr[15:0] : is_mk ? mk_rom_a_a : {1'b0, rom_main_a}),
    .data_a(ioctl_data), .wren_a(rom_wr), .q_a(rom_a_q),
    .clock_b(clk_10m), .address_b(is_mk ? mk_rom_b_a : {4'hA, snd_rom_a}), .data_b(8'd0), .wren_b(1'b0), .q_b(rom_b_q)
);

// gfx_a (48K): Kangaroo blitter ROM (A = the main CPU's bank window $C000, B = the blitter) / Markham sprites (A, B)
kangaroo_rom48 gfx_a
(
    .clk(clk_10m), .a_addr(gfxa_wr ? gfxa_off : is_mk ? mk_spr_a_a : {2'b00, blit_cpu_a}), .a_d(ioctl_data),
    .a_we(gfxa_wr), .a_q(gfxa_a_q), .b_addr(is_mk ? mk_spr_b_a : {2'b00, blitrom_a}), .b_q(gfxa_b_q)
);

// gfx_b (48K): Markham tiles (A, B)
kangaroo_rom48 gfx_b
(
    .clk(clk_10m), .a_addr(gfxb_wr ? gfxb_off : mk_til_a_a), .a_d(ioctl_data), .a_we(gfxb_wr), .a_q(gfxb_a_q),
    .b_addr(mk_til_b_a), .b_q(gfxb_b_q)
);

// MB8841 program (2K) and K-port data ROM (4K): port A = the MCU, port B = the load
dpram_dc #(.widthad_a(11)) mcu_prog
(
    .clock_a(clk_10m), .address_a(is_mk ? mk_mcu_a : mcu_prog_a), .data_a(8'd0), .wren_a(1'b0), .q_a(mcu_q),
    .clock_b(clk_10m), .address_b(ioctl_addr[10:0]), .data_b(ioctl_data), .wren_b(mcu_wr), .q_b()
);
dpram_dc #(.widthad_a(12)) mcu_prot
(
    .clock_a(clk_10m), .address_a(is_mk ? mk_prot_a : {1'b0, mcu_prot_a}), .data_a(8'd0), .wren_a(1'b0), .q_a(prot_q),
    .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(prot_wr), .q_b()
);

// colour PROMs (Markham board): R / G / B (256 each), lookup (1K: A = sprite engine, B = tiles), row scroll control /
// video attribute (512: A = S&S per line, B = Ikki per column and the load)
dpram_dc #(.widthad_a(8)) prom_r
(
    .clock_a(clk_10m), .address_a(mk_pal_a), .data_a(8'd0), .wren_a(1'b0), .q_a(pal_r_q),
    .clock_b(clk_10m), .address_b(ioctl_addr[7:0]), .data_b(ioctl_data), .wren_b(palr_wr), .q_b()
);
dpram_dc #(.widthad_a(8)) prom_g
(
    .clock_a(clk_10m), .address_a(mk_pal_a), .data_a(8'd0), .wren_a(1'b0), .q_a(pal_g_q),
    .clock_b(clk_10m), .address_b(ioctl_addr[7:0]), .data_b(ioctl_data), .wren_b(palg_wr), .q_b()
);
dpram_dc #(.widthad_a(8)) prom_b
(
    .clock_a(clk_10m), .address_a(mk_pal_a), .data_a(8'd0), .wren_a(1'b0), .q_a(pal_b_q),
    .clock_b(clk_10m), .address_b(ioctl_addr[7:0]), .data_b(ioctl_data), .wren_b(palb_wr), .q_b()
);
dpram_dc #(.widthad_a(10)) prom_lut
(
    .clock_a(clk_10m), .address_a(mk_lut_a_a), .data_a(8'd0), .wren_a(1'b0), .q_a(lut_a_q),
    .clock_b(clk_10m), .address_b(lut_wr ? lut_off : mk_lut_b_a), .data_b(ioctl_data), .wren_b(lut_wr), .q_b(lut_b_q)
);
dpram_dc #(.widthad_a(9)) prom_scr
(
    .clock_a(clk_10m), .address_a(mk_scr_a), .data_a(8'd0), .wren_a(1'b0), .q_a(scr_q),
    .clock_b(clk_10m), .address_b(scr_wr ? ioctl_addr[8:0] : mk_scr_b_a), .data_b(ioctl_data), .wren_b(scr_wr),
    .q_b(scr_b_q)
);

/////////////////////////////  Board RAM pool  /////////////////////////////
//   pr 0   2K  Kangaroo work RAM E000 / Markham work RAM C000 (port B hiscore)
//   pr 1-8 16K Kangaroo VRAM byte lanes: lo [7:0] / [15:8], hi [7:0] / [15:8], and the plane-B scanout mirrors lo2 / hi2
//              (every VRAM write is a whole 16-bit word, so a lane pair is exactly the old 16-bit RAM);
//              Markham: pr 1 videoram, pr 2 spriteram, pr 3 shared RAM, pr 4 sprite line buffer, pr 5 spriteram mirror
//   sp 0   1K  Kangaroo sound RAM
ram_pool_pkg::pram_i_t [8:0] pr_i, kg_pr_i, mk_pr_i;
ram_pool_pkg::pram_o_t [8:0] pr_o;
ram_pool_pkg::pram_i_t       sp_i;
ram_pool_pkg::pram_o_t       sp_o;

assign pr_i = is_mk ? mk_pr_i : kg_pr_i;

dpram_dc #(.widthad_a(11)) pr_0
(
    .clock_a(clk_10m), .address_a(pr_i[0].a_addr[10:0]), .data_a(pr_i[0].a_d), .wren_a(pr_i[0].a_we), .q_a(pr_o[0].a_q),
    .clock_b(clk_10m), .address_b(pr_i[0].b_addr[10:0]), .data_b(pr_i[0].b_d), .wren_b(pr_i[0].b_we), .q_b(pr_o[0].b_q)
);
genvar pn;
generate for (pn = 1; pn < 9; pn = pn + 1) begin : rpool
    dpram_dc #(.widthad_a(14)) ram
    (
        .clock_a(clk_10m), .address_a(pr_i[pn].a_addr[13:0]), .data_a(pr_i[pn].a_d), .wren_a(pr_i[pn].a_we),
        .q_a(pr_o[pn].a_q),
        .clock_b(clk_10m), .address_b(pr_i[pn].b_addr[13:0]), .data_b(pr_i[pn].b_d), .wren_b(pr_i[pn].b_we),
        .q_b(pr_o[pn].b_q)
    );
end endgenerate
dpram_dc #(.widthad_a(10)) sp_0
(
    .clock_a(clk_10m), .address_a(sp_i.a_addr[9:0]), .data_a(sp_i.a_d), .wren_a(sp_i.a_we), .q_a(sp_o.a_q),
    .clock_b(clk_10m)
);
assign sp_o.b_q = 8'd0;

/////////////////////////////  Boards  /////////////////////////////

wire [7:0] cpu_sound_latch;
wire       cpu_sound_latch_wr;
wire [2:0] raw_r, raw_g;
wire [1:0] raw_b;
wire       kg_hs, kg_vs, kg_hb, kg_vb, kg_ce;
wire [7:0] kg_hs_d;

Kangaroo_CPU cpu_board
(
    .reset(reset & is_kg),
    .clk_10m(clk_10m),

    .video_r(raw_r),
    .video_g(raw_g),
    .video_b(raw_b),
    .video_hsync(kg_hs),
    .video_vsync(kg_vs),
    .video_hblank(kg_hb),
    .video_vblank(kg_vb),
    .ce_pix(kg_ce),

    .h_center(h_center),
    .v_center(v_center),

    .dsw0(dsw0),
    .in0(in0),
    .in1(in1),
    .in2(in2),

    .sound_latch(cpu_sound_latch),
    .sound_latch_wr(cpu_sound_latch_wr),

    .mcu_present(mcu_present),

    .pause(pause),
    .crt_flip(crt_flip),

    .hs_address(hs_address),
    .hs_data_in(hs_data_in),
    .hs_data_out(kg_hs_d),
    .hs_write(hs_write),

    .z80_0_i(kg_z80_0_i), .z80_0_o(z80_0_o), .mb88_0_i(kg_mb88_0_i), .mb88_0_o(mb88_0_o),
    .rom_main_a(rom_main_a), .rom_main_d(rom_a_q), .blit_cpu_a(blit_cpu_a), .blit_cpu_d(gfxa_a_q),
    .blitrom_a(blitrom_a), .blitrom_d(gfxa_b_q), .mcu_prog_a(mcu_prog_a), .mcu_prog_d(mcu_q),
    .mcu_prot_a(mcu_prot_a), .mcu_prot_d(prot_q),
    .pr_i(kg_pr_i), .pr_o(pr_o)
);

wire signed [15:0] snd_mono;

Kangaroo_SND snd_board
(
    .reset(reset & is_kg),
    .clk_10m(clk_10m),

    .sound_latch(cpu_sound_latch),
    .sound_latch_wr(cpu_sound_latch_wr),

    .vblank(kg_vb),

    .sound_out(snd_mono),

    .pause(pause),

    .z80_1_i(kg_z80_1_i), .z80_1_o(z80_1_o), .ay_0_i(ay_0_i), .ay_0_o(ay_0_o),
    .snd_rom_a(snd_rom_a), .snd_rom_d(rom_b_q), .sp_i(sp_i), .sp_o(sp_o)
);

wire [7:0] mk_r, mk_g, mk_b, mk_hs_d;
wire       mk_hs, mk_vs, mk_hb, mk_vb, mk_ce;
wire signed [15:0] mk_snd;

markham_board markham
(
    .clk(clk_10m), .reset(reset & is_mk), .pause(pause), .flags2(game_flags2), .in_ports(in_ports),
    .crt_flip(crt_flip), .h_center(h_center), .v_center(v_center),
    .video_r(mk_r), .video_g(mk_g), .video_b(mk_b),
    .video_hsync(mk_hs), .video_vsync(mk_vs), .video_hblank(mk_hb), .video_vblank(mk_vb), .ce_pix(mk_ce),
    .sound(mk_snd),
    .hs_address(hs_address), .hs_data_in(hs_data_in), .hs_data_out(mk_hs_d), .hs_write(hs_write), .hs_access(hs_access),
    .z80_0_i(mk_z80_0_i), .z80_0_o(z80_0_o), .z80_1_i(mk_z80_1_i), .z80_1_o(z80_1_o),
    .mb88_0_i(mk_mb88_0_i), .mb88_0_o(mb88_0_o), .sn_0_i(sn_0_i), .sn_0_o(sn_0_o), .sn_1_i(sn_1_i), .sn_1_o(sn_1_o),
    .rom_a_a(mk_rom_a_a), .rom_a_d(rom_a_q), .rom_b_a(mk_rom_b_a), .rom_b_d(rom_b_q),
    .spr_a_a(mk_spr_a_a), .spr_b_a(mk_spr_b_a), .spr_a_d(gfxa_a_q), .spr_b_d(gfxa_b_q),
    .til_a_a(mk_til_a_a), .til_b_a(mk_til_b_a), .til_a_d(gfxb_a_q), .til_b_d(gfxb_b_q),
    .prot_a(mk_prot_a), .prot_d(prot_q), .mcu_a(mk_mcu_a), .mcu_d(mcu_q),
    .lut_a_a(mk_lut_a_a), .lut_b_a(mk_lut_b_a), .lut_a_d(lut_a_q), .lut_b_d(lut_b_q),
    .pal_a(mk_pal_a), .pal_r(pal_r_q), .pal_g(pal_g_q), .pal_b(pal_b_q), .scr_a(mk_scr_a), .scr_d(scr_q), .scr_b_a(mk_scr_b_a), .scr_b_d(scr_b_q),
    .pr_i(mk_pr_i), .pr_o(pr_o)
);

assign sound_l      = is_mk ? mk_snd : snd_mono;
assign sound_r      = is_mk ? mk_snd : snd_mono;
assign video_r      = is_mk ? mk_r : {raw_r, raw_r, raw_r[2:1]};
assign video_g      = is_mk ? mk_g : {raw_g, raw_g, raw_g[2:1]};
assign video_b      = is_mk ? mk_b : {raw_b, raw_b, raw_b, raw_b};
assign video_hsync  = is_mk ? mk_hs : kg_hs;
assign video_vsync  = is_mk ? mk_vs : kg_vs;
assign video_hblank = is_mk ? mk_hb : kg_hb;
assign video_vblank = is_mk ? mk_vb : kg_vb;
assign ce_pix       = is_mk ? mk_ce : kg_ce;
assign hs_data_out  = is_mk ? mk_hs_d : kg_hs_d;

endmodule
