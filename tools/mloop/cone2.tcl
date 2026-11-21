set search_path ". /path/to/cell_library/SynopsysDC/db ../sram_1024x8_t13 ../sram_8192x8_t13 $search_path"
set target_library "slow.db sram_1024x8_t13_slow_syn.db sram_8192x8_t13_slow_syn.db"
set link_library "* $target_library dw_foundation.sldb"
read_ddc $::env(DDC)
current_design SCE
link
proc cone {pat} {
  set r [get_cells -quiet -hier "${pat}" -filter "is_sequential==true"]
  if {[sizeof_collection $r] == 0} { return "0 0 0" }
  set sa 0.0; foreach_in_collection x $r { set sa [expr {$sa + [get_attribute $x area]}] }
  set p [get_pins -quiet -of $r -filter "direction==in && lib_pin_name!~CK*"]
  set c [filter_collection [all_fanin -to $p -only_cells -flat] "is_combinational==true"]
  set a 0.0; foreach_in_collection x $c { set a [expr {$a + [get_attribute $x area]}] }
  return "[sizeof_collection $r] [format %.0f $sa] [format %.0f $a]"
}
foreach f {mwr_reg* sU_r_reg* sL_r_reg* sR_r_reg* mnr_reg* bs2_reg* ltlr_reg* ltrr_reg* cuA_reg* cuB_reg* qcu_reg* qdl_reg* qdr_reg* tpR_reg* g_ML* lwR_reg*} { puts "CONE $f [cone $f]" }
exit
