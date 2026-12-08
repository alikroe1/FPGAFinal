# Pac-Man Feature Expansion Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add four mazes, a wrap-around tunnel, invincible mode, frightened ghosts with power pellets, cherries and full-screen artwork to the VHDL Pac-Man, and raise LUT use from 20.5% to at least 80% of the xc7a35t.

**Architecture:** All maze data stays in the shared package as text converted to ROM constants at elaboration, now indexed by a 2-bit maze number that `game_state` owns. Tunnel wrap is done with two package helpers (`wrap_add`, `wrap_sub`) and a wrapping `tile_is_wall`. Ghost modes (normal / frightened / eaten) live in each `ghost`; `game_state` decides collisions from those modes. Artwork is three 320x224 2-bit pictures in a generated package, read through an `art_rom` entity that is a Lecture 11 distributed ROM by default and a block ROM when its generic says so.

**Tech Stack:** VHDL-2008, Vivado 2025.1 (`C:\Xilinx\2025.1\Vivado\bin`) for xsim simulation and synthesis, Python 3.13 + Pillow 12 for picture generation, Windows PowerShell 5.1.

**Spec:** `docs/superpowers/specs/2026-12-08-pacman-expansion-design.md`

## Global Constraints

- Target part `xc7a35tcpg236-1`; top `pacman_imp`; pixel clock 25.2 MHz (period 39.683 ns). Timing must be met (WNS >= 0).
- LUT goal: Slice LUTs >= 16,640 (80% of 20,800), measured on the routed design.
- Work on local branch `feature/pacman-expansion` only. Do not push.
- Use only techniques from the course lectures; cite them as listed in the spec's "Lecture references" table.
- Port names keep the `_i` / `_o` suffixes. Every port change goes into the component declaration in `pacman_pkg.vhd` and into every instantiation (`pacman_top.vhd`, the module's own `*_sim.vhd`, `game_logic_sim.vhd`) in the same task, so the whole tree compiles after every task.
- Comment style: files that still have a header block (`pacman_pkg.vhd`, `ghost.vhd`, `lfsr16.vhd`, `pacman_ctrl.vhd`, all `*_sim.vhd`) get a new `-- Revision` line. Files whose comments the team removed (`game_state.vhd`, `renderer.vhd`, `pacman_top.vhd`, `pacman_imp.vhd`) get no header and only short comments where the logic is not obvious.
- Simulation: every self-checking test bench must print `<name>: PASS`. Run with `powershell -File scripts/sim.ps1 <bench> ...` (created in Task 0).
- `pacman_imp.vhd` and `pacman.xdc` do not change.
- Do not merge or rebase onto `origin/deva-player-update`; it only rewrites comments in `btn_debounce.vhd` and `pacman_ctrl.vhd` and will be reconciled by the team later (note it in `CHANGES.md`).

## Decisions made in this plan (not in the approved spec; tell Daniel)

| Decision | Value |
|---|---|
| Score | pellet +10 (unchanged), power pellet +50, each eaten ghost +200 (no doubling), cherry +100 |
| After WIN + start | next maze (3 wraps to 0), score and lives kept, READY with auto start |
| After GAME OVER + start | maze 0, score 0, lives 3, title screen |
| Title screen | `state_o = ST_TITLE` ("101") while READY waits for start with no auto start; behaviour otherwise unchanged |
| Frightened movement | random target tile from the (so far unused) `lfsr16`, Lecture 9 |
| Frightened time | 360 ticks (6 s); scatter/chase timer paused meanwhile |
| Speeds | normal ghost 2 px on 3 of 4 ticks; frightened 2 px every other tick; eaten 2 px every tick |
| Eaten ghost | target = its own start tile; becomes normal when it reaches it |
| Cherry | appears on tile (10,12) after the 30th and 80th pellet of a maze, stays 600 ticks (10 s) |
| Invincible | toggled by BTN1 in PLAYING, kept until toggled again or reset; "INV" in HUD cells 12-14 |
| Same tiles in every maze | P (9,12), ghosts (9,7) (10,7) (8,8) (11,8), cherry (10,12); checked by `pacman_pkg_sim` |
| Collision across tunnel | x distance measured the short way round the 640 px screen |

## File Structure

| File | Owner | Change |
|---|---|---|
| `scripts/sim.ps1`, `scripts/sources.txt` | Daniel (tooling) | new: compile + run xsim benches |
| `scripts/synth.tcl`, `scripts/synth.ps1` | Daniel (tooling) | new: batch synthesis + implementation, prints LUT %, BRAM, WNS |
| `scripts/make_art.py` | Daniel (tooling) | new: draws the three pictures, writes `art_pkg.vhd` |
| `.gitignore` | team | new: `build/` |
| `pacman_pkg.vhd` | whole team | four mazes, wall/pellet/power ROM sets, wrapping `tile_is_wall`, `wrap_add/sub`, ghost-mode and timing constants, `ST_TITLE`, component updates, `art_rom` component |
| `pacman_pkg_sim.vhd` | whole team | new: checks the mazes and helpers |
| `art_pkg.vhd` | Annabelle (generated) | new: picture data and palettes |
| `art_rom.vhd` | Annabelle | new: Lecture 11 ROM, LUT or block RAM by generic |
| `game_state.vhd` / `_sim` | Anne | maze register, title code, BCD adder with points, invincible, frightened timer, ghost eating, cherry, tunnel-aware collision |
| `pacman_ctrl.vhd` / `_sim` | Deva | `maze_i`, tunnel wrap |
| `ghost.vhd` / `ghost_sim.vhd` | Daniel | `maze_i`, tunnel wrap, frightened/eaten modes, `rand_i`, `mode_o` |
| `ghost_modes_sim.vhd` | Daniel | new: tunnel and mode tests for one ghost |
| `lfsr16.vhd` | Daniel | unchanged; now instantiated in `pacman_top` |
| `renderer.vhd` / `_sim` | Annabelle | maze walls, tunnel straddle, power pellets, ghost mode colours, skirt animation, cherry sprite, INV, full-screen pictures |
| `pacman_top.vhd` | Anne | wiring, `lfsr16` instance |
| `game_logic_sim.vhd` | team | new ports, tunnel-aware helpers, score invariant, restart rules |
| `CHANGES.md`, `README.md` | team | change log with owners and lecture references |

---

### Task 0: Tooling and ignore file

**Files:**
- Create: `scripts/sim.ps1`, `scripts/sources.txt`, `scripts/synth.tcl`, `scripts/synth.ps1`, `.gitignore`

**Interfaces:**
- Produces: `powershell -File scripts/sim.ps1 <bench>...` prints `ALL PASS: ...` and exits 0, or `FAILED: ...` and exits 1. `powershell -File scripts/synth.ps1` prints a line `RESULT: LUTs=<n> (<pct>%) BRAM=<n> WNS=<ns>` and writes reports to `build/reports/`.

- [ ] **Step 1: Create `scripts/sources.txt`** (compile order; later tasks insert lines where they say)

```text
# Compile order for xsim and synthesis (synthesis skips *_sim.vhd).
# pacman_imp.vhd is added by synth.tcl only (it needs UNISIM).
pacman_pkg.vhd
vga_sync.vhd
renderer.vhd
btn_debounce.vhd
pacman_ctrl.vhd
lfsr16.vhd
ghost.vhd
game_state.vhd
pacman_top.vhd
vga_sync_sim.vhd
renderer_sim.vhd
btn_debounce_sim.vhd
pacman_ctrl_sim.vhd
lfsr16_sim.vhd
ghost_sim.vhd
game_state_sim.vhd
game_logic_sim.vhd
pacman_sim.vhd
```

- [ ] **Step 2: Create `scripts/sim.ps1`**

```powershell
# Compile every file in scripts/sources.txt with the Vivado simulator
# (xvhdl --2008), then elaborate and run each named test bench.
# Usage: powershell -File scripts/sim.ps1 game_state_sim ghost_sim
param([Parameter(Mandatory = $true, ValueFromRemainingArguments = $true)]
      [string[]]$Benches)
$root = Split-Path -Parent $PSScriptRoot
$bin  = "C:\Xilinx\2025.1\Vivado\bin"
$work = Join-Path $root "build\xsim"
New-Item -ItemType Directory -Force $work | Out-Null
Push-Location $work
try {
    $files = Get-Content (Join-Path $PSScriptRoot "sources.txt") |
        Where-Object { $_ -and -not $_.StartsWith("#") } |
        ForEach-Object { Join-Path $root $_.Trim() }
    & "$bin\xvhdl.bat" --2008 @files | Out-File xvhdl.log
    if ($LASTEXITCODE -ne 0) {
        Get-Content xvhdl.log | Select-String "ERROR" | ForEach-Object { $_.Line }
        Write-Host "FAILED: compile"; exit 1
    }
    $failed = @()
    foreach ($tb in $Benches) {
        & "$bin\xelab.bat" $tb -s "${tb}_snap" -debug off | Out-File "$tb.elab.log"
        if ($LASTEXITCODE -ne 0) {
            Get-Content "$tb.elab.log" | Select-String "ERROR" | ForEach-Object { $_.Line }
            $failed += $tb; continue
        }
        & "$bin\xsim.bat" "${tb}_snap" -R | Out-File "$tb.log"
        Get-Content "$tb.log" | Select-String "PASS|FAIL|Error:|CHECK FAILED|Failure" |
            Select-Object -First 30 | ForEach-Object { $_.Line }
        if (-not (Select-String -Path "$tb.log" -SimpleMatch "${tb}: PASS" -Quiet)) {
            $failed += $tb
        }
    }
    if ($failed.Count -gt 0) { Write-Host "FAILED: $($failed -join ', ')"; exit 1 }
    Write-Host "ALL PASS: $($Benches -join ', ')"
} finally { Pop-Location }
```

- [ ] **Step 3: Create `scripts/synth.tcl`**

```tcl
# Batch synthesis + implementation of pacman_imp (non-project mode).
# Reports go to build/reports.  Optional argument "bit" also writes
# build/pacman_imp.bit.
set root [file normalize [file join [file dirname [info script]] ..]]
set out  $root/build/reports
file mkdir $out
set srcs {}
set fh [open $root/scripts/sources.txt]
foreach line [split [read $fh] "\n"] {
    set line [string trim $line]
    if {$line eq "" || [string index $line 0] eq "#"} continue
    if {[string match "*_sim.vhd" $line]} continue
    lappend srcs $root/$line
}
close $fh
lappend srcs $root/pacman_imp.vhd
read_vhdl -vhdl2008 $srcs
read_xdc $root/pacman.xdc
synth_design -top pacman_imp -part xc7a35tcpg236-1
report_utilization -file $out/util_synth.rpt
opt_design
place_design
route_design
report_utilization -file $out/util_routed.rpt
report_timing_summary -file $out/timing.rpt
set u [report_utilization -return_string]
regexp {\|\s*Slice LUTs\s*\|\s*(\d+)} $u -> luts
regexp {\|\s*Block RAM Tile\s*\|\s*([\d.]+)} $u -> bram
set wns [get_property SLACK [lindex [get_timing_paths -max_paths 1 -setup] 0]]
puts "RESULT: LUTs=$luts ([format %.2f [expr {100.0*$luts/20800}]]%) BRAM=$bram WNS=$wns"
if {[lsearch $argv bit] >= 0} {
    write_bitstream -force $root/build/pacman_imp.bit
}
```

- [ ] **Step 4: Create `scripts/synth.ps1`**

```powershell
# Runs scripts/synth.tcl in Vivado batch mode and prints the RESULT line.
# Usage: powershell -File scripts/synth.ps1 [bit]
param([string]$Bit = "")
$root = Split-Path -Parent $PSScriptRoot
New-Item -ItemType Directory -Force (Join-Path $root "build") | Out-Null
Push-Location (Join-Path $root "build")
try {
    $tclArgs = @()
    if ($Bit -eq "bit") { $tclArgs = @("-tclargs", "bit") }
    & "C:\Xilinx\2025.1\Vivado\bin\vivado.bat" -mode batch -nojournal `
        -log vivado.log -source (Join-Path $PSScriptRoot "synth.tcl") @tclArgs |
        Select-String "RESULT:|ERROR" | ForEach-Object { $_.Line }
} finally { Pop-Location }
```

- [ ] **Step 5: Create `.gitignore`**

```text
build/
```

- [ ] **Step 6: Run the existing benches with the new script**

Run: `powershell -File scripts/sim.ps1 game_state_sim ghost_sim pacman_ctrl_sim renderer_sim lfsr16_sim btn_debounce_sim vga_sync_sim`
Expected: last line `ALL PASS: game_state_sim, ghost_sim, pacman_ctrl_sim, renderer_sim, lfsr16_sim, btn_debounce_sim, vga_sync_sim`

- [ ] **Step 7: Run the baseline synthesis** (about 3 minutes)

Run: `powershell -File scripts/synth.ps1`
Expected: `RESULT: LUTs=4265 (20.50%) BRAM=0 WNS=11.4...` (LUT count within ±20 of 4265)

- [ ] **Step 8: Commit**

```bash
git add scripts .gitignore docs
git commit -m "Add xsim/Vivado batch scripts, design spec and plan"
```

---

### Task 1: Package: four mazes, tunnel-aware helpers, new constants

**Files:**
- Modify: `pacman_pkg.vhd` (header, lines 51-105 maze block and helper declarations, lines 116-123 state codes, package body)
- Create: `pacman_pkg_sim.vhd`
- Modify: `scripts/sources.txt` (add `pacman_pkg_sim.vhd` after `vga_sync_sim.vhd`)

**Interfaces:**
- Produces (all in `work.pacman_pkg`):
  - `NUM_MAZES = 4`, `MAZES: maze_set_t`, `MAZE_TXT` (= maze 0)
  - `WALL_ROMS: wall_set_t` (`WALL_ROMS(m)(row)(col)`), `WALL_ROM` (= maze 0)
  - `subtype tile_bits_t is std_logic_vector(NUM_TILES-1 downto 0)`; `MAZE_PELLETS`, `MAZE_POWER: tile_set_t`; `MAZE_PELLET_TOTAL: nat_maze_t` (= 124, 134, 130, 130); `PELLET_INIT`, `PELLET_TOTAL` (maze 0)
  - `build_tiles(txt, chars) return tile_bits_t`, `count_tiles(txt, chars) return natural`
  - `CHERRY_COL = 10`, `CHERRY_ROW = 12`
  - `tile_is_wall(maze: unsigned; col: unsigned; row: unsigned) return std_logic` (column `MAP_COLS` means column 0 and column `2**col'length-1` means column 19); the old `tile_is_wall(col, row)` remains and means maze 0
  - `wrap_add(x: unsigned(9 downto 0); step: natural) return unsigned` and `wrap_sub(...)` (10-bit result, 0..639)
  - `ST_TITLE = "101"`, `GM_NORMAL = "00"`, `GM_FRIGHT = "01"`, `GM_EATEN = "10"`, `FRIGHT_TICKS = 360`, `CHERRY_TICKS = 600`, `CHERRY_AT_1 = 30`, `CHERRY_AT_2 = 80`, `NUM_ART = 3`

- [ ] **Step 1: Write the failing test `pacman_pkg_sim.vhd`**

