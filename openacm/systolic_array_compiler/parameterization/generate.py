from pathlib import Path
from datetime import datetime
import yaml
import re
import shutil

config_path = Path(__file__).resolve().parent / "parameter.yaml"

with config_path.open("r", encoding="utf-8-sig") as file:
    config = yaml.safe_load(file)

if not isinstance(config, dict):
    raise ValueError("parameter.yaml must contain a mapping of parameter names to values")

# Dataflow: WS / OS.
dataflow = config["DATAFLOW"]

# SRAM parameters: depth, word width and banks per PE.
sram_row = config["SRAM_ROW"]
sram_col = config["SRAM_COL"]
sram_bank = config["SRAM_BANK"]

# Multiplier parameters: lane count, operand widths, type and signed flag.
mul_num = config["MUL_NUM"]
mul_a_width = config["MUL_A_WIDTH"]
mul_w_width = config["MUL_W_WIDTH"]
mul_type = config["MUL_TYPE"]
mul_signed = config["MUL_SIGNED"]

# Adder and accumulator parameters.
acc_width = config["ACC_WIDTH"]
add_type = config["ADD_TYPE"]

# PE array dimensions.
pe_row = config["PE_ROW"]
pe_col = config["PE_COL"]

# Check counts and widths. Boolean values are not accepted as integers.
for name in (
    "SRAM_ROW", "SRAM_COL", "SRAM_BANK",
    "MUL_NUM", "MUL_A_WIDTH", "MUL_W_WIDTH",
    "ACC_WIDTH", "PE_ROW", "PE_COL",
):
    value = config[name]

    if type(value) is not int or value <= 0:
        raise ValueError(f"{name} must be a positive integer")

# Check choices and relationships between parameters.
if dataflow not in ("WS", "OS"):
    raise ValueError("DATAFLOW must be WS or OS")

if mul_num not in (1, 2, 4, 8, 16):
    raise ValueError("MUL_NUM must be 1, 2, 4, 8 or 16")

if type(mul_type) is not int or mul_type not in (1, 2, 3):
    raise ValueError("MUL_TYPE must be 1, 2 or 3")

if type(add_type) is not int or add_type not in (1, 2, 3, 4):
    raise ValueError("ADD_TYPE must be 1, 2, 3 or 4")

if type(mul_signed) is not int or mul_signed not in (0, 1):
    raise ValueError("MUL_SIGNED must be 0 or 1")

if mul_signed and (mul_a_width < 2 or mul_w_width < 2):
    raise ValueError("Sign-magnitude operands need at least 2 bits")

if sram_col != mul_w_width:
    raise ValueError("This stage requires SRAM_COL == MUL_W_WIDTH: one weight per word")

if acc_width < mul_a_width + mul_w_width:
    raise ValueError("This stage requires ACC_WIDTH >= MUL_A_WIDTH + MUL_W_WIDTH")

# Check the component types currently implemented.
if mul_type != 1:
    raise ValueError(
        f"MUL_TYPE={mul_type} is not implemented; only type 1 is supported"
    )

if add_type != 1:
    raise ValueError(
        f"ADD_TYPE={add_type} is not implemented; only type 1 is supported"
    )

# Derived parameters: counts and storage capacity.
num_pe = pe_row * pe_col
total_sram = num_pe * sram_bank
total_mul = num_pe * mul_num
total_add = total_mul
total_weight_bits = total_sram * sram_row * sram_col #not so useful

# Derived parameters: one lane and one PE.
product_width = mul_a_width + mul_w_width #MUL_OUT_WIDTH
pe_act_width = mul_num * mul_a_width
pe_product_width = mul_num * product_width #not so useful
pe_psum_width = mul_num * acc_width

# Derived parameters: array buses.
array_act_width = pe_row * pe_act_width
weight_write_width = pe_col * sram_col
ws_psum_in_width = pe_col * pe_psum_width
ws_result_width = ws_psum_in_width
os_result_width = num_pe * pe_psum_width
result_width = ws_result_width if dataflow == "WS" else os_result_width

