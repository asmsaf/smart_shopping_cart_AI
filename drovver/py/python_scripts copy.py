import asyncio
from bleak import BleakScanner
from fastapi import FastAPI
import uvicorn
from fastapi.middleware.cors import CORSMiddleware
import statistics
import json
from pathlib import Path
import time
from collections import defaultdict
from pymodbus.client import ModbusSerialClient as ModbusClient
import struct


app = FastAPI()

# Configure CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# load cell
# Modbus client setup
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


# Beacon configuration paths
BEACON_CONFIG_PATH = "/home/asmsaf/drovver/json/beacon_positions.json"
BEACON_CALIBRATION_PATH = "/home/asmsaf/drovver/json/beacon_calibration.json"
RSSI_HISTORY_PATH = "/home/asmsaf/drovver/json/rssi_history.json"

# RSSI smoothing parameters - EXTREME STABILIZATION
HISTORY_SIZE = 30  # Much larger history for more stability
OUTLIER_PERCENTILE = 20  # Remove bottom and top percentile readings
SCANNING_SAMPLES = 15  # Collect more samples per scan
MIN_SAMPLES_REQUIRED = 5  # Minimum samples needed for a valid reading
MAX_DISTANCE_CHANGE = 2.0  # Maximum allowed distance change in meters between readings
DISTANCE_CHANGE_COEFFICIENT = 0.2  # How much to trust new distance readings vs history

# Store historical RSSI and distance readings
rssi_history = defaultdict(list)
distance_history = defaultdict(list)

def load_config():
    """Load beacon configuration and calibration data"""
    try:
        with open(BEACON_CONFIG_PATH) as f:
            beacon_positions = json.load(f)
    except FileNotFoundError:
        print(f"Warning: Beacon positions not found at {BEACON_CONFIG_PATH}")
        beacon_positions = {
            "D54E": {"x": 195.5, "y": 1.0, "name": "Entrance"},
            "D5D7": {"x": 1.0, "y": 7.0, "name": "Produce Section"}
        }
        
    try:
        with open(BEACON_CALIBRATION_PATH) as f:
            beacon_calibration = json.load(f)
    except FileNotFoundError:
        print(f"Warning: Beacon calibration not found at {BEACON_CALIBRATION_PATH}")
        beacon_calibration = {
            "D54E": {"tx_power": -45, "n": 2.0},
            "D5D7": {"tx_power": -45, "n": 3.0}
        }
        
    # Load RSSI history if available
    try:
        with open(RSSI_HISTORY_PATH) as f:
            data = json.load(f)
            global rssi_history, distance_history
            rssi_history = defaultdict(list, data.get("rssi", {}))
            distance_history = defaultdict(list, data.get("distance", {}))
    except (FileNotFoundError, json.JSONDecodeError):
        print(f"No valid RSSI history found at {RSSI_HISTORY_PATH}, starting fresh")
    
    return beacon_positions, beacon_calibration

def save_history():
    """Save RSSI history to file"""
    with open(RSSI_HISTORY_PATH, 'w') as f:
        json.dump({
            "rssi": dict(rssi_history),
            "distance": dict(distance_history)
        }, f)

beacon_positions, beacon_calibration = load_config()

def remove_outliers(values):
    """Remove outlier values using percentile method"""
    if len(values) < 4:  # Not enough data to filter effectively
        return values
        
    values = sorted(values)
    cut_size = max(1, int(len(values) * OUTLIER_PERCENTILE / 100))
    return values[cut_size:-cut_size] if cut_size > 0 else values

def update_rssi_history(beacon_id, rssi_value):
    """Update RSSI history with new value"""
    rssi_history[beacon_id].append(rssi_value)
    
    # Keep history at specified size
    if len(rssi_history[beacon_id]) > HISTORY_SIZE:
        rssi_history[beacon_id] = rssi_history[beacon_id][-HISTORY_SIZE:]
    
    # Return stabilized value
    if len(rssi_history[beacon_id]) >= 3:
        filtered_values = remove_outliers(rssi_history[beacon_id])
        return statistics.median(filtered_values)
    else:
        return rssi_value

def update_distance_history(beacon_id, new_distance):
    """Update and stabilize distance measurements"""
    # If this is our first reading or distance is too small, just use it
    if not distance_history[beacon_id] or new_distance < 1.0:
        stabilized_distance = new_distance
    else:
        # Get previous stable distance
        prev_distance = distance_history[beacon_id][-1]
        
        # Calculate delta and limit it
        delta = new_distance - prev_distance
        if abs(delta) > MAX_DISTANCE_CHANGE:
            # Limit the change to maximum allowed
            delta = MAX_DISTANCE_CHANGE if delta > 0 else -MAX_DISTANCE_CHANGE
        
        # Apply limited change
        stabilized_distance = prev_distance + (delta * DISTANCE_CHANGE_COEFFICIENT)
    
    # Update history
    distance_history[beacon_id].append(stabilized_distance)
    
    # Keep history at specified size
    if len(distance_history[beacon_id]) > HISTORY_SIZE:
        distance_history[beacon_id] = distance_history[beacon_id][-HISTORY_SIZE:]
    
    return stabilized_distance

