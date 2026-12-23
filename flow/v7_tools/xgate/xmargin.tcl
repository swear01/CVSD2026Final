# called by xmargin.sh. Worst arrival per edge at every flop / clock gate / SRAM input pin, with the setup limit of that edge (netlist + SDF, uncertainty 0)
set search_path ". $env(LIBD)"; set link_path "* slow.db sram_1024x8_t13_slow_syn.db"
read_verilog $env(NL); current_design SCE; link_design
create_clock -period $env(P) [get_ports i_clk]; set_propagated_clock [all_clocks]
set_input_delay 1 -clock i_clk [remove_from_collection [all_inputs] [get_ports i_clk]]
read_sdf -analysis_type single -type sdf_max $env(SDF)
set pins [all_registers -data_pins]
foreach e {rise fall} { set fo [open $env(OUT).$e w]
 foreach_in_collection p [get_timing_paths -${e}_to $pins -delay_type max -max_paths 400000 -nworst 1 -slack_lesser_than 0.60] {
  puts $fo "[format %.4f [get_attribute $p slack]]\t[get_object_name [get_attribute $p startpoint]]\t[get_object_name [get_attribute $p endpoint]]" }
 close $fo }
report_annotated_delay
exit
