import sys
from pathlib import Path
import yaml
import random
from datetime import datetime
import subprocess
import shutil

if len(sys.argv) != 2:
    raise SystemExit("Usage: python3 verify_ws.py GENERATED_PROJECT_DIRECTORY")

# Locate the project directory and its configuration file.
project_dir = Path(sys.argv[1]).resolve()
config_path = project_dir / "parameter.yaml"

# Load YAML configuration into a parameter dictionary.
with config_path.open("r", encoding="utf-8-sig") as file:
    config = yaml.safe_load(file)

# Read the parameters used by the matrix reference model.
dataflow = config["DATAFLOW"]
sram_row = config["SRAM_ROW"]
sram_bank = config["SRAM_BANK"]
pe_row = config["PE_ROW"]
pe_col = config["PE_COL"]
mul_num = config["MUL_NUM"]
a_width = config["MUL_A_WIDTH"]
w_width = config["MUL_W_WIDTH"]
acc_width = config["ACC_WIDTH"]

if dataflow != "WS":
    raise SystemExit("This script only verifies WS projects")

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


# Generate random weights: weights[bank][addr][row][col].
seed = 12345678
rng = random.Random(seed)

weights = []

for bank in range(sram_bank):
    bank_weights = []
    for addr in range(sram_row):
        address_weights = []

        for row in range(pe_row):
            row_weights = []

            for col in range(pe_col):

                weight_bits = rng.getrandbits(w_width)
                row_weights.append(weight_bits)  # Append a column weight to this row.

            address_weights.append(row_weights)  # Append the complete row.

        bank_weights.append(address_weights)  # Append the complete address.
    weights.append(bank_weights)

# Generate five-dimensional activations: eight transactions per bank/address.
transactions = 8

# activations[bank][addr][t][row][lane]
activations = []

for bank in range(sram_bank):
    bank_activations = []
    for addr in range(sram_row):
        address_activations = []

        for t in range(transactions):
            transaction_activations = []

            for row in range(pe_row):
                row_activations = []

                for lane in range(mul_num):
                    activation_bits = rng.getrandbits(a_width)
                    row_activations.append(activation_bits)

                transaction_activations.append(row_activations)

            address_activations.append(transaction_activations)

        bank_activations.append(address_activations)
    activations.append(bank_activations)

# Generate five-dimensional initial partial sums.
# initial_psums[bank][addr][t][col][lane]
initial_psums = []

for bank in range(sram_bank):
    bank_psums = []
    for addr in range(sram_row):
        address_psums = []

        for t in range(transactions):
            transaction_psums = []

            for col in range(pe_col):
                column_psums = []

                for lane in range(mul_num):
                    psum_bits = rng.getrandbits(acc_width)
                    column_psums.append(psum_bits)

                transaction_psums.append(column_psums)

            address_psums.append(transaction_psums)

        bank_psums.append(address_psums)
    initial_psums.append(bank_psums)

# Decode sign-magnitude operands.
def decode_sign_magnitude(raw, width):
    magnitude = raw & ((1 << (width - 1)) - 1)

    if raw & (1 << (width - 1)):
        return -magnitude

    return magnitude


# Expected output matrix.
# expected[bank][addr][t][col][lane]
expected = []

# Retain the low acc_width bits of each accumulation result.
acc_mask = (1 << acc_width) - 1

for bank in range(sram_bank):
    bank_results = []
    for addr in range(sram_row):
        address_results = []

        for t in range(transactions):
            transaction_results = []

            for col in range(pe_col):
                column_results = []

                for lane in range(mul_num):
                    # Start with the initial partial sum for this output.
                    total = initial_psums[bank][addr][t][col][lane]

                    # Sum the products over all array rows.
                    for row in range(pe_row):
                        activation_bits = (
                            activations[bank][addr][t][row][lane]
                        )
                        weight_bits = weights[bank][addr][row][col]

                        activation_value = decode_sign_magnitude(
                            activation_bits,
                            a_width,
                        )

                        weight_value = decode_sign_magnitude(
                            weight_bits,
                            w_width,
                        )

                        total = total + activation_value * weight_value

                    # Store the final output bit pattern for one lane.
                    result_bits = total & acc_mask
                    column_results.append(result_bits)

                # Save all lane results for this column.
                transaction_results.append(column_results)

            # Save all columns for this transaction.
            address_results.append(transaction_results)

        # Save all transactions for this weight address.
        bank_results.append(address_results)
    expected.append(bank_results)

