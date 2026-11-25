function [1:0] r3; input [4:0] x; r3 = R3TAB[2*x +: 2]; endfunction
function [3:0] r9; input [4:0] x; reg [3:0] s; begin s = {1'b0, x[2:0]} - {2'b0, x[4:3]}; r9 = s[3] ? s + 4'd9 : s; end endfunction
