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
class CalibrationCommand(BaseModel):
    command: str
    step: str

# Calibration configuration
CALIBRATION_CONFIG = {
    "range": {
        "command": "0581002710BD",
        "description": "Set range (0-10kg)",
        "response_expected": True
    },
    "division": {
        "command": "058200001C8B",
        "description": "Set division value",
        "response_expected": True
    },
    "weight": {
        "command": "058300006473",
        "description": "Set calibration weight (1kg)",
        "response_expected": True
    },
    "zero": {
        "command": "05850000018B",
        "description": "Zero the scale (ensure basket reads zero)",
        "response_expected": True
    },
    "noload": {
        "command": "05A7000000AC",
        "description": "Calibrate no-load (empty scale)",
        "response_expected": True
    },
    "calibrate": {
        "command": "05A1000000A6",
        "description": "Calibrate first section (1kg weight)",
        "response_expected": True
    }
}

def send_calibration_command_serial(hex_command: str, port='/dev/ttyUSB0', baudrate=9600, timeout=3):
    """
    Send calibration command to loadcell via serial port
    
    Args:
        hex_command: Hex string command (e.g., "0581002710BD")
        port: Serial port device
        baudrate: Serial port baud rate
        timeout: Read timeout in seconds
    
    Returns:
        dict with status and response data
    """
    try:
        # Convert hex string to bytes
        command_bytes = bytes.fromhex(hex_command.replace(' ', ''))
        
        print(f"📤 Sending calibration command: {hex_command}")
        
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Send command
            bytes_sent = ser.write(command_bytes)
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
                    "command": hex_command,
                    "response": hex_response,
                    "bytes_received": len(response_data),
                    "message": "Command sent successfully"
                }
            else:
                print(f"⚠️ No response received")
                return {
                    "status": "success",
                    "command": hex_command,
                    "response": None,
                    "bytes_received": 0,
                    "message": "Command sent (no response expected)"
                }
    
    except serial.SerialException as e:
        print(f"❌ Serial error: {e}")
        return {
            "status": "error",
            "error": f"Serial port error: {str(e)}",
            "command": hex_command
        }
    except ValueError as e:
        print(f"❌ Invalid hex command: {e}")
        return {
            "status": "error",
            "error": f"Invalid command format: {str(e)}",
            "command": hex_command
        }
    except Exception as e:
        print(f"❌ Unexpected error: {e}")
        return {
            "status": "error",
            "error": f"Unexpected error: {str(e)}",
            "command": hex_command
        }

@app.post("/calibrate")
async def calibrate_loadcell(calibration: CalibrationCommand):
    """
    Execute a loadcell calibration step
    
    Request body:
    {
        "command": "0581002710BD",
        "step": "range"
    }
    
    Response:
    {
        "status": "success",
        "step": "range",
        "message": "Calibration step completed",
        "response": "hex_response_data"
    }
    """
    try:
        # Validate command
        if not calibration.command:
            return {
                "status": "error",
                "error": "Command is required"
            }
        
        step_info = CALIBRATION_CONFIG.get(calibration.step)
        if step_info:
            print(f"📋 Executing calibration step: {calibration.step} - {step_info['description']}")
        else:
            print(f"📋 Executing custom calibration command")
        
        # Send command
        result = send_calibration_command_serial(calibration.command)
        
        if result["status"] == "success":
            return {
                "status": "success",
                "step": calibration.step,
                "message": f"Calibration step '{calibration.step}' completed successfully",
                "response": result.get("response"),
                "bytes_received": result.get("bytes_received")
            }
        else:
            return {
                "status": "error",
                "step": calibration.step,
                "error": result.get("error"),
                "message": f"Calibration step '{calibration.step}' failed"
            }
    
    except Exception as e:
        print(f"❌ Calibration error: {e}")
        return {
            "status": "error",
            "error": str(e),
            "message": "Calibration failed"
        }

@app.get("/calibration-info")
async def get_calibration_info():
    """Get available calibration commands and their descriptions"""
    return {
        "calibration_steps": CALIBRATION_CONFIG,
        "total_steps": len(CALIBRATION_CONFIG),
        "sequence": list(CALIBRATION_CONFIG.keys()),
        "instructions": {
            "range": "Sets the measurement range to 0-10kg",
            "division": "Sets the division value for precision",
            "weight": "Sets the calibration weight to 1kg",
            "zero": "Zeros the scale to ensure basket reads zero",
            "noload": "Calibrates the zero point (scale must be empty)",
            "calibrate": "Calibrates with known weight (place 1kg on scale)"
        }
    }