```vhdl
--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team (shared package test)
-- Create Date:    2026-12-08
-- Design Name:    pacman
-- Module Name:    pacman_pkg_sim
-- Project Name:   FPGA Pac-Man
-- Target Devices: simulation only
-- Tool versions:  Vivado 2025.1 simulator (--2008)
-- Description:
--   Self-checking test of the maze data and helpers in pacman_pkg
--   (Lecture 10 test bench style).  For every maze it checks: blank
--   HUD row, wall rows 1 and 14, exactly one tunnel row with open
--   ends, 4 power pellets, P / G / C on the same tiles as maze 0,
--   every open tile reachable from P (with tunnel wrap), the pellet
--   totals, and that the wall ROM matches the text.  It also checks
--   tile_is_wall at the tunnel ends and wrap_add / wrap_sub.
-- Dependencies:   pacman_pkg
-- Revision:
-- Revision 0.01 - File Created
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity pacman_pkg_sim is
end pacman_pkg_sim;

architecture arch of pacman_pkg_sim is
begin
    process
        variable errors: natural := 0;
        variable checks: natural := 0;
        type int_tiles_t is array (0 to NUM_TILES-1) of integer;
        variable seen:   int_tiles_t;
        variable queue:  int_tiles_t;
        variable qh, qt, cur, c, r, nc, nr, n, tun: integer;
        type int4_t is array (0 to 3) of integer;
        constant DC: int4_t := (1, -1, 0, 0);
        constant DR: int4_t := (0, 0, -1, 1);
        constant ZERO: tile_bits_t := (others => '0');

        procedure check(cond: boolean; msg: string) is
        begin
            checks := checks + 1;
            if (not cond) then
                errors := errors + 1;
                report "CHECK FAILED: " & msg severity error;
            end if;
        end procedure;

        function ch(m: natural; rr: natural; cc: natural) return character is
        begin
            return MAZES(m)(rr)(cc+1);
        end function;

        function u(v: natural; w: natural) return unsigned is
        begin
            return to_unsigned(v, w);
        end function;
    begin
        for m in 0 to NUM_MAZES-1 loop
            check(MAZES(m)(0) = (1 to MAP_COLS => ' '),
                  "maze " & integer'image(m) & ": row 0 not blank");
            check(MAZES(m)(1) = (1 to MAP_COLS => '#'),
                  "maze " & integer'image(m) & ": row 1 not wall");
            check(MAZES(m)(MAP_ROWS-1) = (1 to MAP_COLS => '#'),
                  "maze " & integer'image(m) & ": last row not wall");

            -- exactly one tunnel row, both ends ' '
            n := 0;
            tun := -1;
            for rr in 1 to MAP_ROWS-1 loop
                if (ch(m, rr, 0) /= '#') or (ch(m, rr, MAP_COLS-1) /= '#') then
                    n := n + 1;
                    tun := rr;
                    check((ch(m, rr, 0) = ' ') and (ch(m, rr, MAP_COLS-1) = ' '),
                          "maze " & integer'image(m) & ": tunnel ends not ' '");
                end if;
            end loop;
            check(n = 1, "maze " & integer'image(m) & ": " &
                  integer'image(n) & " tunnel rows");

            -- fixed tiles and counts
            check(build_tiles(MAZES(m), "P") = build_tiles(MAZES(0), "P"),
                  "maze " & integer'image(m) & ": P moved");
            check(build_tiles(MAZES(m), "G") = build_tiles(MAZES(0), "G"),
                  "maze " & integer'image(m) & ": G moved");
            check(build_tiles(MAZES(m), "C") = build_tiles(MAZES(0), "C"),
                  "maze " & integer'image(m) & ": C moved");
            check(count_tiles(MAZES(m), "o") = 4,
                  "maze " & integer'image(m) & ": not 4 power pellets");
            check(count_tiles(MAZES(m), ".o") = MAZE_PELLET_TOTAL(m),
                  "maze " & integer'image(m) & ": MAZE_PELLET_TOTAL wrong");
            check(MAZE_PELLET_TOTAL(m) > CHERRY_AT_2,
                  "maze " & integer'image(m) & ": too few pellets");
            check((MAZE_POWER(m) and not MAZE_PELLETS(m)) = ZERO,
                  "maze " & integer'image(m) & ": power tile not a pellet");

            -- wall ROM equals the text
            n := 0;
            for rr in 0 to MAP_ROWS-1 loop
                for cc in 0 to MAP_COLS-1 loop
                    if ((ch(m, rr, cc) = '#') xor
                        (tile_is_wall(u(m, 2), u(cc, 6), u(rr, 6)) = '1')) then
                        n := n + 1;
                    end if;
                end loop;
            end loop;
            check(n = 0, "maze " & integer'image(m) & ": wall ROM differs");

            -- every open tile reachable from P (columns wrap)
            for i in 0 to NUM_TILES-1 loop
                seen(i) := 0;
            end loop;
            queue(0) := PAC_START_ROW*MAP_COLS + PAC_START_COL;
            seen(queue(0)) := 1;
            qh := 0;
            qt := 1;
            while (qh < qt) loop
                cur := queue(qh);
                qh := qh + 1;
                c := cur mod MAP_COLS;
                r := cur / MAP_COLS;
                for d in 0 to 3 loop
                    nc := (c + DC(d) + MAP_COLS) mod MAP_COLS;
                    nr := r + DR(d);
                    if (nr >= 1) and (nr < MAP_ROWS) then
                        if (ch(m, nr, nc) /= '#') and
                           (seen(nr*MAP_COLS+nc) = 0) then
                            seen(nr*MAP_COLS+nc) := 1;
                            queue(qt) := nr*MAP_COLS+nc;
                            qt := qt + 1;
                        end if;
                    end if;
                end loop;
            end loop;
            n := 0;
            for rr in 1 to MAP_ROWS-1 loop
                for cc in 0 to MAP_COLS-1 loop
                    if (ch(m, rr, cc) /= '#') and (seen(rr*MAP_COLS+cc) = 0) then
                        n := n + 1;
                    end if;
                end loop;
            end loop;
            check(n = 0, "maze " & integer'image(m) & ": " &
                  integer'image(n) & " unreachable tiles");

            -- tunnel ends seen through tile_is_wall
            if (tun > 0) then
                check(tile_is_wall(u(m, 2), u(MAP_COLS, 6), u(tun, 6)) = '0',
                      "maze " & integer'image(m) & ": col 20 on tunnel row");
                check(tile_is_wall(u(m, 2), u(63, 6), u(tun, 6)) = '0',
                      "maze " & integer'image(m) & ": col -1 (6 bit)");
                check(tile_is_wall(u(m, 2), u(31, 5), u(tun, 5)) = '0',
                      "maze " & integer'image(m) & ": col -1 (5 bit)");
            end if;
            check(tile_is_wall(u(m, 2), u(MAP_COLS, 6), u(2, 6)) = '1',
                  "maze " & integer'image(m) & ": col 20 on row 2");
            check(tile_is_wall(u(m, 2), u(63, 6), u(2, 6)) = '1',
                  "maze " & integer'image(m) & ": col -1 on row 2");
            check(tile_is_wall(u(m, 2), u(25, 6), u(4, 6)) = '1',
                  "maze " & integer'image(m) & ": col 25");
            check(tile_is_wall(u(m, 2), u(4, 6), u(MAP_ROWS, 6)) = '1',
                  "maze " & integer'image(m) & ": row 15");
        end loop;

        check(wrap_add(u(SCREEN_W-2, 10), 2) = 0, "wrap_add at right edge");
        check(wrap_add(u(100, 10), 2) = 102, "wrap_add in the middle");
        check(wrap_sub(u(0, 10), 2) = SCREEN_W-2, "wrap_sub at left edge");
        check(wrap_sub(u(100, 10), 2) = 98, "wrap_sub in the middle");
        check((PAC_START_COL = 9) and (PAC_START_ROW = 12), "P tile");
        check((CHERRY_COL = 10) and (CHERRY_ROW = 12), "C tile");
        check((GHOST_START_COL(0) = 9) and (GHOST_START_ROW(0) = 7) and
              (GHOST_START_COL(3) = 11) and (GHOST_START_ROW(3) = 8),
              "G tiles");
        check(PELLET_INIT = MAZE_PELLETS(0), "PELLET_INIT alias");
        check(PELLET_TOTAL = MAZE_PELLET_TOTAL(0), "PELLET_TOTAL alias");
        check(WALL_ROM = WALL_ROMS(0), "WALL_ROM alias");
        check((MAZE_PELLET_TOTAL(0) = 124) and (MAZE_PELLET_TOTAL(1) = 134) and
              (MAZE_PELLET_TOTAL(2) = 130) and (MAZE_PELLET_TOTAL(3) = 130),
              "pellet totals");

        if (errors = 0) then
            report "pacman_pkg_sim: PASS (" & integer'image(checks) & " checks)";
        else
            report "pacman_pkg_sim: FAIL (" & integer'image(errors) & " of " &
                   integer'image(checks) & " checks failed)" severity error;
        end if;
        wait;
    end process;
end arch;
```

Add `pacman_pkg_sim.vhd` to `scripts/sources.txt` on the line after `vga_sync_sim.vhd`.

- [ ] **Step 2: Run it to verify it fails**

Run: `powershell -File scripts/sim.ps1 pacman_pkg_sim`
Expected: `FAILED: compile` with xvhdl errors such as `'mazes' is not declared` / `'build_tiles' is not declared`.

- [ ] **Step 3: Edit the package header revision list** (after the `-- Revision:` line)

```vhdl
-- Revision 0.03 - Four mazes (MAZES), tunnel row with wrapping
--                 tile_is_wall, wrap_add / wrap_sub, power pellets
--                 ('o'), cherry tile ('C'), ST_TITLE, ghost modes,
--                 timing constants, new component ports (see CHANGES.md)
```

- [ ] **Step 4: Replace the maze block and helper declarations**

Replace everything from the comment line `-- The maze.  '#' = wall, ...` (line 52) through the declaration `function tile_index(col: unsigned; row: unsigned) return natural;` (line 105) with:

```vhdl
    -- The mazes.  '#' = wall, '.' = pellet, 'o' = power pellet,
    -- ' ' = empty floor, 'P' = Pac-Man start tile, 'G' = ghost start
    -- tiles (4), 'C' = cherry tile (empty floor).  Row 0 is the HUD and
    -- stays blank.  Rows 1 and 14 are walls.  Columns 0 and 19 are
    -- walls except on one tunnel row, whose end tiles are ' ' and where
    -- sprites wrap from one side of the screen to the other.
    -- P, G and C are on the same tiles in every maze (the start tiles
    -- are generics); pacman_pkg_sim checks this and that every open
    -- tile can be reached.
    ----------------------------------------------------------------------
    constant NUM_MAZES: natural := 4;
    type maze_txt_t is array (0 to MAP_ROWS-1) of string(1 to MAP_COLS);
    type maze_set_t is array (0 to NUM_MAZES-1) of maze_txt_t;
    constant MAZES: maze_set_t := (
        (   -- maze 0: the first maze, tunnel on row 10
            "                    ",   -- 0  HUD
            "####################",   -- 1
            "#o.......##.......o#",   -- 2
            "#.##.###.##.###.##.#",   -- 3
            "#..................#",   -- 4
            "#.##.#.######.#.##.#",   -- 5
            "#....#...##...#....#",   -- 6
            "####.###.GG.###.####",   -- 7
            "####.#..G..G..#.####",   -- 8
            "####.#.######.#.####",   -- 9
            " ........##........ ",   -- 10 tunnel
            "#.##.###.##.###.##.#",   -- 11
            "#o.......PC.......o#",   -- 12
            "#.#...#.####.#...#.#",   -- 13
            "####################"    -- 14
        ),
        (   -- maze 1: tunnel on row 8
            "                    ",
            "####################",
            "#o..#....##....#..o#",
            "#.#.#.##.##.##.#.#.#",
            "#.#..............#.#",
            "#...#.#.####.#.#...#",
            "###..#........#..###",
            "####.###.GG.###.####",
            " ....#..G..G..#.... ",
            "####.#.######.#.####",
            "#..................#",
            "#.##.#.######.#.##.#",
            "#o...#...PC...#...o#",
            "#...#..#....#..#...#",
            "####################"
        ),
        (   -- maze 2: tunnel on row 4
            "                    ",
            "####################",
            "#o....#......#....o#",
            "#.##.##.#..#.##.##.#",
            " .................. ",
            "#.#.##.######.##.#.#",
            "#.#...#......#...#.#",
            "####.###.GG.###.####",
            "####.#..G..G..#.####",
            "####.#.######.#.####",
            "#........##........#",
            "#.#.##.#....#.##.#.#",
            "#o#....#.PC.#....#o#",
            "#...#....##....#...#",
            "####################"
        ),
        (   -- maze 3: tunnel on row 6
            "                    ",
            "####################",
            "#o.#............#.o#",
            "#.#..#..####..#..#.#",
            "#.#.##........##.#.#",
            "#...#..#.##.#..#...#",
            " ....#........#.... ",
            "####.###.GG.###.####",
            "####.#..G..G..#.####",
            "####.#.######.#.####",
            "#....#........#....#",
            "#.##.#...##...#.##.#",
            "#o..#....PC....#..o#",
            "#.##..#.####.#..##.#",
            "####################"
        )
    );
    constant MAZE_TXT: maze_txt_t := MAZES(0);  -- first maze

    -- Wall ROMs: WALL_ROMS(maze)(row)(col) = '1' when that tile is a wall.
    type wall_rom_t is array (0 to MAP_ROWS-1)
        of std_logic_vector(MAP_COLS-1 downto 0);
    type wall_set_t is array (0 to NUM_MAZES-1) of wall_rom_t;
    function build_walls(txt: maze_txt_t) return wall_rom_t;
    constant WALL_ROMS: wall_set_t;
    constant WALL_ROM:  wall_rom_t;   -- maze 0

    -- One bit per tile, index = row*MAP_COLS+col.
    subtype tile_bits_t is std_logic_vector(NUM_TILES-1 downto 0);
    type tile_set_t is array (0 to NUM_MAZES-1) of tile_bits_t;
    type nat_maze_t is array (0 to NUM_MAZES-1) of natural;
    -- '1' on the tiles whose character is one of chars
    function build_tiles(txt: maze_txt_t; chars: string) return tile_bits_t;
    function count_tiles(txt: maze_txt_t; chars: string) return natural;
    constant MAZE_PELLETS:      tile_set_t;  -- '.' and 'o'
    constant MAZE_POWER:        tile_set_t;  -- 'o' only
    constant MAZE_PELLET_TOTAL: nat_maze_t;  -- 124, 134, 130, 130
    constant PELLET_INIT:       tile_bits_t; -- maze 0
    constant PELLET_TOTAL:      natural;     -- maze 0

    -- Start tiles found in the maze text (n = which occurrence, 0..)
    function find_col(txt: maze_txt_t; ch: character; n: natural)
        return natural;
    function find_row(txt: maze_txt_t; ch: character; n: natural)
        return natural;
    type nat_array_t is array (0 to NUM_GHOSTS-1) of natural;
    constant PAC_START_COL:   natural;
    constant PAC_START_ROW:   natural;
    constant GHOST_START_COL: nat_array_t;
    constant GHOST_START_ROW: nat_array_t;
    constant CHERRY_COL:      natural;
    constant CHERRY_ROW:      natural;

    ----------------------------------------------------------------------
    -- Helper functions (all synthesizable, pure)
    ----------------------------------------------------------------------
    -- '1' if tile (col,row) of the maze is a wall or outside the map.
    -- col = MAP_COLS (right of column 19) and col = 2**col'length-1
    -- (column 0 minus 1) are the tiles across the tunnel.
    function tile_is_wall(maze: unsigned; col: unsigned; row: unsigned)
        return std_logic;
    -- The same for maze 0 (used by the test benches).
    function tile_is_wall(col: unsigned; row: unsigned) return std_logic;
    -- row*MAP_COLS+col, for indexing the pellet vector.
    function tile_index(col: unsigned; row: unsigned) return natural;
    -- x+step and x-step on the 640 px wide screen, wrapping round for
    -- the tunnel.  x and the result are 0..SCREEN_W-1.
    function wrap_add(x: unsigned(9 downto 0); step: natural)
        return unsigned;
    function wrap_sub(x: unsigned(9 downto 0); step: natural)
        return unsigned;
```

- [ ] **Step 5: Add the new codes and constants** after `constant ST_GAMEOVER: ... := "100";`

```vhdl
    constant ST_TITLE:    std_logic_vector(2 downto 0) := "101";

    ----------------------------------------------------------------------
    -- Ghost modes (2 bits) driven by ghost, read by game_state, renderer
    ----------------------------------------------------------------------
    constant GM_NORMAL: std_logic_vector(1 downto 0) := "00";
    constant GM_FRIGHT: std_logic_vector(1 downto 0) := "01";
    constant GM_EATEN:  std_logic_vector(1 downto 0) := "10";

    -- Times in frame ticks (60 per second) and cherry pellet counts
    constant FRIGHT_TICKS: natural := 360;  -- frightened time, 6 s
    constant CHERRY_TICKS: natural := 600;  -- cherry stays 10 s
    constant CHERRY_AT_1:  natural := 30;   -- pellets eaten in a maze
    constant CHERRY_AT_2:  natural := 80;   -- when a cherry appears

    -- Full-screen pictures in art_pkg: 0 title, 1 win, 2 game over
    constant NUM_ART: natural := 3;
```

- [ ] **Step 6: Replace the package body functions and constants**

Replace `build_pellets` and `count_pellets` (body lines 301-326) with:

```vhdl
    function build_tiles(txt: maze_txt_t; chars: string)
        return tile_bits_t is
        variable ret: tile_bits_t := (others => '0');
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                for k in chars'range loop
                    if (txt(r)(c+1) = chars(k)) then
                        ret(r*MAP_COLS+c) := '1';
                    end if;
                end loop;
            end loop;
        end loop;
        return ret;
    end build_tiles;

    function count_tiles(txt: maze_txt_t; chars: string) return natural is
        variable n: natural := 0;
    begin
        for r in 0 to MAP_ROWS-1 loop
            for c in 0 to MAP_COLS-1 loop
                for k in chars'range loop
                    if (txt(r)(c+1) = chars(k)) then
                        n := n+1;
                    end if;
                end loop;
            end loop;
        end loop;
        return n;
    end count_tiles;
```

Replace the constant block from `constant WALL_ROM: wall_rom_t := build_walls(MAZE_TXT);` through the end of `GHOST_START_ROW` (body lines 362-374) with:

```vhdl
    constant WALL_ROMS: wall_set_t := (
        build_walls(MAZES(0)), build_walls(MAZES(1)),
        build_walls(MAZES(2)), build_walls(MAZES(3)));
    constant WALL_ROM: wall_rom_t := WALL_ROMS(0);
    constant MAZE_PELLETS: tile_set_t := (
        build_tiles(MAZES(0), ".o"), build_tiles(MAZES(1), ".o"),
        build_tiles(MAZES(2), ".o"), build_tiles(MAZES(3), ".o"));
    constant MAZE_POWER: tile_set_t := (
        build_tiles(MAZES(0), "o"), build_tiles(MAZES(1), "o"),
        build_tiles(MAZES(2), "o"), build_tiles(MAZES(3), "o"));
    constant MAZE_PELLET_TOTAL: nat_maze_t := (
        count_tiles(MAZES(0), ".o"), count_tiles(MAZES(1), ".o"),
        count_tiles(MAZES(2), ".o"), count_tiles(MAZES(3), ".o"));
    constant PELLET_INIT:  tile_bits_t := MAZE_PELLETS(0);
    constant PELLET_TOTAL: natural     := MAZE_PELLET_TOTAL(0);

    constant PAC_START_COL: natural := find_col(MAZE_TXT, 'P', 0);
    constant PAC_START_ROW: natural := find_row(MAZE_TXT, 'P', 0);
    constant GHOST_START_COL: nat_array_t := (
        find_col(MAZE_TXT, 'G', 0), find_col(MAZE_TXT, 'G', 1),
        find_col(MAZE_TXT, 'G', 2), find_col(MAZE_TXT, 'G', 3));
    constant GHOST_START_ROW: nat_array_t := (
        find_row(MAZE_TXT, 'G', 0), find_row(MAZE_TXT, 'G', 1),
        find_row(MAZE_TXT, 'G', 2), find_row(MAZE_TXT, 'G', 3));
    constant CHERRY_COL: natural := find_col(MAZE_TXT, 'C', 0);
    constant CHERRY_ROW: natural := find_row(MAZE_TXT, 'C', 0);
```

Replace the body of `tile_is_wall` (body lines 376-383) with the two versions plus the wrap helpers:

```vhdl
    function tile_is_wall(maze: unsigned; col: unsigned; row: unsigned)
        return std_logic is
        variable c: natural;
    begin
        c := to_integer(col);
        if (c = MAP_COLS) then
            c := 0;                       -- right of column 19
        elsif (c = 2**col'length - 1) then
            c := MAP_COLS-1;              -- left of column 0
        end if;
        if (c >= MAP_COLS) or (to_integer(row) >= MAP_ROWS) then
            return '1';
        end if;
        return WALL_ROMS(to_integer(maze))(to_integer(row))(c);
    end tile_is_wall;

    function tile_is_wall(col: unsigned; row: unsigned) return std_logic is
    begin
        return tile_is_wall(to_unsigned(0, 2), col, row);
    end tile_is_wall;

    function wrap_add(x: unsigned(9 downto 0); step: natural)
        return unsigned is
    begin
        if (to_integer(x) + step >= SCREEN_W) then
            return x + step - SCREEN_W;
        end if;
        return x + step;
    end wrap_add;

    function wrap_sub(x: unsigned(9 downto 0); step: natural)
        return unsigned is
    begin
        if (to_integer(x) < step) then
            return x + (SCREEN_W - step);
        end if;
        return x - step;
    end wrap_sub;
```

- [ ] **Step 7: Run the package test and the old benches**

