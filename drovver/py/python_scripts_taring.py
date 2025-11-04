import asyncio
from bleak import BleakScanner

import uvicorn
from fastapi.middleware.cors import CORSMiddleware
import statistics
import json
from pathlib import Path
import time
import math
from collections import defaultdict, deque
from pymodbus.client import ModbusSerialClient as ModbusClient
import struct

# Beacon configuration paths
#!/usr/bin/env python3

from typing import Dict, List, Optional, Tuple
import subprocess
import re

import numpy as np
from scipy.spatial import distance
import heapq
from fastapi import FastAPI, HTTPException, Form
from pydantic import BaseModel
import os
import random
import serial
import fcntl
import termios

# Add card reader imports
from bothcard import ImprovedCardReader
import smtplib
from email.mime.text import MIMEText
from email.mime.multipart import MIMEMultipart
import os
from datetime import datetime


# Single FastAPI app instance
app = FastAPI(title="Smart Shopping Cart Beacon Tracker")

# Configure CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
    allow_credentials=True,
)


class StableWeightReader:
    def __init__(self, window_size=10, stability_threshold=0.01, max_attempts=50):
        self.window_size = window_size
        self.stability_threshold = stability_threshold  # kg
        self.max_attempts = max_attempts
        self.readings = deque(maxlen=window_size)
    
    def is_stable(self):
        """Check if readings are stable within threshold"""
        if len(self.readings) < self.window_size:
            return False
        
        readings_list = list(self.readings)
        max_val = max(readings_list)
        min_val = min(readings_list)
        
        return (max_val - min_val) <= self.stability_threshold
    
    def get_average(self):
        """Get average of current readings"""
        if not self.readings:
            return 0.0
        return sum(self.readings) / len(self.readings)

# Global instance
weight_reader = StableWeightReader()

@app.get("/stable_weight")
async def get_stable_weight(stop_on_first_success: bool = True, max_attempts: int = 10):
    """Get weight reading - stops on first success by default"""
    global weight_reader
    
    # Reset readings for new measurement
    weight_reader.readings.clear()
    
    print(f"Starting weight reading (stop_on_first_success: {stop_on_first_success}, max_attempts: {max_attempts})")
    
    attempt = 0
    
    while attempt < max_attempts:
        attempt += 1
        print(f"=== Attempt {attempt} ===")
        
        # Get single weight reading
        weight_result = await get_weight()
        
        if weight_result and "weight" in weight_result:
            weight = weight_result["weight"]
            weight_reader.readings.append(weight)
            
            print(f"✓ Attempt {attempt}: {weight:.4f} kg - SUCCESS!")
            
            # Stop on first success (default behavior)
            if stop_on_first_success:
                return {
                    "weight": round(weight, 4),
                    "attempts": attempt,
                    "status": "first_success"
                }
            
            # If not stopping on first success, check for stability
            if len(weight_reader.readings) >= 3 and weight_reader.is_stable():
                stable_weight = weight_reader.get_average()
                print(f"✓ Stable weight achieved: {stable_weight:.4f} kg")
                return {
                    "weight": round(stable_weight, 4),
                    "attempts": attempt,
                    "successful_readings": len(weight_reader.readings),
                    "status": "stable"
                }
        else:
            print(f"✗ Attempt {attempt} failed: {weight_result}")
        
        # Small delay before next attempt
        if attempt < max_attempts:
            await asyncio.sleep(0.2)
    
    # If we have any successful readings, return the average
    if weight_reader.readings:
        final_weight = weight_reader.get_average()
        return {
            "weight": round(final_weight, 4),
            "attempts": attempt,
            "successful_readings": len(weight_reader.readings),
            "status": "partial_success"
        }
    
    # If no successful readings at all
    return {
        "error": "Failed to get any weight readings after all attempts", 
        "attempts": attempt,
        "status": "complete_failure"
    }



