import serial
import time
import struct

def hex_to_float(hex_string):
    """Convert hex response to float weight in kilograms"""
    try:
        # Remove any spaces and convert hex string to bytes
        hex_bytes = bytes.fromhex(hex_string.replace(' ', ''))
        print(f"Raw response bytes: {[f'0x{b:02x}' for b in hex_bytes]}")
        
        # Check for expected response length (7 bytes)
        if len(hex_bytes) != 7:
            print(f"Unexpected response length: {len(hex_bytes)} bytes")
            return None
        
        # Extract bytes 4-6 (indices 3:6) for 24-bit weight data
        weight_bytes = hex_bytes[3:6]
        print(f"Weight bytes (4-6): {weight_bytes.hex()}")
        
        # Convert to integer (big-endian for this format)
        weight_raw = int.from_bytes(weight_bytes, byteorder='big')
        print(f"Weight raw value: {weight_raw}")
        
        # Convert to kilograms (divide by 10,000 for 4 decimal places)
        weight_kg = weight_raw / 1000.0
        print(f"Weight in kilograms: {weight_kg:.4f}")
        
        return weight_kg
    
    except Exception as e:
        print(f"Error converting hex to float: {e}")
        return None

def test_hex_conversion():
    """Test the hex conversion with your example"""
    print("=== Testing Hex Conversion ===")
    
    # Your example
    test_response = "05400000035098"
    print(f"Testing with response: {test_response}")
    print()
    
    weight = hex_to_float(test_response)
    if weight is not None:
        print(f"✓ Conversion successful: {weight:.4f} kg")
        print(f"  In grams: {weight * 1000:.1f} g")
    else:
        print("✗ Conversion failed")
    
    print()
    
    # Manual verification
    print("=== Manual Verification ===")
    hex_weight = "000350"
    decimal_value = int(hex_weight, 16)
    result = decimal_value / 10000.0
    print(f"Hex weight portion: {hex_weight}")
    print(f"Decimal value: {decimal_value}")
    print(f"Final result: {result:.4f} kg")

def test_exact_command():
    """Test the exact command 05a9000000ae with verification and float conversion"""
    
    # Verify the command is correct
    command_hex = "05a9000000ae"
    command = bytes.fromhex(command_hex)
    
    print(f"Command hex string: {command_hex}")
    print(f"Command bytes: {[f'0x{b:02x}' for b in command]}")
    print(f"Command as integers: {list(command)}")
    print()
    
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=3) as ser:
            print("Serial port opened successfully")
            
            # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Wait for stabilization
            time.sleep(0.5)
            
            print("Sending command...")
            bytes_sent = ser.write(command)
            ser.flush()
            
            print(f"Bytes sent: {bytes_sent}")
            
            # Try multiple read attempts
            for i in range(10):
                time.sleep(0.5)
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting)
                    hex_response = response.hex()
                    weight = hex_to_float(hex_response)
                    if weight is not None:
                        print(f"✓ Response received: {hex_response}")
                        print(f"Weight: {weight:.4f} kg ({weight*1000:.1f} g)")
                        return weight
                    else:
                        print(f"✓ Response received: {hex_response} (failed to convert to float)")
                        return None
                
                print(f"Attempt {i+1}: No response")
            
            print("✗ No response after 10 attempts")
            return None
            
    except Exception as e:
        print(f"Error: {e}")
        return None

def set_decimal_places(port='/dev/ttyUSB0', baudrate=9600, timeout=5, decimals=3):
    """Set the number of decimal places for weight readings."""
    try:
        if decimals not in [0, 1, 2, 3, 4]:
            print(f"Invalid decimal places: {decimals}. Must be 0, 1, 2, 3, or 4.")
            return False
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("Serial port opened successfully")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(1)
            
            # Check for initialization
            for _ in range(5):
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    if response == "0580ca00000d":
                        print("Module is initializing, waiting...")
                        time.sleep(2)
                        continue
                break
            
            command = bytes.fromhex(f"05 ae 00 00 0{decimals} b{3 + decimals}")
            print(f"Sending decimal places command: {command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(command)
            ser.flush()
            time.sleep(1.5)
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"Decimal places response: {response}")
                expected_response = f"0580ae0000{decimals:02x}36"  # Correct checksum
                return True
               
            
    except Exception as e:
        print(f"Error setting decimal places: {e}")
        return False
