<p align="center">
  <img src="Useful Information/Kangaroo.png" width="800">
  <img src="Useful Information/FunkyFish.png" width="800">
</p>

<h1 align="center">Kangaroo FPGA Core</h1>

<p align="center">
  Arcade hardware implementation for MiSTer FPGA
</p>

---

## Overview

FPGA implementation of **Kangaroo (1982)** and the other Sun Electronics games on two arcade boards: the Kangaroo
board (Kangaroo, Funky Fish) and the Markham board (Markham, Strength & Skill, BanBam, Ikki and their versions).
One core runs them all; the `.mra` you launch selects the game and its board.

This core targets MiSTer FPGA and aims for accurate gameplay behavior, video timing, and sound reproduction.

---

## Core Information

| Field        | Value |
|--------------|--------|
| Core Name    | Kangaroo |
| Developer    | Sun Electronics |
| Players      | 1–2 alternating |

## Games

| Game | Year | Genre | MAME set | Board |
|------|------|-------|----------|-------|
| Kangaroo | 1982 | Platform | `kangaroo` | Kangaroo |
| Kangaroo (Atari) | 1982 | Platform | `kangarooa` | Kangaroo |
| Kangaroo (Löwen-Automaten) | 1982 | Platform | `kangarool` | Kangaroo |
| Kangaroo (bootleg) | 1982 | Platform | `kangaroob` | Kangaroo |
| Funky Fish | 1981 | Platform | `fnkyfish` | Kangaroo |
| Markham | 1983 | Shooter | `markham` | Markham |
| Strength & Skill | 1984 | Sports | `strnskil` | Markham |
| The Guiness (Japan) | 1984 | Sports | `guiness` | Markham |
| BanBam | 1984 | Maze | `banbam` | Markham |
| Pettan Pyuu (Japan) | 1984 | Maze | `pettanp` | Markham |
| Ikki (Japan) | 1985 | Action | `ikki` | Markham |
| Farmers Rebellion | 1985 | Action | `farmer` | Markham |

---

## Controls

Default MiSTer gamepad mapping:

| Kangaroo |
| Input | Action |
|-------|--------|
| D-Pad / Joystick | Move |
| A | Jump |
| B | Punch |
| Select | Insert Coin |
| Start | 1 Player Start |
| Right Shoulder | 2 Player Start |
| Left Shoulder | Pause |

| Funky Fish |
| Input | Action |
|-------|--------|
| D-Pad / Joystick | Move |
| A | Not Used |
| B | Bubbles / Tongue |
| Select | Insert Coin |
| Start | 1 Player Start |
| Right Shoulder | 2 Player Start |
| Left Shoulder | Pause |

| Markham, Strength & Skill, The Guiness |
| Input | Action |
|-------|--------|
| D-Pad / Joystick | Move (8-way) |
| A | Button 1 (Fire) |
| B | Button 2 |
| Select | Insert Coin |
| Start | 1 Player Start |
| Right Shoulder | 2 Player Start |
| Left Shoulder | Pause |

| BanBam, Pettan Pyuu |
| Input | Action |
|-------|--------|
| D-Pad / Joystick | Move (4-way) |
| A | Button 1 |
| Select | Insert Coin |
| Start | 1 Player Start |
| Right Shoulder | 2 Player Start |
| Left Shoulder | Pause |

| Ikki, Farmers Rebellion |
| Input | Action |
|-------|--------|
| D-Pad / Joystick | Move (8-way) |
| A | Button 1 (Fire) |
| Select | Insert Coin |
| Start | 1 Player Start |
| Right Shoulder | 2 Player Start |
| Left Shoulder | Pause |

---

## Features

- Arcade-accurate CPU timing
- Sprite priority and layer handling
- High score saving support on every game
- Two arcade boards in one core (Kangaroo, Markham)
- MiSTer-compatible .mra provided
- Verified ROM definitions with checksums

---

## ROM Requirements

ROM files are **not included**.

To use this arcade core, you must provide legally obtained ROM files.

To simplify setup:

- `.mra` files are provided in the **Releases** section.
- The `.mra` specifies all required ROM files along with checksums.
- The ROM `.zip` filename corresponds to the naming convention used by the MAME project.

For setup instructions and environment configuration, refer to:

MiSTer Arcade ROM guide:  
https://github.com/MiSTer-devel/Main_MiSTer/wiki/Arcade-Roms

---

## Installation

1. Copy the core `.rbf` file to your MiSTer `/_Arcade/cores` folder.
2. Copy the `.mra` files to your MiSTer `/_Arcade` folder (the `_alternatives` folder holds the other versions).
3. Place the appropriate ROM `.zip` files in your `/games/mame` directory.
4. Launch the core from the MiSTer Arcade menu.

---

## Legal Notice

This project contains **no copyrighted game data**.

Users are responsible for obtaining and using ROM files in accordance with applicable laws.

Do not request ROM files in issues or discussions.

---

## Credits

FPGA core development: RodimusFVC 
Original arcade game © Sun Electronics

---