def hex_to_float(hex_string):
    """Convert hex response to float weight in kilograms with proper sign handling"""
    try:
        # Remove any spaces and convert hex string to bytes
        hex_bytes = bytes.fromhex(hex_string.replace(' ', ''))
        print(f"Raw response bytes: {[f'0x{b:02x}' for b in hex_bytes]}")
        
        # Check for expected response length (7 bytes)
        if len(hex_bytes) != 7:
            print(f"Unexpected response length: {len(hex_bytes)} bytes")
            return None
        
        # Check the second byte for sign information
        second_byte = hex_bytes[1]
        print(f"Second byte (sign indicator): 0x{second_byte:02x}")
        
        # Determine if weight is negative based on second byte
        is_negative = (second_byte == 0x50)  # 0x50 indicates negative
        
        # Extract bytes 4-6 (indices 3:6) for 24-bit weight data
        weight_bytes = hex_bytes[3:6]
        print(f"Weight bytes (4-6): {weight_bytes.hex()}")
        
        # Convert to integer (big-endian for this format)
        weight_raw = int.from_bytes(weight_bytes, byteorder='big')
        print(f"Weight raw value: {weight_raw}")
        
        # Convert to kilograms (divide by 1000 for 3 decimal places)
        weight_kg = weight_raw / 1000.0
        
        # Apply sign
        if is_negative:
            weight_kg = -weight_kg
            print(f"Weight in kilograms (NEGATIVE): {weight_kg:.4f}")
        else:
            print(f"Weight in kilograms (POSITIVE): {weight_kg:.4f}")
        
        return weight_kg
    
    except Exception as e:
        print(f"Error converting hex to float: {e}")
        return None
        




@app.get("/weight")
async def get_weight():
    """Test the exact command 05a9000000ae with verification and float conversion"""
    command_hex = "05a9000000ae"
    command = bytes.fromhex(command_hex)
    
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=3) as ser:
            print("Serial port opened successfully")
            
            # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Wait for stabilization
            time.sleep(0.5)
            
            bytes_sent = ser.write(command)
            ser.flush()
            
            # Wait for response
            time.sleep(0.1)  # Give device time to respond
            
            # Read response
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting)
                hex_response = response.hex()
                print(f"Raw hex response: {hex_response}")
                
                weight = hex_to_float(hex_response)
                if weight is not None:
                    print(f"✓ Response received: {hex_response}")
                    print(f"Weight: {weight:.4f} kg ({weight*1000:.1f} g)")
                    return {"weight": weight, "raw_response": hex_response}
                else:
                    print(f"✗ Failed to convert response: {hex_response}")
                    return {"error": "Failed to convert weight response", "raw_response": hex_response}
            else:
                print("✗ No response received")
                return {"error": "No response from scale"}
                    
    except Exception as e:
        print(f"Error: {e}")
        return {"error": str(e)}




