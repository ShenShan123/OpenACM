# Interfaces and Numerical Rules

Updated on 2026-12-14.

## Array parameters

| Parameter | Meaning | Current component limit |
|---|---|---|
| PE_ROW / PE_COL | Compute array rows / columns | Parameterized rectangular topology; representative sizes tested |
| SRAM_ROW | Words per SRAM Bank | Current macro has 16 words |
| SRAM_BANK | Local SRAM Banks per PE | Positive count; user-reported representative counts 1, 2, 3, 4 |
| SRAM_COL (YAML) | Bits per SRAM word | Current macro is 8 bits; must equal MUL_W_WIDTH |
| MUL_NUM | Parallel lanes per PE | 1, 2, 4, 8, 16 |
| MUL_A_WIDTH / MUL_W_WIDTH | Activation / weight widths | Current arithmetic is 8x8 |
| MUL_TYPE | Multiplier selection | 1 = currently implemented Exact |
| MUL_SIGNED | Existing operand encoding selection | 1 = sign-magnitude |
| ACC_WIDTH (YAML) / ADD_WIDTH (RTL) | Accumulator width | At least MUL_A_WIDTH + MUL_W_WIDTH |
| ADD_TYPE | Adder selection | 1 = currently implemented Brent-Kung |
| ID_WIDTH (Wrapper) | AXI transaction ID width | Default 4; not a YAML setting |

Configurable port widths alone do not implement new SRAM macros or new arithmetic input widths. The generator reports incompatible reference-component settings but does not reject every unsupported configuration. Check the support table before using an extended configuration.

## Operand encoding

An 8-bit operand uses sign-magnitude: bit 7 is the sign and bits 6:0 are the magnitude. Both 0x00 and 0x80 represent zero. The numerical range is -127 to +127, not the conventional two's-complement INT8 range. Products are converted to two's complement and accumulated modulo 2**ADD_WIDTH. There is no saturation.

## Shared SRAM controls

`sram_addr` is max(1, ceil(log2(SRAM_ROW))) bits. `sram_bank_sel` is max(1, ceil(log2(SRAM_BANK))) bits. Both selections are shared at array level. `sram_ce` and `sram_we` each contain PE_ROW bits: bit r controls physical row r and is broadcast to its columns. At this interface CE/WE are active high; the SRAM compatibility wrapper converts to the macro's active-low control pins.

`weight_in[col*MUL_W_WIDTH +: MUL_W_WIDTH]` is the weight written into column col of every enabled row. All lanes in a PE share its current weight. A PE has SRAM_BANK macro instances. Total macro count is PE_ROW * PE_COL * SRAM_BANK.

Reset clears compute state and local selection registers; it does not erase SRAM contents. After reset, issue a new read to select the intended Bank output.

## WS array

- `data_in[(row*MUL_NUM+lane)*MUL_A_WIDTH +: MUL_A_WIDTH]` selects one activation.
- `psum_in[(col*MUL_NUM+lane)*ADD_WIDTH +: ADD_WIDTH]` selects one initial partial sum.
- `psum_out` uses the same column/lane layout as `psum_in`.
- Activation travels horizontally; partial sums travel vertically.
- There is no valid/step input on the WS array. The Wrapper schedules inputs and captures valid outputs.

One Wrapper START computes, for every column and lane:

```text
result[col][lane] = initial_psum[col][lane]
                  + sum(row, activation[row][lane] * weight[row][col])
```

The selected Bank/address provides each PE's weight. The Wrapper reads all rows before computing. Software stages one activation per row/lane and one initial partial sum per column/lane; this command does not automatically stream a complete multi-transaction matrix.

## OS array

- Activation input uses the same row/lane layout as WS.
- Results use `((row*PE_COL+col)*MUL_NUM+lane)*ADD_WIDTH +: ADD_WIDTH`.
- There is no external `psum_in` input. Each PE retains its own accumulator.
- One accepted request selects exactly one SRAM storage row using CE. Each column reads a weight from that storage row, Bank, and address and broadcasts it to the compute rows.
- `step` requests acceptance. It does not stop an already active pipeline when low.
- `acc_clear` clears accumulators and flushes in-flight valid requests.
- `busy` reports pipeline occupancy.

One OS Wrapper START adds one product to every row/column/lane accumulator:

```text
acc[row][col][lane] += activation[row][lane] * selected_weight[col]
```

Multiple START commands perform a reduction. CLEAR starts a new accumulation by clearing the accumulators; START does not clear them.

## Fixed MMIO map

The RISC-V integration contract requires internal decoding to use only address bits [11:0], retaining a 4 KB window without extending decoding to 32 bits. AXI address ports are 32 bits and data ports are 64 bits; these widths are independent of CPU instruction length. The offsets below are local. The wrapper ignores high bits; system base-address decoding and target selection belong to the external interconnect.

| Offset | Register/region | Behavior |
|---|---|---|
| 0x000 | SRAM_ADDR | Read/write selected word address |
| 0x008 | SRAM_CE | Read/write physical row enable bits |
| 0x010 | SRAM_WE | Write a one-cycle row write pulse; read returns zero |
| 0x018 | SRAM_BANK_SEL | Read/write local Bank index |
| 0x020 | Weight buffer base | Staged column weights, 64-bit slices |
| 0x100 | Activation buffer base | Staged row/lane activations, 64-bit slices |
| 0x200 | WS initial psum base | WS only; no OS psum preload region |
| 0x400 | Saved result base | WS columns/lanes or OS rows/columns/lanes |
| 0xF00 | START | Write bit 0 = 1 with WSTRB[0] = 1; read returns zero |
| 0xF08 | STATUS | Bit 0 BUSY, bit 1 DONE |
| 0xF10 | CLEAR | OS only; write bit 0 = 1 with WSTRB[0] = 1; read returns zero |

At a buffer base, offset 0 selects bits [63:0], offset 8 selects bits [127:64], and so on. Payload sizes round up to 64-bit words. Readback padding is zero; padding does not enter the array. WSTRB selects written bytes. WE pulses start from zero, not a retained previous WE value.

Staging weights does not write SRAM. Select the Bank/address and row CE, stage the weights, and write SRAM_WE to store them. OS then needs a one-hot CE for START. WS START automatically reads all rows. Do not change inputs while a command is active: writes are rejected with SLVERR, including repeated START and OS CLEAR. Reads remain available. An OS START with an invalid request configuration is rejected. Writing the Bank register itself does not perform a validity check.

STATUS=0 means idle with no completed result, STATUS=1 means pending/active, and STATUS=2 means the saved result is complete. DONE remains set until the next accepted command or reset; OS CLEAR leaves DONE=0. Read saved results after completion. A write response indicates command acceptance, not computation completion.

The wrappers currently serve single-beat MMIO accesses as exercised by the TBs. They do not implement full AXI burst behavior and do not fully process SIZE/BURST attributes. Use 8-byte-aligned accesses. Complete AXI protocol compliance has not been established.

## Address-space limits

The fixed address layout may overlap as configuration sizes grow. In the default OS 16x16/four-lane/32-bit configuration, results occupy 4096 bytes by themselves. Starting them at 0x400 exceeds the 4 KB window and overlaps control addresses. Low-12-bit decoding is a fixed integration requirement. Layout capacity remains unresolved; a future solution must fit within 4 KB, for example through window selection or staged reads. Such mechanisms are not currently implemented. Historical 2x2 AXI tests do not resolve this issue. Peripheral control words also provide at most one 64-bit CE/WE access. Parameter generation must not be confused with successful large-configuration AXI support.
