# dll8_line4 hard-macro integration report (2026-11-28)

## Verdict: signal integration VALIDATED end-to-end; power hookup blocked pending the macro power respin (spec in ../dll8_cells/REPORT_power.md)

## Deliverables
| file | what |
|---|---|
| dll8_line4.gds | derived GDS view: top renamed `dll8_line4`, origin shifted to (0,0) bbox — make_gds_view.py (signed-off stream untouched) |
| dll8_line4.lef | 516-pin abstract, gen_lef.py: IN/OUT (M1), TAP0-3 (M2), ENk[j] 508x (M3/4/5), VDD/VSS (M1); OBS cut at pin shapes |
| dll8_line4.v | blackbox, scalar TAP0-3 + 4x127-bit EN buses (matches LEF mterm names exactly) |
| dll8_line4__{tt,ss,ff}.lib | stub liberties, gen_lib.py — yosys/openroad parse clean; comb arcs IN->OUT/TAP are placeholders, analog timing is SPICE-signed-off elsewhere |
| pin_inventory.json | extract_pins.py — 516 unique labels, all checks pass |
| dll8_line8_test.v + flow_test/ | two-strip chained integration test top + LibreLane config |

## LibreLane validation evidence (flow_test/runs/smoke4)
`librelane --manual-pdk --pdk-root ../build/pdk_root --pdk ihp-sg13g2 --scl sg13g2_stdcell --skip OpenROAD.GeneratePDN --skip Odb.AddPDNObstructions --run-tag smoke4 config.yaml`

- Synthesis/netlist/lint: clean
- LEF reads: "created 1 library cells", macro places at both locations
- Global routing + **detailed routing COMPLETE, 0 DRC violations** (iter8 final),
  275 nets routed incl. the 254 EN broadcast nets (fanout-8 quasi-static control)
- TrDRC checker: clear; disconnected-pin check: ran clean
- Flow stops only at `PSM-0069 Check connectivity failed on VDD` — the power
  grid cannot land vias on the macro's 0.16 um-wide power shapes (physically
  impossible, via enclosure alone exceeds the pin width).  This is the
  power-integrity defect quantified in ../dll8_cells/REPORT_power.md.

## Issues found and fixed during integration (lane handoff notes)
1. Strict-port LVS false-negative (parent signoff issue): use
   `-rd ignore_top_ports_mismatch=true`, see dll8_cells/REPORT_signoff.md.
2. LEF coordinate frame: the signed-off GDS bbox starts at (-0.88,-13.67);
   pins outside the macro bbox break OpenROAD pin access — derived views are
   origin-shifted; never use the raw signed-off stream directly in PnR.
3. Corner naming: LibreLane PDK default corner is `nom_typ_1p20V_25C` —
   LIB keys MUST use the PDK-native names or the stdcell timing model is
   silently not loaded (surface error: IFP-0053 sg13g2_tielo/L_LO not found).
4. Yosys liberty reader crashes (assert) if bus-style pin names `TAP[i]`
   collide with scalar pins — TAP pins must be scalar TAP0..TAP3 in lib,
   LEF and Verilog alike.
5. FP_SIZING must be `absolute` or DIE_AREA is ignored (relative sizing
   produced a ~1000x1000 um die).

## Integration contract (unchanged)
- 8 elements share ONE thermometer code: broadcast decoded bits to
  EN0[j]..EN3[j] of both strips (fanout 8), polarity th[j] XOR (j odd)
  applied in the decoder (see dll8_line4.v header).
- The 254-net DEF count in smoke4 is the 127-bit bus x2 (per-strip branch
  nets created by synthesis); timing-irrelevant (quasi-static DC).

