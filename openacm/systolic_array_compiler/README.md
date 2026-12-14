# WS and OS Systolic Array Compiler

This package contains WS/OS RTL, AXI wrappers, a YAML project generator, array verification scripts, and an existing generic synthesis template. Earlier AXI and Bank boundary testbenches are omitted from the current delivery; their historical passes remain documented.

## Directory layout

```text
systolic_array_compiler/
  README.md
  requirements.txt
  WS/                         WS RTL and sources.f
  OS/                         OS RTL and sources.f
  parameterization/
    parameter.yaml
    generate.py
    verify_ws.py
    verify_os.py
    tb_pe_array_WS.v
    tb_pe_array_OS.v
  synth/
    synth.ys                  Existing generic synthesis template
    sram_blackbox.v
  docs/
    INTERFACES.md
    SUPPORT_AND_VALIDATION.md
    SOURCE_MANIFEST.json
```

WS and OS use the same module names. Compile one dataflow at a time; do not combine their source lists.

## Requirements

- Python 3 and PyYAML: `python3 -m pip install -r requirements.txt`.
- Icarus Verilog with `-g2012` support and its matching `vvp` runtime. The server used version 11.
- Yosys for optional generic synthesis.
- GTKWave only when a waveform is needed.

The included SRAM simulation model is a 16x8 engineering behavior/timing shell. Functional simulation does not require Liberty. SRAM Liberty, standard-cell libraries, and physical implementation data are not bundled.

## Generate an independent project

1. Edit `parameterization/parameter.yaml`.
2. Select `DATAFLOW: WS` or `DATAFLOW: OS`.
3. For a quick run, use `PE_ROW: 2`, `PE_COL: 2`, `SRAM_BANK: 1`, `MUL_NUM: 4`, and `ACC_WIDTH: 24`.
4. Keep `SRAM_ROW: 16`, `SRAM_COL: 8`, both operand widths at 8, and implemented structure/encoding choices at 1.

The supplied YAML defaults to 16x16. Change the dimensions explicitly for a quick run.

```bash
cd parameterization
python3 generate.py
```

Each run creates `generated/ws_TIMESTAMP/` or `generated/os_TIMESTAMP/` with configured PE, array, wrapper, dependencies, sources.f, and a configuration snapshot. Original RTL is not overwritten. YAML ACC_WIDTH maps to RTL ADD_WIDTH; wrapper ID_WIDTH remains 4.

From the generated project directory:

```bash
iverilog -g2012 -Wall -s pe_array -o array_check.vvp -c sources.f
iverilog -g2012 -Wall -s sram_multiplier_system -o wrapper_check.vvp -c sources.f
```

These commands only compile and elaborate, including parameterized instance expansion; they do not prove functionality.

## Verify an array against Python

Run from parameterization/ with the actual timestamped directory:

```bash
python3 -u verify_ws.py generated/ws_TIMESTAMP
# For an OS project:
python3 -u verify_os.py generated/os_TIMESTAMP
```

Each script generates reproducible random inputs and expected values, compiles its array TB, runs vvp, and compares every recorded result. Require the final ALL TESTS PASSED and successful exit. The new verification/ run directory contains input vectors, expected and actual outputs, and compile/simulation logs.

Do not concurrently run two instances of the same script against one generated project: the project-level vector include selects the latest run. Use separate generated projects for independent concurrent runs. Main array TBs require generated vector headers; let Python create them before compilation.

## Confirmed validation

User-supplied server logs confirm Python comparison passes for 16x16 arrays with one Bank per PE, four lanes, 8-bit inputs, and 32-bit accumulation: 8192 WS outputs and 1024 OS outputs. Exact runs and revision evidence are in [SUPPORT_AND_VALIDATION.md](docs/SUPPORT_AND_VALIDATION.md).

The integration contract restricts MMIO decoding to the low 12 address bits (4 KB). The current fixed layout cannot expose all default OS 16x16 results. Array passes do not establish complete AXI access at that size.

## Optional generic synthesis

The existing template synthesizes pe_array, not the AXI wrapper. From WS/ or OS/:

```bash
mkdir -p synth
cp ../synth/sram_blackbox.v synth/sram_blackbox.v
yosys -l synth/yosys.log -s ../synth/synth.ys
```

This uses source defaults: current array templates default to 4x4, whereas YAML defaults to 16x16. To synthesize a generated configuration, run from that generated project, copy the blackbox into its synth/ directory, and supply the template by the correct relative or absolute path.

`read_verilog -lib` declares the SRAM blackbox; it does not read Liberty. The script synthesizes peripheral logic into generic cells while preserving SRAM macros. Do not include the simulation SRAM model. An SRAM `.lib` alone cannot map all peripheral logic to standard cells. This check does not establish physical area, final timing, or signoff.

See [INTERFACES.md](docs/INTERFACES.md) for data layouts and commands, and [SUPPORT_AND_VALIDATION.md](docs/SUPPORT_AND_VALIDATION.md) for support, validation, and remaining work.