def tare_scale(port='/dev/ttyUSB0', baudrate=9600, timeout=5):
    """
    Tare the scale (set current weight as zero reference point).
    Uses command 6: Update reference zero point.
    """
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("Serial port opened successfully")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            # Check for initialization
            for _ in range(5):
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    if response == "0580ca00000d":
                        print("Module is initializing, waiting...")
                        time.sleep(2)
                        continue
                break
            
            # Send tare command: 05 86 00 00 00 8B
            tare_command = bytes.fromhex("05 86 00 00 00 8B")
            print(f"Sending tare command: {tare_command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(tare_command)
            ser.flush()
            time.sleep(1.5)
            
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"Tare response: {response}")
                
                # Expected response: 05 80 86 00 00 00 0B
                expected_response = "05808600000b"
                if response.replace(" ", "").lower() == expected_response:
                    print("✓ Tare successful - Zero reference point updated")
                    return True
                else:
                    print("✗ Unexpected tare response")
                    return False
            else:
                print("✗ No response to tare command")
                return False
               
    except Exception as e:
        print(f"Error during tare operation: {e}")
        return False
                
    except Exception as e:
        print(f"Error during tare: {e}")
        return False
def zero_calibration(port='/dev/ttyUSB0', baudrate=9600, timeout=5):
    """
    Perform no-load (empty) calibration.
    Uses command 7: No load Calibration.
    Note: This should be used when the scale is completely empty.
    """
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("Serial port opened successfully")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            # Check for initialization
            for _ in range(5):
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    if response == "0580ca00000d":
                        print("Module is initializing, waiting...")
                        time.sleep(2)
                        continue
                break
            
            # Send no-load calibration command: 05 a7 00 00 00 ac
            calibration_command = bytes.fromhex("05 a7 00 00 00 ac")
            print(f"Sending no-load calibration command: {calibration_command.hex()}")
            print("WARNING: Make sure the scale is completely empty before proceeding!")
            
            ser.reset_input_buffer()
            ser.write(calibration_command)
            ser.flush()
            time.sleep(2)
            
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"Calibration response: {response}")
                
                # Expected response: 05 80 CB 00 00 00 50
                expected_response = "0580cb00000050"
                if response.replace(" ", "").lower() == expected_response:
                    print("✓ No-load calibration successful")
                    print("  Scale is now calibrated for empty state")
                    return True
                else:
                    print("✗ Unexpected calibration response")
                    return False
            else:
                print("✗ No response to calibration command")
                return False
               
    except Exception as e:
        print(f"Error during calibration: {e}")

def verify_checksum_calculation():
    """Verify our checksum calculation with the weight setting commands"""
    print("=== Verifying Checksum for Weight Commands ===")
    
    # Test with your weights
    first_weight = 193  # 0x0000C1
    second_weight = 341  # 0x000155
    
    # First weight command
    weight_bytes = first_weight.to_bytes(3, 'big')
    command_data = bytes([0x05, 0x83]) + weight_bytes
    checksum = calculate_checksum(command_data)
    
    print(f"First weight ({first_weight}g):")
    print(f"  Weight bytes: {weight_bytes.hex()}")
    print(f"  Command data: {command_data.hex()}")
    print(f"  Calculated checksum: 0x{checksum:02x}")
    print(f"  Full command: {(command_data + bytes([checksum])).hex()}")
    print()
    
    # Second weight command
    weight_bytes = second_weight.to_bytes(3, 'big')
    command_data = bytes([0x05, 0x84]) + weight_bytes
    checksum = calculate_checksum(command_data)
    
    print(f"Second weight ({second_weight}g):")
    print(f"  Weight bytes: {weight_bytes.hex()}")
    print(f"  Command data: {command_data.hex()}")
    print(f"  Calculated checksum: 0x{checksum:02x}")
    print(f"  Full command: {(command_data + bytes([checksum])).hex()}")

def calculate_checksum(data_bytes):
    """Calculate checksum for JLYCLOUD protocol commands"""
    # Based on the protocol examples, it appears to be a simple sum with some offset
    # Let's analyze the pattern from the protocol documentation
    return sum(data_bytes) & 0xFF
    #return False
