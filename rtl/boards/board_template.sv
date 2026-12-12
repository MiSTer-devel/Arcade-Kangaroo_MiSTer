//============================================================================
//  board_template.sv - start a new Kangaroo-core board by copying this file (NOT in files.qip, never compiled).
//  Copyright (C) 2026 Rodimus
//
//  Boards never instantiate a CPU, MCU, sound chip, ROM store or board RAM. They live ONCE in the dispatcher
//  rtl/kangaroo_dispatcher.sv: Z80s z80_0 (main) / z80_1 (sound) on z80r_* buses, MB8841 mb88_0 (mb88_*), AY-3-8910 ay_0
//  (ay8910_i_t / ay8910_o_t), the ROM blocks (all index 0, tools/gen_mra.py REGIONS: the packed store `rom` = maincpu on
//  port A / audiocpu on port B, and the ROM_PARALLEL blocks blitrom (CPU bank window + blitter), mcu_prog, mcu_prot) and
//  the board RAM pool: dual-port pr 0-8 (1K work RAM, 16K VRAM byte lanes x 8) and the single-port sp 0 (1K sound RAM,
//  port A of pram_i_t).
//  To add a board: copy this file to rtl/boards/<board>/<board>.sv, add it to files.qip + verilator/Makefile,
//  instance it in the dispatcher, put its buses on the pools there and tie what it doesn't use to '0. A RAM bigger
//  than its block = grow the block, never a private dpram_dc / spram. ROM images: load decode by index-0 address
//  only (a new region = a REGIONS entry in tools/gen_mra.py), NEVER by a game flag. A RAM / chip that truly can't pool = "// POOL-EXCEPTION: <reason>" on its
//  instance line + a Pool contract row (Claude/ vault note). verilator/common/pool_check.sh (POOL_MODS) enforces it.
//============================================================================

module board_template
(
    input  logic        clk,            // 10 MHz
    input  logic        reset,          // core reset | this board inactive
    input  logic        pause,

    output chip_pool_pkg::z80r_i_t z80_1_i,
    input  chip_pool_pkg::z80r_o_t z80_1_o,
    output chip_pool_pkg::ay8910_i_t  ay_0_i,
    input  chip_pool_pkg::ay8910_o_t   ay_0_o,

    output logic [11:0] snd_rom_a,      // sound ROM block read port
    input  logic  [7:0] snd_rom_d,

    output ram_pool_pkg::pram_i_t  sp_i,
    input  ram_pool_pkg::pram_o_t  sp_o,

    output logic signed [15:0] sound_out
);

assign z80_1_i   = '0;
assign ay_0_i    = '0;
assign snd_rom_a = 12'd0;
assign sp_i      = '0;
assign sound_out = 16'sd0;

endmodule
