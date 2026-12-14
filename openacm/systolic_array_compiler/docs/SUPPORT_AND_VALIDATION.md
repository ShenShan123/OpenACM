# Support Range and Validation Status

Recorded on 2026-12-11. Evidence comes from source inspection and prior server results reported by the user. Packaging does not rerun RTL simulation or synthesis. No raw historical run logs are included in this source-only package.

## Implementation scope

| Area | Implemented | Qualification |
|---|---|---|
| WS/OS selection | YAML selects dedicated RTL at generation time | No runtime flow switching; not required at this stage |
| Generator | Independent timestamp directory, config snapshot, PE, array, Wrapper, dependencies, sources.f | ID_WIDTH remains 4; compilation is separate |
| Rectangular arrays | Parameterized PE_ROW/PE_COL and interconnect | Small and non-square configurations tested; final default 16x16 record pending |
| Parallel lanes | 1, 2, 4, 8, 16 with a shared PE weight | Representative tests, not every combination |
| Local SRAM Banks | Parameterized count and selection | Representative Bank counts 1, 2, 3 |
| SRAM depth/width | Parameterized interfaces | Actual included macro remains 16x8 |
| Independent operand widths | Separate interface parameters | Current multiplier requires 8-bit activation and 8-bit weight |
| Weight word layout | One word per weight | SRAM_COL must equal MUL_W_WIDTH |
| Arithmetic | Exact multiplier, parameterized Brent-Kung adder | Other structures are extension points, not integrated implementations |
| Number format | Sign-magnitude operands, two's-complement wrapped accumulation | Includes positive/negative zero; no saturation |
| WS control | Scheduled activations/initial psums, result snapshot, START/STATUS, write protection | One command computes one output vector per lane |
| OS control | One-step accumulation, CLEAR, result snapshot, START/STATUS, write protection | Multiple START commands build a complete reduction |
| AXI interface | 64-bit slices, byte strobes, padded readback, single-beat MMIO | Fixed low-12-bit address map; limited attribute handling |
| Generic synthesis | Peripheral logic synthesis and retained SRAM macro instances | No standard-cell mapping or physical signoff |

## Verification record

A reported pass applies to the tested configuration and revision. Historical passes are not substituted for current-revision results. Reports below are user-confirmed unless stated otherwise; detailed configuration/log archiving remains to be completed.

| Test | Representative configuration/coverage | Status |
|---|---|---|
| Single SRAM | 16x8 read/write and addresses | Passed |
| Arithmetic and single PE | Exact multiplication, adder tests, lanes, random inputs, pipeline and initial psum | Passed on tested configurations |
| WS/OS array reference comparison | Small sizes, multiple parameters, non-square shapes, Python elementwise comparison | Passed; complete per-run inventory not yet archived |
| Multi-Bank arrays | WS/OS 2x2 with 2 Banks; 2x3 with 3 Banks | Passed |
| SRAM Bank boundaries | 3 Banks, all addresses, switching, invalid selectors, reset retention | Passed; retained tb_sram_bank_edges.v |
| OS array Bank controls | 2x2/four lanes/3 Banks, switching, invalid requests, flush/reset | Passed; retained tb_pe_array_OS_bank_edges.v |
| Arithmetic/control boundaries | Zeros, negative zero, signs, extremes, wrap, clear/reset | Historical suites passed; superseded suites remain in the original workspace |
| Historical OS 16x16 | Four lanes/32-bit; reported 812 checked cycles and 831488 accumulator comparisons | Historical pass only, before later parameter/Bank changes |
| Final-revision default WS/OS 16x16 | 16x16 PE, 16x8 SRAM, 1 Bank, four lanes, 32-bit accumulators | Complete final pass record still pending |
| WS AXI | 2x2/four lanes/2 Banks/24-bit; MMIO, ordering, strobes, backpressure, initial psum, busy/write protection/reset | Passed |
| OS AXI | Same small parameters; accumulation, CLEAR, invalid START, shared AXI checks | Passed after updating the server Wrapper |
| Generated projects with Wrapper | Small WS/OS generation, top-level compilation and corresponding AXI TB | Passed; fixed TB overrides do not prove arbitrary generated configurations |
| Representative synthesis | Small WS/OS multi-Bank configurations; 2x3 with 3 Banks gives 18 SRAM macros | Generic synthesis passed |
| Positive-integer validation | Nine fields, 54 invalid-value checks on the repaired loop | Passed locally; no RTL involved |

Both retained AXI TBs explicitly use PE_ROW=2, PE_COL=2, SRAM_ROW=16, SRAM_BANK=2, MUL_NUM=4, 8-bit operands, and ADD_WIDTH=24. WS results occupy 192 bits/3 AXI words; OS results occupy 384 bits/6 AXI words.

The source translation preserves Verilog non-comment content and Python computational/control structure. The scripts' output messages and generated header comments are translated. See SOURCE_MANIFEST.json for original and packaged file hashes. This does not replace a post-packaging RTL regression.

## Remaining work and retained limits

| Item | Current disposition |
|---|---|
| Positive-integer check indentation | Fixed in the source before packaging; no longer an open issue |
| Final default 16x16 RTL/Python comparison | Pending for the final revision; interrupted or compile-failed jobs are not passes |
| Full AXI address-map parameterization | Deferred by current decision; default OS result storage exceeds the fixed MMIO map |
| Other SRAM shapes and independent operand widths | Await external SRAM/arithmetic components, then integrate and verify |
| Unsupported-configuration handling | Some unsupported reference settings only produce a warning; generated output is not proof of support |
| Validation/synthesis evidence archive | Still collect per-run YAML, RTL revision/hash, commands, PASS output, numerical results, synthesis statistics |
| Usage/interface documentation | Current English README and INTERFACES.md replace obsolete tutorial documentation in this package |
| Full process timing/area | Not established: no SDF timing acceptance, standard-cell mapping, STA or place-and-route signoff |

No new verify_axi.py or arbitrary-size AXI TB is introduced. The existing small AXI TBs provide current interface evidence. No automatic synthesis generation, processor integration, 3D integration, runtime flow reconfiguration, or design-space exploration is added.
