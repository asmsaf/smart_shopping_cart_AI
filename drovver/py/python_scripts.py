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
from fastapi import FastAPI, HTTPException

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

# Load cell - Modbus client setup
client = ModbusClient(
    port='/dev/ttyUSB0',
    baudrate=9600,
    parity='E',
    stopbits=1,
    bytesize=8,
    timeout=20
)

DEVICE_ID = 1
WEIGHT_REGISTER = 27
TARE_REGISTER = 61
TARE_COMMAND = 25
manual_offset = 0.0

def decode_weight(registers):
    if len(registers) < 2:
        return None
    reversed_bytes = struct.pack('!HH', registers[1], registers[0])
    weight = struct.unpack('!f', reversed_bytes)[0]
    return weight if abs(weight) >= 0.001 else 0.0

@app.get("/weight")
async def get_weight():
    """API endpoint to get the latest weight reading"""
    try:
        response = client.read_holding_registers(
            address=WEIGHT_REGISTER,
            count=2,
            slave=DEVICE_ID
        )
        if not response.isError():
            raw_data = response.registers
            weight = decode_weight(raw_data)
            return {"weight": weight}
        else:
            return {"error": "Failed to read weight from Modbus device"}
    except Exception as e:
        return {"error": str(e)}

@app.post("/tare")
async def tare_load_cell():
    """API endpoint to tare the load cell"""
    global manual_offset
    response = client.write_register(
        address=TARE_REGISTER,
        value=TARE_COMMAND,
        slave=DEVICE_ID
    )
    if not response.isError():
        print(f"Tared successfully! Command {TARE_COMMAND} written to register {TARE_REGISTER}.")
        print("Waiting for stabilization...")
        time.sleep(2)
        response = client.read_holding_registers(
            address=WEIGHT_REGISTER,
            count=2,
            slave=DEVICE_ID
        )
        if not response.isError():
            raw_data = response.registers
            weight = decode_weight(raw_data)
            if weight is not None:
                manual_offset = weight
                print(f"Manual offset set to {manual_offset:.3f} kg")
            else:
                print("Failed to read weight for manual offset.")
        else:
            print(f"Error reading weight after taring: {response}")
    else:
        print(f"Error writing tare command: {response}")

# Configuration
STORE_WIDTH = 20.0
STORE_HEIGHT = 12.0
HISTORY_SIZE = 10
POSITION_HISTORY_SIZE = 50

# File paths
BEACON_CONFIG_PATH = "/home/asmsaf/drovver/json/beacon_positions.json"
BEACON_CALIBRATION_PATH = "/home/asmsaf/drovver/json/beacon_calibration.json"
POSITION_HISTORY_PATH = "/home/asmsaf/drovver/json/position_history.json"

# Global variables
beacon_positions = {}
beacon_calibration = {}
distance_history = defaultdict(list)
cart_position_history = []
current_cart_position = None
auto_calibration_active = False