Run: `powershell -File scripts/sim.ps1 pacman_pkg_sim game_state_sim ghost_sim pacman_ctrl_sim renderer_sim`
Expected: `pacman_pkg_sim: PASS (...)`; `game_state_sim`, `pacman_ctrl_sim` and `renderer_sim` still pass (maze 0 keeps every tile they use: P at (9,12), the corridor at x=352, pellet indices are generic). `ghost_sim` may now report errors **only** for a ghost at x=0 or x>=608 on row 10: the tunnel is open in maze 0 but `ghost.vhd` does not wrap until Task 4. Record that and continue. Any other failure: stop and fix the package.

- [ ] **Step 8: Commit**

```bash
git add pacman_pkg.vhd pacman_pkg_sim.vhd scripts/sources.txt
git commit -m "pacman_pkg: four mazes, tunnel-aware tile_is_wall, wrap helpers, new constants"
```

---

### Task 2: game_state: maze progression, title, points, invincible, frightened, cherry

**Files:**
- Modify: `game_state.vhd` (whole file replaced below)
- Modify: `pacman_pkg.vhd` (component `game_state`)
- Modify: `game_state_sim.vhd`, `pacman_top.vhd`, `game_logic_sim.vhd` (port maps)

**Interfaces:**
- Consumes: Task 1 constants (`MAZE_PELLETS`, `MAZE_POWER`, `MAZE_PELLET_TOTAL`, `CHERRY_*`, `FRIGHT_TICKS`, `GM_*`, `ST_TITLE`).
- Produces: component `game_state` with new ports
  `ghost_mode_i: in std_logic_vector(2*NUM_GHOSTS-1 downto 0)` (ghost k = bits 2k+1..2k),
  `maze_o: out std_logic_vector(1 downto 0)`, `power_o: out std_logic` (1-clock pulse when a power pellet is eaten),
  `fright_o: out std_logic` (level, frightened time running), `eaten_o: out std_logic_vector(NUM_GHOSTS-1 downto 0)` (1-clock pulse, ghost k eaten),
  `cherry_o: out std_logic`, `invincible_o: out std_logic`.

- [ ] **Step 1: Update the component in `pacman_pkg.vhd`** (Person D section) to:

```vhdl
    component game_state
        port(
            clock_i:      in  std_logic;
            reset_i:      in  std_logic;
            tick_i:       in  std_logic;
            start_i:      in  std_logic;  -- 1-clock pulse (start button)
            pac_x_i:      in  std_logic_vector(9 downto 0);
            pac_y_i:      in  std_logic_vector(9 downto 0);
            ghost_x_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            ghost_y_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
            ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
            pellets_o:    out std_logic_vector(NUM_TILES-1 downto 0);
            score_o:      out std_logic_vector(15 downto 0); -- 4 BCD
            lives_o:      out std_logic_vector(1 downto 0);
            state_o:      out std_logic_vector(2 downto 0);
            enable_o:     out std_logic;  -- movement allowed
            respawn_o:    out std_logic;  -- hold everyone at start
            scatter_o:    out std_logic;  -- '1' = ghosts in scatter mode
            maze_o:       out std_logic_vector(1 downto 0);
            power_o:      out std_logic;  -- 1 clock: power pellet eaten
            fright_o:     out std_logic;  -- '1' = frightened time running
            eaten_o:      out std_logic_vector(NUM_GHOSTS-1 downto 0);
            cherry_o:     out std_logic;  -- '1' = cherry on its tile
            invincible_o: out std_logic
        );
    end component;
```

- [ ] **Step 2: Write the failing tests in `game_state_sim.vhd`**

2a. Header: add `-- Revision 0.02 - Mazes, title, power pellets, frightened ghosts, cherry, invincible, tunnel collision` and add those items to the Description list.

2b. Signals: after `signal scatter: std_logic;` add:

```vhdl
    signal ghost_mode: std_logic_vector(2*NUM_GHOSTS-1 downto 0)
                       := (others => '0');   -- all GM_NORMAL
    signal maze:       std_logic_vector(1 downto 0);
    signal power:      std_logic;
    signal fright:     std_logic;
    signal eaten:      std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal cherry:     std_logic;
    signal invincible: std_logic;
    type nat_g_t is array (0 to NUM_GHOSTS-1) of natural;
    signal power_cnt:  natural := 0;          -- power_o pulses seen
    signal eaten_cnt:  nat_g_t := (others => 0);
```

2c. Port map: add `ghost_mode_i => ghost_mode,` and, after `scatter_o => scatter` (change its closing `)` to `,`):

```vhdl
            maze_o       => maze,
            power_o      => power,
            fright_o     => fright,
            eaten_o      => eaten,
            cherry_o     => cherry,
            invincible_o => invincible
```

2d. Pulse counters: add after the frame-tick process:

```vhdl
    -- Count 1-clock pulses that next_tick sampling would miss
    process(clock)
    begin
        if rising_edge(clock) then
            if (power = '1') then
                power_cnt <= power_cnt + 1;
            end if;
            for k in 0 to NUM_GHOSTS-1 loop
                if (eaten(k) = '1') then
                    eaten_cnt(k) <= eaten_cnt(k) + 1;
                end if;
            end loop;
        end if;
    end process;
```

2e. Replace the function `pellet_idx` and the procedure `eat_nth` with (power pellets are skipped by `pellet_idx`):

```vhdl
        -- Index of the nth normal pellet (power pellets skipped) or of
        -- the nth power pellet, in maze 0
        function pellet_idx(nth: natural) return natural is
            variable k: natural := 0;
        begin
            for i in 0 to NUM_TILES-1 loop
                if (PELLET_INIT(i) = '1') and (MAZE_POWER(0)(i) = '0') then
                    if (k = nth) then
                        return i;
                    end if;
                    k := k + 1;
                end if;
            end loop;
            return 0;
        end function;

        function power_idx(nth: natural) return natural is
            variable k: natural := 0;
        begin
            for i in 0 to NUM_TILES-1 loop
                if (MAZE_POWER(0)(i) = '1') then
                    if (k = nth) then
                        return i;
                    end if;
                    k := k + 1;
                end if;
            end loop;
            return 0;
        end function;

        procedure eat_at(idx: natural) is
        begin
            put_pac((idx mod MAP_COLS)*TILE_SIZE,
                    (idx / MAP_COLS)*TILE_SIZE);
            next_tick;
            check(pellets(idx) = '0',
                  "pellet " & integer'image(idx) & " not eaten");
        end procedure;

        procedure eat_nth(nth: natural) is
        begin
            eat_at(pellet_idx(nth));
        end procedure;

        procedure eat_power(nth: natural) is
        begin
            eat_at(power_idx(nth));
        end procedure;
```

Add after `check_ready_wait`:

```vhdl
        procedure check_title(msg: string) is
        begin
            check(state = ST_TITLE, msg & ": state not TITLE");
            check(respawn = '1', msg & ": respawn_o not 1 in TITLE");
            check(enable = '0', msg & ": enable_o not 0 in TITLE");
        end procedure;

        procedure set_mode(k: natural; m: std_logic_vector(1 downto 0)) is
        begin
            ghost_mode(2*k+1 downto 2*k) <= m;
        end procedure;

        -- Asynchronous reset, then start a new game in maze 0
        procedure fresh_game is
        begin
            ghosts_away;
            ghost_mode <= (others => '0');
            put_pac(HOME_X, HOME_Y);
            wait for 0.3*PERIOD;
            reset_tb <= '1';
            wait for 2.6*PERIOD;
            reset_tb <= '0';
            next_tick;
            check_title("fresh game");
            pulse_start;
            check_playing("fresh game");
        end procedure;

        -- Eat every pellet of maze m (any order), ending in WIN
        procedure eat_maze(m: natural) is
        begin
            for i in 0 to NUM_TILES-1 loop
                if (MAZE_PELLETS(m)(i) = '1') then
                    eat_at(i);
                end if;
            end loop;
        end procedure;
```

Add variables to the stimulus process: `variable s0, n2: natural;`.

Change `check_full_reset` to:

```vhdl
        procedure check_full_reset(msg: string) is
        begin
            check_title(msg);
            check(score = x"0000", msg & ": score not 0");
            check(lives = "11", msg & ": lives not 3");
            check(maze = "00", msg & ": maze not 0");
            check(pellets = PELLET_INIT, msg & ": pellets not full");
        end procedure;
```

2f. Edit existing tests:
- Test 1: replace `check_ready_wait("first game after 200 ticks");` with `check_title("first game after 200 ticks");`.
- Test 10: replace `check_ready_wait("new game after 200 ticks without start");` with `check_title("new game after 200 ticks without start");`.
- Test 11: replace the whole test with:

```vhdl
        report "Test 11: eat all " & integer'image(PELLET_TOTAL) &
               " pellets -> WIN";
        for i in 0 to PELLET_TOTAL-5 loop
            eat_nth(i);
        end loop;
        for j in 0 to 2 loop
            eat_power(j);
        end loop;
        check_playing("one pellet left");
        eat_power(3);
        check(state = ST_WIN, "not WIN after all pellets");
        check(enable = '0', "enable_o not 0 in WIN");
        check(score = bcd(10*(PELLET_TOTAL-4) + 50*4),
              "score at WIN = " & hex(score));
        check(pellets = (pellets'range => '0'), "pellets left at WIN");
        check(fright = '0', "fright_o still 1 in WIN");
        put_ghost(1, HOME_X, HOME_Y);
        put_pac(HOME_X, HOME_Y);
        ticks(100);
        check(state = ST_WIN, "left WIN without start");
        check(lives = "11", "lives changed in WIN");
        ghosts_away;
```

- Test 12: replace with:

```vhdl
        report "Test 12: start in WIN -> next maze, score and lives kept";
        s0 := 10*(PELLET_TOTAL-4) + 50*4;
        pulse_start;
        check_ready_wait("after WIN + start");
        check(maze = "01", "maze not 1 after WIN");
        check(pellets = MAZE_PELLETS(1), "maze 1 pellets not loaded");
        check(score = bcd(s0), "score not kept after WIN");
        check(lives = "11", "lives not kept after WIN");
        pulse_start;
        check_playing("maze 1 started");
```

- Test 13: delete the lines `pulse_start;`, `eat_nth(0);` and `eat_nth(1);` (keep `die(0, HOME_X, HOME_Y, 2);` and the rest).

2g. Add new tests before the final `if (errors = 0)`:

```vhdl
        ------------------------------------------------------------------
        report "Test 15: power pellet: +50, power_o, 360 ticks, timer paused";
        fresh_game;
        ticks(400);                        -- scatter until tick 420
        check(scatter = '1', "scatter_o not 1 before power pellet");
        n := power_cnt;
        eat_power(0);
        check(score = x"0050", "power pellet score = " & hex(score));
        check(power_cnt = n + 1, "power_o did not pulse once");
        check(fright = '1', "fright_o not 1 after power pellet");
        n2 := 1;
        mism := 0;
        loop
            next_tick;
            exit when (fright = '0') or (n2 > 1000);
            n2 := n2 + 1;
            if (scatter /= '1') then
                mism := mism + 1;
            end if;
        end loop;
        check(n2 = FRIGHT_TICKS, "frightened lasted " & integer'image(n2) &
              " ticks, expected " & integer'image(FRIGHT_TICKS));
        check(mism = 0, "scatter timer ran during frightened time");
        n := 0;
        while (scatter = '1') and (n < 100) loop
            next_tick;
            n := n + 1;
        end loop;
        check((n > 5) and (n < 30), "scatter did not end about 20 ticks " &
              "after frightened time (" & integer'image(n) & ")");

        ------------------------------------------------------------------
        report "Test 16: eat a frightened ghost, ignore an eaten one";
        fresh_game;
        eat_power(1);
        s0 := 50;
        n := eaten_cnt(1);
        set_mode(1, GM_FRIGHT);
        put_ghost(1, HOME_X+5, HOME_Y);
        put_pac(HOME_X, HOME_Y);
        next_tick;
        set_mode(1, GM_EATEN);             -- what the real ghost does
        check(eaten_cnt(1) = n + 1, "eaten_o(1) did not pulse once");
        check(score = bcd(s0 + 200), "score after ghost = " & hex(score));
        check_playing("after eating a ghost");
        ticks(5);
        check_playing("eaten ghost on top of Pac-Man");
        check(score = bcd(s0 + 200), "eaten ghost gave points again");
        set_mode(1, GM_NORMAL);
        next_tick;
        check(state = ST_DYING, "normal ghost during frightened time " &
              "did not kill");

        ------------------------------------------------------------------
        report "Test 17: invincible toggled by start in PLAYING";
        fresh_game;
        check(invincible = '0', "invincible after reset");
        pulse_start;
        check(invincible = '1', "start in PLAYING did not set invincible");
        check_playing("invincible");
        put_ghost(2, HOME_X, HOME_Y);
        ticks(10);
        check_playing("ghost on invincible Pac-Man");
        check(lives = "11", "invincible Pac-Man lost a life");
        ghosts_away;
        pulse_start;
        check(invincible = '0', "second start did not clear invincible");
        put_ghost(2, HOME_X, HOME_Y);
        next_tick;
        check(state = ST_DYING, "ghost did not kill after invincible off");

        ------------------------------------------------------------------
        report "Test 18: cherry after 30 and 80 pellets, eaten, times out";
        fresh_game;
        for i in 0 to CHERRY_AT_1-2 loop
            eat_nth(i);
        end loop;
        check(cherry = '0', "cherry before pellet 30");
        eat_nth(CHERRY_AT_1-1);
        check(cherry = '1', "no cherry after pellet 30");
        s0 := 10*CHERRY_AT_1;
        put_pac(CHERRY_COL*TILE_SIZE, CHERRY_ROW*TILE_SIZE);
        next_tick;
        check(cherry = '0', "cherry not eaten");
        check(score = bcd(s0 + 100), "cherry score = " & hex(score));
        for i in CHERRY_AT_1 to CHERRY_AT_2-1 loop
            eat_nth(i);
        end loop;
        check(cherry = '1', "no cherry after pellet 80");
        put_pac(HOME_X, HOME_Y);
        n := 1;
        loop
            next_tick;
            exit when (cherry = '0') or (n > 1000);
            n := n + 1;
        end loop;
        check(n = CHERRY_TICKS, "cherry stayed " & integer'image(n) &
              " ticks, expected " & integer'image(CHERRY_TICKS));

        ------------------------------------------------------------------
        report "Test 19: WIN advances through all four mazes and wraps";
        fresh_game;
        for m in 0 to NUM_MAZES-1 loop
            check(to_integer(unsigned(maze)) = m,
                  "maze " & integer'image(m) & " not selected");
            eat_maze(m);
            check(state = ST_WIN, "no WIN in maze " & integer'image(m));
            pulse_start;
            check_ready_wait("after WIN in maze " & integer'image(m));
            check(pellets = MAZE_PELLETS((m+1) mod NUM_MAZES),
                  "pellets of the next maze not loaded");
            pulse_start;
            check_playing("next maze");
        end loop;
        check(maze = "00", "maze did not wrap to 0");

        ------------------------------------------------------------------
        report "Test 20: collision across the tunnel";
        fresh_game;
        put_pac(4, 10*TILE_SIZE);          -- tunnel row of maze 0
        put_ghost(0, SCREEN_W-30, 10*TILE_SIZE);   -- 34 px the short way
        ticks(3);
        check_playing("ghost 34 px away across the tunnel");
        put_ghost(0, SCREEN_W-10, 10*TILE_SIZE);   -- 14 px the short way
        next_tick;
        check(state = ST_DYING, "no collision across the tunnel");
        ghosts_away;
```

- [ ] **Step 3: Update `pacman_top.vhd` and `game_logic_sim.vhd` so the tree compiles**

In `pacman_top.vhd`, add signals after `signal scatter: std_logic;`:

```vhdl
    signal maze:        std_logic_vector(1 downto 0);
    signal ghost_mode:  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
    signal power:       std_logic;
    signal fright:      std_logic;
    signal eaten:       std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal cherry:      std_logic;
    signal invincible:  std_logic;
```

and, until Task 5 connects the ghosts, add after `begin`: `ghost_mode <= (others => '0');  -- replaced in Task 5`. Replace the `u_game` port map with:

```vhdl
    u_game: game_state
        port map(
            clock_i      => clock_i,
            reset_i      => reset_i,
            tick_i       => frame_tick,
            start_i      => start_pulse(0),
            pac_x_i      => pac_x,
            pac_y_i      => pac_y,
            ghost_x_i    => ghost_x,
            ghost_y_i    => ghost_y,
            ghost_mode_i => ghost_mode,
            pellets_o    => pellets,
            score_o      => score,
            lives_o      => lives,
            state_o      => state,
            enable_o     => enable,
            respawn_o    => respawn,
            scatter_o    => scatter,
            maze_o       => maze,
            power_o      => power,
            fright_o     => fright,
            eaten_o      => eaten,
            cherry_o     => cherry,
            invincible_o => invincible
        );
```

In `game_logic_sim.vhd`, add the same seven signals after `signal scatter: std_logic;`, add `ghost_mode <= (others => '0');  -- replaced in Task 5` after `begin`, and replace the `u_game` port map with:

```vhdl
    u_game: game_state
        port map(
            clock_i => clock, reset_i => reset, tick_i => tick,
            start_i => start,
            pac_x_i => pac_x, pac_y_i => pac_y,
            ghost_x_i => ghost_x, ghost_y_i => ghost_y,
            ghost_mode_i => ghost_mode,
            pellets_o => pellets, score_o => score, lives_o => lives,
            state_o => state, enable_o => enable, respawn_o => respawn,
            scatter_o => scatter, maze_o => maze, power_o => power,
            fright_o => fright, eaten_o => eaten, cherry_o => cherry,
            invincible_o => invincible);
```

- [ ] **Step 4: Run to verify the new tests fail**

Run: `powershell -File scripts/sim.ps1 game_state_sim`
Expected: FAIL (`game_state` has no port `ghost_mode_i`).

- [ ] **Step 5: Replace `game_state.vhd` with:**

