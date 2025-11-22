import asyncio
from bleak import BleakScanner
from fastapi import FastAPI
import uvicorn
from fastapi.middleware.cors import CORSMiddleware
import statistics
import json
from pathlib import Path
import time
import math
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

# Beacon configuration paths
BEACON_CONFIG_PATH = "/home/asmsaf/drovver/json/beacon_positions.json"
BEACON_CALIBRATION_PATH = "/home/asmsaf/drovver/json/beacon_calibration.json"
RSSI_HISTORY_PATH = "/home/asmsaf/drovver/json/rssi_history.json"
CART_POSITION_PATH = "/home/asmsaf/drovver/json/cart_position.json"

# Store dimensions
STORE_WIDTH = 20.0  # Increased to accommodate your cart at x=19
STORE_HEIGHT = 12.0  # meters

# RSSI smoothing parameters
HISTORY_SIZE = 20
OUTLIER_PERCENTILE = 15
SCANNING_SAMPLES = 10
MIN_SAMPLES_REQUIRED = 2  # Reduced from 3 to 2
MIN_BEACONS_FOR_POSITION = 1  # Reduced from 3 to 1 for testing

# Position smoothing parameters
POSITION_HISTORY_SIZE = 10
MAX_POSITION_JUMP = 5.0  # Increased from 3.0 to allow larger movements
POSITION_SMOOTHING_FACTOR = 0.7  # Increased from 0.3 to trust new positions more

# Store historical data
rssi_history = defaultdict(list)
distance_history = defaultdict(list)
cart_position_history = []
current_cart_position = {"x": 19.0, "y": 0.5, "timestamp": time.time()}  # Set to your actual position

def load_config():
    """Load beacon configuration and calibration data"""
    try:
        with open(BEACON_CONFIG_PATH) as f:
            beacon_positions = json.load(f)
    except FileNotFoundError:
        print(f"Warning: Beacon positions not found at {BEACON_CONFIG_PATH}")
        beacon_positions = {
            "D54E": {"x": 19.0, "y": 1.0, "name": "Sleep1"},
            "D5D7": {"x": 1.0, "y": 7.0, "name": "living1"},
            "EFDB": {"x": 8.0, "y": 1.0, "name": "living2"},
            "F168": {"x": 18.0, "y": 12.0, "name": "Sleep2"},
            "F1A5": {"x": 5.0, "y": 11.0, "name": "Kitchen"}
        }
        # Save default config
        Path(BEACON_CONFIG_PATH).parent.mkdir(parents=True, exist_ok=True)
        with open(BEACON_CONFIG_PATH, 'w') as f:
            json.dump(beacon_positions, f, indent=2)

    try:
        with open(BEACON_CALIBRATION_PATH) as f:
            beacon_calibration = json.load(f)
    except FileNotFoundError:
        print(f"Warning: Beacon calibration not found at {BEACON_CALIBRATION_PATH}")
        beacon_calibration = {
            "D54E": {"tx_power": -45, "n": 2.0},
            "D5D7": {"tx_power": -45, "n": 2.5},
            "EFDB": {"tx_power": -45, "n": 2.0},
            "F168": {"tx_power": -45, "n": 2.5},
            "F1A5": {"tx_power": -45, "n": 2.0}
        }
        with open(BEACON_CALIBRATION_PATH, 'w') as f:
            json.dump(beacon_calibration, f, indent=2)

    # Load RSSI history
    try:
        with open(RSSI_HISTORY_PATH) as f:
            data = json.load(f)
        global rssi_history, distance_history
        rssi_history = defaultdict(list, data.get("rssi", {}))
        distance_history = defaultdict(list, data.get("distance", {}))
    except (FileNotFoundError, json.JSONDecodeError):
        print(f"No valid RSSI history found, starting fresh")

    # Load cart position history
    try:
        with open(CART_POSITION_PATH) as f:
            data = json.load(f)
        global cart_position_history, current_cart_position
        cart_position_history = data.get("history", [])
        if data.get("current"):
            current_cart_position = data.get("current")
    except (FileNotFoundError, json.JSONDecodeError):
        print(f"No cart position history found, starting fresh")

    return beacon_positions, beacon_calibration