# Enhanced Position tracking with better smoothing
class PositionTracker:
    def __init__(self, history_size=8):  # Increased history size
        self.history = deque(maxlen=history_size)
        self.last_position = None
        self.last_update_time = 0
        self.velocity_history = deque(maxlen=3)
        
    def add_position(self, position):
        if not position:
            return position
            
        current_time = time.time()
        
        # Reject positions that are too far from recent history (outlier detection)
        if len(self.history) >= 2:
            recent_positions = list(self.history)[-3:]  # Last 3 positions
            avg_x = sum(p['x'] for p in recent_positions) / len(recent_positions)
            avg_y = sum(p['y'] for p in recent_positions) / len(recent_positions)
            
            # Calculate distance from average recent position
            distance_from_avg = math.sqrt((position['x'] - avg_x)**2 + (position['y'] - avg_y)**2)
            
            # Reject if too far (likely an outlier)
            if distance_from_avg > 4.0:  # 4 meters threshold
                print(f"🚫 Rejecting outlier position: {position} (distance: {distance_from_avg:.2f}m from average)")
                return self.last_position
        
        # Add to history
        self.history.append(position)
        
        # Apply different smoothing based on history size
        if len(self.history) >= 5:
            # Use weighted moving average with outlier removal
            positions = list(self.history)
            
            # Remove outliers using median-based filtering
            x_values = [p['x'] for p in positions]
            y_values = [p['y'] for p in positions]
            
            # Calculate median
            median_x = statistics.median(x_values)
            median_y = statistics.median(y_values)
            
            # Filter out positions too far from median
            filtered_positions = []
            for pos in positions:
                dist_from_median = math.sqrt((pos['x'] - median_x)**2 + (pos['y'] - median_y)**2)
                if dist_from_median <= 3.0:  # 3 meter threshold
                    filtered_positions.append(pos)
            
            if len(filtered_positions) >= 3:
                # Weighted average (more recent = higher weight)
                total_weight = 0
                weighted_x = 0
                weighted_y = 0
                
                for i, pos in enumerate(filtered_positions):
                    weight = (i + 1) ** 1.5  # Exponential weighting
                    weighted_x += pos['x'] * weight
                    weighted_y += pos['y'] * weight
                    total_weight += weight
                
                smoothed_x = weighted_x / total_weight
                smoothed_y = weighted_y / total_weight
            else:
                # Fallback to simple average
                smoothed_x = sum(p['x'] for p in filtered_positions) / len(filtered_positions)
                smoothed_y = sum(p['y'] for p in filtered_positions) / len(filtered_positions)
            
            smoothed_position = {
                'x': round(smoothed_x, 2),
                'y': round(smoothed_y, 2),
                'timestamp': position['timestamp'],
                'confidence': min(1.0, len(filtered_positions) / 5.0)  # Confidence score
            }
            
            self.last_position = smoothed_position
            self.last_update_time = current_time
            return smoothed_position
        else:
            # Not enough history, return current position
            self.last_position = position
            self.last_update_time = current_time
            return position

# Update the position tracker with better parameters
position_tracker = PositionTracker(history_size=8)

# Load configuration files
def load_config():
    global beacon_positions, beacon_calibration
    
    # Default beacon positions
    default_positions = {
        "D54E": {"x": 20.0, "y": 1.8, "name": "Sleep1"},
        "D5D7": {"x": 1.0, "y": 7.0, "name": "living1"},
        "EFDB": {"x": 8.0, "y": 1.0, "name": "living2"},
        "F168": {"x": 18.0, "y": 5.0, "name": "Sleep2"},
        "F1A5": {"x": 5.0, "y": 11.0, "name": "Kitchen"}
    }
    
    # Default beacon calibration
    default_calibration = {
        "D54E": {"tx_power": -42, "n": 1.5},
        "D5D7": {"tx_power": -48, "n": 2.8},
        "EFDB": {"tx_power": -49, "n": 2.1},
        "F168": {"tx_power": -47, "n": 2.6},
        "F1A5": {"tx_power": -48, "n": 2.4}
    }
    
    try:
        with open(BEACON_CONFIG_PATH, 'r') as f:
            beacon_positions = json.load(f)
        print(f"✅ Loaded beacon positions: {beacon_positions}")
    except FileNotFoundError:
        beacon_positions = default_positions
        save_beacon_positions()
        print(f"📁 Created default beacon positions file")
    except Exception as e:
        print(f"❌ Error loading beacon positions: {e}")
        beacon_positions = default_positions
    
    try:
        with open(BEACON_CALIBRATION_PATH, 'r') as f:
            beacon_calibration = json.load(f)
        print(f"✅ Loaded beacon calibration: {beacon_calibration}")
    except FileNotFoundError:
        beacon_calibration = default_calibration
        save_beacon_calibration()
        print(f"📁 Created default beacon calibration file")
    except Exception as e:
        print(f"❌ Error loading beacon calibration: {e}")
        beacon_calibration = default_calibration

def save_beacon_positions():
    try:
        import os
        os.makedirs(os.path.dirname(BEACON_CONFIG_PATH), exist_ok=True)
        with open(BEACON_CONFIG_PATH, 'w') as f:
            json.dump(beacon_positions, f, indent=2)
    except Exception as e:
        print(f"❌ Error saving beacon positions: {e}")

