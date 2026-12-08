# Pac-Man feature expansion: design

Approved by Daniel on 2026-12-08. (D) = Daniel's request, (C) = Claude's
choice that Daniel saw and approved; he can still change it.

## Project

- VHDL Pac-Man for the Digilent Cmod A7-35T (`xc7a35tcpg236-1`), JHU 520.424
  FPGA Synthesis Lab final project. Four-person team.
- 640x480 VGA, 25.2 MHz pixel clock from an MMCM, 32x32 tiles, 20x15 tile map
  (row 0 is the HUD). VGA output is 2 bits per colour channel.
- Inputs: BTN0 = reset, BTN1 = start, four direction buttons (active low).

### File owners (README.md)

| Owner | Files |
|---|---|
| Annabelle | `vga_sync.vhd`, `renderer.vhd` |
| Deva | `btn_debounce.vhd`, `pacman_ctrl.vhd` |
| Daniel | `ghost.vhd`, `lfsr16.vhd` |
| Anne | `game_state.vhd`, `pacman_top.vhd`, `pacman_imp.vhd`, `pacman.xdc` |
| Whole team | `pacman_pkg.vhd` |

## Baseline (measured 2026-12-08, Vivado 2025.1, routed)

| Resource | Used | Available | % |
|---|---|---|---|
| Slice LUTs | 4,265 | 20,800 | 20.50 |
| Slice registers | 625 | 41,600 | 1.50 |
| Block RAM tiles | 0 | 50 | 0 |
| DSPs | 0 | 90 | 0 |

Timing met, WNS +11.48 ns on the 39.68 ns pixel clock. All seven unit test
benches pass in xsim 2025.1.

Target: at least 80% of LUTs (about 16,640). Source: Lecture 1, "targetting a
20% utilization of the FPGA resources per team member", times four members.

## Approved features

1. **More maps** (D). Four mazes in a ROM with a map-select register; winning
   advances to the next maze (C).
2. **Tunnel** (D). One open row at the left and right edges; Pac-Man and
   ghosts wrap from one side to the other. The renderer draws a sprite that
   straddles the edge (C).
3. **Invincible mode** (D), so the win screen can be reached by eating every
   pellet. BTN1 while PLAYING toggles it; shown in the HUD (C).
4. **Frightened mode** (Daniel calls it "scatter mode"; the existing timed
   corner mode keeps the name scatter) (C).
   - Ghosts flash blue and white the whole time (D).
   - An eaten ghost turns white and goes back to the middle (D), then
     resumes normal behaviour (C).
   - Triggered by four power pellets per maze (C).
   - Ghosts slow down while frightened (C).
5. **Cherries** (D). Appear under the ghost house after a set number of
   pellets, give bonus points, time out (C).
6. **Utilization** (D). Artwork as constant ROMs read without an output
   register so they stay in LUTs (Lecture 11 distributed style): full-screen
   title, win and game-over pictures and multi-colour animated sprites. Each
   ROM has a generic that switches it to registered-read block RAM (C).
7. **`CHANGES.md`** (D): every change, which file, who is responsible, and the
   lecture reference used.

## Lecture references

| Technique | Where |
|---|---|
| 20% utilization per team member | Lecture 1, "Project Continued" |
| Async reset, power-on values, edge detection, clock enables | Lectures 2, 3, 7 |
| Two-segment coding, padding before compare | Lecture 4 |
| Multiplication, avoiding latches | Lecture 5 |
| `RAMB36E1` / `RAMB18E1`, synchronous read, ROM contents | Lecture 6 |
| Arrays of `std_logic_vector` to infer memory; object-based VGA rendering | Lecture 7 |
| LFSR, maximal-length taps | Lecture 9 |
| Packages for team projects; `_top` / `_imp` / `_sim` split | Lecture 10 |
| Block RAM and distributed RAM inference templates, pitfalls | Lecture 11 |

Lecture 11 pitfalls: one inferred RAM per process; do not manipulate address
or data bits inside the RAM process; a registered output turns distributed
RAM into block RAM.

## Working rules

- Local branch `feature/pacman-expansion`; do not push unless Daniel asks.
- Record every change in `CHANGES.md` with the file owner.
- Keep `_i` / `_o` suffixes and the `_top` / `_imp` / `_sim` structure.
- Update the testbenches when ports change.
