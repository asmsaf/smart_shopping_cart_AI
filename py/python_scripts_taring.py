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

@app.get("/weight")
async def get_weight():
    """Test the exact command 05a9000000ae with verification and float conversion"""
    
    # Verify the command is correct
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
            
            #print("Sending command...")
            bytes_sent = ser.write(command)
            ser.flush()
            
            #print(f"Bytes sent: {bytes_sent}")
            
            # Try multiple read attempts
            for i in range(1):
                time.sleep(0.007)
                
                #if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting)
                hex_response = response.hex()
                weight = hex_to_float(hex_response)
                if weight is not None:
                    print(f"✓ Response received: {hex_response}")
                    print(f"Weight: {weight:.4f} kg ({weight*1000:.1f} g)")
                    return {"weight": weight}
                else:
                    #print(f"✓ Response received: {hex_response} (failed to convert to float)")
                    return {"error": "Failed to read weight from Modbus device"}
                    
                # print(f"Attempt {i+1}: No response")
            
            print("✗ No response after 10 attempts")
            #return None
            
    except Exception as e:
        print(f"Error: {e}")
        return None


        
@app.post("/zero")      
async def zero_scale(port='/dev/ttyUSB0', baudrate=9600, timeout=3):
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("Serial port opened successfully")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)

            tare_command = bytes.fromhex("05 A6 00 00 00 AB")
            print(f"Sending tare command: {tare_command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(tare_command)
            ser.flush()
            time.sleep(1.5)
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
            print(response)
    except Exception as e:
        print(f"Error during tare operation: {e}")
        return {"status": "error", "error": str(e)}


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
            
            # STEP 1: Read current weight before taring
            print("Reading current weight before taring...")
            command_hex = "05a9000000ae"
            weight_command = bytes.fromhex(command_hex)
            
            ser.reset_input_buffer()
            ser.write(weight_command)
            ser.flush()
            time.sleep(0.1)
            
            current_weight = None
            if ser.in_waiting > 0:
                weight_response = ser.read(ser.in_waiting)
                hex_response = weight_response.hex()
                current_weight = hex_to_float(hex_response)
                print(f"Current weight before tare: {current_weight:.4f} kg")
            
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
                        "tared_weight": current_weight if current_weight is not None else 0.0,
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

            tare_command = bytes.fromhex("05 A6 00 00 00 AB")
            print(f"Sending tare command: {tare_command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(tare_command)
            ser.flush()
            time.sleep(1.5)
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
            print(response)   
            
    except Exception as e:
        print(f"Error during tare operation: {e}")
        return {"status": "error", "error": str(e)}
        
        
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