```vhdl
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity game_state is
    port(
        clock_i:      in  std_logic;
        reset_i:      in  std_logic;
        tick_i:       in  std_logic;
        start_i:      in  std_logic;
        pac_x_i:      in  std_logic_vector(9 downto 0);
        pac_y_i:      in  std_logic_vector(9 downto 0);
        ghost_x_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        ghost_y_i:    in  std_logic_vector(10*NUM_GHOSTS-1 downto 0);
        ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
        pellets_o:    out std_logic_vector(NUM_TILES-1 downto 0);
        score_o:      out std_logic_vector(15 downto 0);
        lives_o:      out std_logic_vector(1 downto 0);
        state_o:      out std_logic_vector(2 downto 0);
        enable_o:     out std_logic;
        respawn_o:    out std_logic;
        scatter_o:    out std_logic;
        maze_o:       out std_logic_vector(1 downto 0);
        power_o:      out std_logic;
        fright_o:     out std_logic;
        eaten_o:      out std_logic_vector(NUM_GHOSTS-1 downto 0);
        cherry_o:     out std_logic;
        invincible_o: out std_logic
    );
end game_state;

architecture arch of game_state is
    constant DYING_TICKS: natural := 90;
    constant READY_TICKS: natural := 120;
    constant HIT_DIST:    natural := 20;

    type mode_len_t is array (0 to 6) of natural;
    constant MODE_LEN: mode_len_t := (420, 1200, 420, 1200, 300, 1200, 300);
    signal mode_phase: unsigned(2 downto 0)  := (others => '0');
    signal mode_count: unsigned(10 downto 0) := (others => '0');
    signal scatter_r:  std_logic := '1';

    type state_t is (READY, PLAYING, DYING, WIN, GAMEOVER);
    signal state: state_t := READY;
    signal tick_d1:      std_logic := '0';
    signal maze:         unsigned(1 downto 0) := "00";
    signal pellets:      unsigned(NUM_TILES-1 downto 0)
                         := unsigned(PELLET_INIT);
    signal pellets_left: unsigned(8 downto 0)
                         := to_unsigned(PELLET_TOTAL, 9);
    signal lives:        unsigned(1 downto 0) := "11";
    signal count:        unsigned(6 downto 0) := (others => '0');
    signal auto_start:   std_logic := '0';
    signal enable_r:     std_logic := '0';
    signal respawn_r:    std_logic := '1';
    signal state_code:   std_logic_vector(2 downto 0) := ST_TITLE;
    signal invincible:   std_logic := '0';
    signal fright_cnt:   unsigned(8 downto 0) := (others => '0');
    signal cherry_r:     std_logic := '0';
    signal cherry_cnt:   unsigned(9 downto 0) := (others => '0');

    type bcd_t is array (0 to 3) of unsigned(3 downto 0);
    signal digit:      bcd_t := (others => (others => '0'));
    signal digit_next: bcd_t;
    signal add:        bcd_t;   -- points this clock, one BCD digit each

    signal pac_cx:     unsigned(10 downto 0);
    signal pac_cy:     unsigned(10 downto 0);
    signal tile_col:   unsigned(5 downto 0);
    signal tile_row:   unsigned(5 downto 0);
    signal tile_idx:   natural range 0 to NUM_TILES-1;
    signal pel_here:   std_logic;
    signal pow_here:   std_logic;
    signal eat:        std_logic;
    signal eaten_cnt:  unsigned(8 downto 0);  -- pellets eaten in this maze
    signal eat_cherry: std_logic;

    signal near:       std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal hit_k:      std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal eat_ghost:  std_logic_vector(NUM_GHOSTS-1 downto 0);
    signal hit:        std_logic;
    signal n_ghosts:   unsigned(3 downto 0);

begin
    pac_cx   <= ('0' & unsigned(pac_x_i)) + 16;
    pac_cy   <= ('0' & unsigned(pac_y_i)) + 16;
    tile_col <= pac_cx(10 downto 5);
    tile_row <= pac_cy(10 downto 5);

    process(tile_col, tile_row, pellets, maze)
    begin
        tile_idx <= 0;
        pel_here <= '0';
        pow_here <= '0';
        if (tile_col < MAP_COLS) and (tile_row < MAP_ROWS) then
            tile_idx <= tile_index(tile_col, tile_row);
            pel_here <= pellets(tile_index(tile_col, tile_row));
            pow_here <= MAZE_POWER(to_integer(maze))
                                  (tile_index(tile_col, tile_row));
        end if;
    end process;

    eat <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                    (pel_here = '1') else '0';

    eaten_cnt <= to_unsigned(MAZE_PELLET_TOTAL(to_integer(maze)), 9)
                 - pellets_left;

    eat_cherry <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                           (cherry_r = '1') and
                           (tile_col = CHERRY_COL) and
                           (tile_row = CHERRY_ROW) else '0';

    collide: for k in 0 to NUM_GHOSTS-1 generate
        signal px, py, gx, gy: unsigned(9 downto 0);
        signal dx, dy, dxw:    unsigned(9 downto 0);
        signal mode:           std_logic_vector(1 downto 0);
    begin
        px <= unsigned(pac_x_i);
        py <= unsigned(pac_y_i);
        gx <= unsigned(ghost_x_i(10*k+9 downto 10*k));
        gy <= unsigned(ghost_y_i(10*k+9 downto 10*k));
        dx <= px - gx when (px >= gx) else gx - px;
        dy <= py - gy when (py >= gy) else gy - py;
        -- across the tunnel the short way round is 640 - dx
        dxw <= to_unsigned(SCREEN_W, 10) - dx when (dx > SCREEN_W/2)
               else dx;
        near(k) <= '1' when (dxw < HIT_DIST) and (dy < HIT_DIST) else '0';
        mode <= ghost_mode_i(2*k+1 downto 2*k);
        hit_k(k) <= near(k) when (mode = GM_NORMAL) else '0';
        eat_ghost(k) <= '1' when (tick_d1 = '1') and (state = PLAYING) and
                                 (near(k) = '1') and (mode = GM_FRIGHT)
                        else '0';
    end generate;

    hit <= '1' when (hit_k /= (hit_k'range => '0')) and
                    (invincible = '0') else '0';

    process(eat_ghost)
        variable n: unsigned(3 downto 0);
    begin
        n := (others => '0');
        for k in 0 to NUM_GHOSTS-1 loop
            if (eat_ghost(k) = '1') then
                n := n + 1;
            end if;
        end loop;
        n_ghosts <= n;
    end process;

    -- pellet 10, power pellet 50, cherry 100, each ghost 200
    process(eat, pow_here, eat_cherry, n_ghosts)
    begin
        add <= (others => (others => '0'));
        if (eat = '1') then
            if (pow_here = '1') then
                add(1) <= to_unsigned(5, 4);
            else
                add(1) <= to_unsigned(1, 4);
            end if;
        end if;
        add(2) <= shift_left(n_ghosts, 1) + ("000" & eat_cherry);
    end process;

    process(digit, add)
        variable carry: unsigned(0 downto 0);
        variable s:     unsigned(4 downto 0);
    begin
        carry := "0";
        for i in 0 to 3 loop
            s := ('0' & digit(i)) + ('0' & add(i)) + carry;
            if (s > 9) then
                digit_next(i) <= resize(s - 10, 4);
                carry := "1";
            else
                digit_next(i) <= s(3 downto 0);
                carry := "0";
            end if;
        end loop;
    end process;

    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            tick_d1      <= '0';
            state        <= READY;
            maze         <= "00";
            pellets      <= unsigned(MAZE_PELLETS(0));
            pellets_left <= to_unsigned(MAZE_PELLET_TOTAL(0), 9);
            lives        <= "11";
            count        <= (others => '0');
            auto_start   <= '0';
            digit        <= (others => (others => '0'));
            enable_r     <= '0';
            respawn_r    <= '1';
            state_code   <= ST_TITLE;
            invincible   <= '0';
        elsif rising_edge(clock_i) then
            tick_d1 <= tick_i;
            digit   <= digit_next;

            case state is
                when READY =>
                    if (start_i = '1') then
                        state      <= PLAYING;
                        enable_r   <= '1';
                        respawn_r  <= '0';
                        state_code <= ST_PLAYING;
                    elsif (tick_d1 = '1') and (auto_start = '1') then
                        if (count = 0) then
                            state      <= PLAYING;
                            enable_r   <= '1';
                            respawn_r  <= '0';
                            state_code <= ST_PLAYING;
                        else
                            count <= count - 1;
                        end if;
                    end if;

                when PLAYING =>
                    if (start_i = '1') then
                        invincible <= not invincible;
                    end if;
                    if (tick_d1 = '1') then
                        if (eat = '1') then
                            pellets(tile_idx) <= '0';
                            pellets_left      <= pellets_left - 1;
                        end if;
                        if (eat = '1') and (pellets_left = 1) then
                            state      <= WIN;
                            enable_r   <= '0';
                            respawn_r  <= '0';
                            state_code <= ST_WIN;
                        elsif (hit = '1') then
                            state      <= DYING;
                            lives      <= lives - 1;
                            count      <= to_unsigned(DYING_TICKS-1, 7);
                            enable_r   <= '0';
                            respawn_r  <= '0';
                            state_code <= ST_DYING;
                        end if;
                    end if;

                when DYING =>
                    if (tick_d1 = '1') then
                        if (count = 0) then
                            if (lives = 0) then
                                state      <= GAMEOVER;
                                enable_r   <= '0';
                                respawn_r  <= '0';
                                state_code <= ST_GAMEOVER;
                            else
                                state      <= READY;
                                auto_start <= '1';
                                count      <= to_unsigned(READY_TICKS-1, 7);
                                enable_r   <= '0';
                                respawn_r  <= '1';
                                state_code <= ST_READY;
                            end if;
                        else
                            count <= count - 1;
                        end if;
                    end if;

                when WIN =>
                    -- next maze; score and lives are kept
                    if (start_i = '1') then
                        state        <= READY;
                        maze         <= maze + 1;
                        pellets      <= unsigned(MAZE_PELLETS(
                                            to_integer(maze + 1)));
                        pellets_left <= to_unsigned(MAZE_PELLET_TOTAL(
                                            to_integer(maze + 1)), 9);
                        auto_start   <= '1';
                        count        <= to_unsigned(READY_TICKS-1, 7);
                        enable_r     <= '0';
                        respawn_r    <= '1';
                        state_code   <= ST_READY;
                    end if;

                when GAMEOVER =>
                    if (start_i = '1') then
                        state        <= READY;
                        maze         <= "00";
                        pellets      <= unsigned(MAZE_PELLETS(0));
                        pellets_left <= to_unsigned(MAZE_PELLET_TOTAL(0), 9);
                        lives        <= "11";
                        auto_start   <= '0';
                        count        <= (others => '0');
                        digit        <= (others => (others => '0'));
                        enable_r     <= '0';
                        respawn_r    <= '1';
                        state_code   <= ST_TITLE;
                    end if;

                when others =>
                    null;
            end case;
        end if;
    end process;

    -- frightened time and cherry, both only while PLAYING
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            fright_cnt <= (others => '0');
            cherry_r   <= '0';
            cherry_cnt <= (others => '0');
        elsif rising_edge(clock_i) then
            if (state /= PLAYING) then
                fright_cnt <= (others => '0');
                cherry_r   <= '0';
                cherry_cnt <= (others => '0');
            elsif (tick_d1 = '1') then
                if (eat = '1') and (pow_here = '1') then
                    fright_cnt <= to_unsigned(FRIGHT_TICKS, 9);
                elsif (fright_cnt /= 0) then
                    fright_cnt <= fright_cnt - 1;
                end if;
                if (eat_cherry = '1') then
                    cherry_r   <= '0';
                    cherry_cnt <= (others => '0');
                elsif (eat = '1') and ((eaten_cnt = CHERRY_AT_1-1) or
                                       (eaten_cnt = CHERRY_AT_2-1)) then
                    cherry_r   <= '1';
                    cherry_cnt <= to_unsigned(CHERRY_TICKS-1, 10);
                elsif (cherry_r = '1') then
                    if (cherry_cnt = 0) then
                        cherry_r <= '0';
                    else
                        cherry_cnt <= cherry_cnt - 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

    -- scatter / chase timer, paused while frightened
    process(clock_i, reset_i)
    begin
        if (reset_i = '1') then
            mode_phase <= (others => '0');
            mode_count <= (others => '0');
            scatter_r  <= '1';
        elsif rising_edge(clock_i) then
            if (respawn_r = '1') then
                mode_phase <= (others => '0');
                mode_count <= (others => '0');
                scatter_r  <= '1';
            elsif (tick_d1 = '1') and (state = PLAYING) and
                  (fright_cnt = 0) and (mode_phase /= 7) then
                if (mode_count = MODE_LEN(to_integer(mode_phase)) - 1) then
                    mode_count <= (others => '0');
                    mode_phase <= mode_phase + 1;
                    scatter_r  <= mode_phase(0);
                else
                    mode_count <= mode_count + 1;
                end if;
            end if;
        end if;
    end process;

    pellets_o    <= std_logic_vector(pellets);
    score_o      <= std_logic_vector(digit(3)) & std_logic_vector(digit(2)) &
                    std_logic_vector(digit(1)) & std_logic_vector(digit(0));
    lives_o      <= std_logic_vector(lives);
    state_o      <= state_code;
    enable_o     <= enable_r;
    respawn_o    <= respawn_r;
    scatter_o    <= scatter_r;
    maze_o       <= std_logic_vector(maze);
    power_o      <= eat and pow_here;
    fright_o     <= '0' when (fright_cnt = 0) else '1';
    eaten_o      <= eat_ghost;
    cherry_o     <= cherry_r;
    invincible_o <= invincible;

end arch;
```

- [ ] **Step 6: Run the tests**

Run: `powershell -File scripts/sim.ps1 game_state_sim pacman_pkg_sim pacman_ctrl_sim renderer_sim`
Expected: `ALL PASS` (`ghost_sim` is left out until Task 4 adds the tunnel wrap to the ghosts). If Test 15's "scatter did not end about 20 ticks after" fails with a count just outside 5..30, print the count and check the arithmetic (400 ticks + 1 eat tick + 360 frightened ticks; scatter ends at PLAYING tick 420 of the paused timer) before widening the bounds.

- [ ] **Step 7: Commit**

```bash
git add game_state.vhd game_state_sim.vhd pacman_pkg.vhd pacman_top.vhd game_logic_sim.vhd
git commit -m "game_state: mazes, title, points adder, invincible, frightened timer, ghost eating, cherry"
```

---

### Task 3: pacman_ctrl: maze input and tunnel wrap

**Files:**
- Modify: `pacman_ctrl.vhd` (header, ports, wall lines 104-107, next-position process 182-195)
- Modify: `pacman_pkg.vhd` (component `pacman_ctrl`), `pacman_ctrl_sim.vhd`, `pacman_top.vhd`, `game_logic_sim.vhd`

**Interfaces:**
- Consumes: `tile_is_wall(maze, col, row)`, `wrap_add`, `wrap_sub` (Task 1); `maze` signal in top / `game_logic_sim` (Task 2).
- Produces: component `pacman_ctrl` with new port `maze_i: in std_logic_vector(1 downto 0)` after `respawn_i`.

- [ ] **Step 1: Write the failing test** in `pacman_ctrl_sim.vhd`

Add `-- Revision 0.02 - maze_i port, test 7: tunnel wrap both ways` to the header and `--     7. tunnel on row 10: x 0 -> 638 going left, 638 -> 0 going right` to the test list.

Add `signal maze: std_logic_vector(1 downto 0) := "00";` and change the port map to:

```vhdl
    dut: pacman_ctrl
        generic map(STEP => STEP)
        port map(clock_i => clock, reset_i => reset, tick_i => tick,
                 enable_i => enable, respawn_i => respawn, maze_i => maze,
                 up_i => up, down_i => down, left_i => left,
                 right_i => right, pac_x_o => pac_x, pac_y_o => pac_y,
                 pac_dir_o => pac_dir);
```

In the checker process replace

```vhdl
                    dist := abs(to_integer(x)-to_integer(p_x))
                          + abs(to_integer(y)-to_integer(p_y));
```

with

```vhdl
                    -- x distance the short way round (tunnel)
                    dist := abs(to_integer(x)-to_integer(p_x));
                    if (dist > SCREEN_W/2) then
                        dist := SCREEN_W - dist;
                    end if;
                    dist := dist + abs(to_integer(y)-to_integer(p_y));
```

Before `report "pacman_ctrl_sim: PASS (all 7 checks + invariants)";` insert:

```vhdl
        -- 7. Tunnel on row 10 of maze 0
        do_respawn;
        buttons('1', '0', '0', '0');        -- UP latched: left, then up
        wait_ticks(60);                     -- at col 8 it turns up
        assert xi = 256 and yi = 320 and pac_dir = DIR_UP
            report "tunnel: did not reach (8,10)" severity failure;
        buttons('0', '0', '1', '0');        -- LEFT along row 10
        wait_ticks(128);                    -- 256 px
        assert xi = 0 and yi = 320
            report "tunnel: not at x=0" severity failure;
        wait_ticks(1);
        assert xi = SCREEN_W-STEP and yi = 320 and pac_dir = DIR_LEFT
            report "tunnel: no wrap 0 -> 638" severity failure;
        wait_ticks(31);
        assert xi = 576 and yi = 320
            report "tunnel: did not keep going left" severity failure;
        buttons('0', '0', '0', '1');        -- reverse: RIGHT
        wait_ticks(32);
        assert xi = 0 and yi = 320 and pac_dir = DIR_RIGHT
            report "tunnel: no wrap 638 -> 0" severity failure;
        buttons('0', '0', '0', '0');
        report "7. tunnel wraps both ways  ok";
```

and change that line to `report "pacman_ctrl_sim: PASS (all 8 checks + invariants)";`.

In `pacman_pkg.vhd` change the `pacman_ctrl` component: after `respawn_i: in std_logic;  -- '1' = hold at start tile` add `maze_i:    in  std_logic_vector(1 downto 0); -- maze number`.

- [ ] **Step 2: Run to verify it fails**

Run: `powershell -File scripts/sim.ps1 pacman_ctrl_sim`
Expected: FAIL (elaboration error: `pacman_ctrl` has no port `maze_i`).

- [ ] **Step 3: Implement in `pacman_ctrl.vhd`**

Header: add `-- Revision 0.02 - maze_i selects the maze; x wraps at the screen edge (tunnel), see wrap_add / wrap_sub in pacman_pkg`. In the Additional Comments replace the sentence about col-1 and col+1 being outside the map with `--   col-1 at col 0 gives 63 and col+1 at col 19 gives 20; tile_is_wall maps both across the tunnel.`

Entity: after `respawn_i: ...` add `maze_i:    in  std_logic_vector(1 downto 0);  -- maze number`.

Replace the four wall lines with:

```vhdl
    wall_r  <= tile_is_wall(unsigned(maze_i), col+1, row);
    wall_l  <= tile_is_wall(unsigned(maze_i), col-1, row);
    wall_u  <= tile_is_wall(unsigned(maze_i), col, row-1);
    wall_d  <= tile_is_wall(unsigned(maze_i), col, row+1);
```

In the next-position process replace the RIGHT and LEFT lines with:

```vhdl
                when DIR_RIGHT => x_next <= wrap_add(x, STEP);
                when DIR_LEFT  => x_next <= wrap_sub(x, STEP);
```

- [ ] **Step 4: Wire the port in `pacman_top.vhd` and `game_logic_sim.vhd`**

`pacman_top.vhd` `u_pac`: add `maze_i    => maze,` after `respawn_i => respawn,`.
`game_logic_sim.vhd` `u_pac`: add `maze_i => maze,` after `respawn_i => respawn,`.

- [ ] **Step 5: Run the tests**

Run: `powershell -File scripts/sim.ps1 pacman_ctrl_sim game_state_sim`
Expected: `ALL PASS`, and the log contains `7. tunnel wraps both ways  ok`.

- [ ] **Step 6: Commit**

```bash
git add pacman_ctrl.vhd pacman_ctrl_sim.vhd pacman_pkg.vhd pacman_top.vhd game_logic_sim.vhd
git commit -m "pacman_ctrl: maze_i port and tunnel wrap"
```

---

### Task 4: ghost: maze input and tunnel wrap

**Files:**
- Modify: `ghost.vhd` (header, ports, decision process, back_ok checks, moves)
- Modify: `pacman_pkg.vhd` (component `ghost`), `ghost_sim.vhd`, `pacman_top.vhd`, `game_logic_sim.vhd`
- Create: `ghost_modes_sim.vhd`; add it to `scripts/sources.txt` after `ghost_sim.vhd`

**Interfaces:**
- Consumes: Task 1 helpers.
- Produces: component `ghost` with new port `maze_i: in std_logic_vector(1 downto 0)` after `respawn_i`.

- [ ] **Step 1: Write the failing test `ghost_modes_sim.vhd`** (Task 5 extends it)

```vhdl
--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Daniel Guo (Ghosts)
-- Create Date:    2026-12-08
-- Design Name:    pacman
-- Module Name:    ghost_modes_sim
-- Project Name:   FPGA Pac-Man
-- Target Devices: simulation only
-- Tool versions:  Vivado 2025.1 simulator (--2008)
-- Description:
--   Self-checking tests of single ghosts (Lecture 10 style).
--   T1 tunnel: a Pinky started at tile (1,10) of maze 0, with Pac-Man
--      at (0,10) facing left (target 4 tiles left of the screen), must
--      go left, reach x=0 and wrap to x=638.  Every move is 2 px the
--      short way round.
-- Dependencies:   pacman_pkg, ghost
-- Revision:
-- Revision 0.01 - File Created
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.pacman_pkg.all;

entity ghost_modes_sim is
end ghost_modes_sim;

architecture arch of ghost_modes_sim is
    constant PERIOD:     time    := 40 ns;
    constant TICK_EVERY: natural := 8;

    signal clock:   std_logic := '0';
    signal reset:   std_logic := '1';
    signal done:    boolean   := false;
    signal tick:    std_logic := '0';
    signal tx, ty:  std_logic_vector(9 downto 0);   -- tunnel ghost

    function px(t: natural) return std_logic_vector is
    begin
        return std_logic_vector(to_unsigned(t*TILE_SIZE, 10));
    end function;
begin
    u_tunnel: ghost
        generic map(START_COL => 1, START_ROW => 10, PERSONALITY => 1)
        port map(
            clock_i => clock, reset_i => reset, tick_i => tick,
            enable_i => '1', respawn_i => '0', maze_i => "00",
            pac_x_i => px(0), pac_y_i => px(10), pac_dir_i => DIR_LEFT,
            scatter_i => '0',
            blinky_x_i => px(0), blinky_y_i => px(10),
            ghost_x_o => tx, ghost_y_o => ty);

    process
    begin
        if done then
            wait;
        end if;
        clock <= '1';
        wait for PERIOD/2;
        clock <= '0';
        wait for PERIOD/2;
    end process;

    process
    begin
        reset <= '1';
        wait for 3.25*PERIOD;
        reset <= '0';
        wait;
    end process;

    process(clock)
        variable cnt: natural range 0 to TICK_EVERY-1 := 0;
    begin
        if rising_edge(clock) then
            if (cnt = TICK_EVERY-1) then
                cnt  := 0;
                tick <= '1';
            else
                cnt  := cnt + 1;
                tick <= '0';
            end if;
        end if;
    end process;

    process
        variable errors:  natural := 0;
        variable checks:  natural := 0;
        variable x, prev: integer;
        variable d:       integer;
        variable seen0:   boolean := false;
        variable wrapped: boolean := false;

        procedure check(cond: boolean; msg: string) is
        begin
            checks := checks + 1;
            if (not cond) then
                errors := errors + 1;
                report "CHECK FAILED: " & msg severity error;
            end if;
        end procedure;
    begin
        wait until reset = '0';
        report "T1: tunnel wrap";
        prev := to_integer(unsigned(tx));
        for i in 1 to 100*TICK_EVERY loop
            wait until rising_edge(clock);
            x := to_integer(unsigned(tx));
            d := abs(x - prev);
            if (d > SCREEN_W/2) then
                d := SCREEN_W - d;
            end if;
            check((d = 0) or (d = 2), "tunnel ghost step " & integer'image(d));
            check(to_integer(unsigned(ty)) = 10*TILE_SIZE,
                  "tunnel ghost left row 10");
            if (x = 0) then
                seen0 := true;
            end if;
            if seen0 and (prev = 0) and (x = SCREEN_W-2) then
                wrapped := true;
            end if;
            prev := x;
        end loop;
        check(wrapped, "tunnel ghost did not wrap from x=0 to x=638");

        if (errors = 0) then
            report "ghost_modes_sim: PASS (" & integer'image(checks) &
                   " checks)";
        else
            report "ghost_modes_sim: FAIL (" & integer'image(errors) &
                   " of " & integer'image(checks) & " checks failed)"
                severity error;
        end if;
        done <= true;
        wait;
    end process;
end arch;
```

Update the `ghost` component in `pacman_pkg.vhd`: add `maze_i:     in  std_logic_vector(1 downto 0);` after `respawn_i:  in  std_logic;`.

- [ ] **Step 2: Run to verify it fails**

Run: `powershell -File scripts/sim.ps1 ghost_modes_sim`
Expected: FAIL (`ghost` has no port `maze_i`).

- [ ] **Step 3: Implement in `ghost.vhd`**

Header: add `-- Revision 0.04 - maze_i (four mazes); tunnel: x wraps at the screen edge and neighbour distances use column -1 / 20 across the tunnel`.

Entity: after `respawn_i: ...` add `maze_i:    in  std_logic_vector(1 downto 0); -- maze number`.

Architecture declarations: after `type dist_arr_t ...` add `type scol_arr_t is array (0 to 3) of signed(8 downto 0);`.

Decision process: change the sensitivity list to `process(x, y, dir, tgt_col, tgt_row, maze_i)`, add the variable `variable dcol: scol_arr_t;  -- neighbour column for the distance`, replace

```vhdl
            open_d(i) := not tile_is_wall(ncol(i), nrow(i));
```

with

```vhdl
            open_d(i) := not tile_is_wall(unsigned(maze_i), ncol(i), nrow(i));
```