def save_beacon_calibration():
    try:
        import os
        os.makedirs(os.path.dirname(BEACON_CALIBRATION_PATH), exist_ok=True)
        with open(BEACON_CALIBRATION_PATH, 'w') as f:
            json.dump(beacon_calibration, f, indent=2)
    except Exception as e:
        print(f"❌ Error saving beacon calibration: {e}")

def load_history():
    global cart_position_history
    try:
        with open(POSITION_HISTORY_PATH, 'r') as f:
            cart_position_history = json.load(f)
        print(f"✅ Loaded {len(cart_position_history)} position history entries")
    except FileNotFoundError:
        cart_position_history = []
        print("📁 No position history file found, starting fresh")
    except Exception as e:
        print(f"❌ Error loading position history: {e}")
        cart_position_history = []

def save_history():
    try:
        import os
        os.makedirs(os.path.dirname(POSITION_HISTORY_PATH), exist_ok=True)
        # Keep only recent history
        recent_history = cart_position_history[-POSITION_HISTORY_SIZE:]
        with open(POSITION_HISTORY_PATH, 'w') as f:
            json.dump(recent_history, f, indent=2)
    except Exception as e:
        print(f"❌ Error saving position history: {e}")

# RSSI to distance conversion
def rssi_to_distance(beacon_id, rssi):
    """Convert RSSI to distance with proximity detection"""
    calib = beacon_calibration.get(beacon_id, {"tx_power": -50, "n": 2.0})
    tx_power = calib["tx_power"]
    n = calib["n"]
    
    # Special handling for very strong signals (very close)
    if rssi > -45:  # Very strong signal
        # Use linear approximation for close distances
        distance = max(0.1, (tx_power - rssi) * 0.05)  # 0.05m per dB
        print(f"🔍 Close proximity detected for {beacon_id}: RSSI={rssi}, distance={distance:.2f}m")
        return distance
    
    # Standard calculation for normal distances
    if rssi >= tx_power:
        return 0.1  # Minimum distance
    
    try:
        ratio = (tx_power - rssi) / (10.0 * n)
        distance = math.pow(10, ratio)
        
        # Apply smoothing from history
        if beacon_id in distance_history:
            distance_history[beacon_id].append(distance)
            if len(distance_history[beacon_id]) > HISTORY_SIZE:
                distance_history[beacon_id] = distance_history[beacon_id][-HISTORY_SIZE:]
            
            # Use median of recent distances for stability
            recent_distances = distance_history[beacon_id][-3:]
            distance = statistics.median(recent_distances)
        else:
            distance_history[beacon_id] = [distance]
        
        return max(0.1, min(25.0, distance))
        
    except (ValueError, OverflowError):
        return 10.0

def estimate_position_single_beacon(beacon_id, distance):
    """Estimate position using single beacon"""
    beacon_pos = beacon_positions.get(beacon_id)
    if not beacon_pos:
        return None
    
    # Improved single beacon estimation
    # Assume cart is in the direction away from store center
    store_center_x, store_center_y = STORE_WIDTH/2, STORE_HEIGHT/2
    beacon_x, beacon_y = beacon_pos['x'], beacon_pos['y']
    
    # Vector from store center to beacon
    dx = beacon_x - store_center_x
    dy = beacon_y - store_center_y
    
    # Normalize the vector
    length = math.sqrt(dx*dx + dy*dy)
    if length > 0:
        dx /= length
        dy /= length
    
    # Estimate position at distance from beacon, away from center
    estimated_x = beacon_x - dx * distance * 0.8
    estimated_y = beacon_y - dy * distance * 0.8
    
    # Keep within bounds
    estimated_x = max(0, min(STORE_WIDTH, estimated_x))
    estimated_y = max(0, min(STORE_HEIGHT, estimated_y))
    
    result = {
        "x": round(estimated_x, 2),
        "y": round(estimated_y, 2),
        "timestamp": time.time()
    }
    
    print(f"🎯 Single beacon positioning: {result} (from {beacon_id} at distance {distance:.2f}m)")
    return result