def save_history():
    """Save all history data to files"""
    try:
        # Save RSSI history
        with open(RSSI_HISTORY_PATH, 'w') as f:
            json.dump({
                "rssi": dict(rssi_history),
                "distance": dict(distance_history)
            }, f)
        
        # Save cart position history
        with open(CART_POSITION_PATH, 'w') as f:
            json.dump({
                "current": current_cart_position,
                "history": cart_position_history[-100:]  # Keep last 100 positions
            }, f)
    except Exception as e:
        print(f"Error saving history: {e}")

beacon_positions, beacon_calibration = load_config()

def remove_outliers(values):
    """Remove outlier values using percentile method"""
    if len(values) < 4:
        return values
    values = sorted(values)
    cut_size = max(1, int(len(values) * OUTLIER_PERCENTILE / 100))
    return values[cut_size:-cut_size] if cut_size > 0 else values

def update_rssi_history(beacon_id, rssi_value):
    """Update RSSI history with new value"""
    rssi_history[beacon_id].append(rssi_value)
    if len(rssi_history[beacon_id]) > HISTORY_SIZE:
        rssi_history[beacon_id] = rssi_history[beacon_id][-HISTORY_SIZE:]
    
    if len(rssi_history[beacon_id]) >= 3:
        filtered_values = remove_outliers(rssi_history[beacon_id])
        return statistics.median(filtered_values)
    else:
        return rssi_value

def rssi_to_distance(beacon_id, rssi):
    """Convert RSSI to distance in meters"""
    config = beacon_calibration.get(beacon_id, {"tx_power": -45, "n": 2.5})
    raw_distance = 10 ** ((config["tx_power"] - rssi) / (10 * config["n"]))
    
    # Cap unreasonable values
    if raw_distance > 30:
        raw_distance = 30
    elif raw_distance < 0.1:
        raw_distance = 0.1
    
    return raw_distance

def estimate_position_single_beacon(beacon_id, distance):
    """Estimate position using single beacon (fallback method)"""
    beacon_pos = beacon_positions.get(beacon_id)
    if not beacon_pos:
        return None
    
    # Simple estimation: place cart at beacon position with some offset based on distance
    # This is rough but better than (0,0)
    offset_x = min(distance * 0.5, 2.0)  # Max 2m offset
    offset_y = min(distance * 0.3, 1.0)  # Max 1m offset
    
    estimated_x = beacon_pos["x"] + offset_x
    estimated_y = beacon_pos["y"] + offset_y
    
    # Keep within store bounds
    estimated_x = max(0, min(STORE_WIDTH, estimated_x))
    estimated_y = max(0, min(STORE_HEIGHT, estimated_y))
    
    return {"x": round(estimated_x, 2), "y": round(estimated_y, 2)}

def trilaterate(beacon_distances):
    """Calculate position using trilateration from beacon distances"""
    print(f"🔍 Trilateration with {len(beacon_distances)} beacons: {beacon_distances}")
    
    if len(beacon_distances) < 3:
        print(f"⚠️ Not enough beacons for trilateration ({len(beacon_distances)} < 3)")
        # Use single beacon estimation as fallback
        if len(beacon_distances) >= 1:
            beacon_id, distance = list(beacon_distances.items())[0]
            print(f"🔄 Using single beacon estimation with {beacon_id} at {distance}m")
            return estimate_position_single_beacon(beacon_id, distance)
        return None

    # Convert to list for easier handling
    beacons = list(beacon_distances.items())
    
    # Use first three beacons for trilateration
    (id1, d1), (id2, d2), (id3, d3) = beacons[:3]
    
    # Get beacon positions
    pos1 = beacon_positions.get(id1)
    pos2 = beacon_positions.get(id2)
    pos3 = beacon_positions.get(id3)
    
    if not all([pos1, pos2, pos3]):
        print(f"❌ Missing beacon positions: {id1}={pos1}, {id2}={pos2}, {id3}={pos3}")
        return None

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
            print(f"❌ Trilateration failed: denominator too small ({denominator})")
            return None

        x = (C * E - F * B) / denominator
        y = (A * F - D * C) / denominator

        print(f"🎯 Raw trilateration result: ({x:.2f}, {y:.2f})")

        # Constrain to store boundaries
        x = max(0, min(STORE_WIDTH, x))
        y = max(0, min(STORE_HEIGHT, y))
        
        result = {"x": round(x, 2), "y": round(y, 2)}
        print(f"✅ Final trilateration result: {result}")
        return result

    except (ZeroDivisionError, ValueError) as e:
        print(f"❌ Trilateration calculation error: {e}")
        return None

