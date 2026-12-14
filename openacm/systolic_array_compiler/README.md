# WS and OS Systolic Array Source Project

This package contains the current WS and OS RTL, the YAML generator, the active array verification scripts, small AXI tests, Bank boundary tests, and the existing generic synthesis template. It excludes generated projects, logs, waveforms, compiled simulations, backups, duplicate drafts, and superseded tutorial tests.

The original working project is preserved. Source comments and user-facing messages in this package are in English. The WS/OS interfaces, numerical rules, and computation logic are preserved.

## Directory layout

```text
clean_project/
  README.md
  requirements.txt
  WS/                         WS RTL, sources.f, tb_axi_ws.v
  OS/                         OS RTL, sources.f, tb_axi_os.v
  parameter/
    parameter.yaml
    generate.py
    verify_ws.py
    verify_os.py
    tb_pe_array_WS.v
    tb_pe_array_OS.v
    tb_sram_bank_edges.v
    tb_pe_array_OS_bank_edges.v
  synth/
    synth.ys                  Existing generic synthesis template
    sram_blackbox.v
  docs/
    INTERFACES.md
    SUPPORT_AND_VALIDATION.md
    SOURCE_MANIFEST.json
```

WS and OS deliberately use the same RTL module names. Compile one dataflow at a time; do not put both source lists in one compilation.

## Requirements

- Python 3 with PyYAML (`python3 -m pip install -r requirements.txt`).
- Icarus Verilog with `-g2012` support and the matching `vvp` runtime (the server previously used version 11).
- Yosys for optional generic synthesis checks.
- GTKWave only when a waveform is needed.

The included SRAM simulation model is a 16x8 engineering behavior/timing shell. A technology Liberty library is not required for functional simulation. SRAM Liberty, standard-cell libraries, and physical implementation data are not bundled here.

## Generate an independent project

1. Edit `parameter/parameter.yaml`.
2. Select `DATAFLOW: WS` or `DATAFLOW: OS`.
3. For a quick first run, use `PE_ROW: 2`, `PE_COL: 2`, `SRAM_BANK: 2`, `MUL_NUM: 4`, and `ACC_WIDTH: 24`.
4. Keep `SRAM_ROW: 16`, `SRAM_COL: 8`, both operand widths at 8, and the implemented type/encoding values at 1.

The retained YAML uses the previous default 16x16 configuration; change the size explicitly for a quick run.

```bash
cd parameter
python3 generate.py
```

Each run creates `generated/ws_TIMESTAMP/` or `generated/os_TIMESTAMP/` containing the configured PE, array, AXI wrapper, dependencies, `sources.f`, and a copy of `parameter.yaml`. Original RTL is not overwritten. `ACC_WIDTH` maps to the RTL parameter `ADD_WIDTH`. Wrapper `ID_WIDTH` stays at its default of 4.

To check the generated defaults, run from the generated directory:

```bash
iverilog -g2012 -Wall -s pe_array -o array_check.vvp -c sources.f
iverilog -g2012 -Wall -s sram_multiplier_system -o wrapper_check.vvp -c sources.f
```

These commands only compile and elaborate; they do not prove functionality.

## Verify an array against Python

Run from `parameter/` with the actual timestamped directory name:

```bash
python3 -u verify_ws.py generated/ws_TIMESTAMP
# For an OS project instead:
python3 -u verify_os.py generated/os_TIMESTAMP
```

Each script generates deterministic random input vectors and expected values, compiles the corresponding array TB, runs vvp, and compares every recorded result. Require the final `ALL TESTS PASSED` message and successful exit. Inspect the newly created `verification/` directory for inputs, expected outputs, actual outputs, and compile/simulation logs.

The scripts retain the previous 36000-second compile and simulation limits. Do not run two instances of the same verification script against the same generated project concurrently: the project-level vector include selects the latest run. Separate generated projects are safe for separate runs.

The main array TBs require generated vector headers. Do not compile them directly before the Python script has created those headers.

## Verify the AXI wrappers

The retained AXI TBs explicitly instantiate 2x2 PEs, four lanes, two Banks, 8-bit operands, and 24-bit accumulators. They test the small configuration; they do not prove arbitrary wrapper configurations.

From `WS/`:

```bash
iverilog -g2012 -Wall -s tb_axi_ws -o axi_ws.vvp -c sources.f tb_axi_ws.v && vvp axi_ws.vvp
# Optional waveform after compilation:
vvp axi_ws.vvp +WAVE
```

From `OS/`:

```bash
iverilog -g2012 -Wall -s tb_axi_os -o axi_os.vvp -c sources.f tb_axi_os.v && vvp axi_os.vvp
vvp axi_os.vvp +WAVE
```

Expect `ALL TESTS PASSED: WS AXI 2x2 ...` or `ALL TESTS PASSED: OS AXI 2x2 ...`. No waveform is produced unless `+WAVE` is supplied. There is no new AXI automation script.

To apply the same small TB to a generated project, copy the appropriate TB there and use the same compile command from that generated directory. Its explicit TB parameters still take precedence over the generated module defaults.

## Verify Bank boundaries

Run the SRAM Bank test from either `WS/` or `OS/`:

```bash
iverilog -g2012 -Wall -s tb_sram_bank_edges -o bank_edges.vvp sram_timing_v014_sampling.v rfsp16x8.v sram_banked.v ../parameter/tb_sram_bank_edges.v && vvp bank_edges.vvp
```

Run the OS array Bank test from `OS/`:

```bash
iverilog -g2012 -Wall -s tb_pe_array_OS_bank_edges -o os_bank_edges.vvp -c sources.f ../parameter/tb_pe_array_OS_bank_edges.v && vvp os_bank_edges.vvp
```

These retained tests use three Banks, including an unused selector encoding. Older arithmetic-edge suites remain in the original project as historical evidence and are not included in this clean source package.

## Optional generic synthesis

The existing template synthesizes `pe_array`, not the AXI wrapper. From `WS/` or `OS/`:

```bash
mkdir -p synth
cp ../synth/sram_blackbox.v synth/sram_blackbox.v
yosys -l synth/yosys.log -s ../synth/synth.ys
```

The source module defaults apply in this command. To synthesize a generated configuration, run from that generated project, copy the blackbox to its `synth/` directory, and supply the template using its correct relative or absolute path.

`read_verilog -lib` declares the SRAM blackbox; it does not read a Liberty file. The script synthesizes peripheral logic into generic cells and preserves the SRAM macro instances. Do not include the simulation SRAM model in this synthesis run. A SRAM `.lib` alone cannot map all peripheral logic to a standard-cell process library. This check does not establish physical area, final timing, or signoff.

See `docs/INTERFACES.md` for data layouts and commands, and `docs/SUPPORT_AND_VALIDATION.md` for supported configurations and outstanding work.
