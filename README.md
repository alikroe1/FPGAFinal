# FPGAFinal

Annabelle:
    vga_sync.vhd
    renderer.vhd
    art_rom.vhd
    art_pkg.vhd (generated)

Deva:
    btn_debounce.vhd
    pacman_ctrl.vhd

Daniel:
    ghost.vhd
    lfsr16.vhd
    ghost_modes_sim.vhd
    scripts/

Anne:
    game_state.vhd
    pacman_top.vhd
    pacman_imp.vhd
    pacman.xdc

Build and test (Windows, Vivado 2025.1):

    powershell -File scripts/sim.ps1 pacman_pkg_sim game_state_sim ghost_sim ghost_modes_sim pacman_ctrl_sim renderer_sim game_logic_sim lfsr16_sim btn_debounce_sim vga_sync_sim
    powershell -File scripts/synth.ps1 [bit]
    python scripts/make_art.py [--stars N]   # regenerates art_pkg.vhd

See CHANGES.md for what changed on feature/pacman-expansion.