@app.post("/zero")      
async def zero_scale(port='/dev/ttyUSB0', baudrate=9600, timeout=3):
    """
    Zeros the scale. This is functionally the same as taring but named for clarity.
    It uses the verified command from the /tare endpoint.
    """
    # CORRECTED: Use the same command as your working /tare function
    command_hex = "05 85 00 00 01 8B"
    command = bytes.fromhex(command_hex.replace(" ", ""))
    
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
             # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Send command
            bytes_sent = ser.write(command)
            ser.flush()
            
            print(f"✓ Sent {bytes_sent} bytes")
            
            # Wait for response
            time.sleep(0.5)
            
            response_data = b''
            start_time = time.time()
            
            while time.time() - start_time < timeout:
                if ser.in_waiting > 0:
                    chunk = ser.read(ser.in_waiting)
                    response_data += chunk
                
                if len(response_data) >= 7:  # Minimum response length
                    break
                
                time.sleep(0.05)

            if response_data:
                hex_response = response_data.hex()
                print(f"✓ Received response: {hex_response}")
                
                return {
                    "status": "success",
                    "command": command_hex,  # ← FIXED: Return hex string, not bytes
                    "response": hex_response,
                    "bytes_received": len(response_data),
                    "message": "Command sent successfully"
                }
            else:
                print(f"⚠️ No response received")
                return {
                    "status": "success",
                    "command": command_hex,  # ← FIXED: Return hex string, not bytes
                    "response": None,
                    "bytes_received": 0,
                    "message": "Command sent (no response expected)"
                }
    
    except serial.SerialException as e:
        print(f"❌ Serial error: {e}")
        return {
            "status": "error",
            "error": f"Serial port error: {str(e)}",
            "command": command_hex  # ← FIXED: Return hex string, not bytes
        }
    except ValueError as e:
        print(f"❌ Invalid hex command: {e}")
        return {
            "status": "error",
            "error": f"Invalid command format: {str(e)}",
            "command": command_hex  # ← FIXED: Return hex string, not bytes
        }
    except Exception as e:
        print(f"❌ Unexpected error: {e}")
        return {
            "status": "error",
            "error": f"Unexpected error: {str(e)}",
            "command": command_hex  # ← FIXED: Return hex string, not bytes
        }


