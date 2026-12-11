//  Copyright (C) 2026 Rodimus
// Based on MAME kangaroo.cpp (Ville Laitinen, Aaron Giles, BSD-3-Clause)

module kangaroo_dispatcher
(
    input                reset,
    input                clk_10m,

    input          [4:0] in0,              // {coin_r, coin_l, start2, start1, service}
    input          [7:0] in1,              // {3'b0, punch, down, up, left, right} P1
    input          [7:0] in2,              // {punch, down, up, left, right} P2
    input          [7:0] dsw0,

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
    input                ioctl_wr,
    input          [7:0] ioctl_index,

    input                pause,
    input                crt_flip,

    input                mcu_present,

    input         [15:0] hs_address,
    input          [7:0] hs_data_in,
    output         [7:0] hs_data_out,
    input                hs_write
);

// ioctl index 0: main CPU ROMs tvg_75-80, 4K each at 0000-5FFF; index 1: sound ROM tvg_81 (4K);
// index 2: blitter ROMs tvg_83 / 85 / 84 / 86 (v0-v3), 4K each at 0000-3FFF
wire idx0_wr = ioctl_wr & (ioctl_index == 8'd0);
wire rom0_cs = (ioctl_addr < 25'h1000);
wire rom1_cs = (ioctl_addr >= 25'h1000 && ioctl_addr < 25'h2000);
wire rom2_cs = (ioctl_addr >= 25'h2000 && ioctl_addr < 25'h3000);
wire rom3_cs = (ioctl_addr >= 25'h3000 && ioctl_addr < 25'h4000);
wire rom4_cs = (ioctl_addr >= 25'h4000 && ioctl_addr < 25'h5000);
wire rom5_cs = (ioctl_addr >= 25'h5000 && ioctl_addr < 25'h6000);

wire sndrom_cs = (ioctl_index == 8'd1);
wire idx1_wr = ioctl_wr & sndrom_cs;

wire idx6_wr = ioctl_wr & (ioctl_index == 8'd6);

wire idx2_wr  = ioctl_wr & (ioctl_index == 8'd2);
wire blit0_cs = (ioctl_addr < 25'h1000);
wire blit1_cs = (ioctl_addr >= 25'h1000 && ioctl_addr < 25'h2000);
wire blit2_cs = (ioctl_addr >= 25'h2000 && ioctl_addr < 25'h3000);
wire blit3_cs = (ioctl_addr >= 25'h3000 && ioctl_addr < 25'h4000);

/////////////////////////////  Shared CPU / MCU / sound chip pool  /////////////////////////////
chip_pool_pkg::z80r_i_t z80_0_i, z80_1_i;
chip_pool_pkg::z80r_o_t z80_0_o, z80_1_o;
chip_pool_pkg::mb88_i_t mb88_0_i;
chip_pool_pkg::mb88_o_t mb88_0_o;
chip_pool_pkg::ay8910_i_t  ay_0_i;
chip_pool_pkg::ay8910_o_t  ay_0_o;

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

// AY-3-8910, default output curve (legacy, 1 kOhm loads), no port read callbacks
ay8910sv_fleet #(.TYPE(0)) ay_0 (.clk(clk_10m), .i(ay_0_i), .o(ay_0_o));

/////////////////////////////  Shared ROM blocks  /////////////////////////////

wire [11:0] rom_cpu_a, snd_rom_a;
wire [13:0] blitrom_a;
wire [10:0] mcu_prog_a, mcu_prot_a;
wire  [7:0] rom0_d, rom1_d, rom2_d, rom3_d, rom4_d, rom5_d, blit0_d, blit1_d, blit2_d, blit3_d;
wire  [7:0] blitrom_d, mcu_prog_d, mcu_prot_d, snd_rom_d;

dpram_dc #(.widthad_a(12)) rom0 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(rom0_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & rom0_cs & idx0_wr));
dpram_dc #(.widthad_a(12)) rom1 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(rom1_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & rom1_cs & idx0_wr));
dpram_dc #(.widthad_a(12)) rom2 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(rom2_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & rom2_cs & idx0_wr));
dpram_dc #(.widthad_a(12)) rom3 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(rom3_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & rom3_cs & idx0_wr));
dpram_dc #(.widthad_a(12)) rom4 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(rom4_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & rom4_cs & idx0_wr));
dpram_dc #(.widthad_a(12)) rom5 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(rom5_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & rom5_cs & idx0_wr));

dpram_dc #(.widthad_a(12)) blit0 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(blit0_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & blit0_cs & idx2_wr));
dpram_dc #(.widthad_a(12)) blit1 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(blit1_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & blit1_cs & idx2_wr));
dpram_dc #(.widthad_a(12)) blit2 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(blit2_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & blit2_cs & idx2_wr));
dpram_dc #(.widthad_a(12)) blit3 (.clock_a(clk_10m), .address_a(rom_cpu_a), .q_a(blit3_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(ioctl_wr & blit3_cs & idx2_wr));

wire blit0_wr = blit0_cs & idx2_wr, blit1_wr = blit1_cs & idx2_wr, blit2_wr = blit2_cs & idx2_wr, blit3_wr = blit3_cs & idx2_wr;
wire [13:0] blitrom_dl_addr = blit0_wr ? {2'b00, ioctl_addr[11:0]} :
                               blit1_wr ? {2'b01, ioctl_addr[11:0]} :
                               blit2_wr ? {2'b10, ioctl_addr[11:0]} :
                               blit3_wr ? {2'b11, ioctl_addr[11:0]} :
                               14'd0;
wire blitrom_dl_wr = ioctl_wr & (blit0_wr | blit1_wr | blit2_wr | blit3_wr);
dpram_dc #(.widthad_a(14), .width_a(8)) blitrom_mem
(
    .clock_a(clk_10m), .address_a(blitrom_a), .data_a(8'd0), .wren_a(1'b0), .q_a(blitrom_d),
    .clock_b(clk_10m), .address_b(blitrom_dl_addr), .data_b(ioctl_data), .wren_b(blitrom_dl_wr), .q_b()
);

dpram_dc #(.widthad_a(11), .width_a(8)) mcu_prog
(
    .clock_a(clk_10m), .address_a(mcu_prog_a), .data_a(8'd0), .wren_a(1'b0), .q_a(mcu_prog_d),
    .clock_b(clk_10m), .address_b(ioctl_addr[10:0]), .data_b(ioctl_data), .wren_b(idx6_wr & ~ioctl_addr[11]), .q_b()
);
dpram_dc #(.widthad_a(11), .width_a(8)) mcu_prot
(
    .clock_a(clk_10m), .address_a(mcu_prot_a), .data_a(8'd0), .wren_a(1'b0), .q_a(mcu_prot_d),
    .clock_b(clk_10m), .address_b(ioctl_addr[10:0]), .data_b(ioctl_data), .wren_b(idx6_wr & ioctl_addr[11]), .q_b()
);

dpram_dc #(.widthad_a(12)) sndrom (.clock_a(clk_10m), .address_a(snd_rom_a), .q_a(snd_rom_d), .clock_b(clk_10m), .address_b(ioctl_addr[11:0]), .data_b(ioctl_data), .wren_b(idx1_wr & sndrom_cs));

/////////////////////////////  Board RAM pool  /////////////////////////////
//   pr 0  1K   work RAM E000 (port B hiscore)
//   pr 1-8 16K VRAM byte lanes: lo [7:0] / [15:8], hi [7:0] / [15:8], and the plane-B scanout mirrors lo2 / hi2
//              (every VRAM write is a whole 16-bit word, so a lane pair is exactly the old 16-bit RAM)
ram_pool_pkg::pram_i_t [8:0] pr_i;
ram_pool_pkg::pram_o_t [8:0] pr_o;
ram_pool_pkg::pram_i_t       sp_i;
ram_pool_pkg::pram_o_t       sp_o;

dpram_dc #(.widthad_a(10)) pr_0
(
    .clock_a(clk_10m), .address_a(pr_i[0].a_addr[9:0]), .data_a(pr_i[0].a_d), .wren_a(pr_i[0].a_we), .q_a(pr_o[0].a_q),
    .clock_b(clk_10m), .address_b(pr_i[0].b_addr[9:0]), .data_b(pr_i[0].b_d), .wren_b(pr_i[0].b_we), .q_b(pr_o[0].b_q)
);
dpram_dc #(.widthad_a(14)) pr_1
(
    .clock_a(clk_10m), .address_a(pr_i[1].a_addr[13:0]), .data_a(pr_i[1].a_d), .wren_a(pr_i[1].a_we), .q_a(pr_o[1].a_q),
    .clock_b(clk_10m), .address_b(pr_i[1].b_addr[13:0]), .data_b(pr_i[1].b_d), .wren_b(pr_i[1].b_we), .q_b(pr_o[1].b_q)
);
dpram_dc #(.widthad_a(14)) pr_2
(
    .clock_a(clk_10m), .address_a(pr_i[2].a_addr[13:0]), .data_a(pr_i[2].a_d), .wren_a(pr_i[2].a_we), .q_a(pr_o[2].a_q),
    .clock_b(clk_10m), .address_b(pr_i[2].b_addr[13:0]), .data_b(pr_i[2].b_d), .wren_b(pr_i[2].b_we), .q_b(pr_o[2].b_q)
);
dpram_dc #(.widthad_a(14)) pr_3
(
    .clock_a(clk_10m), .address_a(pr_i[3].a_addr[13:0]), .data_a(pr_i[3].a_d), .wren_a(pr_i[3].a_we), .q_a(pr_o[3].a_q),
    .clock_b(clk_10m), .address_b(pr_i[3].b_addr[13:0]), .data_b(pr_i[3].b_d), .wren_b(pr_i[3].b_we), .q_b(pr_o[3].b_q)
);
dpram_dc #(.widthad_a(14)) pr_4
(
    .clock_a(clk_10m), .address_a(pr_i[4].a_addr[13:0]), .data_a(pr_i[4].a_d), .wren_a(pr_i[4].a_we), .q_a(pr_o[4].a_q),
    .clock_b(clk_10m), .address_b(pr_i[4].b_addr[13:0]), .data_b(pr_i[4].b_d), .wren_b(pr_i[4].b_we), .q_b(pr_o[4].b_q)
);
dpram_dc #(.widthad_a(14)) pr_5
(
    .clock_a(clk_10m), .address_a(pr_i[5].a_addr[13:0]), .data_a(pr_i[5].a_d), .wren_a(pr_i[5].a_we), .q_a(pr_o[5].a_q),
    .clock_b(clk_10m), .address_b(pr_i[5].b_addr[13:0]), .data_b(pr_i[5].b_d), .wren_b(pr_i[5].b_we), .q_b(pr_o[5].b_q)
);
dpram_dc #(.widthad_a(14)) pr_6
(
    .clock_a(clk_10m), .address_a(pr_i[6].a_addr[13:0]), .data_a(pr_i[6].a_d), .wren_a(pr_i[6].a_we), .q_a(pr_o[6].a_q),
    .clock_b(clk_10m), .address_b(pr_i[6].b_addr[13:0]), .data_b(pr_i[6].b_d), .wren_b(pr_i[6].b_we), .q_b(pr_o[6].b_q)
);
dpram_dc #(.widthad_a(14)) pr_7
(
    .clock_a(clk_10m), .address_a(pr_i[7].a_addr[13:0]), .data_a(pr_i[7].a_d), .wren_a(pr_i[7].a_we), .q_a(pr_o[7].a_q),
    .clock_b(clk_10m), .address_b(pr_i[7].b_addr[13:0]), .data_b(pr_i[7].b_d), .wren_b(pr_i[7].b_we), .q_b(pr_o[7].b_q)
);
dpram_dc #(.widthad_a(14)) pr_8
(
    .clock_a(clk_10m), .address_a(pr_i[8].a_addr[13:0]), .data_a(pr_i[8].a_d), .wren_a(pr_i[8].a_we), .q_a(pr_o[8].a_q),
    .clock_b(clk_10m), .address_b(pr_i[8].b_addr[13:0]), .data_b(pr_i[8].b_d), .wren_b(pr_i[8].b_we), .q_b(pr_o[8].b_q)
);
dpram_dc #(.widthad_a(10)) sp_0
(
    .clock_a(clk_10m), .address_a(sp_i.a_addr[9:0]), .data_a(sp_i.a_d), .wren_a(sp_i.a_we), .q_a(sp_o.a_q),
    .clock_b(clk_10m)
);
assign sp_o.b_q = 8'd0;

wire [7:0] cpu_sound_latch;
wire       cpu_sound_latch_wr;
wire [2:0] raw_r, raw_g;
wire [1:0] raw_b;

Kangaroo_CPU cpu_board
(
    .reset(reset),
    .clk_10m(clk_10m),

    .video_r(raw_r),
    .video_g(raw_g),
    .video_b(raw_b),
    .video_hsync(video_hsync),
    .video_vsync(video_vsync),
    .video_hblank(video_hblank),
    .video_vblank(video_vblank),
    .ce_pix(ce_pix),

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
    .hs_data_out(hs_data_out),
    .hs_write(hs_write),

    .z80_0_i(z80_0_i), .z80_0_o(z80_0_o), .mb88_0_i(mb88_0_i), .mb88_0_o(mb88_0_o),
    .rom_cpu_a(rom_cpu_a), .rom0_d(rom0_d), .rom1_d(rom1_d), .rom2_d(rom2_d), .rom3_d(rom3_d), .rom4_d(rom4_d),
    .rom5_d(rom5_d), .blit0_d(blit0_d), .blit1_d(blit1_d), .blit2_d(blit2_d), .blit3_d(blit3_d),
    .blitrom_a(blitrom_a), .blitrom_d(blitrom_d), .mcu_prog_a(mcu_prog_a), .mcu_prog_d(mcu_prog_d),
    .mcu_prot_a(mcu_prot_a), .mcu_prot_d(mcu_prot_d),
    .pr_i(pr_i), .pr_o(pr_o)
);

wire signed [15:0] snd_mono;

Kangaroo_SND snd_board
(
    .reset(reset),
    .clk_10m(clk_10m),

    .sound_latch(cpu_sound_latch),
    .sound_latch_wr(cpu_sound_latch_wr),

    .vblank(video_vblank),

    .sound_out(snd_mono),

    .pause(pause),

    .z80_1_i(z80_1_i), .z80_1_o(z80_1_o), .ay_0_i(ay_0_i), .ay_0_o(ay_0_o),
    .snd_rom_a(snd_rom_a), .snd_rom_d(snd_rom_d), .sp_i(sp_i), .sp_o(sp_o)
);

assign sound_l = snd_mono;
assign sound_r = snd_mono;

assign video_r = {raw_r, raw_r, raw_r[2:1]};
assign video_g = {raw_g, raw_g, raw_g[2:1]};
assign video_b = {raw_b, raw_b, raw_b, raw_b};

endmodule