# Create a new run directory and preserve previous results.
timestamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")

run_dir = project_dir / "verification" / f"run_{timestamp}"
run_dir.mkdir(parents=True, exist_ok=False)

print(f"Verification directory: {run_dir}")


# Write the hexadecimal vector files.
# Each hexadecimal digit represents four bits.
# Round up the number of hexadecimal digits required per weight.
weight_hex_digits = (w_width + 3) // 4

with (run_dir / "weights.hex").open(
    "w", encoding="ascii"
) as file:

    for bank in range(sram_bank):
        for addr in range(sram_row):
            for row in range(pe_row):
                for col in range(pe_col):
                    value = weights[bank][addr][row][col]

                    file.write(
                        f"{value:0{weight_hex_digits}x}\n"
                    )

def write_five_dimensional_hex(path, data, width):
    # Determine the number of hexadecimal digits from the element width.
    hex_digits = (width + 3) // 4

    with path.open("w", encoding="ascii") as file:
        for bank_data in data:
            for address_data in bank_data:
                for transaction_data in address_data:
                    for position_data in transaction_data:
                        for value in position_data:
                            file.write(
                                f"{value:0{hex_digits}x}\n"
                            )


write_five_dimensional_hex(
    run_dir / "activations.hex",
    activations,
    a_width,
)

write_five_dimensional_hex(
    run_dir / "psum_in.hex",
    initial_psums,
    acc_width,
)

write_five_dimensional_hex(
    run_dir / "expected.hex",
    expected,
    acc_width,
)

print("Generated weights, activations, initial partial sums, and expected results")


weight_count = sram_bank * sram_row * pe_row * pe_col
activation_count = sram_bank * sram_row * transactions * pe_row * mul_num
result_count = sram_bank * sram_row * transactions * pe_col * mul_num


run_relative = run_dir.relative_to(project_dir).as_posix()

# Generate a Verilog header for this vector set.
header_text = f"""
// Generated by verify_ws.py. Do not edit manually.
localparam integer WS_VECTOR_BANKS = {sram_bank};
localparam integer WS_TRANSACTIONS = {transactions};
localparam integer WS_EXPECTED_COUNT = {result_count};

reg [{w_width - 1}:0] ws_weight_mem [0:{weight_count - 1}];
reg [{a_width - 1}:0] ws_activation_mem [0:{activation_count - 1}];
reg [{acc_width - 1}:0] ws_psum_mem [0:{result_count - 1}];
reg [{acc_width - 1}:0] ws_expected_mem [0:{result_count - 1}];

task ws_load_vectors;
begin
    $readmemh("{run_relative}/weights.hex", ws_weight_mem);
    $readmemh("{run_relative}/activations.hex", ws_activation_mem);
    $readmemh("{run_relative}/psum_in.hex", ws_psum_mem);
    $readmemh("{run_relative}/expected.hex", ws_expected_mem);
    $display("WS vectors loaded: banks=%0d expected_count=%0d",
             WS_VECTOR_BANKS, WS_EXPECTED_COUNT);
end
endtask
"""

# Save this run's header.
run_header = run_dir / "ws_vectors_data.vh"
run_header.write_text(header_text, encoding="utf-8")

# Update the project-level include so the TB need not know the timestamp.
root_header_text = (
    "// Updated by verify_ws.py to select the latest generated vectors.\n"
    f'`include "{run_relative}/ws_vectors_data.vh"\n'
)

(project_dir / "ws_vectors.vh").write_text(
    root_header_text,
    encoding="utf-8",
)

