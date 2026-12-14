import sys
from pathlib import Path
import yaml
import random
from datetime import datetime
import subprocess
import shutil

if len(sys.argv) != 2:
    raise SystemExit("Usage: python3 verify_os.py GENERATED_PROJECT_DIRECTORY")

# Locate the project directory and its configuration file.
project_dir = Path(sys.argv[1]).resolve()
config_path = project_dir / "parameter.yaml"

# Load YAML configuration into a parameter dictionary.
with config_path.open("r", encoding="utf-8-sig") as file:
    config = yaml.safe_load(file)

# Read the parameters used by the matrix reference model.
dataflow = config["DATAFLOW"]
sram_row = config["SRAM_ROW"]
pe_row = config["PE_ROW"]
pe_col = config["PE_COL"]
mul_num = config["MUL_NUM"]
a_width = config["MUL_A_WIDTH"]
w_width = config["MUL_W_WIDTH"]
acc_width = config["ACC_WIDTH"]
sram_bank = config["SRAM_BANK"]

if dataflow != "OS":
    raise SystemExit("This script only verifies OS projects")

if type(sram_bank) is not int or sram_bank <= 0:
    raise SystemExit("SRAM_BANK must be a positive integer")

# Display the loaded configuration to identify the selected project.
print(f"Project directory: {project_dir}")
print(f"Dataflow: {dataflow}")
print(f"Array size: {pe_row} rows x {pe_col} columns")
print(f"SRAM banks per PE: {sram_bank}")
print(f"Compute lanes per PE: {mul_num}")
print(f"Activation width: {a_width}")
print(f"Weight width: {w_width}")
print(f"Accumulator width: {acc_width}")

seed = 12345678
rng = random.Random(seed)

# weights[storage_row][bank][addr][col]
# storage_row is the physical PE storage row; bank is the SRAM index within a PE.
weights = []

for row in range(pe_row):
    row_weights = []
    for bank in range(sram_bank):
        bank_weights = []
        for addr in range(sram_row):
            address_weights = []
            for col in range(pe_col):
                weight_bits = rng.getrandbits(w_width)
                address_weights.append(weight_bits)

            bank_weights.append(address_weights)
        row_weights.append(bank_weights)
    weights.append(row_weights)

# Reduction length for one matrix multiplication.
k_count = pe_row * sram_bank * sram_row

# activations[k][row][lane]
# k traverses all weight locations in storage_row -> bank -> addr order.
# k = (storage_row*sram_bank + bank)*sram_row + addr
# row is the activation compute row, distinct from the physical storage_row.
# k already includes the bank index; no separate bank dimension is added.
activations = []

for k in range(k_count):
    request_activations = []

    for row in range(pe_row):
        row_activations = []

        for lane in range(mul_num):
            activation_bits = rng.getrandbits(a_width)
            row_activations.append(activation_bits)

        request_activations.append(row_activations)

    activations.append(request_activations)

def decode_sign_magnitude(raw, width):
    magnitude = raw & ((1 << (width - 1)) - 1)

    if raw & (1 << (width - 1)):
        return -magnitude

    return magnitude

# expected[row][col][lane]
expected = []

acc_mask = (1 << acc_width) - 1