## Remaining for the DLL8 tile
1. Macro power respin (bounded, spec'd) -> regenerate views (scripted minutes)
   -> rerun this flow WITHOUT the PDN skips as the acceptance test.
2. DLL8 tile RTL: 2x dll8_line4 + thermometer decoder (polarity contract) +
   TDC + loop filter + SR regeneration (src/dll8_*.v exist as models).
3. Real liberty: the stub has placeholder arcs; decide whether STA needs
   extracted timing or whether SPICE-level signoff + blackbox STA exclusion
   is the correct treatment for this analog macro.

---

# Update 2026-11-28 evening: power respin acceptance + per-element codes

## Power respin acceptance (LibreLane, accept1..accept6)

The respin (M5 end pads, 15.5 um pad window) made the macro power reachable:

| run | result |
|---|---|
| accept1/2 | PDN-0179 channel repair (die too narrow, ~5 um channels) |
| accept3 | PDN generated; PSM-0069 VSS: only one stripe polarity per pad window |
| accept4 | PDN-0175: the 0.62 um pad gap cannot host the 1.9 um horizontal-strap pitch |
| accept5 | **PSM-0040: all VDD/VSS shapes connected**; GRT-0116 2 residual cells at 5.4% |
| accept6 | detailed routing reached; 6 Metal5 spacing violations at the EN-pin staircases + PSM-0069 from welltap rails (no stdcells in this top) |

Recipe that works: `PDN_CFG: pdn_cfg.tcl` (stock template + `add_pdn_connect
-grid macro -layers "Metal5 TopMetal1"`), `PDN_VOFFSET: 65.24` (stripe pair
lands in both 15.5 um pad windows, strips at 2x the 75.6 um pitch apart),
`PDN_ENABLE_RAILS: false` (no stdcells in the acceptance top),
`RUN_TAP_ENDCAP_INSERTION: false` (welltaps would otherwise inject floating
M1 rails), `GRT_ALLOW_CONGESTION: true` (2 residual cells are a 30%-
adjustment artifact at 5.4% utilisation).

## EN pin routing on Metal5 is the last DRC blocker

The 508 EN pins per strip are staircased across M3/M4/M5.  Detailed routing
with `RT_MAX_LAYER: Metal5` leaves 5-10 Metal5 spacing violations where
signal wires run parallel to the pin staircases (bbox x 76.98-78.26 local
~67-68, i.e. just inside the pins).  The pins are also on M3/M4, so the
acceptance config now caps signal routing at Metal4 (`RT_MAX_LAYER:
Metal4`): vias still land on the M5 pin ends but no M5 wires share the layer.
accept8 tests this.

## Per-element codes: the tile drives 8 independent 127-bit buses

The production tile (`src/dll8_tile.v`) sets a separate code per element
(Bresenham fractional split).  This is REQUIRED for the 30 ps budget: the
SPICE element curve is cubic, the local LSB at the operating point is
8.85 ps (SS code 112), so a single broadcast code makes tap7 step 71 ps and a
sign-only loop limit-cycles over it.  Consequence for integration: 8 x 127 =
1016 EN nets, not 127 broadcast nets.  The strip was designed with
independent EN0..EN3 buses, so the pins exist; the tile PnR must close the
congestion (flow_test/tile.yaml).

---

# Update 2026-11-28 night: tile PnR status (tile1/tile2)

## What was run
- `tile1.yaml`: die 300x760, strips at 2x PDN pitch, decoder channels 82 / 64 um.
- `tile2.yaml`: die 520x760, strips at 3x PDN pitch (same stripe phase),
  channels 147 / 224 um.
- Both synthesize the full tile (per-element Bresenham decoder + DFF PD +
  saturating loop accumulator + SR regenerators), place, CTS, route globally
  and enter detailed routing.

## Result: global routing has ZERO congestion, detailed routing has a hard
## core of ~36-43 Metal Spacing violations, almost all on Metal5
- GRT (tile2): M2 15.5 %, M3 8.9 %, M4 10.2 %, M5 6.3 % usage, 0 congested
  tiles, 2724 nets.
- DRT: 64 opt iterations + 40+ "stubborn tile" iterations converge to 43
  (tile2) / 36 (tile1).  Layer split at the 3-iteration diagnostic:
  M2 12, M4 2, M5 51.
- Widening the channels 4x does NOT change the count -> the residual is at
  the macro control-pin interface, not channel capacity.
- The macro's own DRC is clean; the pins are 36 um long M5 strips at 5/5.5 um
  pitch (plus the M4/M3 staircase groups), and the tile's logic area is only
  ~21 000 um^2 (util ~5 % of the 520x760 die).

## ROOT CAUSE (confirmed from the pin inventory + DRC bboxes)

The macro's EN pin field has **0.51-0.52 um y-pitch on M4 and M5** (0.30 um
pin height -> 0.21-0.22 um space, i.e. exactly the M5/M4 minimum spacing),
for 60 um of parallel run.  The macro passes its own DRC because it is drawn
on-grid at exactly 0.21, but the detailed router's own metal/vias have no
margin there: every reported violation is a horizontal sliver 0.215 um tall
at a pin edge (acceptance bboxes at local x 67-68 match the pin ends; tile
DRT layer split 51 M5 / 12 M2 / 2 M4 at the 3-iteration diagnostic).
This is a *pin-field geometry* limit, not congestion and not an RTL issue.

## Fix options (macro change, not RTL)
1. Bounded EN-escape respin: relax the escape pitch to >=0.7 um (508 tracks x
   0.7 = 356 um < 358 um strip height, fits with ~2 um slack) or split the
   tracks over three planes.  Re-run DRC/LVS/views.
2. Or harden the decoder as a tall-thin macro abutted to the strip so each
   pin is a short stub (no parallel corridor for the router to misuse).
3. The RTL is unaffected: verified, synthesized and STA-clean with the SR
   regenerators (latch loop broken by tile.sdc).  A standalone DRT (no
   antenna/NDR passes) reaches 19 violations on the same DEF, so the
   LibreLane DRT config also has ~20 removable violations of its own.
