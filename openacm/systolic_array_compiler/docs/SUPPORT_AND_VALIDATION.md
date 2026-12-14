# Support Range and Validation Status

Updated on 2026-12-14 from local source inspection, user-edited Chinese documentation, and user-supplied server logs/pass records. This revision does not rerun RTL simulation or synthesis. Historical raw logs and generated projects are not bundled.

## Implementation scope

| Area | Implemented | Qualification |
|---|---|---|
| WS/OS selection | YAML selects dedicated RTL at generation | No runtime switching; not required at this stage |
| Generator | Timestamp directory, config snapshot, PE, array, wrapper, dependencies, sources.f | Scripts in parameterization/; ID_WIDTH stays 4; compilation separate |
| Rectangular arrays | Parameterized PE_ROW/PE_COL and interconnect | Small, non-square, and the default 16x16 array runs below passed |
| Lanes | 1, 2, 4, 8, 16 with shared PE weight | Representative tests, not every combination |
| Local SRAM Banks | Parameterized count and selection | User's Chinese record lists counts 1, 2, 3, 4; per-run evidence archiving pending |
| SRAM depth/width | Parameterized interfaces | Included macro remains 16x8 |
| Independent operand widths | Separate parameters | Current multiplier requires 8-bit activation and weight |
| Weight layout | One weight per word | SRAM_COL must equal MUL_W_WIDTH |
| Arithmetic | Exact multiplier, parameterized Brent-Kung adder | Other structures not integrated; generator rejects unimplemented types |
| Number format | Sign-magnitude operands, wrapped two's-complement accumulation | Positive/negative zero; no saturation |
| WS wrapper | Scheduling, result snapshot, START/STATUS, write protection | One output vector per lane per command |
| OS wrapper | One-product accumulation, CLEAR, snapshot, START/STATUS, write protection | Multiple START commands complete a reduction |
| AXI | 64-bit slices, strobes, zero-padded readback, single-beat MMIO | Low 12 address bits required; current layout cannot expose all default OS 16x16 results |
| Generic synthesis | Peripheral logic with retained SRAM macros | No standard-cell mapping or physical signoff |

## Verification record

A pass applies to the tested configuration and revision. Records below are user-confirmed, not exhaustive parameter coverage. Per-run configurations and logs remain to be archived.

| Test | Representative coverage | Status |
|---|---|---|
| Single SRAM | 16x8 read/write, addresses | Passed |
| Arithmetic and single PE | Exact multiplication, adders, lanes, random inputs, pipeline, initial psum | Passed for tested configurations |
| WS/OS array comparison | Small sizes, parameters, non-square shapes, Python elementwise checks | Passed |
| Multi-Bank arrays | WS/OS 2x2/2 Banks, 2x3/3 Banks; other counts per user's record | Passed; full per-run inventory pending |
| SRAM Bank boundaries | 3 Banks, addresses, switching, invalid selectors, reset retention | Historical pass; standalone TB omitted from delivery |
| OS Bank controls | 2x2/four lanes/3 Banks, switching, invalid requests, flush/reset | Historical pass; standalone TB omitted |
| Arithmetic/control boundaries | Zero, negative zero, signs, extremes, wrap, clear/reset | Historical passes; old suites remain in original workspace |
| Default WS 16x16 | 1 Bank, four lanes, 8-bit inputs, 32-bit accumulation | Server Python comparison passed: 8192 outputs, exit code 0 |
| Default OS 16x16 | Same configuration, 256 requests | Server Python comparison passed: 1024 outputs |
| WS AXI | 2x2/four lanes/2 Banks/24-bit; MMIO, ordering, strobes, backpressure, psum, busy/write protection/reset | Passed; standalone TB omitted |
| OS AXI | Same parameters; accumulation, CLEAR, invalid START, shared AXI checks | Passed after server wrapper update; standalone TB omitted |
| Generated projects with wrapper | Small WS/OS generation, top compilation, AXI TB | Passed; TB overrides do not establish arbitrary configuration support |
| Representative synthesis | Small multi-Bank WS/OS; 2x3/3 Banks gives 18 macros | Generic synthesis passed |
| Positive-integer validation | Nine fields, 54 invalid cases on repaired loop | Passed locally; no RTL involved |