for row in range(pe_row):
    row_results = []

    for col in range(pe_col):
        column_results = []

        for lane in range(mul_num):
            # OS accumulators start at zero; there is no external psum_in.
            total = 0

            for k in range(k_count):
                storage_row = k // (sram_bank * sram_row)
                bank = (k // sram_row) % sram_bank
                addr = k % sram_row

                activation_value = decode_sign_magnitude(
                    activations[k][row][lane],
                    a_width,
                )

                weight_value = decode_sign_magnitude(
                    weights[storage_row][bank][addr][col],
                    w_width,
                )

                total += activation_value * weight_value

            column_results.append(total & acc_mask)

        row_results.append(column_results)

    expected.append(row_results)

# Create a separate directory for every run.
timestamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")

run_dir = project_dir / "verification" / f"os_run_{timestamp}"
run_dir.mkdir(parents=True, exist_ok=False)

print(f"Verification directory: {run_dir}")

def write_three_dimensional_hex(path, data, width):
    # Each hexadecimal digit represents four bits; round up.
    hex_digits = (width + 3) // 4

    with path.open("w", encoding="ascii") as file:
        for first_dimension in data:
            for second_dimension in first_dimension:
                for value in second_dimension:
                    file.write(
                        f"{value:0{hex_digits}x}\n"
                    )

# Flatten four-dimensional weights in storage-row, bank, address, column order.
def write_four_dimensional_hex(path, data, width):
    hex_digits = (width + 3) // 4
    with path.open("w", encoding="ascii") as file:
        for row_data in data:
            for bank_data in row_data:
                for address_data in bank_data:
                    for value in address_data:
                        file.write(f"{value:0{hex_digits}x}\n")


write_four_dimensional_hex(
    run_dir / "weights.hex",
    weights,
    w_width,
)

write_three_dimensional_hex(
    run_dir / "activations.hex",
    activations,
    a_width,
)

write_three_dimensional_hex(
    run_dir / "expected.hex",
    expected,
    acc_width,
)

weight_count = pe_row * sram_bank * sram_row * pe_col
activation_count = k_count * pe_row * mul_num
result_count = pe_row * pe_col * mul_num

file_counts = [
    ("weights.hex", weight_count),
    ("activations.hex", activation_count),
    ("expected.hex", result_count),
]

for filename, expected_count in file_counts:
    path = run_dir / filename

    with path.open("r", encoding="ascii") as file:
        actual_count = sum(1 for line in file)

    if actual_count != expected_count:
        raise SystemExit(
            f"{filename} count mismatch: "
            f"expected {expected_count}, actual {actual_count}"
        )

    print(f"{filename}: generated {actual_count} values")

run_relative = run_dir.relative_to(project_dir).as_posix()

header_text = f"""
// Generated by verify_os.py. Do not edit manually.

localparam integer OS_VECTOR_BANKS = {sram_bank};
localparam integer OS_K_COUNT = {k_count};
localparam integer OS_EXPECTED_COUNT = {result_count};

reg [{w_width - 1}:0] os_weight_mem [0:{weight_count - 1}];
reg [{a_width - 1}:0] os_activation_mem [0:{activation_count - 1}];

task os_load_vectors;
begin
    $readmemh("{run_relative}/weights.hex", os_weight_mem);
    $readmemh("{run_relative}/activations.hex", os_activation_mem);

    $display("OS vectors loaded: banks=%0d requests=%0d expected_outputs=%0d",
             OS_VECTOR_BANKS, OS_K_COUNT, OS_EXPECTED_COUNT);
end
endtask
"""

run_header = run_dir / "os_vectors_data.vh"

run_header.write_text(
    header_text,
    encoding="utf-8",
)

# Project-level include selecting this run's generated vector header.
root_header_text = (
    "// Updated by verify_os.py.\n"
    f'`include "{run_relative}/os_vectors_data.vh"\n'
)

root_header = project_dir / "os_vectors.vh"

root_header.write_text(
    root_header_text,
    encoding="utf-8",
)

print(f"Vector header: {run_header}")
print(f"TB include entry: {root_header}")

script_dir = Path(__file__).resolve().parent
tb_source = script_dir / "tb_pe_array_OS.v"
tb_snapshot = run_dir / "tb_pe_array_OS.v"
shutil.copyfile(tb_source, tb_snapshot)

vvp_path = run_dir / "os_sim.vvp"
actual_path = run_dir / "actual.txt"

compile_log = run_dir / "compile.log"
simulation_log = run_dir / "simulation.log"

compile_command = [
    "iverilog",
    "-g2012",
    "-Wall",
    "-I.",
    "-s", "tb_pe_array_OS",
]

parameter_names = [
    "SRAM_ROW",
    "SRAM_COL",
    "SRAM_BANK",
    "MUL_NUM",
    "MUL_A_WIDTH",
    "MUL_W_WIDTH",
    "MUL_TYPE",
    "MUL_SIGNED",
    "ACC_WIDTH",
    "ADD_TYPE",
    "PE_ROW",
    "PE_COL",
]

for name in parameter_names:
    value = config[name]

    compile_command.append(
        f"-Ptb_pe_array_OS.{name}={value}"
    )

compile_command.extend([
    "-o", str(vvp_path),
    "-c", "sources.f",
    str(tb_snapshot),
])

print("Starting compilation; log:", compile_log, flush=True)

with compile_log.open("w", encoding="utf-8") as log:
    subprocess.run(
        compile_command,
        cwd=project_dir,
        stdout=log,
        stderr=subprocess.STDOUT,
        check=True,
        timeout=36000,
    )

print("Compilation complete", flush=True)

simulation_command = [
    "vvp",
    str(vvp_path),
    f"+RESULT_FILE={actual_path}",
]

print("Starting simulation; log:", simulation_log, flush=True)

with simulation_log.open("w", encoding="utf-8") as log:
    subprocess.run(
        simulation_command,
        cwd=project_dir,
        stdout=log,
        stderr=subprocess.STDOUT,
        check=True,
        timeout=36000,
    )

print("Simulation complete", flush=True)
print("Actual output file:", actual_path)

print("Comparing OS computation results", flush=True)

actual_values = {}
done_count = None

with actual_path.open("r", encoding="ascii") as file:
    lines = file.read().splitlines()

if not lines or lines[0] != "OS_RESULT_V1":
    raise SystemExit("Missing OS_RESULT_V1 result header")

# Read actual outputs recorded by the TB.
for line_number, line in enumerate(lines[1:], start=2):
    fields = line.split()

    if not fields:
        continue

    if done_count is not None:
        raise SystemExit(
            f"Line {line_number}: extra content after DONE"
        )

    if fields[0] == "R":
        # Format: R row col lane value
        if len(fields) != 5:
            raise SystemExit(
                f"Malformed line {line_number}: {line}"
            )

        _, row, col, lane, value = fields

        row = int(row)
        col = int(col)
        lane = int(lane)

        if not (
            0 <= row < pe_row
            and 0 <= col < pe_col
            and 0 <= lane < mul_num
        ):
            raise SystemExit(
                f"Coordinates out of range at line {line_number}: {line}"
            )

        key = (row, col, lane)

        if key in actual_values:
            raise SystemExit(f"Duplicate output: {key}")

        if any(char in value.lower() for char in "xz"):
            raise SystemExit(f"Output contains X/Z: {key}, value={value}")

        actual_values[key] = int(value, 16)

    elif fields[0] == "DONE":
        if len(fields) != 2:
            raise SystemExit(
                f"Malformed DONE at line {line_number}: {line}"
            )

        done_count = int(fields[1])

    else:
        raise SystemExit(
            f"Unrecognized line {line_number}: {line}"
        )

# Check that the output stream completed.
if done_count != result_count:
    raise SystemExit(
        f"DONE count mismatch: expected {result_count}, actual {done_count}"
    )

if len(actual_values) != result_count:
    raise SystemExit(
        f"Output count mismatch: expected {result_count}, "
        f"actual {len(actual_values)}"
    )

# Compare every PE and lane.
for row in range(pe_row):
    for col in range(pe_col):
        for lane in range(mul_num):
            key = (row, col, lane)

            if key not in actual_values:
                raise SystemExit(f"Missing output: {key}")

            actual_value = actual_values[key]
            expected_value = expected[row][col][lane]

            if actual_value != expected_value:
                raise SystemExit(
                    f"Result mismatch: row={row} col={col} lane={lane}, "
                    f"expected=0x{expected_value:x}, "
                    f"actual=0x{actual_value:x}"
                )

print(
    f"ALL TESTS PASSED: OS {pe_row}x{pe_col}, "
    f"banks={sram_bank}, lanes={mul_num}, requests={k_count}, "
    f"outputs={result_count}",
    flush=True,
)