@app.post("/tare")      
async def tare_scale(port='/dev/ttyUSB0', baudrate=9600, timeout=3):
    """
    Tare the scale (set current weight as zero reference point).
    Returns the weight that was tared.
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
            
            # STEP 1: Read current weight before taring (using same logic as get_weight)
            print("Reading current weight before taring...")
            command_hex = "05a9000000ae"
            weight_command = bytes.fromhex(command_hex)
            
            current_weight = None
            
            # Clear buffers before weight reading
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Send weight command
            bytes_sent = ser.write(weight_command)
            ser.flush()
            print(f"Weight command sent: {bytes_sent} bytes")
            
            # Try multiple read attempts (same as get_weight function)
            for i in range(10):
                time.sleep(2)  # Same timing as get_weight
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting)
                    hex_response = response.hex()
                    current_weight = hex_to_float(hex_response)
                    if current_weight is not None:
                        print(f"✓ Weight response received: {hex_response}")
                        print(f"Current weight before tare: {current_weight:.4f} kg")
                        break
                    else:
                        print(f"✓ Response received but failed to convert: {hex_response}")
                else:
                    print(f"Weight read attempt {i+1}: No response")
            
            if current_weight is None:
                print("✗ Failed to read current weight")
                # You might want to continue with tare anyway, or return an error
            
            # STEP 2: Perform tare operation
            print("Performing tare operation...")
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
                expected_response = "0580860000000b"
                if response.replace(" ", "").lower() == expected_response:
                    print("✓ Tare successful - Zero reference point updated")
                    return {
                        "status": "success", 
                        "tared_weight": current_weight,
                        "message": "Tare successful"
                    }
                else:
                    print("✗ Unexpected tare response")
                    return {
                        "status": "error", 
                        "tared_weight": current_weight if current_weight is not None else 0.0,
                        "error": "Unexpected tare response"
                    }
            else:
                print("✗ No response to tare command")
                return {
                    "status": "error", 
                    "tared_weight": current_weight if current_weight is not None else 0.0,
                    "error": "No response to tare command"
                }
            
    except Exception as e:
        print(f"Error during tare operation: {e}")
        return {"status": "error", "error": str(e)}


@app.post("/tare1")      
async def tare_scale1(port='/dev/ttyUSB0', baudrate=9600, timeout=3):
   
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
            
            
            # STEP 2: Perform tare operation
            print("Performing tare operation...")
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
                expected_response = "0580860000000b"
                if response.replace(" ", "").lower() == expected_response:
                    print("✓ Tare successful - Zero reference point updated")
                    return {
                        "status": "success", 
                        #"tared_weight": 0.0,
                        "message": "Tare successful"
                    }
                else:
                    print("✗ Unexpected tare response")
                    return {
                        "status": "error", 
                       # "tared_weight": current_weight if current_weight is not None else 0.0,
                        "error": "Unexpected tare response"
                    }
            else:
                print("✗ No response to tare command")
                return {
                    "status": "error", 
                    #"tared_weight": current_weight if current_weight is not None else 0.0,
                    "error": "No response to tare command"
                }
            
    except Exception as e:
        print(f"Error during tare operation: {e}")
        return {"status": "error", "error": str(e)}       
#########################################################################
def hex_to_float_simple(hex_string):
    """Simple conversion without sign detection"""
    try:
        hex_bytes = bytes.fromhex(hex_string.replace(' ', ''))
        if len(hex_bytes) != 7:
            return None
        
        weight_bytes = hex_bytes[3:6]
        weight_raw = int.from_bytes(weight_bytes, byteorder='big')
        weight_kg = weight_raw / 1000.0
        
        return weight_kg
        
    except Exception as e:
        return None

@app.get("/weight_simple")
async def get_weight_simple():
    """Get weight with simple conversion (no sign detection)"""
    command_hex = "05a9000000ae"
    command = bytes.fromhex(command_hex)
    
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=3) as ser:
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            bytes_sent = ser.write(command)
            ser.flush()
            
            for i in range(10):
                time.sleep(0.007)
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting)
                    hex_response = response.hex()
                    weight = hex_to_float_simple(hex_response)
                    if weight is not None:
                        return {
                            "weight": weight,
                            "raw_response": hex_response,
                            "note": "Simple conversion - always positive"
                        }
            
            return {"error": "No response from scale"}
            
    except Exception as e:
        return {"error": str(e)}


# Global variable to track tare state
tare_offset = 0.0

@app.post("/tare_with_tracking")
async def tare_with_tracking():
    """Tare with software tracking of offset"""
    global tare_offset
    
    try:
        # Get current weight before tare
        current_weight_result = await get_weight()
        if "weight" not in current_weight_result:
            return {"error": "Could not read current weight"}
        
        current_weight = current_weight_result["weight"]
        
        # Perform hardware tare
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=3) as ser:
            tare_command = bytes.fromhex("05 86 00 00 00 8B")
            ser.write(tare_command)
            ser.flush()
            time.sleep(2)
            
            tare_response = ""
            if ser.in_waiting > 0:
                tare_response = ser.read(ser.in_waiting).hex()
        
        # Set the tare offset
        tare_offset = current_weight
        
        return {
            "status": "success",
            "tared_weight": current_weight,
            "tare_offset": tare_offset,
            "tare_response": tare_response
        }
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/weight_with_tare")
async def get_weight_with_tare():
    """Get weight with tare offset applied"""
    global tare_offset
    
    weight_result = await get_weight()
    if "weight" not in weight_result:
        return weight_result
    
    raw_weight = weight_result["weight"]
    adjusted_weight = raw_weight - tare_offset
    
    return {
        "weight": adjusted_weight,
        "raw_weight": raw_weight,
        "tare_offset": tare_offset,
        "raw_response": weight_result.get("raw_response", "")
    }

@app.post("/reset_tare")
async def reset_tare():
    """Reset tare offset to zero"""
    global tare_offset
    tare_offset = 0.0
    return {"status": "success", "tare_offset": 0.0}


##############################################################################

# Main execution
if __name__ == "__main__":
    
    try:
        uvicorn.run(
            app,
            host="0.0.0.0",
            port=8003,
            log_level="info",
            access_log=True
        )
    except KeyboardInterrupt:
        print("\n🛑 Server stopped by user")
    except Exception as e:
        print(f"❌ Server error: {e}")
    finally:
        print("🔄 Saving final data...")
   
        try:
          
            print("🔌 Card reader disconnected")
        except:
            pass
        print("✅ Shutdown complete!")