def smooth_position(new_position):
    """Apply smoothing to position changes"""
    global current_cart_position, cart_position_history
    
    if not new_position:
        print("⚠️ No new position to smooth")
        return current_cart_position

    print(f"🔄 Smoothing position: {new_position} (current: {current_cart_position})")

    # If this is our first position, use it directly
    if not current_cart_position:
        current_cart_position = {
            "x": new_position["x"],
            "y": new_position["y"],
            "timestamp": time.time()
        }
        print(f"✅ First position set: {current_cart_position}")
        return current_cart_position

    # Calculate distance from current position
    dx = new_position["x"] - current_cart_position["x"]
    dy = new_position["y"] - current_cart_position["y"]
    distance_change = math.sqrt(dx**2 + dy**2)
    
    print(f"📏 Position change: dx={dx:.2f}, dy={dy:.2f}, distance={distance_change:.2f}m")

    # If change is too large, limit it
    if distance_change > MAX_POSITION_JUMP:
        print(f"⚠️ Large position jump detected ({distance_change:.2f}m > {MAX_POSITION_JUMP}m), limiting movement")
        # Limit the movement
        scale = MAX_POSITION_JUMP / distance_change
        dx *= scale
        dy *= scale
        print(f"🔧 Scaled movement: dx={dx:.2f}, dy={dy:.2f}")

    # Apply smoothing
    smoothed_x = current_cart_position["x"] + (dx * POSITION_SMOOTHING_FACTOR)
    smoothed_y = current_cart_position["y"] + (dy * POSITION_SMOOTHING_FACTOR)

    # Update current position
    current_cart_position = {
        "x": round(smoothed_x, 2),
        "y": round(smoothed_y, 2),
        "timestamp": time.time()
    }
    
    print(f"✅ Smoothed position: {current_cart_position}")

    # Add to history
    cart_position_history.append(current_cart_position.copy())
    if len(cart_position_history) > POSITION_HISTORY_SIZE:
        cart_position_history = cart_position_history[-POSITION_HISTORY_SIZE:]

    return current_cart_position

async def collect_samples():
    """Collect multiple samples of beacon RSSI readings"""
    print(f"🔍 Starting beacon scan ({SCANNING_SAMPLES} samples)...")
    all_samples = defaultdict(list)
    
    for sample_num in range(SCANNING_SAMPLES):
        print(f"📡 Scan {sample_num + 1}/{SCANNING_SAMPLES}")
        try:
            devices = await BleakScanner.discover(timeout=1.0)
            found_beacons = 0
            
            for d in devices:
                if d.name and d.name.startswith("CP28"):
                    parts = d.name.split("-")
                    if len(parts) >= 2:
                        uuid = parts[1].strip()
                        if d.rssi is not None and d.rssi < 0:
                            all_samples[uuid].append(d.rssi)
                            found_beacons += 1
                            print(f"  📍 Found {d.name}: RSSI={d.rssi}")
            
            print(f"  ✅ Found {found_beacons} beacons in this scan")
            await asyncio.sleep(0.1)
            
        except Exception as e:
            print(f"  ❌ Scan error: {e}")
            continue
    
    print(f"🎯 Total samples collected: {dict(all_samples)}")
    return all_samples