Historical AXI TB parameters were PE_ROW=2, PE_COL=2, SRAM_ROW=16, SRAM_BANK=2, MUL_NUM=4, 8-bit operands, ADD_WIDTH=24. WS results occupy 192 bits/three 64-bit words; OS occupies 384 bits/six words. These tests do not establish full default 16x16 wrapper access.

Initial English packaging preserved Verilog non-comment content and Python computational/control structure while translating messages/comments. SOURCE_MANIFEST.json retains provenance and updates current paths/inventory/hashes. Its initial packaging check rtl_simulation_rerun=false does not negate later server passes. Source comparison is not a replacement for RTL regression.

## Default 16x16 server runs

Both successful runs used:

```text
SRAM_ROW=16, SRAM_COL=8, SRAM_BANK=1
PE_ROW=16, PE_COL=16, MUL_NUM=4
MUL_A_WIDTH=8, MUL_W_WIDTH=8, ACC_WIDTH=32
```

WS project and run directory:

```text
/data1/zhouzc/systolic_array/parameter/generated/ws_20261210_203658_462713/
verification/run_20261210_211722_606792/
```

The supplied log reports ALL TESTS PASSED for WS 16x16, banks=1, 8192 compared outputs, followed by exit code 0. Eight transactions per Bank/address yield 1*16*8*16*4=8192 outputs.

OS project and run directory:

```text
/data1/zhouzc/systolic_array/parameter/generated/os_20261210_203741_236854/
verification/os_run_20261210_211804_333887/
```

```text
ALL TESTS PASSED: OS 16x16, banks=1, lanes=4, requests=256, outputs=1024
```

OS accumulates 16*1*16=256 requests and checks 16*16*4=1024 final outputs. Different output counts reflect test organization, not omitted outputs.

Server paths retain their actual parameter/ directory name; the local delivery uses parameterization/. Full hashes of these two server RTL snapshots were not retrieved in this revision, so these records do not automatically establish uploaded-file revision identity. Archive YAML, RTL hashes, commands, and original logs to establish that link.

## Current delivery and post-packaging checks

The user confirmed small array, WS/OS AXI, and representative synthesis passes for the earlier clean package. This revision confirmed all 16 delivered RTL files are byte-identical to local clean_project counterparts. The OS synthesis warning about expanding DELAY_WEIGHT.delay_q into registers concerns the weight delay chain, not replacement of an SRAM macro.

Only parameterization/tb_pe_array_WS.v and parameterization/tb_pe_array_OS.v are delivered as automated array TBs. Earlier AXI and Bank boundary TBs are omitted; their historical records do not imply those files are included.

## Remaining work and retained limits

| Item | Current disposition |
|---|---|
| Positive-integer loop indentation | Fixed before packaging; no longer open |
| MMIO layout capacity within 4 KB | Low-12-bit decoding is a fixed integration requirement; default OS results exceed the current layout and a future solution must fit this window |
| Large-array AXI access | Full default 16x16 access not established; array passes do not prove full-size wrapper support |
| Other SRAM shapes/operand widths | Await external components, then integrate and verify |
| Unsupported settings | Some incompatible reference settings only warn; generated files do not prove support |
| Evidence archive | Collect per-run YAML, RTL revision/hashes, commands, PASS output, numerical results, synthesis statistics |
| Documentation | Current README and INTERFACES replace obsolete tutorials |
| Process timing/area | Not established: no SDF timing acceptance, standard-cell mapping, STA, or physical signoff |

No new verify_axi.py, arbitrary-size AXI TB, automatic synthesis generation, processor integration, 3D integration, runtime flow reconfiguration, or design-space exploration is introduced.