def set_calibration_values(port='/dev/ttyUSB0', baudrate=9600, timeout=5, first_weight=None, second_weight=None):
    """
    Set the calibration weight values (not the actual calibration process).
    Uses commands 3 and 4: Set first and second calibration values.
    
    Args:
        first_weight: First calibration weight in grams (e.g., 1000 for 1kg)
        second_weight: Second calibration weight in grams (e.g., 5000 for 5kg)
    """
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("Serial port opened successfully")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            # Check for initialization
            for _ in range(5):
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    if response == "0580ca00000d":
                        print("Module is initializing, waiting...")
                        time.sleep(2)
                        continue
                break
            
            success = True
            
            # Set first calibration value if provided
            if first_weight is not None:
                # Convert weight to 3-byte hex format (big-endian)
                if first_weight > 0xFFFFFF:
                    print(f"Weight {first_weight} is too large (max 16777215)")
                    return False
                
                weight_bytes = first_weight.to_bytes(3, 'big')
                command_data = bytes([0x05, 0x83]) + weight_bytes
                
                # Calculate checksum using the pattern from protocol examples
                # From protocol: Send (HEX): 05 83 xx yyzz and verification code
                # Let's try a different checksum approach
                checksum = calculate_checksum(command_data)
                command = command_data + bytes([checksum])
                
                print(f"Setting first calibration weight: {first_weight}g")
                print(f"Weight bytes: {weight_bytes.hex()}")
                print(f"Command data: {command_data.hex()}")
                print(f"Checksum: 0x{checksum:02x}")
                print(f"Full command: {command.hex()}")
                
                ser.reset_input_buffer()
                ser.write(command)
                ser.flush()
                time.sleep(2)  # Increase timeout
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    print(f"First calibration response: {response}")
                    
                    # Expected response format: 05 80 83 xx yy zz checksum
                    if response.startswith("058083"):
                        print("✓ First calibration weight set successfully")
                    else:
                        print("✗ Unexpected first calibration response")
                        success = False
                else:
                    print("✗ No response to first calibration command")
                    success = False
            
            # Set second calibration value if provided
            if second_weight is not None:
                # Convert weight to 3-byte hex format (big-endian)
                if second_weight > 0xFFFFFF:
                    print(f"Weight {second_weight} is too large (max 16777215)")
                    return False
                
                weight_bytes = second_weight.to_bytes(3, 'big')
                command_data = bytes([0x05, 0x84]) + weight_bytes
                
                # Calculate checksum
                checksum = (sum(command_data) + 0x00) & 0xFF
                command = command_data + bytes([checksum])
                
                print(f"Setting second calibration weight: {second_weight}g")
                print(f"Weight bytes: {weight_bytes.hex()}")
                print(f"Command data: {command_data.hex()}")
                print(f"Checksum: 0x{checksum:02x}")
                print(f"Full command: {command.hex()}")
                
                ser.reset_input_buffer()
                ser.write(command)
                ser.flush()
                time.sleep(2)  # Increase timeout
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    print(f"Second calibration response: {response}")
                    
                    # Expected response format: 05 80 84 xx yy zz checksum
                    if response.startswith("058084"):
                        print("✓ Second calibration weight set successfully")
                    else:
                        print("✗ Unexpected second calibration response")
                        success = False
                else:
                    print("✗ No response to second calibration command")
                    success = False
            
            return success
               
    except Exception as e:
        print(f"Error setting calibration values: {e}")
        return False