async def scan_beacons():
    """Scan for nearby beacons and return processed data"""
    print("=" * 50)
    print("🚀 Starting beacon scan...")
    
    beacon_samples = await collect_samples()
    beacons = []
    beacon_distances = {}
    
    print(f"📊 Processing {len(beacon_samples)} beacon types...")
    
    for uuid, rssi_samples in beacon_samples.items():
        print(f"🔧 Processing beacon {uuid}: {len(rssi_samples)} samples")
        
        if len(rssi_samples) >= MIN_SAMPLES_REQUIRED:
            # Remove extreme outliers
            filtered_samples = remove_outliers(rssi_samples)
            median_rssi = statistics.median(filtered_samples)
            
            print(f"  📈 Raw samples: {rssi_samples}")
            print(f"  🔍 Filtered: {filtered_samples}")
            print(f"  📊 Median RSSI: {median_rssi}")

            # Apply historical stabilization
            stabilized_rssi = update_rssi_history(uuid, median_rssi)
            print(f"  🎯 Stabilized RSSI: {stabilized_rssi}")

            # Calculate distance
            distance = rssi_to_distance(uuid, stabilized_rssi)
            beacon_distances[uuid] = distance
            print(f"  📏 Distance: {distance:.2f}m")

            # Get beacon info
            position = beacon_positions.get(uuid, {"x": 0, "y": 0, "name": "Unknown"})
            
            beacons.append({
                "id": f"CP28-{uuid}",
                "uuid": uuid,
                "location": position.get("name", "Unknown"),
                "rssi": round(stabilized_rssi, 1),
                "raw_rssi_samples": rssi_samples,
                "filtered_rssi": round(median_rssi, 1),
                "raw_distance": round(rssi_to_distance(uuid, median_rssi), 2),
                "distance": round(distance, 2),
                "position": position
            })
        else:
            print(f"  ⚠️ Not enough samples for {uuid}: {len(rssi_samples)} < {MIN_SAMPLES_REQUIRED}")

    print(f"✅ Processed beacons: {len(beacons)}")
    print(f"📏 Beacon distances: {beacon_distances}")

    # Calculate cart position using trilateration
    cart_position = None
    if len(beacon_distances) >= MIN_BEACONS_FOR_POSITION:
        print(f"🎯 Attempting position calculation with {len(beacon_distances)} beacons...")
        calculated_position = trilaterate(beacon_distances)
        if calculated_position:
            cart_position = smooth_position(calculated_position)
            print(f"🎉 Final cart position: {cart_position}")
            # Save updated history
            save_history()
        else:
            print("❌ Trilateration failed")
    else:
        print(f"⚠️ Not enough beacons for positioning: {len(beacon_distances)} < {MIN_BEACONS_FOR_POSITION}")
        # Return current position as fallback
        cart_position = current_cart_position

    print("=" * 50)
    return beacons, beacon_distances, cart_position

@app.get("/beacons")
async def get_beacons():
    """API endpoint to get beacon data"""
    try:
        beacons, beacon_distances, cart_position = await scan_beacons()
        
        response = {
            "beacons": beacons,
            "beacon_distances": beacon_distances,
            "cart_position": cart_position,
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            },
            "debug": {
                "beacons_found": len(beacons),
                "distances_calculated": len(beacon_distances),
                "position_available": cart_position is not None,
                "current_position": current_cart_position
            }
        }
        
        print(f"📤 API Response: {response}")
        return response
        
    except Exception as e:
        print(f"❌ API Error: {e}")
        return {
            "error": str(e), 
            "beacons": [],
            "cart_position": current_cart_position
        }

@app.get("/cart-position")
async def get_cart_position():
    """API endpoint to get current cart position"""
    try:
        beacons, beacon_distances, cart_position = await scan_beacons()
        
        response = {
            "position": cart_position,
            "beacon_count": len(beacon_distances),
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            },
            "timestamp": time.time(),
            "debug": {
                "beacons_detected": list(beacon_distances.keys()),
                "distances": beacon_distances,
                "fallback_position": current_cart_position
            }
        }
        
        print(f"📤 Cart Position API Response: {response}")
        return response
        
    except Exception as e:
        print(f"❌ Cart Position API Error: {e}")
        return {
            "error": str(e), 
            "position": current_cart_position,
            "beacon_count": 0
        }

