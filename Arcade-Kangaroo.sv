//============================================================================
//
//  Kangaroo: Sun Electronics arcade hardware for MiSTer
//  Copyright (C) 2026 Rodimus
//
//  Top level from the RodimusCoresMaster template (Konami82 / Pac-Man lineage, MikeJ / Sorgelig)
//
//  Permission is hereby granted, free of charge, to any person obtaining a
//  copy of this software and associated documentation files (the "Software"),
//  to deal in the Software without restriction, including without limitation
//  the rights to use, copy, modify, merge, publish, distribute, sublicense,
//  and/or sell copies of the Software, and to permit persons to whom the
//  Software is furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in
//  all copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
//  FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
//  DEALINGS IN THE SOFTWARE.
//
//============================================================================

module emu
(
    `include "sys/emu_ports.vh"
);

wire        CLK_40M;                    // video
wire        CLK_10M;                    // board master clock (CLK_SYS)
wire        locked;
wire [31:0] status;
wire  [1:0] buttons;
wire        forced_scandoubler;
wire [10:0] ps2_key;

wire        ioctl_download;
wire        ioctl_upload;
wire        ioctl_upload_req;
wire  [7:0] ioctl_index;
wire        ioctl_wr;
wire [24:0] ioctl_addr;
wire  [7:0] ioctl_dout;
wire  [7:0] ioctl_din;

wire [15:0] joystick_0, joystick_1;

wire [21:0] gamma_bus;
wire        direct_video;
wire        video_rotated;

wire        pause_cpu;
wire        hblank, vblank;

assign ADC_BUS  = 'Z;
assign USER_OUT = '1;
assign {UART_RTS, UART_TXD, UART_DTR} = 0;
assign {SD_SCK, SD_MOSI, SD_CS} = 'Z;
assign {SDRAM_DQ, SDRAM_A, SDRAM_BA, SDRAM_CLK, SDRAM_CKE, SDRAM_DQML, SDRAM_DQMH, SDRAM_nWE, SDRAM_nCAS, SDRAM_nRAS, SDRAM_nCS} = 'Z;

assign VGA_F1         = 0;
assign VGA_SCALER     = 0;
assign VGA_DISABLE    = 0;
assign FB_FORCE_BLANK = 0;
assign HDMI_FREEZE    = 0;
assign HDMI_BLACKOUT  = 0;
assign HDMI_BOB_DEINT = 0;

wire signed [15:0] audio_l, audio_r;
assign AUDIO_L   = pause_cpu ? 16'd0 : audio_l;
assign AUDIO_R   = pause_cpu ? 16'd0 : audio_r;
assign AUDIO_S   = 1;
assign AUDIO_MIX = 0;

assign LED_DISK  = 0;
assign LED_POWER = 0;
assign LED_USER  = ioctl_download;
assign BUTTONS   = 0;

/////////////////////////////  OSD / HPS  /////////////////////////////

wire [1:0] ar = status[14:13];
assign VIDEO_ARX = status[12] ? ((!ar) ? 12'd4 : (ar - 1'd1)) : ((!ar) ? 12'd3 : (ar - 1'd1));
assign VIDEO_ARY = status[12] ? ((!ar) ? 12'd3 : 12'd0) : ((!ar) ? 12'd4 : 12'd0);

`include "build_id.v"
localparam CONF_STR = {
	"KANGAROO;;",
	"P1,Video Options;",
	"P1ODE,Aspect Ratio,Original,Full screen,[ARC1],[ARC2];",
	"P1OC,Orientation,Vert,Horz;",
	"P1OM,Flip Screen,Off,On;",
	"P1OFH,Scandoubler Fx,None,HQ2x,CRT 25%,CRT 50%,CRT 75%;",
	"P1O36,H Center,0,+1,+2,+3,+4,+5,+6,+7,-8,-7,-6,-5,-4,-3,-2,-1;",
	"P1O79,V Center,0,+1,+2,+3,-4,-3,-2,-1;",
	"-;",
	"P2,Pause Options;",
	"P2OP,Pause when OSD is open,On,Off;",
	"P2OQ,Dim video after 10s,On,Off;",
	"-;",
	"P3,High Score Options;",
	"P3OR,Autosave Hiscores,Off,On;",
	"-;",
	"DIP;",
	"-;",
	"R0,Reset;",
	"J1,Button1,Button2,Coin,Start 1P,Start 2P,Pause;",
	"jn,A,B,Select,Start,R,L;",
	"V,v",`BUILD_DATE
};

hps_io #(.CONF_STR(CONF_STR)) hps_io
(
	.clk_sys(CLK_10M),
	.HPS_BUS(HPS_BUS),
	.EXT_BUS(),
	.gamma_bus(gamma_bus),
	.direct_video(direct_video),
	.video_rotated(video_rotated),

	.forced_scandoubler(forced_scandoubler),

	.buttons(buttons),
	.status(status),
	.status_menumask({direct_video}),

	.ioctl_download(ioctl_download),
	.ioctl_upload(ioctl_upload),
	.ioctl_upload_req(ioctl_upload_req),
	.ioctl_wr(ioctl_wr),
	.ioctl_addr(ioctl_addr),
	.ioctl_dout(ioctl_dout),
	.ioctl_din(ioctl_din),
	.ioctl_index(ioctl_index),

	.joystick_0(joystick_0),
	.joystick_1(joystick_1),
	.ps2_key(ps2_key)
);

/////////////////////////////  Clocks / reset  /////////////////////////////

pll pll
(
	.refclk(CLK_50M),
	.rst(0),
	.outclk_0(CLK_40M),
	.outclk_1(CLK_10M),
	.locked(locked)
);

assign CLK_VIDEO = CLK_40M;

wire reset = RESET | status[0] | buttons[1] | ioctl_download;

/////////////////////////////  Controls  /////////////////////////////

// ctl_keyboard: kb [0] up [1] down [2] left [3] right [4] ctrl [6] 1 [7] 2 [8] 5 [9] 6 [10] 9 (service) [12] P;
// kbx [0] = left shift (extra key 0x12)
/* verilator lint_off UNUSED */
wire [12:0] kb;
wire  [0:0] kbx;
/* verilator lint_on UNUSED */
ctl_keyboard #(.NX(1), .NXO(1), .XKEYS(24'h10_12_00)) u_kb(.clk(CLK_10M), .ps2_key(ps2_key), .pause(pause_cpu), .kb(kb),
	.kbx(kbx));

// core byte on ioctl index 5: 1 = Funky Fish (button 1 is not "up"), bit 1 = the set has the MB8841 protection MCU
reg  [7:0] core_mod = 8'd0;
always @(posedge CLK_10M)
	if (ioctl_wr & (ioctl_index == 8'd5))
		core_mod <= ioctl_dout;
wire is_funkyfish = (core_mod == 8'd1);
wire mcu_present  = core_mod[1];

// players 1 / 2: joystick bits 0 R, 1 L, 2 D, 3 U, 4 button 1 (up as well, except Funky Fish), 5 button 2 (punch);
// player 1 pad: 6 coin, 7 start 1P, 8 start 2P, 9 pause; keyboard drives both players
wire m_up1      = kb[0] | joystick_0[3] | (is_funkyfish ? 1'b0 : joystick_0[4]);
wire m_down1    = kb[1] | joystick_0[2];
wire m_left1    = kb[2] | joystick_0[1];
wire m_right1   = kb[3] | joystick_0[0];
wire m_punch_p1 = kb[4] | joystick_0[5];

wire m_up2      = kb[0] | joystick_1[3] | (is_funkyfish ? 1'b0 : joystick_1[4]);
wire m_down2    = kb[1] | joystick_1[2];
wire m_left2    = kb[2] | joystick_1[1];
wire m_right2   = kb[3] | joystick_1[0];
wire m_punch_p2 = kb[4] | joystick_1[5];

wire m_start1   = kb[6] | joystick_0[7];
wire m_start2   = kb[7] | joystick_0[8];
wire m_coin1    = kb[8] | joystick_0[6];
wire m_coin2    = kb[9] | joystick_1[6];
wire m_pause    = kb[12] | joystick_0[9];
wire m_service  = kb[10];

reg [7:0] dip_sw[8] = '{8'h00,8'h00,8'h00,8'h00,8'h00,8'h00,8'h00,8'h00};
always @(posedge CLK_10M) begin
	if (ioctl_wr && (ioctl_index == 8'd254) && !ioctl_addr[24:3])
		dip_sw[ioctl_addr[2:0]] <= ioctl_dout;
end

/////////////////////////////  Board  /////////////////////////////

wire [15:0] hs_address;
wire  [7:0] hs_data_in;
wire  [7:0] hs_data_out;
wire        hs_write_enable;
wire        hs_access_read;
wire        hs_access_write;
wire        hs_pause;
wire        hs_configured;

wire        hs, vs;
wire  [7:0] r, g, b;
wire        ce_pix;

kangaroo_dispatcher board
(
	.reset(~reset),
	.clk_10m(CLK_10M),
	.pause(pause_cpu),
	.crt_flip(status[22]),                     // Flip Screen: the board mirrors its own scanout

	.in0({m_coin2, m_coin1, m_start2, m_start1, m_service}),
	.in1({3'b00, m_punch_p1, m_down1, m_up1, m_left1, m_right1}),
	.in2({3'b00, m_punch_p2, m_down2, m_up2, m_left2, m_right2}),
	.dsw0(dip_sw[0]),
	.mcu_present(mcu_present),

	.video_hsync(hs),
	.video_vsync(vs),
	.video_vblank(vblank),
	.video_hblank(hblank),
	.ce_pix(ce_pix),
	.h_center(status[6:3]),
	.v_center(status[9:7]),
	.video_r(r),
	.video_g(g),
	.video_b(b),

	.sound_l(audio_l),
	.sound_r(audio_r),

	.ioctl_addr(ioctl_addr),
	.ioctl_data(ioctl_dout),
	.ioctl_wr(ioctl_wr),
	.ioctl_index(ioctl_index),

	.hs_address(hs_address),
	.hs_data_in(hs_data_in),
	.hs_data_out(hs_data_out),
	.hs_write(hs_write_enable)
);

hiscore #(
	.HS_ADDRESSWIDTH(16),
	.CFG_ADDRESSWIDTH(3),
	.CFG_LENGTHWIDTH(2)
) hi (
	.*,
	.clk(CLK_10M),
	.paused(pause_cpu),
	.autosave(status[27]),
	.ram_address(hs_address),
	.data_from_ram(hs_data_out),
	.data_to_ram(hs_data_in),
	.data_from_hps(ioctl_dout),
	.data_to_hps(ioctl_din),
	.ram_write(hs_write_enable),
	.ram_intent_read(hs_access_read),
	.ram_intent_write(hs_access_write),
	.pause_cpu(hs_pause),
	.configured(hs_configured)
);

/////////////////////////////  Video  /////////////////////////////

wire [23:0] rgb_out;
pause #(8,8,8,10) pause
(
	.*,
	.clk_sys(CLK_10M),
	.user_button(m_pause),
	.pause_request(hs_pause),
	.options(~status[26:25])
);

// ce_pix for the 40 MHz video side: phase 2 samples after the core's RGB has settled
reg [1:0] ce_pix_div = 2'd0;
always @(posedge CLK_40M) ce_pix_div <= ce_pix_div + 1'd1;
wire ce_pix_2x = (ce_pix_div == 2'd2);

// vertical game: the frame buffer turns it unless Orientation = Horz; Flip Screen is the board's own mirror, not this one
wire rotate_ccw = 0;
wire no_rotate  = status[12] | direct_video;
wire flip       = ~no_rotate;
screen_rotate screen_rotate(.*);

arcade_video #(512, 24) arcade_video
(
	.*,
	.clk_video(CLK_40M),
	.ce_pix(ce_pix_2x),
	.RGB_in(rgb_out),
	.HBlank(hblank),
	.VBlank(vblank),
	.HSync(hs),
	.VSync(vs),
	.fx(status[17:15])
);

endmodule