print(f"TB include generated: {project_dir / 'ws_vectors.vh'}")

# Directory containing this Python script.
script_dir = Path(__file__).resolve().parent

# Use the TB stored alongside this script.
tb_source = script_dir / "tb_pe_array_WS.v"

# Snapshot the TB used by this run into the verification directory.
tb_snapshot = run_dir / "tb_pe_array_WS.v"
shutil.copyfile(tb_source, tb_snapshot)

# Paths used for this compilation and simulation run.
vvp_path = run_dir / "ws_sim.vvp"
actual_path = run_dir / "actual.txt"

compile_log = run_dir / "compile.log"
simulation_log = run_dir / "simulation.log"

compile_command = [
    "iverilog",
    "-g2012",
    "-Wall",
    "-I.",
    "-s", "tb_pe_array_WS",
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
        f"-Ptb_pe_array_WS.{name}={value}"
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

print("Simulation complete; comparing results", flush=True)

actual_values = {}
done_count = None
lines = actual_path.read_text(encoding="ascii").splitlines()
if not lines or lines[0] != "WS_RESULT_V2":
    raise SystemExit("Missing WS_RESULT_V2 header (including bank indices)")

for line_number, line in enumerate(lines[1:], start=2):
    fields = line.split()
    if not fields:
        continue
    if done_count is not None:
        raise SystemExit(f"actual.txt line {line_number} appears after DONE: {line}")

    if fields[0] == "R":
        if len(fields) != 8:
            raise SystemExit(f"Malformed actual.txt line {line_number}: {line}")
        _, bank_text, addr_text, t_text, col_text, lane_text, cycle_text, value_text = fields
        try:
            key = tuple(int(v) for v in (bank_text, addr_text, t_text, col_text, lane_text))
            cycle_id = int(cycle_text)
            value = int(value_text, 16)
        except ValueError:
            raise SystemExit(f"Invalid number or X/Z at actual.txt line {line_number}: {line}")
        limits = (sram_bank, sram_row, transactions, pe_col, mul_num)
        if any(v < 0 or v >= limit for v, limit in zip(key, limits)):
            raise SystemExit(f"Output coordinates out of range: {key}")
        if cycle_id != pe_row + key[3] + 1 + key[2]:
            raise SystemExit(f"Output cycle mismatch: {key}, cycle={cycle_id}")
        if value < 0 or value > acc_mask:
            raise SystemExit(f"Output exceeds accumulator width: {key}, value={value_text}")
        if key in actual_values:
            raise SystemExit(f"Duplicate result: {key}")
        actual_values[key] = value

    elif fields[0] == "DONE":
        if len(fields) != 2:
            raise SystemExit(f"Malformed DONE at actual.txt line {line_number}: {line}")
        try:
            done_count = int(fields[1])
        except ValueError:
            raise SystemExit(f"Invalid DONE count at actual.txt line {line_number}: {line}")
    else:
        raise SystemExit(f"Unrecognized actual.txt line {line_number}: {line}")

if done_count != result_count:
    raise SystemExit(f"DONE count mismatch: expected {result_count}, actual {done_count}")
if len(actual_values) != result_count:
    raise SystemExit(f"Output count mismatch: expected {result_count}, actual {len(actual_values)}")

for bank in range(sram_bank):
    for addr in range(sram_row):
        for t in range(transactions):
            for col in range(pe_col):
                for lane in range(mul_num):
                    key = (bank, addr, t, col, lane)
                    expected_value = expected[bank][addr][t][col][lane]
                    if key not in actual_values:
                        raise SystemExit(f"Missing output: {key}")
                    actual_value = actual_values[key]
                    if actual_value != expected_value:
                        raise SystemExit(
                            f"Result mismatch: {key}, expected 0x{expected_value:x}, "
                            f"actual 0x{actual_value:x}")

print(f"ALL TESTS PASSED: WS {pe_row}x{pe_col}, banks={sram_bank}, compared {result_count} outputs")
print("Actual output file:", actual_path)
