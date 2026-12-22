# What the core's own timing exceptions hide.
#
#   quartus_sta -t scripts/ci-sta-raw.tcl <project> <out.txt>
#
# Reads the constraints with every set_false_path and set_multicycle_path of
# AmigaCD.sdc left out, except the four of the external SDRAM interface, and
# lists the paths that then miss: each one is held up by an exception, and by
# nothing else. A fit that closes timing and still fails on the board is a fit
# where one of those exceptions is wrong, and this is where it shows. Compare a
# seed that fails with seeds that do not (e600e63 seeds 2 and 4, 2026-12-22).
#
# One line per group (register names with their digits folded):
#   <setup|hold> <worst slack> <paths> <launch clock> <latch clock> <relation> <from> <to>
# A third argument "still" keeps the false paths of settings and frozen
# save-state vectors, which are the worst source of most endpoints and hide
# the live path behind them.
# "relation" is the time from launch to latch edge that the slack was taken at,
# so relation - slack is what the path needs.
set proj [lindex $quartus(args) 0]
set out  [lindex $quartus(args) 1]
set still {USERIO1\|(cpu|chipset|memory|ide)_config|USERIO1\|bootrom|CPU1\|halt|z[23]ram_|ss_serdes|shadow_ld_data|ss_dbg_meta|poly_use_adaptive}
set keep_still [expr {[lindex $quartus(args) 2] eq "still"}]

project_open $proj -revision $proj
create_timing_netlist

set in [open AmigaCD.sdc r]
set body [string map {"\r" ""} [read $in]]
close $in
regsub -all {\\\n} $body " " body
set kept {}
set dropped 0
foreach line [split $body "\n"] {
	if {[regexp {^\s*set_(false|multicycle)_path} $line] && ![string match "*SDRAM_CLK_out*" $line] && !($keep_still && [regexp $still $line])} {
		incr dropped
	} else {
		lappend kept $line
	}
}
set f [open $out.sdc w]
puts $f [join $kept "\n"]
close $f
puts "dropped $dropped exceptions"

read_sdc sys/sys_top.sdc
read_sdc $out.sdc
update_timing_netlist

proc short {c} {
	set c [get_clock_info $c -name]
	regsub {^emu\|pll\|.*counter\[(\d+)\].*$} $c {pll\1} c
	regsub {\|.*$} $c {} c
	return $c
}
array set worst {}
array set cnt {}
foreach_in_collection oc [get_available_operating_conditions] {
	set_operating_conditions $oc
	update_timing_netlist
	foreach kind {setup hold} {
		array unset here
		foreach_in_collection p [get_timing_paths -$kind -npaths 60000 -nworst 1 -less_than_slack 0] {
			set from [get_node_info -name [get_path_info $p -from]]
			set to   [get_node_info -name [get_path_info $p -to]]
			regsub -all {\d+} $from {#} from
			regsub -all {\d+} $to   {#} to
			set key [list $kind [short [get_path_info $p -from_clock]] [short [get_path_info $p -to_clock]] \
				[get_path_info $p -clock_relationship] $from $to]
			if {[info exists here($key)]} { incr here($key) } else { set here($key) 1 }
			set s [get_path_info $p -slack]
			if {![info exists worst($key)] || $s < $worst($key)} { set worst($key) $s }
		}
		foreach k [array names here] {
			if {![info exists cnt($k)] || $here($k) > $cnt($k)} { set cnt($k) $here($k) }
		}
	}
}
set rows {}
foreach k [array names worst] { lappend rows [list $worst($k) $k] }
set f [open $out w]
foreach r [lsort -real -index 0 $rows] {
	set k [lindex $r 1]
	puts $f "[lindex $k 0] [lindex $r 0] $cnt($k) [join [lrange $k 1 end] { }]"
}
close $f
puts "wrote [llength $rows] groups"
project_close