@app.get("/cart-tracking")
async def get_cart_tracking():
    """API endpoint for real-time cart tracking with history"""
    try:
        beacons, beacon_distances, cart_position = await scan_beacons()
        
        return {
            "current_position": cart_position,
            "position_history": cart_position_history[-10:],  # Last 10 positions
            "beacons": beacons,
            "beacon_distances": beacon_distances,
            "store_map": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT,
                "beacon_positions": beacon_positions
            },
            "tracking_quality": {
                "beacons_detected": len(beacon_distances),
                "min_required": MIN_BEACONS_FOR_POSITION,
                "position_available": cart_position is not None
            },
            "timestamp": time.time()
        }
    except Exception as e:
        print(f"❌ Cart Tracking API Error: {e}")
        return {"error": str(e)}

@app.get("/store-map")
async def get_store_map():
    """API endpoint to get store layout and beacon positions"""
    return {
        "store_dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        },
        "beacon_positions": beacon_positions,
        "current_cart_position": current_cart_position
    }

@app.post("/update-beacon-position/{beacon_id}")
async def update_beacon_position(beacon_id: str, x: float, y: float, name: str = None):
    """Update beacon position in the store"""
    global beacon_positions
    
    # Validate coordinates
    if not (0 <= x <= STORE_WIDTH and 0 <= y <= STORE_HEIGHT):
        return {"error": f"Coordinates must be within store bounds (0-{STORE_WIDTH}, 0-{STORE_HEIGHT})"}
    
    if beacon_id not in beacon_positions:
        beacon_positions[beacon_id] = {}
    
    beacon_positions[beacon_id]["x"] = x
    beacon_positions[beacon_id]["y"] = y
    if name:
        beacon_positions[beacon_id]["name"] = name
    
    # Save updated positions
    with open(BEACON_CONFIG_PATH, 'w') as f:
        json.dump(beacon_positions, f, indent=2)
    
    return {"status": "success", "beacon_id": beacon_id, "position": beacon_positions[beacon_id]}

@app.get("/reload-config")
async def reload_config():
    """API endpoint to reload configuration"""
    global beacon_positions, beacon_calibration
    beacon_positions, beacon_calibration = load_config()
    return {"status": "success", "message": "Configuration reloaded"}

@app.get("/reset-history")
async def reset_history():
    """Reset the RSSI and distance history data"""
    global rssi_history, distance_history, cart_position_history, current_cart_position
    
    rssi_history = defaultdict(list)
    distance_history = defaultdict(list)
    cart_position_history = []
    current_cart_position = {"x": 19.0, "y": 0.5, "timestamp": time.time()}  # Reset to your actual position
    
    save_history()
    return {"status": "History reset", "new_position": current_cart_position}

@app.get("/debug-info")
async def get_debug_info():
    """Get debugging information about the tracking system"""
    try:
        beacons, beacon_distances, cart_position = await scan_beacons()
        
        return {
            "current_position": cart_position,
            "beacon_distances": beacon_distances,
            "rssi_history_sizes": {k: len(v) for k, v in rssi_history.items()},
            "position_history_size": len(cart_position_history),
            "beacon_positions": beacon_positions,
            "beacon_calibration": beacon_calibration,
            "parameters": {
                "history_size": HISTORY_SIZE,
                "scanning_samples": SCANNING_SAMPLES,
                "min_beacons_required": MIN_BEACONS_FOR_POSITION,
                "position_smoothing_factor": POSITION_SMOOTHING_FACTOR,
                "max_position_jump": MAX_POSITION_JUMP,
                "store_width": STORE_WIDTH,
                "store_height": STORE_HEIGHT
            }
        }
    except Exception as e:
        return {"error": str(e)}

def run_server():
    """Run the FastAPI server"""
    print("🚀 Starting beacon cart tracker server...")
    print(f"📏 Store dimensions: {STORE_WIDTH}x{STORE_HEIGHT} meters")
    print(f"📡 Configured beacons: {list(beacon_positions.keys())}")
    print(f"🎯 Current cart position: {current_cart_position}")
    print(f"⚙️ Min beacons required: {MIN_BEACONS_FOR_POSITION}")
    print(f"📊 Scanning samples: {SCANNING_SAMPLES}")
    
    uvicorn.run(app, host="0.0.0.0", port=8001, log_level="info")

if __name__ == "__main__":
    # Create required directories if they don't exist
    Path("/home/asmsaf/drovver/json").mkdir(parents=True, exist_ok=True)
    
    # Run the server
    run_server()