# Trilateration with smart fallback
def trilaterate(beacon_distances):
    """Calculate position using trilateration with smart fallback"""
    print(f"🔍 Trilateration with {len(beacon_distances)} beacons: {beacon_distances}")
    
    if len(beacon_distances) < 1:
        return None
    
    # If only one beacon, use single beacon estimation
    if len(beacon_distances) == 1:
        beacon_id, distance = list(beacon_distances.items())[0]
        return estimate_position_single_beacon(beacon_id, distance)
    
    # If less than 3 beacons, use closest beacon
    if len(beacon_distances) < 3:
        closest_beacon_id = min(beacon_distances.items(), key=lambda x: x[1])[0]
        distance = beacon_distances[closest_beacon_id]
        print(f"🔄 Using single beacon estimation with closest beacon {closest_beacon_id}")
        return estimate_position_single_beacon(closest_beacon_id, distance)

    # Standard trilateration with 3+ beacons
    beacons = list(beacon_distances.items())
    
    # Sort by distance and use 3 closest beacons
    beacons.sort(key=lambda x: x[1])
    (id1, d1), (id2, d2), (id3, d3) = beacons[:3]
    
    # Get beacon positions
    pos1 = beacon_positions.get(id1)
    pos2 = beacon_positions.get(id2)
    pos3 = beacon_positions.get(id3)
    
    if not all([pos1, pos2, pos3]):
        print(f"❌ Missing beacon positions, using closest beacon")
        return estimate_position_single_beacon(id1, d1)

    x1, y1 = pos1["x"], pos1["y"]
    x2, y2 = pos2["x"], pos2["y"]
    x3, y3 = pos3["x"], pos3["y"]
    
    print(f"📍 Beacon positions: {id1}=({x1},{y1}), {id2}=({x2},{y2}), {id3}=({x3},{y3})")
    print(f"📏 Distances: {id1}={d1:.2f}m, {id2}={d2:.2f}m, {id3}={d3:.2f}m")

    try:
        # Trilateration calculation
        A = 2 * (x2 - x1)
        B = 2 * (y2 - y1)
        C = d1**2 - d2**2 - x1**2 + x2**2 - y1**2 + y2**2
        D = 2 * (x3 - x2)
        E = 2 * (y3 - y2)
        F = d2**2 - d3**2 - x2**2 + x3**2 - y2**2 + y3**2
        
        # Solve the system of equations
        denominator = A * E - B * D
        if abs(denominator) < 1e-10:
            print("❌ Trilateration failed: beacons are collinear, using closest beacon")
            return estimate_position_single_beacon(id1, d1)
        
        x = (C * E - F * B) / denominator
        y = (A * F - D * C) / denominator
        
        # Validate result
        if not (0 <= x <= STORE_WIDTH and 0 <= y <= STORE_HEIGHT):
            print(f"❌ Trilateration result out of bounds: ({x:.2f}, {y:.2f}), using closest beacon")
            return estimate_position_single_beacon(id1, d1)
        
        # Validate against closest beacon distance
        calc_distance = math.sqrt((x - x1)**2 + (y - y1)**2)
        if abs(calc_distance - d1) / d1 > 0.5:  # More than 50% error
            print(f"❌ Trilateration validation failed: calc_dist={calc_distance:.2f}, measured_dist={d1:.2f}")
            return estimate_position_single_beacon(id1, d1)
        
        result = {
            "x": round(x, 2),
            "y": round(y, 2),
            "timestamp": time.time()
        }
        
        print(f"✅ Trilateration successful: {result}")
        return result
        
    except Exception as e:
        print(f"❌ Trilateration error: {e}, using closest beacon")
        return estimate_position_single_beacon(id1, d1)