@app.post("/calibration-sequence")
async def run_calibration_sequence():
    """
    Run the complete calibration sequence automatically
    
    Returns progress of each step
    """
    try:
        results = {
            "status": "running",
            "steps_completed": [],
            "steps_failed": [],
            "total_steps": len(CALIBRATION_CONFIG),
            "current_step": 0,
            "message": "Calibration sequence started"
        }
        
        for step_num, (step_key, step_config) in enumerate(CALIBRATION_CONFIG.items(), 1):
            print(f"\n🔧 Running calibration step {step_num}/{len(CALIBRATION_CONFIG)}: {step_key}")
            
            results["current_step"] = step_num
            
            # Special instructions
            if step_key == "noload":
                print("⚠️ IMPORTANT: Ensure scale tray is empty!")
                time.sleep(2)  # Give user time to prepare
            elif step_key == "calibrate":
                print("⚠️ IMPORTANT: Place 1kg weight on scale!")
                time.sleep(2)  # Give user time to prepare
            
            # Send command
            result = send_calibration_command_serial(step_config["command"])
            
            if result["status"] == "success":
                results["steps_completed"].append({
                    "step": step_key,
                    "command": step_config["command"],
                    "response": result.get("response")
                })
                print(f"✓ Step {step_key} completed")
            else:
                results["steps_failed"].append({
                    "step": step_key,
                    "error": result.get("error")
                })
                print(f"✗ Step {step_key} failed: {result.get('error')}")
            
            # Delay between steps
            time.sleep(1)
        
        results["status"] = "completed" if not results["steps_failed"] else "completed_with_errors"
        results["message"] = f"Calibration sequence completed: {len(results['steps_completed'])} successful, {len(results['steps_failed'])} failed"
        
        print(f"\n{'='*50}")
        print(f"Calibration Summary:")
        print(f"✓ Successful: {len(results['steps_completed'])}")
        print(f"✗ Failed: {len(results['steps_failed'])}")
        print(f"{'='*50}\n")
        
        return results
    
    except Exception as e:
        print(f"❌ Calibration sequence error: {e}")
        return {
            "status": "error",
            "error": str(e),
            "message": "Calibration sequence failed"
        }

@app.post("/verify-calibration")
async def verify_calibration():
    """
    Verify calibration by reading weight multiple times
    """
    try:
        print("🔍 Verifying calibration...")
        
        readings = []
        for i in range(5):
            # Use existing weight endpoint
            command_hex = "05a9000000ae"
            result = send_calibration_command_serial(command_hex)
            
            if result["status"] == "success" and result.get("response"):
                weight = hex_to_float(result["response"])
                if weight is not None:
                    readings.append(weight)
                    print(f"   Reading {i+1}: {weight:.4f} kg")
            
            time.sleep(0.5)
        
        if readings:
            avg_weight = sum(readings) / len(readings)
            variance = max(readings) - min(readings)
            
            return {
                "status": "success",
                "readings": readings,
                "average_weight": round(avg_weight, 4),
                "variance": round(variance, 4),
                "stability": "good" if variance < 0.1 else "fair" if variance < 0.5 else "poor",
                "message": f"Calibration verified. Average: {avg_weight:.4f}kg"
            }
        else:
            return {
                "status": "error",
                "error": "Could not read weight for verification",
                "message": "Calibration verification failed"
            }
    
    except Exception as e:
        return {
            "status": "error",
            "error": str(e),
            "message": "Verification failed"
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
    """Robust weight reading with better error handling"""
    command_hex = "05a9000000ae"
    command = bytes.fromhex(command_hex)
    
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=2) as ser:
            # Configure serial port for better reliability
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Wait longer for scale to stabilize
            time.sleep(0.2)
            
            # Send command
            bytes_sent = ser.write(command)
            ser.flush()
            
            # Wait for complete response
            time.sleep(0.1)
            
            # Read with timeout
            start_time = time.time()
            response_data = b''
            
            while time.time() - start_time < 1.0:  # 1 second timeout
                if ser.in_waiting > 0:
                    chunk = ser.read(ser.in_waiting)
                    response_data += chunk
                    
                    # Check if we have a complete response (7 bytes expected)
                    if len(response_data) >= 7:
                        break
                
                time.sleep(0.01)  # Small delay
            
            if len(response_data) >= 7:
                # Take only the first 7 bytes
                response_data = response_data[:7]
                hex_response = response_data.hex()
                print(f"Complete response: {hex_response}")
                
                weight = hex_to_float(hex_response)
                if weight is not None:
                    return {
                        "weight": weight,
                        "raw_response": hex_response,
                        "response_length": len(response_data)
                    }
                else:
                    return {
                        "error": "Failed to convert weight",
                        "raw_response": hex_response,
                        "response_length": len(response_data)
                    }
            else:
                return {
                    "error": "Incomplete response",
                    "raw_response": response_data.hex() if response_data else "no_data",
                    "response_length": len(response_data)
                }
                
    except Exception as e:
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
