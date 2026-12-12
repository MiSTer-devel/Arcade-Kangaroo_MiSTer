#!/usr/bin/env python3
"""Generate MRAs for the Kangaroo core straight from MAME source. Engine: RodimusCoresMaster_MiSTer/tools/mra_lib.py
(its docstring has the release layout, the ioctl index map and the game-ID block).

Usage:
    gen_mra.py <releases_dir> [set ...]      (no sets: every supported set)
    gen_mra.py --check                       every GAME() in DRIVERS accounted for, every ROM_START parsed
    gen_mra.py --rom-budget                  passaudit 5c: index-0 block-RAM footprint vs max-game packing

Index-0 layout (the dispatcher's Shared ROM blocks; laid out for the Sun board family, markham.cpp / ikki.cpp sets
take the same bases, so these MRAs keep their layout):
    0x00000 maincpu            40K  packed store, port A (main CPU)
    0x0A000 audiocpu / subcpu / sub  24K  packed store, port B (sound / sub CPU); Markham's sub 0x4000 ROM at 0x2000
    0x10000 blitter / gfx1 / sprites 48K  ROM_PARALLEL (Kangaroo blitter + the CPU's bank window; Markham sprites)
    0x1C000 gfx2 / tiles       48K  ROM_PARALLEL (Markham tiles)
    0x28000 prot                4K  ROM_PARALLEL (MB8841 data ROM; BanBam's 8K ROM is only addressed to 4K)
    0x2A000 mcu                 2K  ROM_PARALLEL (MB8841 program)
    0x2A800 proms               2K  ROM_PARALLEL (R, G, B, colour lookup)
    0x2B000 scroll_prom / videoattr_proms 512  ROM_PARALLEL (S&S row scroll control; Ikki column attribute)
Boards (game-ID byte 0): 0 Kangaroo (kangaroo.cpp), 1 Markham (markham.cpp, ikki.cpp).
"""
import sys
sys.path.insert(0, "/Work/Projects/RodimusCoresMaster_MiSTer/tools")
import mra_lib

KANGAROO_BTN = {("BUTTON1", 1): 6, ("BUTTON1", 2): 14}     # the game's button = pad B (button 2); pad A = Jump