# max(1, ...) keeps the address port at least one bit wide.
# bit_length computes ceil(log2(depth)) for positive integer depths.
sram_addr_width = max(1, (sram_row - 1).bit_length())
pe_weight_depth = sram_bank * sram_row
os_column_banks = pe_row * sram_bank
os_column_weight_depth = os_column_banks * sram_row

# Check structural compatibility with the CURRENT reference RTL.
# A valid design estimate does not mean these extensions are implemented.
reference_fixed = {
    "SRAM_ROW": 16,
    "SRAM_COL": 8,
    "MUL_A_WIDTH": 8,
    "MUL_W_WIDTH": 8,
    "MUL_TYPE": 1,
    "MUL_SIGNED": True,
    "ADD_TYPE": 1,
}
unsupported = []
for name, reference_value in reference_fixed.items():
    if config[name] != reference_value:
        unsupported.append(f"{name}={config[name]} (reference: {reference_value})")

# Print the calculated values for inspection before generating RTL.
print(f"CONFIGURATION SUMMARY: {dataflow}, {pe_row}x{pe_col}")
print("Stage: generate parameterized PE and array RTL.")
print(f"NUM_PE = {num_pe}")
print(f"TOTAL_SRAM = {total_sram}")
print(f"TOTAL_MUL = {total_mul}")
print(f"TOTAL_ADD = {total_add}")
print(f"TOTAL_WEIGHT_BITS = {total_weight_bits}")
if total_weight_bits % 8 == 0:
    print(f"TOTAL_WEIGHT_BYTES = {total_weight_bits // 8}")
print(f"PRODUCT_WIDTH = {product_width}")
print(f"PE_ACT_WIDTH = {pe_act_width}")
print(f"PE_PRODUCT_WIDTH = {pe_product_width}")
print(f"PE_PSUM_WIDTH = {pe_psum_width}")
print(f"ARRAY_ACT_WIDTH = {array_act_width}")
print(f"WEIGHT_WRITE_WIDTH = {weight_write_width}")
print(f"SRAM_ADDR_WIDTH = {sram_addr_width}")
print(f"PE_WEIGHT_DEPTH = {pe_weight_depth}")
if dataflow == "WS":
    print(f"WS_PSUM_IN_WIDTH = {ws_psum_in_width}")
else:
    print(f"OS_COLUMN_BANKS = {os_column_banks}")
    print(f"OS_COLUMN_WEIGHT_DEPTH = {os_column_weight_depth}")
print(f"RESULT_WIDTH = {result_width}")

if unsupported:
    print("CURRENT_RTL_SUPPORTED = NO; values above are design estimates.")
    for item in unsupported:
        print(f"  Requires RTL/model support: {item}")
else:
    print("CURRENT_RTL_SUPPORTED = YES (structural compatibility only)")
    print("Operand encoding: SIGN_MAGNITUDE; accumulation: TWOS_COMPLEMENT, WRAP.")
print("Simulation and synthesis verification are separate from configuration checks.")

# Directory containing this script.
script_dir = Path(__file__).resolve().parent

# Source directory for the selected dataflow.
source_dir = script_dir.parent / dataflow

dependency_files = [
    "adder.v",
    "Exact_8bit.v",
    "rfsp16x8.v",
    "sram_banked.v",
    "sram_timing_v014_sampling.v",
]

# Complete source list required by the generated project.
required_files = dependency_files + [
    "pe_1sram_4mul.v",
    "pe_array.v",
    "pe_axi_wrapper.v",
]

for filename in required_files:
    source_path = source_dir / filename

    if not source_path.is_file():
        raise FileNotFoundError(f"Missing source file: {source_path}")

# 1. Get the timestamp for this generation run.
timestamp = datetime.now().strftime("%Y%m%d_%H%M%S_%f")

# 2. Create an independent project directory for each run.
output_dir = script_dir / "generated" / f"{dataflow.lower()}_{timestamp}"
output_dir.mkdir(parents=True, exist_ok=False)

# Save a copy of this configuration in the output directory.
config_copy_path = output_dir / "parameter.yaml"

print(f"Output directory: {output_dir}")

shutil.copyfile(config_path, config_copy_path)