and replace the distance comment and loop (from `-- Squared straight-line distance from each neighbor to the` through the loop's `end loop;`) with:

```vhdl
        -- Squared distance from each neighbor to the target.  The
        -- distance column is -1 left of column 0 and 20 right of column
        -- 19, so a ghost in the tunnel measures across the edge.
        -- Neighbors are -1..20 and targets -23..42, so each difference
        -- fits in 9 signed bits and the sum in 14 bits.
        dcol(0) := signed(resize(col, 9)) + 1;
        dcol(1) := signed(resize(col, 9)) - 1;
        dcol(2) := signed(resize(col, 9));
        dcol(3) := signed(resize(col, 9));
        for i in 0 to 3 loop
            dc := dcol(i) - resize(tgt_col, 9);
            dr := signed(resize(nrow(i), 9)) - resize(tgt_row, 9);
            dist(i) := ('0' & square(dc)) + ('0' & square(dr));
        end loop;
```

Position process: in all four `back_ok := tile_is_wall(` calls insert `unsigned(maze_i), ` as the first argument, e.g.

```vhdl
                                back_ok := tile_is_wall(unsigned(maze_i),
                                    x(9 downto 5) + 1, y(9 downto 5)) = '0';
```

and replace the two horizontal moves with:

```vhdl
                        when "00" =>  x <= wrap_add(x, 2);   -- right
                        when "01" =>  x <= wrap_sub(x, 2);   -- left
```

- [ ] **Step 4: Update `ghost_sim.vhd` for the tunnel and the port**

Header: add `-- Revision 0.04 - maze_i port; wall_at, step check and heat map wrap at the tunnel`.

Port map: add `maze_i    => "00",` after `respawn_i => respawn,`.

Replace `wall_at` with:

```vhdl
    function wall_at(c: integer; r: integer) return boolean is
        variable cc: integer := c;
    begin
        if (cc = -1) then
            cc := MAP_COLS-1;              -- across the tunnel
        elsif (cc = MAP_COLS) then
            cc := 0;
        end if;
        if (cc < 0) or (r < 0) or (cc >= MAP_COLS) or (r >= MAP_ROWS) then
            return true;
        end if;
        return WALL_ROM(r)(cc) = '1';
    end wall_at;
```

In the monitor, right after `dy := y - py(k);` add:

```vhdl
                    -- the short way round the screen (tunnel)
                    if (dx > SCREEN_W/2) then
                        dx := dx - SCREEN_W;
                    elsif (dx < -SCREEN_W/2) then
                        dx := dx + SCREEN_W;
                    end if;
```

In the statistics block replace `gc := (x + 16) / 32;` with `gc := ((x + 16) / 32) mod MAP_COLS;`.

- [ ] **Step 5: Wire `maze_i` in `pacman_top.vhd` and `game_logic_sim.vhd`**

`pacman_top.vhd` `u_ghost`: add `maze_i    => maze,` after `respawn_i => respawn,`.
`game_logic_sim.vhd` `u_ghost`: add `maze_i => maze,` after `respawn_i => respawn,`.

- [ ] **Step 6: Run the tests**

Run: `powershell -File scripts/sim.ps1 ghost_modes_sim ghost_sim game_state_sim pacman_ctrl_sim`
Expected: `ALL PASS`. `ghost_sim` decision counts may differ from the old 658 per ghost because ghosts can now use the tunnel; every decision must still match the model.

- [ ] **Step 7: Commit**

```bash
git add ghost.vhd ghost_sim.vhd ghost_modes_sim.vhd pacman_pkg.vhd pacman_top.vhd game_logic_sim.vhd scripts/sources.txt
git commit -m "ghost: maze_i port and tunnel wrap"
```

---

### Task 5: ghost: frightened and eaten modes, LFSR targets

**Files:**
- Modify: `ghost.vhd`, `pacman_pkg.vhd` (component `ghost`), `ghost_modes_sim.vhd`, `ghost_sim.vhd`, `pacman_top.vhd`, `game_logic_sim.vhd`

**Interfaces:**
- Consumes: `power_o`, `fright_o`, `eaten_o` of `game_state` (Task 2); `lfsr16` (existing, `value_o` 16 bits).
- Produces: component `ghost` with new ports (after `scatter_i`):
  `power_i: in std_logic` (1-clock pulse), `fright_i: in std_logic` (level), `eaten_i: in std_logic` (1-clock pulse),
  `rand_i: in std_logic_vector(15 downto 0)`, and (after `ghost_y_o`) `mode_o: out std_logic_vector(1 downto 0)` (`GM_*`).

- [ ] **Step 1: Write the failing tests** in `ghost_modes_sim.vhd`

Header: add to the description:

```vhdl
--   T2 frightened: four ghosts (as in pacman_top, random targets from
--      a real lfsr16).  After 200 normal ticks, power_i: mode_o goes to
--      GM_FRIGHT, each ghost moves exactly 20 times in 40 ticks, and
--      they visit at least 8 different tiles in 600 ticks.
--   T3 fright_i = '0' returns every frightened ghost to GM_NORMAL.
--   T4 eaten: power_i then eaten_i(k): mode GM_EATEN, 40 moves in 40
--      ticks, power_i is ignored, and within 3000 clocks the ghost is
--      back on its start tile with GM_NORMAL.
--   T5 respawn_i returns every ghost to GM_NORMAL.
```

and `-- Revision 0.02 - T2..T5 for frightened and eaten modes`.

Add declarations (architecture):

```vhdl
    signal enable:   std_logic := '0';
    signal respawn:  std_logic := '0';
    signal power:    std_logic := '0';
    signal fright:   std_logic := '0';
    signal eaten:    std_logic_vector(NUM_GHOSTS-1 downto 0)
                     := (others => '0');
    signal rand:     std_logic_vector(15 downto 0);
    signal gx, gy:   std_logic_vector(10*NUM_GHOSTS-1 downto 0);
    signal gmode:    std_logic_vector(2*NUM_GHOSTS-1 downto 0);
    type nat_g_t is array (0 to NUM_GHOSTS-1) of natural;
    signal moves:    nat_g_t := (others => 0);   -- position changes
```

Change `u_tunnel`'s map to add `power_i => '0', fright_i => '0', eaten_i => '0', rand_i => (others => '0'),` after `scatter_i => '0',` and `mode_o => open` after `ghost_y_o => ty,` (add the comma). Add after `u_tunnel`:

```vhdl
    u_rand: lfsr16
        port map(clock_i => clock, reset_i => reset, enable_i => '1',
                 value_o => rand);

    g_ghost: for k in 0 to NUM_GHOSTS-1 generate
        u_ghost: ghost
            generic map(START_COL => GHOST_START_COL(k),
                        START_ROW => GHOST_START_ROW(k),
                        PERSONALITY => k)
            port map(
                clock_i => clock, reset_i => reset, tick_i => tick,
                enable_i => enable, respawn_i => respawn, maze_i => "00",
                pac_x_i => px(PAC_START_COL), pac_y_i => px(PAC_START_ROW),
                pac_dir_i => DIR_LEFT, scatter_i => '0',
                power_i => power, fright_i => fright, eaten_i => eaten(k),
                rand_i => rand,
                blinky_x_i => gx(9 downto 0), blinky_y_i => gy(9 downto 0),
                ghost_x_o => gx(10*k+9 downto 10*k),
                ghost_y_o => gy(10*k+9 downto 10*k),
                mode_o => gmode(2*k+1 downto 2*k));
    end generate;

    -- count position changes of each ghost
    process(clock)
        variable ox, oy: std_logic_vector(10*NUM_GHOSTS-1 downto 0)
                         := (others => '0');
    begin
        if rising_edge(clock) then
            for k in 0 to NUM_GHOSTS-1 loop
                if (gx(10*k+9 downto 10*k) /= ox(10*k+9 downto 10*k)) or
                   (gy(10*k+9 downto 10*k) /= oy(10*k+9 downto 10*k)) then
                    moves(k) <= moves(k) + 1;
                end if;
            end loop;
            ox := gx;
            oy := gy;
        end if;
    end process;
```

In the stimulus process add variables and helpers:

```vhdl
        variable m0:      nat_g_t;
        variable n:       natural;
        type visit_t is array (0 to NUM_TILES-1) of boolean;
        variable visited: visit_t;
        variable ok:      boolean;

        procedure ticks(k: natural) is
        begin
            for i in 1 to k loop
                wait until rising_edge(clock) and (tick = '1');
            end loop;
            wait for PERIOD/4;
        end procedure;

        procedure pulse(signal s: out std_logic) is
        begin
            s <= '1';
            wait until rising_edge(clock);
            wait for PERIOD/4;
            s <= '0';
        end procedure;

        impure function mode_of(k: natural) return std_logic_vector is
        begin
            return gmode(2*k+1 downto 2*k);
        end function;

        impure function at_start(k: natural) return boolean is
        begin
            return (to_integer(unsigned(gx(10*k+9 downto 10*k))) =
                    GHOST_START_COL(k)*TILE_SIZE) and
                   (to_integer(unsigned(gy(10*k+9 downto 10*k))) =
                    GHOST_START_ROW(k)*TILE_SIZE);
        end function;
```

Before the final `if (errors = 0)` add:

```vhdl
        report "T2: frightened mode";
        enable <= '1';
        ticks(200);
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_NORMAL, "not normal before power");
        end loop;
        fright <= '1';
        pulse(power);
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_FRIGHT,
                  "ghost " & integer'image(k) & " not frightened");
        end loop;
        ticks(2);                           -- let the reversal happen
        m0 := moves;
        ticks(40);
        for k in 0 to NUM_GHOSTS-1 loop
            check(moves(k) - m0(k) = 20, "frightened ghost " &
                  integer'image(k) & " moved " &
                  integer'image(moves(k) - m0(k)) & " times in 40 ticks");
        end loop;
        visited := (others => false);
        for i in 1 to 600 loop
            ticks(1);
            for k in 0 to NUM_GHOSTS-1 loop
                visited(((to_integer(unsigned(gy(10*k+9 downto 10*k)))+16)/32)
                        * MAP_COLS +
                        ((to_integer(unsigned(gx(10*k+9 downto 10*k)))+16)/32)
                        mod MAP_COLS) := true;
            end loop;
        end loop;
        n := 0;
        for t in 0 to NUM_TILES-1 loop
            if visited(t) then
                n := n + 1;
            end if;
        end loop;
        check(n >= 8, "frightened ghosts visited only " &
              integer'image(n) & " tiles");

        report "T3: frightened time ends";
        fright <= '0';
        wait until rising_edge(clock);
        wait for PERIOD/4;
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_NORMAL,
                  "ghost " & integer'image(k) & " still frightened");
        end loop;

        report "T4: eaten ghost goes home";
        fright <= '1';
        pulse(power);
        ticks(30);
        eaten(2) <= '1';
        wait until rising_edge(clock);
        wait for PERIOD/4;
        eaten(2) <= '0';
        check(mode_of(2) = GM_EATEN, "ghost 2 not eaten");
        m0 := moves;
        ticks(40);
        check(moves(2) - m0(2) = 40, "eaten ghost moved " &
              integer'image(moves(2) - m0(2)) & " times in 40 ticks");
        pulse(power);
        check(mode_of(2) = GM_EATEN, "power_i changed an eaten ghost");
        ok := false;
        for i in 1 to 3000*TICK_EVERY loop
            wait until rising_edge(clock);
            if (mode_of(2) = GM_NORMAL) then
                ok := at_start(2);
                exit;
            end if;
        end loop;
        check(ok, "eaten ghost did not become normal on its start tile");
        fright <= '0';

        report "T5: respawn clears the modes";
        fright <= '1';
        pulse(power);
        respawn <= '1';
        ticks(2);
        for k in 0 to NUM_GHOSTS-1 loop
            check(mode_of(k) = GM_NORMAL, "respawn did not clear mode");
            check(at_start(k), "respawn did not reset position");
        end loop;
        respawn <= '0';
        fright <= '0';
```

Note: T4's eaten ghost may reach home in fewer than 40 ticks if it was close; if `moves(2) - m0(2) = 40` fails with a smaller number *and* `mode_of(2) = GM_NORMAL` already, start T4 with `ticks(120)` instead of `ticks(30)` so the ghost is farther from home.

Update the `ghost` component in `pacman_pkg.vhd` to:

```vhdl
    component ghost
        generic(
            START_COL:   natural := 9;
            START_ROW:   natural := 7;
            PERSONALITY: natural := 0  -- 0 Blinky, 1 Pinky, 2 Inky,
                                       -- 3 Clyde (see ghost.vhd)
        );
        port(
            clock_i:    in  std_logic;
            reset_i:    in  std_logic;
            tick_i:     in  std_logic;
            enable_i:   in  std_logic;
            respawn_i:  in  std_logic;
            maze_i:     in  std_logic_vector(1 downto 0);
            pac_x_i:    in  std_logic_vector(9 downto 0);
            pac_y_i:    in  std_logic_vector(9 downto 0);
            pac_dir_i:  in  std_logic_vector(1 downto 0);
            scatter_i:  in  std_logic;  -- '1' = scatter mode
            power_i:    in  std_logic;  -- 1 clock: power pellet eaten
            fright_i:   in  std_logic;  -- '1' = frightened time running
            eaten_i:    in  std_logic;  -- 1 clock: this ghost was eaten
            rand_i:     in  std_logic_vector(15 downto 0); -- lfsr16
            blinky_x_i: in  std_logic_vector(9 downto 0); -- ghost 0
            blinky_y_i: in  std_logic_vector(9 downto 0);
            ghost_x_o:  out std_logic_vector(9 downto 0);
            ghost_y_o:  out std_logic_vector(9 downto 0);
            mode_o:     out std_logic_vector(1 downto 0)  -- GM_*
        );
    end component;
```

- [ ] **Step 2: Run to verify it fails**

Run: `powershell -File scripts/sim.ps1 ghost_modes_sim`
Expected: FAIL (`ghost` has no port `power_i`).

- [ ] **Step 3: Implement in `ghost.vhd`**

Header: add to the Description:

```vhdl
--   Modes (mode_o, GM_* in pacman_pkg):
--     GM_NORMAL  the targets above.
--     GM_FRIGHT  set by power_i (unless eaten), with a forced reversal.
--                Target = a random tile from rand_i (lfsr16, Lecture 9),
--                rotated by 4*PERSONALITY so the ghosts differ.  Moves
--                2 px every other tick.  Back to normal when fright_i
--                is '0'.
--     GM_EATEN   set by eaten_i.  Target = own start tile, 2 px every
--                tick; back to normal on reaching the start tile.
--   respawn_i puts every ghost back to GM_NORMAL.
```

and `-- Revision 0.05 - Frightened and eaten modes, rand_i, mode_o`.

Entity: after `scatter_i: ...` add:

```vhdl
        power_i:   in  std_logic;                     -- power pellet eaten
        fright_i:  in  std_logic;                     -- frightened time
        eaten_i:   in  std_logic;                     -- this ghost eaten
        rand_i:    in  std_logic_vector(15 downto 0); -- lfsr16 value
```

and make the last port `ghost_y_o: out std_logic_vector(9 downto 0); -- ghost y` followed by `mode_o:    out std_logic_vector(1 downto 0)  -- GM_* mode`.

Signals: after `signal rev_pend ...` add `signal mode:     std_logic_vector(1 downto 0) := GM_NORMAL;`.

Target process: add `variable rnd: unsigned(15 downto 0);` and replace

```vhdl
            if (scatter_i = '1') then -- scatter mode, everyone goes to corner
```

with

```vhdl
            if (mode = GM_EATEN) then -- go home to the start tile
                tgt_col <= to_signed(START_COL, 8);
                tgt_row <= to_signed(START_ROW, 8);
            elsif (mode = GM_FRIGHT) then -- random tile from the LFSR
                rnd := rotate_left(unsigned(rand_i), 4*PERSONALITY);
                tgt_col <= signed(resize(rnd(4 downto 0), 8));
                tgt_row <= signed(resize(rnd(8 downto 5), 8));
            elsif (scatter_i = '1') then -- scatter mode, everyone goes to corner
```

Position process: add `variable go: boolean;`. In the reset branch add `mode     <= GM_NORMAL;`. Replace the block from `scat_d <= scatter_i;` down to (not including) `if (respawn_i = '0') and (tick_i = '1') and` with:

```vhdl
            scat_d <= scatter_i;
            if (respawn_i = '1') then
                x        <= START_X;
                y        <= START_Y;
                dir      <= D_UP;
                tick_cnt <= (others => '0');
                rev_pend <= '0';
                mode     <= GM_NORMAL;
            else
                -- Mode switch or frightened start (edge detection, L3):
                -- reverse on the next move
                if (scatter_i /= scat_d) or
                   ((power_i = '1') and (mode /= GM_EATEN)) then
                    rev_pend <= '1';
                end if;
                if (eaten_i = '1') then
                    mode <= GM_EATEN;
                elsif (power_i = '1') and (mode /= GM_EATEN) then
                    mode <= GM_FRIGHT;
                elsif (mode = GM_FRIGHT) and (fright_i = '0') then
                    mode <= GM_NORMAL;
                elsif (mode = GM_EATEN) and (x = START_X) and
                      (y = START_Y) then
                    mode <= GM_NORMAL;
                end if;
            end if;
```

Replace

```vhdl
                tick_cnt <= tick_cnt + 1;      -- 0,1,2,3,0,...
                if (tick_cnt /= 3) then        -- skip every 4th tick
```

with

```vhdl
                tick_cnt <= tick_cnt + 1;      -- 0,1,2,3,0,...
                if (mode = GM_EATEN) then      -- every tick
                    go := true;
                elsif (mode = GM_FRIGHT) then  -- every other tick
                    go := (tick_cnt(0) = '0');
                else                           -- skip every 4th tick
                    go := (tick_cnt /= 3);
                end if;
                if go then
```

Outputs: add `mode_o    <= mode;` after `ghost_y_o <= ...`.

- [ ] **Step 4: Update `ghost_sim.vhd`, `pacman_top.vhd`, `game_logic_sim.vhd`**

`ghost_sim.vhd` port map: after `scatter_i => scatter,` add
`power_i => '0', fright_i => '0', eaten_i => '0', rand_i => (others => '0'),`
and change the last line to `ghost_y_o => ghost_y(10*k+9 downto 10*k), mode_o => open`. Header revision `-- Revision 0.05 - New mode ports tied off (modes are tested in ghost_modes_sim)`.

`pacman_top.vhd`: add `signal rand: std_logic_vector(15 downto 0);`, delete the line `ghost_mode <= (others => '0');  -- replaced in Task 5`, add before `g_ghost`:

```vhdl
    -- random numbers for frightened ghosts (lfsr16, Lecture 9)
    u_rand: lfsr16
        port map(
            clock_i  => clock_i,
            reset_i  => reset_i,
            enable_i => '1',
            value_o  => rand
        );
```

and in `u_ghost` add after `scatter_i => scatter,`:

```vhdl
                power_i   => power,
                fright_i  => fright,
                eaten_i   => eaten(k),
                rand_i    => rand,
```

and change the last mapping to `ghost_y_o => ghost_y(10*k+9 downto 10*k),` followed by `mode_o    => ghost_mode(2*k+1 downto 2*k)`.

`game_logic_sim.vhd`: the same changes (signal `rand`, delete the tie-off, `u_rand` instance with `clock_i => clock, reset_i => reset, enable_i => '1', value_o => rand`, ghost ports `power_i => power, fright_i => fright, eaten_i => eaten(k), rand_i => rand,` and `mode_o => ghost_mode(2*k+1 downto 2*k)`).

- [ ] **Step 5: Run the tests**

Run: `powershell -File scripts/sim.ps1 ghost_modes_sim ghost_sim game_state_sim`
Expected: `ALL PASS`. If T4 times out, the greedy path never reached the start tile: print the eaten ghost's tile every 200 ticks to find the loop before changing anything.

- [ ] **Step 6: Commit**

```bash
git add ghost.vhd ghost_sim.vhd ghost_modes_sim.vhd pacman_pkg.vhd pacman_top.vhd game_logic_sim.vhd
git commit -m "ghost: frightened and eaten modes with LFSR targets; lfsr16 in top"
```

---

### Task 6: renderer: mazes, tunnel, power pellets, ghost modes, cherry, INV

**Files:**
- Modify: `renderer.vhd`, `pacman_pkg.vhd` (component `renderer`), `renderer_sim.vhd`, `pacman_top.vhd`

**Interfaces:**
- Consumes: `maze`, `ghost_mode`, `cherry`, `invincible` signals in `pacman_top` (Tasks 2 and 5); `MAZE_POWER`, `CHERRY_COL/ROW`, `GM_*`, `tile_is_wall(maze, ...)`.
- Produces: component `renderer` with new ports after `state_i`:
  `maze_i: in std_logic_vector(1 downto 0)`, `ghost_mode_i: in std_logic_vector(2*NUM_GHOSTS-1 downto 0)`, `cherry_i: in std_logic`, `invincible_i: in std_logic`. Pipeline depth stays 4 clocks.

- [ ] **Step 1: Write the failing test** in `renderer_sim.vhd`

Header: add `--     frame 4: PLAYING in maze 1, cherry, INV, ghost 0 frightened, ghost 1 eaten, ghost 2 across the tunnel -> frame_play.ppm, with pixel checks` and `-- Revision 0.02 - Frame 4 and pixel checks for the new features`.

Signals: add

```vhdl
    signal maze:       std_logic_vector(1 downto 0) := "00";
    signal ghost_mode: std_logic_vector(2*NUM_GHOSTS-1 downto 0)
                       := (others => '0');
    signal cherry:     std_logic := '0';
    signal invincible: std_logic := '0';
```

Port map: add after `state_i => state,`:

```vhdl
            maze_i       => maze,
            ghost_mode_i => ghost_mode,
            cherry_i     => cherry,
            invincible_i => invincible,
```

Stimulus: replace the final `wait;` of the stimulus process with:

```vhdl
        wait until rising_edge(clock) and frame_tick = '1';
        -- frame 4 is PLAYING in maze 1 with the new features
        state      <= ST_PLAYING;
        maze       <= "01";
        pellets    <= MAZE_PELLETS(1);
        pac_x      <= px(9);
        pac_dir    <= DIR_LEFT;
        cherry     <= '1';
        invincible <= '1';
        ghost_mode <= GM_NORMAL & GM_NORMAL & GM_EATEN & GM_FRIGHT;
        ghost_x(29 downto 20) <= std_logic_vector(to_unsigned(630, 10));
        ghost_y(29 downto 20) <= px(8);   -- tunnel row of maze 1
        wait;
```

Capture process: add variables `variable rgb: std_logic_vector(11 downto 0);` and `variable inv_px: natural := 0;` and, in the process declarative part (after the variables), this procedure:

```vhdl
        procedure expect(x, y: natural; c1, c2: std_logic_vector(11 downto 0);
                         msg: string) is
        begin
            if (dx = x) and (dy = y) and (rgb /= c1) and (rgb /= c2) then
                errors := errors+1;
                report msg & ": pixel (" & integer'image(x) & "," &
                    integer'image(y) & ") = " & to_hstring(rgb)
                    severity error;
            end if;
        end procedure;
```

In the frame-file branch add, after the `frame_no = 3` case:

```vhdl
                elsif (frame_no = 4) then
                    file_open(ofile, "frame_play.ppm", write_mode);
                    writing := true;
```

After the `RGB not black in blanking` check add:

```vhdl
            rgb := red & green & blue;
            if (frame_no = 4) and (hvid(LATENCY) = '1') then
                expect(5,   272, x"0FF", x"0FF", "ghost 2 left half (tunnel)");
                expect(634, 272, x"0FF", x"0FF", "ghost 2 right half (tunnel)");
                expect(335, 244, x"FFF", x"FFF", "eaten ghost 1 not white");
                expect(303, 244, x"22F", x"FFF", "frightened ghost 0 colour");
                expect(330, 408, x"F00", x"F00", "cherry");
                expect(48,  80,  x"FCA", x"FCA", "power pellet");
                if (dy >= 8) and (dy < 24) and (dx >= 192) and (dx < 240) and
                   (rgb /= x"000") then
                    inv_px := inv_px + 1;
                end if;
            end if;
```

Change `exit when (frame_no = 3) and (not writing);` to `exit when (frame_no = 4) and (not writing);`, and both `3*SCREEN_W*SCREEN_H` to `4*SCREEN_W*SCREEN_H`. Before the PASS/FAIL report add:

```vhdl
        if (inv_px = 0) then
            errors := errors+1;
            report "INV not drawn in the HUD" severity error;
        end if;
```

Update the component in `pacman_pkg.vhd`: after `state_i: in std_logic_vector(2 downto 0);` add

```vhdl
            maze_i:       in  std_logic_vector(1 downto 0);
            ghost_mode_i: in  std_logic_vector(2*NUM_GHOSTS-1 downto 0);
            cherry_i:     in  std_logic;
            invincible_i: in  std_logic;
```

- [ ] **Step 2: Run to verify it fails**

Run: `powershell -File scripts/sim.ps1 renderer_sim`
Expected: FAIL (`renderer` has no port `maze_i`).

- [ ] **Step 3: Implement in `renderer.vhd`**

3a. Entity: after `state_i: ...` add the same four ports as the component.

3b. Constants: after `C_TEXT_RED` add:

```vhdl
    constant C_FRIGHT:      color_t := x"22F";
    constant C_FRIGHT_FACE: color_t := x"FCA";
    constant C_EATEN:       color_t := x"FFF";
    constant C_CHERRY:      color_t := x"F00";
    constant C_STEM:        color_t := x"0A0";
```

and after `R2_ICON` add `constant R2_POWER: natural := 144;  -- power pellet, radius 6 px`.

3c. Sprites: after `constant GHOST_HI ...` add:

```vhdl
    -- second skirt for the walking animation
    function with_skirt(txt: sprite_txt_t; a, b, c: string)
        return sprite_txt_t is
        variable ret: sprite_txt_t := txt;
    begin
        ret(27) := a;
        ret(28) := b;
        ret(29) := c;
        return ret;
    end with_skirt;
    constant GHOST2_TXT: sprite_txt_t := with_skirt(GHOST_TXT,
        "..##..#####..#####..#####..###..",
        "..#....###....###....###....##..",
        "........#......#......#.........");
    constant GHOST2_LO: sprite_rom_t := build_sprite(GHOST2_TXT, "#B");
    constant GHOST2_HI: sprite_rom_t := build_sprite(GHOST2_TXT, "WB");

    -- 'R' red, 'G' stem, 'W' highlight
    constant CHERRY_TXT: sprite_txt_t := (
        "................................",
        "................................",
        "........................GGGG....",
        "......................GGG.......",
        ".....................GGG........",
        "....................GGGG........",
        "...................GG.GG........",
        "...................GG.GG........",
        "..................GG..GG........",
        ".................GG...GG........",
        "................GG....GG........",
        "...............GG.....GG........",
        "..............GG......GG........",
        ".............GG.......GG........",
        ".............GG.......GG........",
        "..........R.GG........GG........",
        ".......RRRRRRR........RG........",
        "......RRRRRRRRR....RRRRRRR......",
        ".....RRWRRRRRRRR..RRRRRRRRR.....",
        "....RRWWWRRRRRRRRRRWRRRRRRRR....",
        "....RRRWRRRRRRRRRRWWWRRRRRRRR...",
        "....RRRRRRRRRRRRRRRWRRRRRRRRR...",
        "...RRRRRRRRRRRRRRRRRRRRRRRRRR...",
        "....RRRRRRRRRRRRRRRRRRRRRRRRRR..",
        "....RRRRRRRRRRRRRRRRRRRRRRRRR...",
        "....RRRRRRRRRRRRRRRRRRRRRRRRR...",
        ".....RRRRRRRRRRRRRRRRRRRRRRRR...",
        "......RRRRRRRRR..RRRRRRRRRRR....",
        ".......RRRRRRR....RRRRRRRRR.....",
        "..........R........RRRRRRR......",
        "......................R.........",
        "................................"
    );
    constant CHERRY_LO: sprite_rom_t := build_sprite(CHERRY_TXT, "RW");
    constant CHERRY_HI: sprite_rom_t := build_sprite(CHERRY_TXT, "GW");
```

3d. `hud_char`: add a parameter `inv: std_logic` (after `score`), and before `if (state = ST_READY) then` add:

```vhdl
        if (inv = '1') then
            case c is
                when 12 => ret := CH_I;
                when 13 => ret := CH_N;
                when 14 => ret := CH_V;
                when others => null;
            end case;
        end if;
```

Change the call to `hud_char(cell, state_i, score_i, invincible_i)`.

3e. Wrap helper: after `magnitude` add:

```vhdl
    -- offset of pixel p from a sprite's left edge s, round the 640 px
    -- screen, so a sprite in the tunnel shows on both edges
    function wrap_offset(p: unsigned(9 downto 0); s: unsigned(9 downto 0))
        return unsigned is
        variable d: unsigned(10 downto 0);
    begin
        d := ('0' & p) - ('0' & s);
        if (d(10) = '1') then
            d := d + SCREEN_W;
        end if;
        return d;
    end wrap_offset;
```

3f. New signals: `s1_pow`, `s1_cherry_in` (std_logic); `s2_power` (std_logic), `s2_cherry` (unsigned(1 downto 0)); `s3_power` (std_logic), `s3_cherry` (unsigned(1 downto 0)). Reset each to `'0'` / `(others => '0')` in its stage's reset branch.

3g. Stage 1: replace the nine `tile_is_wall(col..., row...)` calls with `tile_is_wall(unsigned(maze_i), col..., row...)`. In the pellet-index `if` add `s1_pow <= MAZE_POWER(to_integer(unsigned(maze_i)))(tile_index(col, row));` in the true branch and `s1_pow <= '0';` in the else branch. Replace `dx := ('0' & x) - ('0' & unsigned(pac_x_i));` with `dx := wrap_offset(x, unsigned(pac_x_i));` and in the ghost loop replace the `dx :=` assignment with `dx := wrap_offset(x, unsigned(ghost_x_i(10*k+9 downto 10*k)));`. Add:

```vhdl
            if (cherry_i = '1') and (col = CHERRY_COL) and
               (row = CHERRY_ROW) then
                s1_cherry_in <= '1';
            else
                s1_cherry_in <= '0';
            end if;
```

3h. Stage 2: replace the pellet `if` with:

```vhdl
            s2_pellet <= '0';
            s2_power  <= '0';
            if (s1_pel_ok = '1') and
               (pellets_i(to_integer(s1_pel_idx)) = '1') then
                if (s1_pow = '1') then
                    s2_power <= '1';
                elsif (lx >= 13) and (lx <= 18) and
                      (ly >= 13) and (ly <= 18) then
                    s2_pellet <= '1';
                end if;
            end if;
```

Replace the ghost `cls :=` assignment with:

```vhdl
                if (frame_cnt(2) = '0') then
                    cls := GHOST_HI(to_integer(s1_gh_ly(k)))
                                   (to_integer(s1_gh_lx(k)))
                         & GHOST_LO(to_integer(s1_gh_ly(k)))
                                   (to_integer(s1_gh_lx(k)));
                else
                    cls := GHOST2_HI(to_integer(s1_gh_ly(k)))
                                    (to_integer(s1_gh_lx(k)))
                         & GHOST2_LO(to_integer(s1_gh_ly(k)))
                                    (to_integer(s1_gh_lx(k)));
                end if;
```

Add:

```vhdl
            if (s1_cherry_in = '1') then
                s2_cherry <= CHERRY_HI(to_integer(ly))(to_integer(lx))
                           & CHERRY_LO(to_integer(ly))(to_integer(lx));
            else
                s2_cherry <= "00";
            end if;
```

3i. Stage 3: add

```vhdl
            if (s2_power = '1') and (s2_icon_r2 <= R2_POWER) then
                s3_power <= '1';
            else
                s3_power <= '0';
            end if;
            s3_cherry <= s2_cherry;
```

3j. Output stage: add `variable gm: std_logic_vector(1 downto 0);` to the process and replace the branches from `elsif (s3_gh_cls /= "00") then` through `elsif (s3_pellet = '1') then out_color <= C_PELLET;` with:

```vhdl
            elsif (s3_gh_cls /= "00") then
                gm := GM_NORMAL;
                for k in 0 to NUM_GHOSTS-1 loop
                    if (s3_gh_id = k) then
                        gm := ghost_mode_i(2*k+1 downto 2*k);
                    end if;
                end loop;
                if (gm = GM_FRIGHT) then
                    -- flash blue / white the whole frightened time
                    if (s3_gh_cls /= "01") then
                        out_color <= C_FRIGHT_FACE;
                    elsif (frame_cnt(3) = '0') then
                        out_color <= C_FRIGHT;
                    else
                        out_color <= C_EATEN;
                    end if;
                else
                    case s3_gh_cls is
                        when "01" =>
                            if (gm = GM_EATEN) then
                                out_color <= C_EATEN;
                            else
                                out_color <= GHOST_COLOR(to_integer(s3_gh_id));
                            end if;
                        when "10"   => out_color <= C_EYE;
                        when others => out_color <= C_PUPIL;
                    end case;
                end if;
            elsif (s3_pac = '1') then
                out_color <= C_PAC;
            elsif (s3_cherry /= "00") then
                case s3_cherry is
                    when "01"   => out_color <= C_CHERRY;
                    when "10"   => out_color <= C_STEM;
                    when others => out_color <= C_EYE;
                end case;
            elsif (s3_pellet = '1') or (s3_power = '1') then
                out_color <= C_PELLET;
```

3k. `pacman_top.vhd` `u_render`: add after `state_i => state,`:

```vhdl
            maze_i       => maze,
            ghost_mode_i => ghost_mode,
            cherry_i     => cherry,
            invincible_i => invincible,
```

- [ ] **Step 4: Run the tests**

Run: `powershell -File scripts/sim.ps1 renderer_sim`
Expected: `ALL PASS`. Convert `build/xsim/frame_play.ppm` with `python -c "from PIL import Image; Image.open('build/xsim/frame_play.ppm').save('build/frame_play.png')"` and look at it: maze 1, the cherry under the ghost house, a cyan ghost split across both edges on row 8, a white ghost, a blue or white ghost, INV in the HUD.

- [ ] **Step 5: Commit**

```bash
git add renderer.vhd renderer_sim.vhd pacman_pkg.vhd pacman_top.vhd
git commit -m "renderer: mazes, tunnel straddle, power pellets, ghost modes, skirt animation, cherry, INV"
```

---

### Task 7: Full-screen pictures: generator, art_rom, renderer

**Files:**
- Create: `scripts/make_art.py`, `art_pkg.vhd` (generated), `art_rom.vhd`
- Modify: `renderer.vhd`, `renderer_sim.vhd`, `pacman_pkg.vhd` (components `renderer`, `art_rom`), `scripts/sources.txt` (add `art_pkg.vhd` and `art_rom.vhd` after `pacman_pkg.vhd`)

**Interfaces:**
- Produces: package `work.art_pkg` with `ART_W = 320`, `ART_H = 224`, `ART_COUNT = 3`, `art_rows_t`, `ART_ROWS(img)(row)` (640-bit row, pixel c at bits 2c+1..2c), `ART_PALETTE(img)(index)` (12-bit colour).
- Produces: entity/component `art_rom` generic `(IMAGE: natural; USE_BRAM: boolean)`, ports `clock_i`, `addr_i: std_logic_vector(16 downto 0)` (= row*320+col, must be < 71,680), `data_o: std_logic_vector(1 downto 0)` (one clock after the address).
- Produces: `renderer` generic `ART_BRAM: std_logic_vector(NUM_ART-1 downto 0) := (others => '0')` (bit i = '1' puts picture i in block RAM). The picture is shown on screen rows y = 32..479 (2x2 pixels per picture pixel) in states ST_TITLE (0), ST_WIN (1), ST_GAMEOVER (2); the HUD row is unchanged.

- [ ] **Step 1: Write `scripts/make_art.py`**

```python
"""Draw the three full-screen pictures and write art_pkg.vhd.

Pictures are 320 x 224 pixels, 2 bits per pixel (a 4-colour palette
each); the renderer shows each picture pixel as 2 x 2 screen pixels on
screen rows 32..479.  --stars N adds N single-pixel stars to every
picture: more detail costs more LUTs, which is the knob used in Task 9
to tune utilization.  Previews are written to build/art/*.png.

Usage: python scripts/make_art.py [--stars N]
"""
import argparse
import math
import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

W, H = 320, 224
ROOT = Path(__file__).resolve().parent.parent

FONT_FILES = [
    "arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]


def font(size):
    for name in FONT_FILES:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default(size=size)


class Picture:
    """A 320x224 picture of palette indices 0..3."""

    def __init__(self, name, palette):
        self.name = name
        self.palette = palette            # four 12-bit ints
        self.img = Image.new("P", (W, H), 0)

    def stamp(self, index, draw):
        """Run draw(ImageDraw) on a 1-bit mask and paint it with index."""
        mask = Image.new("1", (W, H), 0)
        draw(ImageDraw.Draw(mask))
        self.img.paste(index, mask=mask)

    def text(self, index, xy, s, size):
        f = font(size)
        self.stamp(index, lambda d: d.text(xy, s, font=f, fill=1,
                                           anchor="mm"))

    def ghost(self, index, eye, pupil, cx, cy, r):
        def body(d):
            d.pieslice([cx - r, cy - r, cx + r, cy + r], 180, 360, fill=1)
            d.rectangle([cx - r, cy, cx + r, cy + r], fill=1)

        def skirt(d):
            for k in range(4):
                x0 = cx - r + k * r // 2
                d.polygon([(x0, cy + r + 1), (x0 + r // 4, cy + r - r // 3),
                           (x0 + r // 2, cy + r + 1)], fill=1)

        self.stamp(index, body)
        self.stamp(0, skirt)
        for ex in (cx - r // 2, cx + r // 2):
            self.stamp(eye, lambda d, ex=ex: d.ellipse(
                [ex - r // 4, cy - r // 3, ex + r // 4, cy + r // 6], fill=1))
            self.stamp(pupil, lambda d, ex=ex: d.ellipse(
                [ex - r // 8, cy - r // 6, ex + r // 8, cy + r // 12], fill=1))

    def pacman(self, index, cx, cy, r, mouth=35):
        self.stamp(index, lambda d: d.pieslice(
            [cx - r, cy - r, cx + r, cy + r], mouth, 360 - mouth, fill=1))

    def stars(self, index, n, seed):
        rnd = random.Random(seed)
        px = self.img.load()
        for _ in range(n):
            x, y = rnd.randrange(W), rnd.randrange(H)
            if px[x, y] == 0:
                px[x, y] = index


def title(stars):
    p = Picture("title", [0x000, 0xFF0, 0x33F, 0xFFF])
    p.stars(3, stars, 1)
    p.stamp(2, lambda d: d.rounded_rectangle([4, 4, W - 5, H - 5], 12,
                                             outline=1, width=3))
    p.stamp(2, lambda d: d.rounded_rectangle([10, 10, W - 11, H - 11], 9,
                                             outline=1, width=1))
    p.text(1, (W // 2, 46), "PAC-MAN", 56)
    p.pacman(1, 52, 118, 24)
    for x in range(96, 170, 16):
        p.stamp(3, lambda d, x=x: d.ellipse([x - 3, 115, x + 3, 121], fill=1))
    for i, x in enumerate((196, 236, 276)):
        body = 2 if i == 1 else 3
        p.ghost(body, 0 if body == 3 else 3, 1, x, 118, 16)
    p.text(3, (W // 2, 172), "PRESS START", 22)
    p.text(2, (W // 2, 202), "JHU 520.424 FPGA SYNTHESIS LAB", 11)
    return p


def win(stars):
    p = Picture("win", [0x000, 0xFF0, 0x5AF, 0xFFF])
    p.stars(3, stars, 2)
    p.text(1, (W // 2, 44), "YOU WIN!", 52)
    for k in range(12):
        a = k * math.pi / 6
        c = (W // 2 + int(46 * math.cos(a)), 124 + int(46 * math.sin(a)),
             W // 2 + int(70 * math.cos(a)), 124 + int(70 * math.sin(a)))
        p.stamp(2, lambda d, c=c: d.line(c, fill=1, width=4))
    p.pacman(1, W // 2, 124, 38, mouth=25)
    p.text(3, (W // 2, 196), "PRESS START FOR THE NEXT MAZE", 15)
    return p


def game_over(stars):
    p = Picture("gameover", [0x000, 0xF00, 0x33F, 0xFFF])
    p.stars(3, stars, 3)
    p.text(1, (W // 2, 44), "GAME OVER", 50)
    p.ghost(1, 3, 2, W // 2, 124, 40)
    p.text(3, (W // 2, 196), "PRESS START", 22)
    return p


def row_hex(img, y):
    px = img.load()
    v = 0
    for x in range(W):
        v |= (px[x, y] & 3) << (2 * x)
    return f'x"{v:0{W // 2}X}"'


def write_vhdl(pics, path):
    lines = [
        "-- Generated by scripts/make_art.py - do not edit by hand.",
        "-- Full-screen pictures, 320 x 224, 2 bits per pixel; pixel c of",
        "-- a row is bits 2c+1..2c.  0 title, 1 win, 2 game over.",
        "library IEEE;",
        "use IEEE.std_logic_1164.all;",
        "use IEEE.numeric_std.all;",
        "",
        "package art_pkg is",
        f"    constant ART_W:     natural := {W};",
        f"    constant ART_H:     natural := {H};",
        f"    constant ART_COUNT: natural := {len(pics)};",
        "    subtype art_row_t is std_logic_vector(2*ART_W-1 downto 0);",
        "    type art_rows_t is array (0 to ART_H-1) of art_row_t;",
        "    type art_set_t is array (0 to ART_COUNT-1) of art_rows_t;",
        "    type art_palette_t is array (0 to 3) of unsigned(11 downto 0);",
        "    type art_palette_set_t is array (0 to ART_COUNT-1)",
        "        of art_palette_t;",
        "    constant ART_PALETTE: art_palette_set_t := (",
    ]
    for i, p in enumerate(pics):
        pal = ", ".join(f'x"{c:03X}"' for c in p.palette)
        sep = "," if i < len(pics) - 1 else ""
        lines.append(f"        ({pal}){sep}  -- {p.name}")
    lines.append("    );")
    lines.append("    constant ART_ROWS: art_set_t := (")
    for i, p in enumerate(pics):
        lines.append(f"        (   -- {i}: {p.name}")
        for y in range(H):
            sep = "," if y < H - 1 else ""
            lines.append(f"            {row_hex(p.img, y)}{sep}")
        lines.append("        )" + ("," if i < len(pics) - 1 else ""))
    lines.append("    );")
    lines.append("end package art_pkg;")
    path.write_text("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--stars", type=int, default=0)
    args = ap.parse_args()
    pics = [title(args.stars), win(args.stars), game_over(args.stars)]
    out = ROOT / "build" / "art"
    out.mkdir(parents=True, exist_ok=True)
    for p in pics:
        flat = []
        for c in p.palette:
            flat += [((c >> 8) & 15) * 17, ((c >> 4) & 15) * 17, (c & 15) * 17]
        preview = p.img.copy()
        preview.putpalette(flat + [0] * (768 - len(flat)))
        preview.convert("RGB").resize((2 * W, 2 * H), Image.NEAREST).save(
            out / f"{p.name}.png")
    write_vhdl(pics, ROOT / "art_pkg.vhd")
    print(f"wrote art_pkg.vhd ({len(pics)} pictures, stars={args.stars})")


if __name__ == "__main__":
    main()
```

- [ ] **Step 2: Generate and look at the pictures**

Run: `python scripts/make_art.py`
Expected: `wrote art_pkg.vhd (3 pictures, stars=0)`; open `build/art/title.png`, `win.png`, `gameover.png` and check that the text is readable and nothing is cut off. Adjust positions/sizes in the script if a word runs off the edge, and rerun.

- [ ] **Step 3: Write `art_rom.vhd`**

```vhdl
--------------------------------------------------------------------------
-- Company:        Johns Hopkins University, 520.424 FPGA Synthesis Lab
-- Engineer:       Pac-Man team, Person A (Video)
-- Create Date:    2026-12-08
-- Design Name:    pacman
-- Module Name:    art_rom
-- Project Name:   FPGA Pac-Man
-- Target Devices: Digilent Cmod A7-35T (xc7a35tcpg236-1)
-- Tool versions:  Vivado 2025.1
-- Description:
--   One full-screen picture from art_pkg as a ROM of 2-bit words
--   (Lecture 7: array of std_logic_vector; Lecture 11 templates).
--   USE_BRAM = false: distributed ROM, unregistered read into LUTs,
--   then a pipeline register.  rom_style "distributed" keeps Vivado
--   from moving that register into the ROM and making it block RAM
--   (Lecture 11: "a registered output turns distributed RAM into
--   block RAM").
--   USE_BRAM = true: block ROM with a synchronous (registered) read
--   (Lecture 6 / 11 block RAM template).
--   Either way data_o is the word at addr_i one clock later.
-- Dependencies:   art_pkg
-- Revision:
-- Revision 0.01 - File Created
-- Additional Comments:
--   addr_i = row*ART_W+col and must be below ART_W*ART_H.  The ROM
--   process only reads ROM(addr); address arithmetic is done outside
--   (Lecture 11 pitfall).
--------------------------------------------------------------------------
library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;
use work.art_pkg.all;

entity art_rom is
    generic(
        IMAGE:    natural := 0;      -- 0 title, 1 win, 2 game over
        USE_BRAM: boolean := false   -- true = block RAM
    );
    port(
        clock_i: in  std_logic;
        addr_i:  in  std_logic_vector(16 downto 0);
        data_o:  out std_logic_vector(1 downto 0)
    );
end art_rom;

architecture arch of art_rom is
    type rom_t is array (0 to ART_W*ART_H-1)
        of std_logic_vector(1 downto 0);

    function unpack(rows: art_rows_t) return rom_t is
        variable ret: rom_t;
    begin
        for r in 0 to ART_H-1 loop
            for c in 0 to ART_W-1 loop
                ret(r*ART_W+c) := rows(r)(2*c+1 downto 2*c);
            end loop;
        end loop;
        return ret;
    end unpack;

    constant ROM: rom_t := unpack(ART_ROWS(IMAGE));
begin

    g_bram: if USE_BRAM generate
        signal q: std_logic_vector(1 downto 0) := "00";
        attribute rom_style: string;
        attribute rom_style of q: signal is "block";
    begin
        process(clock_i)
        begin
            if rising_edge(clock_i) then
                q <= ROM(to_integer(unsigned(addr_i)));
            end if;
        end process;
        data_o <= q;
    end generate;

    g_lut: if not USE_BRAM generate
        signal rd: std_logic_vector(1 downto 0);
        signal q:  std_logic_vector(1 downto 0) := "00";
        attribute rom_style: string;
        attribute rom_style of rd: signal is "distributed";
    begin
        rd <= ROM(to_integer(unsigned(addr_i)));   -- unregistered read
        process(clock_i)
        begin
            if rising_edge(clock_i) then
                q <= rd;
            end if;
        end process;
        data_o <= q;
    end generate;

end arch;
```

Add the component to `pacman_pkg.vhd` (after `renderer`):

```vhdl
    component art_rom
        generic(
            IMAGE:    natural := 0;      -- 0 title, 1 win, 2 game over
            USE_BRAM: boolean := false   -- true = block RAM
        );
        port(
            clock_i: in  std_logic;
            addr_i:  in  std_logic_vector(16 downto 0); -- row*320+col
            data_o:  out std_logic_vector(1 downto 0)   -- 1 clock later
        );
    end component;
```

and give the `renderer` component a generic before `port(`:

```vhdl
        generic(
            ART_BRAM: std_logic_vector(NUM_ART-1 downto 0) := (others => '0')
        );
```

Add to `scripts/sources.txt` after `pacman_pkg.vhd`: `art_pkg.vhd` then `art_rom.vhd`.

- [ ] **Step 4: Write the failing test** in `renderer_sim.vhd`

Add `use work.art_pkg.all;` after `use work.pacman_pkg.all;`. Header: `--     frames 2 and 3 (GAME OVER, WIN) and 5 (TITLE): every pixel below the HUD must equal the art_pkg picture` and `-- Revision 0.03 - Full-screen picture checks, frame 5 TITLE`.

Stimulus: replace the final `wait;` with:

```vhdl
        wait until rising_edge(clock) and frame_tick = '1';
        state <= ST_TITLE;               -- frame 5
        wait;
```

Capture: add `variable art_bad: natural := 0;` and `variable img: integer;`, open `frame_title.ppm` for `frame_no = 5` (same pattern as frame 4), and after the frame-4 checks add:

```vhdl
            if (frame_no = 2) then
                img := 2;
            elsif (frame_no = 3) then
                img := 1;
            elsif (frame_no = 5) then
                img := 0;
            else
                img := -1;
            end if;
            if (img >= 0) and (hvid(LATENCY) = '1') and (dy >= TILE_SIZE) then
                if (unsigned(rgb) /= ART_PALETTE(img)(to_integer(unsigned(
                        ART_ROWS(img)((dy-TILE_SIZE)/2)
                                (2*(dx/2)+1 downto 2*(dx/2)))))) then
                    if (art_bad = 0) then
                        report "picture " & integer'image(img) &
                            " wrong at (" & integer'image(dx) & "," &
                            integer'image(dy) & ")" severity error;
                    end if;
                    art_bad := art_bad + 1;
                end if;
            end if;
```

Change the exit to `exit when (frame_no = 5) and (not writing);`, both pixel totals to `5*SCREEN_W*SCREEN_H`, and before the PASS/FAIL report add:

```vhdl
        if (art_bad /= 0) then
            errors := errors+1;
            report integer'image(art_bad) & " picture pixels wrong"
                severity error;
        end if;
```

- [ ] **Step 5: Run to verify it fails**

Run: `powershell -File scripts/sim.ps1 renderer_sim`
Expected: FAIL with `picture 2 wrong at (...)` (the renderer still draws the maze in GAME OVER).

- [ ] **Step 6: Implement the pictures in `renderer.vhd`**

Add `use work.art_pkg.all;`. Entity: add before `port(`:

```vhdl
    generic(
        ART_BRAM: std_logic_vector(NUM_ART-1 downto 0) := (others => '0')
    );
```

Declarations:

```vhdl
    type art_px_t is array (0 to NUM_ART-1) of std_logic_vector(1 downto 0);
    signal art_addr:   std_logic_vector(16 downto 0);
    signal art_px:     art_px_t;            -- valid with the s1 signals
    signal s2_art_on:  std_logic;
    signal s2_art_sel: unsigned(1 downto 0);
    signal s2_art_px:  std_logic_vector(1 downto 0);
    signal s3_art_on:  std_logic;
    signal s3_art_sel: unsigned(1 downto 0);
    signal s3_art_px:  std_logic_vector(1 downto 0);
```

After `begin` (before the frame counter process):

```vhdl
    -- picture address: 2x2 screen pixels per picture pixel, rows 32..479
    process(pixel_x_i, pixel_y_i)
        variable x, y, ar, ac: unsigned(16 downto 0);
    begin
        x  := resize(unsigned(pixel_x_i), 17);
        y  := resize(unsigned(pixel_y_i), 17);
        ar := shift_right(y - TILE_SIZE, 1);
        ac := shift_right(x, 1);
        if (y >= TILE_SIZE) and (y < SCREEN_H) and (x < SCREEN_W) then
            art_addr <= std_logic_vector(shift_left(ar, 8) +
                                         shift_left(ar, 6) + ac);
        else
            art_addr <= (others => '0');
        end if;
    end process;

    g_art: for i in 0 to NUM_ART-1 generate
        u_art: art_rom
            generic map(
                IMAGE    => i,
                USE_BRAM => (ART_BRAM(i) = '1')
            )
            port map(
                clock_i => clock_i,
                addr_i  => art_addr,
                data_o  => art_px(i)
            );
    end generate;
```

Stage 2 (reset branch: `s2_art_on <= '0'; s2_art_sel <= "00"; s2_art_px <= "00";`; clocked branch):

```vhdl
            s2_art_on <= '1';
            if (state_i = ST_TITLE) then
                s2_art_sel <= "00";
                s2_art_px  <= art_px(0);
            elsif (state_i = ST_WIN) then
                s2_art_sel <= "01";
                s2_art_px  <= art_px(1);
            elsif (state_i = ST_GAMEOVER) then
                s2_art_sel <= "10";
                s2_art_px  <= art_px(2);
            else
                s2_art_on  <= '0';
                s2_art_sel <= "00";
                s2_art_px  <= "00";
            end if;
```

Stage 3: `s3_art_on <= s2_art_on; s3_art_sel <= s2_art_sel; s3_art_px <= s2_art_px;` (and reset them).

Output stage: insert after the HUD branch (before `elsif (s3_gh_cls /= "00") then`):

```vhdl
            elsif (s3_art_on = '1') then
                out_color <= ART_PALETTE(to_integer(s3_art_sel))
                                        (to_integer(unsigned(s3_art_px)));
```

- [ ] **Step 7: Run the tests**

Run: `powershell -File scripts/sim.ps1 renderer_sim pacman_pkg_sim`
Expected: `ALL PASS`; convert `build/xsim/frame_title.ppm` to PNG as in Task 6 and check that it shows the title picture under the HUD.

- [ ] **Step 8: Check that both ROM styles synthesize**

Run: `powershell -File scripts/synth.ps1`
Expected: a `RESULT:` line, `BRAM=0`, WNS >= 0. Write the LUT number down (needed in Task 9). Then temporarily set the renderer generic default to `"111"`, rerun, and expect `BRAM` > 0 and fewer LUTs; set it back to `(others => '0')`.

- [ ] **Step 9: Commit**

```bash
git add scripts/make_art.py art_pkg.vhd art_rom.vhd renderer.vhd renderer_sim.vhd pacman_pkg.vhd scripts/sources.txt
git commit -m "Full-screen title, win and game-over pictures as LUT ROMs (block RAM by generic)"
```

---

### Task 8: Integration test bench

**Files:**
- Modify: `game_logic_sim.vhd`

**Interfaces:**
- Consumes: everything above; `pacman_top.vhd` is already fully wired by Tasks 2-6.

- [ ] **Step 1: Update `game_logic_sim.vhd` checks for the new rules**

Header: `-- Revision 0.02 - New ports and lfsr16; tunnel-aware helpers; score invariant (pellets, power pellets, ghosts, cherries); restart rules for WIN (next maze) and GAME OVER (title)`.

Replace `is_wall_int` with:

```vhdl
    function is_wall_int(c: integer; r: integer) return boolean is
        variable cc: integer := c;
    begin
        if (cc = -1) then
            cc := MAP_COLS-1;
        elsif (cc = MAP_COLS) then
            cc := 0;
        end if;
        if (cc < 0) or (r < 0) or (cc >= MAP_COLS) or (r >= MAP_ROWS) then
            return true;
        end if;
        return WALL_ROM(r)(cc) = '1';
    end function;
```

In `bfs`, replace `nc := c + DC(k);` with `nc := (c + DC(k) + MAP_COLS) mod MAP_COLS;`. In the autopilot ghost-blocking loop replace `gc := (gx(ghost_x, k)+16)/32;` with `gc := ((gx(ghost_x, k)+16)/32) mod MAP_COLS;` and `nc := gc + DC(j);` with `nc := (gc + DC(j) + MAP_COLS) mod MAP_COLS;`.

Replace the score check

```vhdl
            if (sc /= 10*eaten) then
                report "score " & integer'image(sc) & " /= 10 x eaten " &
                       integer'image(eaten) severity error;
                errors := errors+1;
            end if;
```

with

```vhdl
            -- pellets give 10, power pellets 50, ghosts 200, cherries 100
            if (sc mod 10 /= 0) or (sc < 10*eaten) or (sc < prev_sc) then
                report "score " & integer'image(sc) & " not valid for " &
                       integer'image(eaten) & " pellets (previous " &
                       integer'image(prev_sc) & ")" severity error;
                errors := errors+1;
            end if;
            prev_sc := sc;
```

In the "moved while not PLAYING" check replace `(state /= ST_READY) then` with `(state /= ST_READY) and (state /= ST_TITLE) then`, and add `elsif (s = ST_TITLE) then return "TITLE";` to `state_name`.

Replace the restart sequence check (the `if (state /= ST_READY) or (bcd_value(score) /= 0) ...` block after the first `press_start`) with:

```vhdl
        if (state = ST_TITLE) then
            if (bcd_value(score) /= 0) or (lives /= "11") or
               (maze /= "00") or (pellets /= PELLET_INIT) then
                report "GAME OVER + start did not reset the game"
                    severity error;
                errors := errors+1;
            end if;
        elsif (state = ST_READY) then
            if (maze /= "01") or (pellets /= MAZE_PELLETS(1)) or
               (bcd_value(score) /= sc) then
                report "WIN + start did not load maze 1 with the score kept"
                    severity error;
                errors := errors+1;
            end if;
        else
            report "restart gave state " & state_name(state)
                severity error;
            errors := errors+1;
        end if;
```

- [ ] **Step 2: Run the integration test and the full set**

Run: `powershell -File scripts/sim.ps1 game_logic_sim pacman_pkg_sim game_state_sim ghost_sim ghost_modes_sim pacman_ctrl_sim renderer_sim lfsr16_sim btn_debounce_sim vga_sync_sim`
Expected: `ALL PASS` (game_logic_sim takes a few minutes). If game_logic_sim reports `game did not finish`, read the state-change lines in `build/xsim/game_logic_sim.log` before changing anything.

- [ ] **Step 3: Commit**

```bash
git add game_logic_sim.vhd
git commit -m "game_logic_sim: new ports, tunnel-aware autopilot, new score and restart rules"
```

---

### Task 9: Synthesis and utilization tuning to at least 80% LUTs

**Files:**
- Modify (only if needed): `art_pkg.vhd` (regenerated by `scripts/make_art.py --stars N`), `renderer.vhd` generic default `ART_BRAM`

**Interfaces:**
- Consumes: `scripts/synth.ps1` `RESULT:` line.

- [ ] **Step 1: Synthesize the full design**

Run: `powershell -File scripts/synth.ps1`
Record the `RESULT:` line. Pass condition: LUT % >= 80.00 and WNS >= 0.

- [ ] **Step 2: If LUT % < 80, add detail and repeat**

Each star pixel is random detail that Vivado cannot compress away. Run, in order, until LUT % >= 80 (stop at the first that passes):

```
python scripts/make_art.py --stars 400
powershell -File scripts/synth.ps1
python scripts/make_art.py --stars 1200
powershell -File scripts/synth.ps1
python scripts/make_art.py --stars 3000
powershell -File scripts/synth.ps1
```

If 3000 stars still gives < 80%, compute LUTs per star from the last two runs, pick the star count that gives 82%, and run once more. After every change to `art_pkg.vhd` rerun `powershell -File scripts/sim.ps1 renderer_sim`.

- [ ] **Step 3: If LUT % > 95 or WNS < 0, move pictures to block RAM**

Set the `renderer` generic default `ART_BRAM` to `"100"` (game-over picture in block RAM) and rerun synthesis; if still over, `"110"`. Do not go below 80%.

- [ ] **Step 4: Optional bitstream**

Run: `powershell -File scripts/synth.ps1 bit`
Expected: `build/pacman_imp.bit` exists. (Programming the board is Daniel's step.)

- [ ] **Step 5: Commit**

```bash
git add art_pkg.vhd renderer.vhd
git commit -m "Tune artwork detail for >= 80% LUT utilization"
```

Put the final `RESULT:` line in the commit message body.

---

### Task 10: CHANGES.md and README

**Files:**
- Create: `CHANGES.md`
- Modify: `README.md`

- [ ] **Step 1: Write `CHANGES.md`** (replace `<LUTS>`, `<PCT>`, `<WNS>` with the Task 9 result)

```markdown
# Changes on branch feature/pacman-expansion

Base: `main` at bfb575d. Design: docs/superpowers/specs/2026-12-08-pacman-expansion-design.md.
Implementation plan: docs/superpowers/plans/2026-12-08-pacman-expansion.md.
Utilization: before 4,265 LUTs (20.50%); after <LUTS> LUTs (<PCT>%), WNS <WNS> ns (Vivado 2025.1, routed).

| File | Responsible | Change | Lecture |
|---|---|---|---|
| pacman_pkg.vhd | whole team | Four mazes (`MAZES`), wall / pellet / power-pellet ROM sets indexed by maze, cherry tile, `tile_is_wall(maze,col,row)` with tunnel wrap, `wrap_add` / `wrap_sub`, `ST_TITLE`, ghost modes `GM_*`, timing constants, `NUM_ART`; new ports in the `game_state`, `pacman_ctrl`, `ghost`, `renderer` components; new `art_rom` component | L10 (packages for team projects), L4 (padding before compare) |
| pacman_pkg_sim.vhd | whole team | New: checks every maze (frame, tunnel, fixed tiles, reachability, totals) and the helpers | L10 (test benches) |
| game_state.vhd | Anne | Maze register; WIN + start = next maze with score and lives kept; GAME OVER + start = maze 0 and title; BCD adder with points (10 / 50 / 100 / 200); invincible toggle on BTN1 in PLAYING; frightened timer (power pellets) pausing the scatter timer; eating frightened ghosts; cherry timer; collision distance across the tunnel; ports `ghost_mode_i`, `maze_o`, `power_o`, `fright_o`, `eaten_o`, `cherry_o`, `invincible_o` | L4 (two-segment), L3/L7 (clock enables), L5 (no latches) |
| game_state_sim.vhd | Anne | Tests 15-20 and updated tests 1, 3-4, 10-13 | L10 |
| pacman_ctrl.vhd | Deva | `maze_i`; x wraps at the screen edge in the tunnel | L4 |
| pacman_ctrl_sim.vhd | Deva | Test 7 (tunnel both ways); step check measures the short way round | L10 |
| ghost.vhd | Daniel | `maze_i`; tunnel wrap; frightened mode (random LFSR target, half speed, reversal), eaten mode (go home, full speed); ports `power_i`, `fright_i`, `eaten_i`, `rand_i`, `mode_o` | L9 (LFSR), L5 (multiplication), L3 (edge detection) |
| ghost_sim.vhd | Daniel | New ports tied off; reference model and checks wrap at the tunnel | L10 |
| ghost_modes_sim.vhd | Daniel | New: tunnel, frightened, eaten and respawn tests | L10 |
| lfsr16.vhd | Daniel | Unchanged; now instantiated in pacman_top for the frightened ghosts | L9 |
| renderer.vhd | Annabelle | Maze-selected walls; sprites straddle the tunnel; power pellets; frightened (blue/white flash) and eaten (white) ghosts; two-frame ghost skirt; cherry sprite; "INV" in the HUD; full-screen title / win / game-over pictures; generic `ART_BRAM` | L7 (object-based VGA, arrays), L11 (distributed ROM) |
| renderer_sim.vhd | Annabelle | Frame 4 (new features) and frame 5 (title) with pixel checks; every picture pixel checked | L10 |
| art_rom.vhd | Annabelle | New: picture ROM, unregistered LUT read or registered block RAM by generic | L11 (templates and pitfalls), L6 (block RAM synchronous read) |
| art_pkg.vhd | Annabelle | New, generated by scripts/make_art.py: picture data and palettes | L6 (ROM contents), L7 |
| pacman_top.vhd | Anne | Wires the new ports; lfsr16 instance | L10 (_top / _imp / _sim) |
| game_logic_sim.vhd | whole team | New ports and lfsr16; tunnel-aware autopilot; score invariant; restart rules | L10 |
| scripts/sim.ps1, synth.ps1, synth.tcl, sources.txt, make_art.py | Daniel | New: batch simulation, synthesis and picture generation | none |
| pacman_imp.vhd, pacman.xdc, vga_sync.vhd, btn_debounce.vhd | Anne / Annabelle / Deva | Unchanged | none |

## Notes for the team

- `origin/deva-player-update` rewrites comments in btn_debounce.vhd and pacman_ctrl.vhd. This branch changes logic in pacman_ctrl.vhd, so merging both will conflict there; keep this branch's logic and Deva's comments.
- Utilization target from Lecture 1 ("20% utilization of the FPGA resources per team member" x 4 members). The pictures are the main LUT users; `ART_BRAM` moves any of them into block RAM if the design needs room.
- Choices made during implementation (not in the approved design): points 10 / 50 / 100 / 200; WIN keeps score and lives; title screen = READY waiting for start; frightened 6 s; cherry at 30 and 80 pellets for 10 s; invincibility stays on until toggled.
```

- [ ] **Step 2: Update `README.md`**: fix the typo `ifsr16.vhd` → `lfsr16.vhd`; add under Annabelle `art_rom.vhd`, `art_pkg.vhd (generated)` and under Daniel `ghost_modes_sim.vhd`, `scripts/`; append:

```markdown

Build and test (Windows, Vivado 2025.1):

    powershell -File scripts/sim.ps1 pacman_pkg_sim game_state_sim ghost_sim ghost_modes_sim pacman_ctrl_sim renderer_sim game_logic_sim
    powershell -File scripts/synth.ps1 [bit]
    python scripts/make_art.py [--stars N]   # regenerates art_pkg.vhd

See CHANGES.md for what changed on feature/pacman-expansion.
```

- [ ] **Step 3: Final full run**

Run: `powershell -File scripts/sim.ps1 pacman_pkg_sim game_state_sim ghost_sim ghost_modes_sim pacman_ctrl_sim renderer_sim game_logic_sim lfsr16_sim btn_debounce_sim vga_sync_sim`
Expected: `ALL PASS`.

- [ ] **Step 4: Commit**

```bash
git add CHANGES.md README.md
git commit -m "CHANGES.md and README for the feature expansion"
```

---

## Self-review notes

- Spec coverage: mazes and map select (Tasks 1, 2); tunnel including the renderer straddle (1, 3, 4, 6); invincible with HUD (2, 6); frightened with flashing, eaten white ghost going home, power pellets, slow-down (2, 5, 6); cherries (2, 6); artwork ROMs with the LUT/BRAM generic (7, 9); CHANGES.md with owners and lectures (10); test benches updated with every port change (all tasks).
- Names used across tasks: `maze_i`/`maze_o`, `ghost_mode_i`/`mode_o` (`GM_*`), `power_o`→`power_i`, `fright_o`→`fright_i`, `eaten_o(k)`→`eaten_i`, `cherry_o`→`cherry_i`, `invincible_o`→`invincible_i`, `rand_i` from `lfsr16.value_o`, `ART_BRAM`, `art_rom(IMAGE, USE_BRAM)`, `NUM_ART`.
- Not verifiable here: colours on the 2-bit VGA DAC and button feel need the board. Utilization and timing are measured in Task 9 on this machine.