class Core(mra_lib.Core):
    RBF = "Kangaroo"
    DRIVERS = ["kangaroo.cpp", "markham.cpp", "ikki.cpp"]      # MAME driver files in Useful Information/mame/
    MACRO_HEADERS = []
    CLK_HZ, FRAME_HZ = 10_000_000, 10_000_000 / (640 * 260)   # CLK_10M; screen set_raw(10 MHz, 640, 260)
    ARTWORK = False                 # the top level has no artwork module (Kangaroo artwork waits for the MCR redo)
    ART_NATIVE = (256, 240)
    REGIONS = {
        "maincpu":  (0x00000, 0xA000),
        "audiocpu": (0x0A000, 0x6000),
        "subcpu":   (0x0A000, 0x6000),
        "sub":      (0x0A000, 0x6000),
        "blitter":  (0x10000, 0xC000),
        "gfx1":     (0x10000, 0xC000),
        "gfx2":     (0x1C000, 0xC000),
        "sprites":  (0x10000, 0xC000),
        "tiles":    (0x1C000, 0xC000),
        "prot":     (0x28000, 0x1000),
        "mcu":      (0x2A000, 0x0800),
        "proms":    (0x2A800, 0x0800),
        "scroll_prom": (0x2B000, 0x0100),
        "videoattr_proms": (0x2B000, 0x0200),
    }
    REGION_TRUNCATE = {("banbam", "prot")}          # MCU addresses 12 bits (P:O): the ROM's upper 4K is never read
    ROM_MOVE = {"markham": [("subcpu", 0x4000, 0x2000, 0x2000)]}   # board maps sub 0x4000-0x5FFF there
    ROM_PARALLEL = {
        "blitter": "blitter engine and the main CPU's bank window ($C000) read it in the same clock as the main CPU",
        "prot":    "MB8841 K-port data ROM, read in the same clock as its program and both CPUs",
        "mcu":     "MB8841 program, fetched in the same clock as both CPUs",
        "gfx1":    "Markham sprite engine, reads in the same clock as the tile fetch and both CPUs",
        "gfx2":    "Markham tile fetch, every pixel",
        "proms":   "Markham colour lookup + RGB, every pixel",
        "scroll_prom": "Markham row scroll control, read in the same clock as the tile fetch",
        "sprites": "Ikki sprite engine, reads in the same clock as the tile fetch and both CPUs",
        "tiles":   "Ikki tile fetch, every pixel",
        "videoattr_proms": "Ikki column attribute, every pixel",
    }
    SUPPORTED = {("fnkyfish", "empty_init"): 0, ("kangaroo", "empty_init"): 0, ("kangaroob", "empty_init"): 0,
                 ("markham", "empty_init"): 1, ("strnskil", "empty_init"): 1, ("banbam", "empty_init"): 1,
                 ("ikki", "empty_init"): 1}
    PORTS = [("DSW0",), ("IN0",), ("IN1",), ("IN2",), ("UNUSED4",), ("UNUSED5",)]   # DSW0 first: DIP byte 0 as before
    MK_PORTS = [("DSW1",), ("DSW2",), ("P1",), ("P2",), ("SYSTEM",), ("UNUSED5",)]
    PORTS_BY_MACHINE = {"markham": MK_PORTS, "strnskil": MK_PORTS, "banbam": MK_PORTS, "ikki": MK_PORTS}
    CTL_BY_MACHINE = {"fnkyfish": KANGAROO_BTN, "kangaroo": KANGAROO_BTN, "kangaroob": KANGAROO_BTN}
    BUTTONS_BY_MACHINE = {"fnkyfish": {2: "Bubbles / Tongue"},
                          "kangaroo": {1: "Jump", 2: "Punch"}, "kangaroob": {1: "Jump", 2: "Punch"}}
    # Kangaroo / Funky Fish: the hand MRAs' hiscore wait (0x02FAF080 clocks = 5 s), ported: 298 frames at 60.1 Hz.
    # Markham board: last boot-time write to the hiscore.dat ranges, MAME write taps over 30 s, no inputs (2026-12-11):
    # markham f1, strnskil f0 / f13, pettanp f0 / f14 (banbam identical bytes and frames), ikki table f1 / f3, top-score
    # digits f3 (the game redraws them from the table at f1314).
    HISCORE_INIT_FRAME = {"kangaroo": 298, "fnkyfish": 298, "markham": 1, "strnskil": 13, "pettanp": 14, "ikki": 3}
    HISCORE_FROM = {"banbam": "pettanp"}          # banbam has no entry; its c0c2 table = pettanp's (MAME, same frames)
    MK_FRAME_HZ = 5_000_000 / (320 * 262)         # Markham board: 5 MHz pixel, 320 x 262
    SERIES_BY_PARENT = {"kangaroo": ("Kangaroo", "Platform"), "fnkyfish": ("Funky Fish", "Platform"),
                        "markham": ("Markham", "Shooter"), "strnskil": ("Strength & Skill", "Sports"),
                        "banbam": ("BanBam", "Maze"), "ikki": ("Ikki", "Action")}
    DEFAULT_CATEGORY = "Platform"
    FOUR_PLAYERS = True             # the top level feeds players 3 / 4 (joystick_2 / joystick_3, 7-bit control ids)
    PORT_SLOTS = 6                  # input port slots in the game-ID block: 8 with top level NP = 8 (README)

    def parse_games(self, src=None):
        """mra_lib's GAME regex reads only plain "..." strings; kangarool's GAME() line has u8"..." (master gap)"""
        return super().parse_games((src or self.src).replace('u8"', '"'))

    def hiscore_xml(self, g):
        """START_WAIT counts the board's frames: Markham board 59.64 Hz, Kangaroo 60.10 Hz (same 10 MHz clock)"""
        kg = self.FRAME_HZ
        if self.board(g) == 1:
            self.FRAME_HZ = self.MK_FRAME_HZ
        try:
            return super().hiscore_xml(g)
        finally:
            self.FRAME_HZ = kg

    def flags2(self, g):
        """bit 0: MB8841 fitted (kangaroo / banbam machines); bit 1: pad button 1 also pushes Up (Kangaroo's Jump);
        bit 2: Strength & Skill memory map, bit 3: Ikki memory map (markham board)"""
        return (1 if g["machine"] in ("kangaroo", "banbam") else 0) | \
               (2 if g["machine"] in ("kangaroo", "kangaroob") else 0) | (4 if g["machine"] in ("strnskil", "banbam") else 0) | \
               (8 if g["machine"] == "ikki" else 0)


if __name__ == "__main__":
    Core().main(sys.argv)