def rssi_to_distance(beacon_id, rssi):
    """Convert RSSI to distance in meters"""
    config = beacon_calibration.get(beacon_id, {"tx_power": -45, "n": 2.5})
    
    # Using the path loss model for distance calculation
    raw_distance = 10 ** ((config["tx_power"] - rssi) / (10 * config["n"]))
    
    # Cap unreasonable values
    if raw_distance > 50:  # Cap maximum distance
        raw_distance = 50
    elif raw_distance < 0.1:  # Cap minimum distance
        raw_distance = 0.1
        
    return raw_distance

async def collect_samples():
    """Collect multiple samples of beacon RSSI readings"""
    all_samples = defaultdict(list)
    
    # Collect multiple samples
    for _ in range(SCANNING_SAMPLES):
        devices = await BleakScanner.discover(timeout=0.5)
        
        for d in devices:
            if d.name and d.name.startswith("CP28"):
                parts = d.name.split("-")
                if len(parts) >= 2:
                    uuid = parts[1].strip()
                    if d.rssi is not None and d.rssi < 0:  # Valid RSSI should be negative
                        all_samples[d.name].append(d.rssi)
        
        # Small delay between samples
        await asyncio.sleep(0.1)
    
    return all_samples

async def scan_beacons():
    """Scan for nearby beacons and return processed data"""
    beacon_samples = await collect_samples()
    beacons = []
    
    for beacon_id, rssi_samples in beacon_samples.items():
        if len(rssi_samples) >= MIN_SAMPLES_REQUIRED:
            parts = beacon_id.split("-")
            uuid = parts[1].strip()
            location = parts[2].strip() if len(parts) >= 3 else "Unknown"
            
            # Remove extreme outliers
            filtered_samples = remove_outliers(rssi_samples)
            
            # Use median as it's more robust to outliers
            median_rssi = statistics.median(filtered_samples)
            
            # Apply historical stabilization
            stabilized_rssi = update_rssi_history(uuid, median_rssi)
            
            # Calculate raw distance
            raw_distance = rssi_to_distance(uuid, stabilized_rssi)
            
            # Apply distance stabilization
            stabilized_distance = update_distance_history(uuid, raw_distance)
            
            beacons.append({
                "id": beacon_id,
                "uuid": uuid,
                "location": location,
                "rssi": round(stabilized_rssi, 1),
                "raw_rssi_samples": rssi_samples,
                "filtered_rssi": median_rssi,
                "raw_distance": round(raw_distance, 2),
                "distance": round(stabilized_distance, 2),
                "position": beacon_positions.get(uuid, {"x": 0, "y": 0, "name": "Unknown"})
            })
    
    # Save updated history
    save_history()
    
    return beacons

@app.get("/beacons")
async def get_beacons():
    """API endpoint to get beacon data"""
    try:
        beacons = await scan_beacons()
        return {"beacons": beacons}
    except Exception as e:
        return {"error": str(e), "beacons": []}

@app.get("/reload-config")
async def reload_config():
    """API endpoint to reload configuration"""
    global beacon_positions, beacon_calibration
    beacon_positions, beacon_calibration = load_config()
    return {"status": "success"}

@app.get("/reset-history")
async def reset_history():
    """Reset the RSSI and distance history data"""
    global rssi_history, distance_history
    rssi_history = defaultdict(list)
    distance_history = defaultdict(list)
    save_history()
    return {"status": "History reset"}

@app.get("/calibrate/{beacon_id}")
async def calibrate_beacon(beacon_id: str, distance: float = 1.0):
    """
    Calibrate a specific beacon at a known distance
    Example: /calibrate/D54E?distance=1.0
    """
    # Collect samples for this specific beacon
    all_samples = await collect_samples()
    
    # Find the matching beacon
    matching_beacons = [bid for bid in all_samples.keys() if beacon_id in bid]
    
    if not matching_beacons:
        return {"error": f"Beacon {beacon_id} not found"}
    
    bid = matching_beacons[0]
    rssi_samples = all_samples[bid]
    
    if len(rssi_samples) < MIN_SAMPLES_REQUIRED:
        return {"error": f"Not enough samples ({len(rssi_samples)}) for calibration"}
    
    # Remove outliers and get median
    filtered_samples = remove_outliers(rssi_samples)
    median_rssi = statistics.median(filtered_samples)
    
    # Calculate tx_power based on the known distance
    if distance <= 0:
        return {"error": "Distance must be greater than 0"}
    
    # Default path loss exponent
    n = 2.0
    if beacon_id in beacon_calibration:
        n = beacon_calibration[beacon_id].get("n", 2.0)
    
    # Calculate tx_power: RSSI = tx_power - 10 * n * log10(distance)
    tx_power = median_rssi + 10 * n * (math.log10(distance))
    
    # Update calibration
    if beacon_id not in beacon_calibration:
        beacon_calibration[beacon_id] = {}
    
    beacon_calibration[beacon_id]["tx_power"] = tx_power
    
    # Save calibration
    with open(BEACON_CALIBRATION_PATH, 'w') as f:
        json.dump(beacon_calibration, f)
    
    return {
        "status": "success",
        "beacon_id": beacon_id,
        "tx_power": tx_power,
        "n": n,
        "samples": len(rssi_samples),
        "median_rssi": median_rssi
    }

def run_server():
    """Run the FastAPI server"""
    print("Starting beacon scanner server with extreme stabilization...")
    uvicorn.run(app, host="0.0.0.0", port=8001, log_level="info")

if __name__ == "__main__":
    # Create required directories if they don't exist
    Path("/home/asmsaf/drovver/json").mkdir(parents=True, exist_ok=True)
    
    # Run the server
    run_server()
