# dll8_tile timing exceptions.
#
# The SR regenerators are cross-coupled NAND latches: asynchronous edge
# formers, not timed logic.  Break their arcs so STA does not report a
# combinational loop (the loop is the intended storage element).
set_disable_timing [get_cells -hierarchical *u_q]
set_disable_timing [get_cells -hierarchical *u_qb]