def perform_calibration(port='/dev/ttyUSB0', baudrate=9600, timeout=10, first_weight=1000, second_weight=2000):
    """
    Perform full calibration process with known weights.
    
    This function guides through the complete calibration process:
    1. No-load calibration (empty scale)
    2. First weight calibration
    3. Second weight calibration (optional)
    
    Args:
        first_weight: First calibration weight in grams (e.g., 1000 for 1kg)
        second_weight: Second calibration weight in grams (e.g., 5000 for 5kg)
    """
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("=== FULL CALIBRATION PROCESS ===")
            print("This will perform a complete calibration of the load cell.")
            print("Please have your calibration weights ready:")
            print(f"- First weight: {first_weight}g ({first_weight/1000:.1f}kg)")
            print(f"- Second weight: {second_weight}g ({second_weight/1000:.1f}kg)")
            print()
            
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            # Check for initialization
            for _ in range(5):
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    if response == "0580ca00000d":
                        print("Module is initializing, waiting...")
                        time.sleep(2)
                        continue
                break
            
            # Step 1: Set calibration values first
            print("Step 1: Setting calibration weight values...")
            if not set_calibration_values(port, baudrate, timeout, first_weight, second_weight):
                print("✗ Failed to set calibration values")
                return False
            
            print("\nStep 2: No-load calibration...")
            input("Make sure the scale is COMPLETELY EMPTY and press Enter to continue...")
            
            # Send no-load calibration command: 05 a7 00 00 00 ac
            calibration_command = bytes.fromhex("05 a7 00 00 00 ac")
            print(f"Sending no-load calibration command: {calibration_command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(calibration_command)
            ser.flush()
            time.sleep(2)
            
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"No-load calibration response: {response}")
                
                # Expected response: 05 80 CB 00 00 00 50
                expected_response = "0580cb00000050"
                if response.replace(" ", "").lower() != expected_response:
                    print("✗ No-load calibration failed")
                    return False
                else:
                    print("✓ No-load calibration successful")
            else:
                print("✗ No response to no-load calibration")
                return False
            
            # Step 3: First weight calibration
            print(f"\nStep 3: First weight calibration ({first_weight}g)...")
            input(f"Place the {first_weight}g weight on the scale and press Enter to continue...")
            
            # Send first calibration command: 05 a1 00 00 00 A6
            first_cal_command = bytes.fromhex("05 a1 00 00 00 A6")
            print(f"Sending first calibration command: {first_cal_command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(first_cal_command)
            ser.flush()
            time.sleep(2)
            
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"First calibration response: {response}")
                
                # Expected response: 05 80 CC 00 00 51
                expected_response = "0580cc00000051"
                if response.replace(" ", "").lower() != expected_response:
                    print("✗ First calibration failed")
                    return False
                else:
                    print("✓ First calibration successful")
            else:
                print("✗ No response to first calibration")
                return False
            
            # Step 4: Second weight calibration (optional)
            if second_weight and second_weight != first_weight:
                print(f"\nStep 4: Second weight calibration ({second_weight}g)...")
                input(f"Place the {second_weight}g weight on the scale and press Enter to continue...")
                
                # Send second calibration command: 05 a2 00 00 00 A7
                second_cal_command = bytes.fromhex("05 a2 00 00 00 A7")
                print(f"Sending second calibration command: {second_cal_command.hex()}")
                
                ser.reset_input_buffer()
                ser.write(second_cal_command)
                ser.flush()
                time.sleep(2)
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    print(f"Second calibration response: {response}")
                    
                    # Expected responses:
                    # Success: 05 80 CD 00 00 00 52
                    # Complete: 05 80 CE 00 00 53 (calibration complete)
                    success_response = "0580cd00000052"
                    complete_response = "0580ce00000053"
                    
                    response_clean = response.replace(" ", "").lower()
                    if response_clean == success_response:
                        print("✓ Second calibration successful")
                        print("✓ Calibration process completed!")
                        return True
                    elif response_clean == complete_response:
                        print("✓ Calibration process completed!")
                        return True
                    else:
                        print("✗ Second calibration failed")
                        return False
                else:
                    print("✗ No response to second calibration")
                    return False
            else:
                print("\nSkipping second weight calibration (single-point calibration)")
                print("✓ Calibration process completed!")
                return True
                
    except Exception as e:
        print(f"Error during calibration process: {e}")
        return False

def test_weight_command():
    """Test just the weight reading command to verify communication"""
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=3) as ser:
            print("Testing basic weight command...")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            # Send weight command
            command = bytes.fromhex("05a9000000ae")
            print(f"Sending weight command: {command.hex()}")
            ser.write(command)
            ser.flush()
            
            time.sleep(1)
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"Weight response: {response}")
                return True
            else:
                print("No response to weight command")
                return False
                
    except Exception as e:
        print(f"Error testing weight command: {e}")
        return False

if __name__ == "__main__":
    print("=== Load Cell Debug with Corrected Conversion ===\n")
    #print("Taring load cell...")
    #if tare():
    #    print("Tare operation completed successfully.")
    #else:
    #    print("Tare operation failed.")
    # Test the hex conversion first
    #test_hex_conversion()
    #print("\n" + "="*50 + "\n")
    
    # Test actual command
    
    response = test_exact_command()
    #print("1. Testing tare function (update zero reference point)...")
    #if tare_scale():
    #    print("✓ Tare completed successfully")
    #else:
    #    print("✗ Tare failed")

    #if zero_calibration():
    #     print("✓ Zero calibration completed successfully")
    #else:
    #     print("✗ Zero calibration failed")
    # Uncomment to test decimal places setting
    # print("\nSetting decimal places to 4...")
    #if set_decimal_places(decimals=3):
    #     print("Decimal places set successfully.")
    #else:
    #     print("Failed to set decimal places.")
    # Test checksum calculation first
    #verify_checksum_calculation()
    #print("\n" + "="*50 + "\n")

    # Test basic communication first
    #if test_weight_command():
    #    print("✓ Basic communication working")
    #    print("\n" + "="*50 + "\n")
        
        # Now try setting calibration values
    #    print("Testing calibration value setting...")
    #    if set_calibration_values(first_weight=10000, second_weight=20000):
    #        print("✓ Calibration values set successfully")
    #    else:
    #        print("✗ Failed to set calibration values")
    #else:
    #    print("✗ Basic communication failed - check connection")
    
    #if perform_calibration(first_weight=1000, second_weight=2000):
    #     print("✓ Full calibration completed successfully")
    #else:
    #     print("✗ Full calibration failed")