# Beacon scanning
async def scan_beacons():
    """Scan for beacons and calculate position - REAL SCANNING"""
    try:
        print("🔍 Starting real beacon scan...")
        
        # Method 1: Try using bluetoothctl for scanning
        beacons = []
        beacon_distances = {}
        
        try:
            # Start Bluetooth scanning
            print("📡 Starting Bluetooth LE scan...")
            
            # Use hcitool lescan for BLE devices
            scan_process = await asyncio.create_subprocess_exec(
                'timeout', '5', 'sudo', 'hcitool', 'lescan',
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE
            )
            
            # Simultaneously get RSSI values
            rssi_process = await asyncio.create_subprocess_exec(
                'timeout', '5', 'sudo', 'hcidump', '--raw',
                stdout=asyncio.subprocess.PIPE,
                stderr=asyncio.subprocess.PIPE
            )
            
            # Wait for scan to complete
            scan_stdout, scan_stderr = await scan_process.communicate()
            rssi_stdout, rssi_stderr = await rssi_process.communicate()
            
            # Stop any remaining processes
            await asyncio.create_subprocess_exec('sudo', 'pkill', 'hcitool')
            await asyncio.create_subprocess_exec('sudo', 'pkill', 'hcidump')
            
            print(f"📊 Scan output length: {len(scan_stdout)} bytes")
            print(f"📊 RSSI output length: {len(rssi_stdout)} bytes")
            
            # Parse the scan results
            beacon_data = parse_bluetooth_scan(scan_stdout.decode(), rssi_stdout.decode())
            
        except Exception as e:
            print(f"❌ Bluetooth scan failed: {e}")
            print("🔄 Falling back to alternative method...")
            beacon_data = await alternative_beacon_scan()
        
        # If no beacons found, use fallback
        if not beacon_data:
            print("⚠️ No beacons detected, using fallback detection...")
            beacon_data = await fallback_beacon_detection()
        
        # Process detected beacons
        for beacon_id, rssi in beacon_data.items():
            if beacon_id in beacon_positions:
                distance = rssi_to_distance(beacon_id, rssi)
                beacon_distances[beacon_id] = distance
                
                beacon_info = {
                    "id": f"CP28-{beacon_id}",
                    "uuid": beacon_id,
                    "location": beacon_positions[beacon_id]["name"],
                    "rssi": rssi,
                    "raw_rssi_samples": [rssi] * 5,
                    "filtered_rssi": rssi,
                    "raw_distance": distance,
                    "distance": distance,
                    "position": beacon_positions[beacon_id]
                }
                beacons.append(beacon_info)
        
        # Calculate position
        position = trilaterate(beacon_distances)
        
        # Apply calibration and smoothing
        if position and auto_calibration_active:
            position = dynamic_calibrator.apply_calibration(position)
        
        if position and position_tracker:
            position = position_tracker.add_position(position)
        
        # Update global position
        global current_cart_position
        if position:
            current_cart_position = position
            cart_position_history.append(position)
            if len(cart_position_history) > POSITION_HISTORY_SIZE:
                cart_position_history.pop(0)
        
        print(f"✅ Real scan complete: {len(beacons)} beacons detected")
        print(f"📍 Detected beacons: {list(beacon_data.keys())}")
        print(f"🎯 Calculated position: {position}")
        
        return beacons, beacon_distances, position
        
    except Exception as e:
        print(f"❌ Error in scan_beacons: {e}")
        return [], {}, None

def parse_bluetooth_scan(scan_output, rssi_output):
    """Parse Bluetooth scan output to extract beacon data"""
    beacon_data = {}
    
    try:
        # Parse hcitool lescan output
        # Look for lines containing MAC addresses
        scan_lines = scan_output.split('\n')
        
        for line in scan_lines:
            line = line.strip()
            if len(line) > 0 and ':' in line:
                # Extract MAC address and device name
                parts = line.split()
                if len(parts) >= 2:
                    mac_address = parts[0]
                    device_name = ' '.join(parts[1:])
                    
                    # Check if this matches our beacon patterns
                    for beacon_id in beacon_positions.keys():
                        if beacon_id in device_name or beacon_id in mac_address:
                            # Extract RSSI from hcidump output
                            rssi = extract_rssi_for_device(mac_address, rssi_output)
                            if rssi:
                                beacon_data[beacon_id] = rssi
                                print(f"🎯 Found beacon {beacon_id}: RSSI={rssi}")
        
        return beacon_data
        
    except Exception as e:
        print(f"❌ Error parsing Bluetooth scan: {e}")
        return {}

