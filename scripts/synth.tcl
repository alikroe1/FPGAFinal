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
