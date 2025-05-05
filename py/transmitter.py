from pymodbus.client import ModbusSerialClient as ModbusClient
import time
import struct

client = ModbusClient(
    port='/dev/ttyUSB0',
    baudrate=9600,
    parity='E',
    stopbits=1,
    bytesize=8,
    timeout=200
)
DEVICE_ID = 1
WEIGHT_REGISTER = 25  # Address for reading weight
TARE_REGISTER = 61    # Address for writing tare command
TARE_COMMAND = 25     # Command to tare and save the offset

def decode_weight(registers):
    """Decode weight from two 16-bit registers as a 32-bit floating-point number"""
    if len(registers) < 2:
        print("Error: Insufficient registers provided.")
        return None

    # Reverse the order of the two registers
    reversed_bytes = struct.pack('!HH', registers[1], registers[0])

    # Interpret the reversed bytes as a 32-bit floating-point number
    weight = struct.unpack('!f', reversed_bytes)[0]

    # Clamp very small negative values to zero
    if abs(weight) < 0.001:
        weight = 0.0

    return weight

# Variable to store the manual offset
manual_offset = 0.0

def tare_scale():
    """Write the tare command to the TARE_REGISTER and calculate a manual offset"""
    global manual_offset
    
    # Write the tare command to the device
    response = client.write_register(
        address=TARE_REGISTER,
        value=TARE_COMMAND,
        slave=DEVICE_ID
    )
    
    if not response.isError():
        print(f"Tared successfully! Command {TARE_COMMAND} written to register {TARE_REGISTER}.")
        print("Waiting for stabilization...")
        time.sleep(2)  # Wait 2 seconds for the scale to stabilize
        
        # Read the weight immediately after taring
        response = client.read_holding_registers(
            address=WEIGHT_REGISTER,
            count=2,  # Read 2 registers
            slave=DEVICE_ID
        )
        
        if not response.isError():
            raw_data = response.registers
            weight = decode_weight(raw_data)
            
            if weight is not None:
                # Set the manual offset to the current weight
                manual_offset = weight
                print(f"Manual offset set to {manual_offset:.3f} kg")
            else:
                print("Failed to read weight for manual offset.")
        else:
            print(f"Error reading weight after taring: {response}")
    else:
        print(f"Error writing tare command: {response}")

def get_tared_weight(weight):
    """Apply the manual offset to the weight reading"""
    return weight - manual_offset
try:
    client.connect()
    
    if client.connected:
        print("Connected to device - monitoring weight...")
        print("Press 'T' to tare the scale.")
        
        while True:
            response = client.read_holding_registers(
                address=WEIGHT_REGISTER,
                count=2,  # Read 2 registers
                slave=DEVICE_ID
            )
            
            if not response.isError():
                raw_data = response.registers
                weight = decode_weight(raw_data)
                
                if weight is not None:
                    # Apply the manual offset to get the tared weight
                    tared_weight = get_tared_weight(weight)
                    print(f"Raw Weight: {weight:.3f} kg, Tared Weight: {tared_weight:.3f} kg")
                else:
                    print("Failed to decode weight.")
            else:
                print(f"Error reading registers: {response}")
            
            # Check for user input to tare the scale
            user_input = input("Enter 'T' to tare or press Enter to continue: ").strip().upper()
            if user_input == 'T':
                tare_scale()
            
            time.sleep(1)
except KeyboardInterrupt:
    print("Stopped by user")
finally:
    client.close()