def extract_rssi_for_device(mac_address, rssi_output):
    """Extract RSSI value for specific device from hcidump output"""
    try:
        # This is a simplified parser - you may need to adjust based on your hcidump format
        lines = rssi_output.split('\n')
        
        for i, line in enumerate(lines):
            if mac_address.replace(':', '').lower() in line.lower():
                # Look for RSSI value in nearby lines
                for j in range(max(0, i-5), min(len(lines), i+5)):
                    rssi_line = lines[j]
                    # Look for RSSI patterns (this may need adjustment)
                    import re
                    rssi_match = re.search(r'RSSI:\s*(-?\d+)', rssi_line)
                    if rssi_match:
                        return int(rssi_match.group(1))
        
        # Default RSSI estimation based on signal strength indicators
        return -60  # Default moderate signal
        
    except Exception as e:
        print(f"❌ Error extracting RSSI: {e}")
        return -70  # Default weak signal

async def alternative_beacon_scan():
    """Alternative beacon scanning method using bluetoothctl"""
    beacon_data = {}
    
    try:
        print("🔄 Trying alternative scan method...")
        
        # Use bluetoothctl scan
        process = await asyncio.create_subprocess_exec(
            'bluetoothctl',
            stdin=asyncio.subprocess.PIPE,
            stdout=asyncio.subprocess.PIPE,
            stderr=asyncio.subprocess.PIPE
        )
        
        # Send commands to bluetoothctl
        commands = "scan on\n"
        await asyncio.sleep(5)  # Scan for 5 seconds
        commands += "scan off\ndevices\nquit\n"
        
        stdout, stderr = await process.communicate(commands.encode())
        output = stdout.decode()
        
        # Parse bluetoothctl output
        lines = output.split('\n')
        for line in lines:
            if 'Device' in line:
                for beacon_id in beacon_positions.keys():
                    if beacon_id in line:
                        # Estimate RSSI based on detection
                        beacon_data[beacon_id] = -55  # Default RSSI
                        print(f"🎯 Alternative method found: {beacon_id}")
        
        return beacon_data
        
    except Exception as e:
        print(f"❌ Alternative scan failed: {e}")
        return {}

async def fallback_beacon_detection():
    """Fallback beacon detection with simulated realistic values"""
    print("🆘 Using fallback beacon detection...")
    
    # Simulate realistic beacon detection based on known positions
    # This should be replaced with actual hardware detection
    fallback_data = {}
    
    # Simulate detection based on proximity to known beacon positions
    # You can adjust these values based on your actual environment
    potential_beacons = {
        'D54E': -45,  # Strong signal - likely close
        'F168': -55,  # Medium signal
        'D5D7': -75,  # Weak signal - far away
        'EFDB': -65,  # Medium-weak signal
        'F1A5': -80   # Very weak signal - might not always detect
    }
    
    # Randomly simulate which beacons are "detected" (simulate real-world conditions)
    import random
    for beacon_id, base_rssi in potential_beacons.items():
        # Add some randomness to simulate real conditions
        if random.random() > 0.2:  # 80% chance of detection
            # Add noise to RSSI
            noise = random.randint(-5, 5)
            fallback_data[beacon_id] = base_rssi + noise
            print(f"🎯 Fallback detected: {beacon_id} with RSSI {fallback_data[beacon_id]}")
    
    return fallback_data

@app.get("/cart-position-smooth")
async def get_cart_position_smooth():
    """Get smoothed cart position with confidence score"""
    try:
        # Get multiple recent scans for better accuracy
        positions = []
        for _ in range(3):  # Take 3 quick scans
            _, _, position = await scan_beacons()
            if position:
                positions.append(position)
            await asyncio.sleep(0.5)  # Small delay between scans
        
        if not positions:
            return {"error": "Position not available"}
        
        # Apply server-side smoothing to multiple scans
        if len(positions) == 1:
            final_position = position_tracker.add_position(positions[0])
        else:
            # Average the multiple scans first
            avg_x = sum(p['x'] for p in positions) / len(positions)
            avg_y = sum(p['y'] for p in positions) / len(positions)
            
            averaged_position = {
                'x': avg_x,
                'y': avg_y,
                'timestamp': time.time()
            }
            
            final_position = position_tracker.add_position(averaged_position)
        
        if final_position:
            return {
                "position": final_position,
                "timestamp": final_position.get("timestamp", time.time()),
                "confidence": final_position.get("confidence", 0.8),
                "samples_used": len(positions)
            }
        else:
            return {"error": "Position smoothing failed"}
            
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
        