print(f"Saved configuration: {config_copy_path}")

pe_parameters = {
    "SRAM_ROW": sram_row,
    "SRAM_BANK": sram_bank,
    "MUL_NUM": mul_num,
    "MUL_A_WIDTH": mul_a_width,
    "MUL_W_WIDTH": mul_w_width,
    "MUL_TYPE": mul_type,
    "MUL_SIGNED": mul_signed,
    "ADD_TYPE": add_type,
    "ADD_WIDTH": acc_width,
}

print("\nPE parameters:")
for name, value in pe_parameters.items():
    print(f"parameter {name} = {value}")

pe_path = script_dir.parent / dataflow / "pe_1sram_4mul.v"
pe_text = pe_path.read_text(encoding="utf-8-sig")

print(f"readfile:{pe_path}")

# Start with the original source text.
pe_text_new = pe_text

# Substitute each PE parameter in turn.
for name, value in pe_parameters.items():
    pattern = rf"(\bparameter\s+{name}\s*=\s*)[0-9]+\b"
    pe_text_new, count = re.subn(
        pattern,
        lambda match: match.group(1) + str(value),
        pe_text_new
    )
    if count != 1:
        raise ValueError(f"Expected exactly one parameter declaration: {name}")
    print(f"Updated: {name} = {value}")


# Save the generated PE source.
output_path = output_dir / "pe_1sram_4mul.v"
output_path.write_text(pe_text_new, encoding="utf-8")

# Map YAML configuration fields to array Verilog parameters.
array_parameters = {
    "PE_ROW": pe_row,
    "PE_COL": pe_col,
    "SRAM_ROW": sram_row,
    "SRAM_BANK": sram_bank,
    "MUL_NUM": mul_num,
    "MUL_A_WIDTH": mul_a_width,
    "MUL_W_WIDTH": mul_w_width,
    "MUL_TYPE": mul_type,
    "MUL_SIGNED": mul_signed,
    "ADD_TYPE": add_type,
    "ADD_WIDTH": acc_width,
}

print("\nArray parameters:")

for name, value in array_parameters.items():
    print(f"parameter {name} = {value}")

array_path = script_dir.parent / dataflow / "pe_array.v"
array_text = array_path.read_text(encoding="utf-8-sig")
array_text_new = array_text

for name, value in array_parameters.items():
    pattern = rf"(\bparameter\s+{name}\s*=\s*)[0-9]+\b"
    array_text_new, count = re.subn(
        pattern,
        lambda match: match.group(1) + str(value),
        array_text_new
    )
    if count != 1:
        raise ValueError(f"Expected exactly one parameter declaration: {name}")
    print(f"Updated: {name} = {value}")

output_path = output_dir / "pe_array.v"
output_path.write_text(array_text_new, encoding="utf-8")

# The wrapper uses the same parameter mapping as the array.
wrapper_parameters = array_parameters.copy()

wrapper_path = source_dir / "pe_axi_wrapper.v"
wrapper_text = wrapper_path.read_text(encoding="utf-8-sig")

for name, value in wrapper_parameters.items():
    pattern = rf"(\bparameter\s+{name}\s*=\s*)[0-9]+\b"

    wrapper_text, count = re.subn(
        pattern,
        lambda match: match.group(1) + str(value),
        wrapper_text
    )

    if count != 1:
        raise ValueError(
            f"Expected exactly one wrapper parameter declaration: {name}"
        )

    print(f"Updated wrapper: {name} = {value}")

wrapper_output_path = output_dir / "pe_axi_wrapper.v"
wrapper_output_path.write_text(wrapper_text, encoding="utf-8")

for filename in dependency_files:
    source_path = source_dir / filename
    target_path = output_dir / filename

    shutil.copyfile(source_path, target_path)
    print(f"Copied dependency: {filename}")

# Write one source filename per line.
file_list_text = "\n".join(required_files) + "\n"

# Save the compilation source list.
file_list_path = output_dir / "sources.f"
file_list_path.write_text(file_list_text, encoding="utf-8")

print(f"Saved source list: {file_list_path}")