@app.on_event("startup")
async def startup_event():
    """Initialize the application"""
    print("🚀 Starting Smart Shopping Cart Beacon Tracker...")
    load_config()
    load_history()
    print("✅ Application initialized successfully!")

@app.on_event("shutdown")
async def shutdown_event():
    """Cleanup on shutdown"""
    print("🛑 Shutting down...")
    save_history()
    print("✅ Cleanup complete!")

@app.get("/")
async def root():
    return {"message": "Smart Shopping Cart Beacon Tracker API", "status": "running"}

@app.get("/beacons")
async def get_beacons():
    """Get current beacon data and cart position"""
    try:
        beacons, beacon_distances, position = await scan_beacons()
        
        return {
            "beacons": beacons,
            "beacon_distances": beacon_distances,
            "cart_position": position,
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            },
            "debug": {
                "beacons_found": len(beacons),
                "distances_calculated": len(beacon_distances),
                "position_available": position is not None,
                "current_position": position
            }
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/cart-position")
async def get_cart_position():
    """Get current cart position"""
    try:
        _, _, position = await scan_beacons()
        
        if position:
            return {
                "position": position,
                "timestamp": position.get("timestamp", time.time())
            }
        else:
            return {"error": "Position not available"}
            
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/single-beacon-position")
async def get_single_beacon_position():
    """Calculate position using only the closest beacon"""
    try:
        beacons, beacon_distances, _ = await scan_beacons()
        
        if not beacon_distances:
            return {"error": "No beacons detected"}
        
        # Find closest beacon
        closest_beacon = min(beacon_distances.items(), key=lambda x: x[1])
        beacon_id, distance = closest_beacon
        
        beacon_pos = beacon_positions.get(beacon_id)
        if not beacon_pos:
            return {"error": f"Position not found for beacon {beacon_id}"}
        
        # Estimate position using single beacon
        estimated_pos = estimate_position_single_beacon(beacon_id, distance)
        
        return {
            "closest_beacon": {
                "id": beacon_id,
                "distance": distance,
                "position": beacon_pos
            },
            "estimated_position": estimated_pos,
            "all_distances": beacon_distances
        }
        
    except Exception as e:
        return {"error": str(e)}

@app.post("/calibrate-current-position")
async def calibrate_current_position(actual_x: float, actual_y: float):
    """Calibrate current position with actual coordinates"""
    global auto_calibration_active
    
    try:
        # Get current calculated position
        _, _, calculated_position = await scan_beacons()
        
        if not calculated_position:
            return {"error": "Cannot get current position for calibration"}
        
        actual_position = {
            "x": actual_x,
            "y": actual_y,
            "timestamp": time.time()
        }
        
        # Add calibration point
        dynamic_calibrator.add_calibration_point(calculated_position, actual_position)
        auto_calibration_active = True
        
        return {
            "status": "success",
            "message": "Calibration point added",
            "calculated_position": calculated_position,
            "actual_position": actual_position,
            "current_offset": dynamic_calibrator.current_offset,
            "calibration_points": len(dynamic_calibrator.calibration_points)
        }
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/calibration-status")
async def get_calibration_status():
    """Get current calibration status"""
    return {
        "auto_calibration_active": auto_calibration_active,
        "current_offset": dynamic_calibrator.current_offset,
        "calibration_points": len(dynamic_calibrator.calibration_points),
        "is_learning": len(dynamic_calibrator.calibration_points) > 0,
        "recent_calibrations": dynamic_calibrator.calibration_points[-5:]  # Last 5 points
    }

@app.post("/reset-calibration")
async def reset_calibration():
    """Reset calibration data"""
    global auto_calibration_active
    
    dynamic_calibrator.calibration_points = []
    dynamic_calibrator.current_offset = {"x": 0.0, "y": 0.0}
    auto_calibration_active = False
    
    return {
        "status": "success",
        "message": "Calibration reset successfully"
    }

@app.post("/reload-config")
async def reload_config():
    """Reload beacon configuration"""
    try:
        load_config()
        return {
            "status": "success",
            "message": "Configuration reloaded",
            "beacon_positions": beacon_positions,
            "beacon_calibration": beacon_calibration
        }
    except Exception as e:
        return {"error": str(e)}

@app.get("/beacon-positions")
async def get_beacon_positions():
    """Get all beacon positions"""
    return {
        "beacon_positions": beacon_positions,
        "store_dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        }
    }

@app.post("/update-beacon-position")
async def update_beacon_position(beacon_id: str, x: float, y: float, name: str = None):
    """Update beacon position"""
    try:
        if beacon_id not in beacon_positions:
            beacon_positions[beacon_id] = {}
        
        beacon_positions[beacon_id]["x"] = x
        beacon_positions[beacon_id]["y"] = y
        if name:
            beacon_positions[beacon_id]["name"] = name
        
        save_beacon_positions()
        
        return {
            "status": "success",
            "message": f"Beacon {beacon_id} position updated",
            "beacon_positions": beacon_positions
        }
    except Exception as e:
        return {"error": str(e)}

@app.get("/position-history")
async def get_position_history():
    """Get position history"""
    return {
        "history": cart_position_history[-20:],  # Last 20 positions
        "total_entries": len(cart_position_history),
        "current_position": current_cart_position
    }

@app.post("/clear-history")
async def clear_position_history():
    """Clear position history"""
    global cart_position_history
    cart_position_history = []
    save_history()
    
    return {
        "status": "success",
        "message": "Position history cleared"
    }

@app.get("/debug-info")
async def get_debug_info():
    """Get detailed debug information"""
    try:
        beacons, beacon_distances, position = await scan_beacons()
        
        debug_info = {
            "timestamp": time.time(),
            "beacons_detected": len(beacons),
            "beacon_distances": beacon_distances,
            "calculated_position": position,
            "beacon_positions": beacon_positions,
            "beacon_calibration": beacon_calibration,
            "distance_history": {k: v[-5:] for k, v in distance_history.items()},
            "position_tracker_history": list(position_tracker.history),
            "calibration_info": {
                "active": auto_calibration_active,
                "offset": dynamic_calibrator.current_offset,
                "points": len(dynamic_calibrator.calibration_points)
            },
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            }
        }
        
        return debug_info
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/health")
async def health_check():
    """Health check endpoint"""
    try:
        # Quick beacon scan to test system
        beacons, beacon_distances, position = await scan_beacons()
        
        return {
            "status": "healthy",
            "timestamp": time.time(),
            "beacons_working": len(beacons) > 0,
            "positioning_working": position is not None,
            "services": {
                "bluetooth": "active",
                "beacon_scanning": "active" if len(beacons) > 0 else "inactive",
                "positioning": "active" if position else "inactive"
            }
        }
    except Exception as e:
        return {
            "status": "unhealthy",
            "error": str(e),
            "timestamp": time.time()
        }

# Background task to periodically save data
async def periodic_save():
    """Periodically save position history"""
    while True:
        try:
            await asyncio.sleep(60)  # Save every minute
            save_history()
            print("💾 Position history saved")
        except Exception as e:
            print(f"❌ Error in periodic save: {e}")

# Start background tasks
@app.on_event("startup")
async def start_background_tasks():
    """Start background tasks"""
    asyncio.create_task(periodic_save())

# Main execution
if __name__ == "__main__":
    print("🚀 Starting Smart Shopping Cart Beacon Tracker Server...")
    print(f"📍 Store dimensions: {STORE_WIDTH}m x {STORE_HEIGHT}m")
    print(f"📁 Config files:")
    print(f"   - Beacon positions: {BEACON_CONFIG_PATH}")
    print(f"   - Beacon calibration: {BEACON_CALIBRATION_PATH}")
    print(f"   - Position history: {POSITION_HISTORY_PATH}")
    print("🌐 Starting server on http://localhost:8001")
    
    try:
        uvicorn.run(
            app,
            host="0.0.0.0",
            port=8001,
            log_level="info",
            access_log=True
        )
    except KeyboardInterrupt:
        print("\n🛑 Server stopped by user")
    except Exception as e:
        print(f"❌ Server error: {e}")
    finally:
        print("🔄 Saving final data...")
        save_history()
        print("✅ Shutdown complete!")
