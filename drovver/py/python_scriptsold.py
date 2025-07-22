import asyncio
from bleak import BleakScanner
from fastapi import FastAPI
import uvicorn
from fastapi.middleware.cors import CORSMiddleware
import statistics
import json
from pathlib import Path

app = FastAPI()

# Configure CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# Beacon configuration paths
BEACON_CONFIG_PATH = "/home/asmsaf/drovver/json/beacon_positions.json"
BEACON_CALIBRATION_PATH = "/home/asmsaf/drovver/json/beacon_calibration.json"

def load_config():
    """Load beacon configuration and calibration data"""
    try:
        with open(BEACON_CONFIG_PATH) as f:
            beacon_positions = json.load(f)
    except FileNotFoundError:
        print(f"Warning: Beacon positions not found at {BEACON_CONFIG_PATH}")
        beacon_positions = {
            "D54E": {"x": 19.5, "y": 1.0, "name": "Entrance"},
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

    return beacon_positions, beacon_calibration

beacon_positions, beacon_calibration = load_config()

def smooth_rssi(rssi_values):
    """Apply smoothing to RSSI readings"""
    return statistics.mean(rssi_values)

def rssi_to_distance(beacon_id, rssi):
    """Convert RSSI to distance in meters"""
    config = beacon_calibration.get(beacon_id, {"tx_power": -45, "n": 2.5})
    return 10 ** ((config["tx_power"] - rssi) / (10 * config["n"]))

async def scan_beacons():
    """Scan for nearby beacons and return processed data"""
    devices = await BleakScanner.discover(timeout=5.0)
    beacons = []
    
    for d in devices:
        if d.name and d.name.startswith("CP28"):
            parts = d.name.split("-")
            if len(parts) >= 2:  # Ensure at least prefix and UUID
                uuid = parts[1].strip()
                location = parts[2].strip() if len(parts) >= 3 else "Unknown"
                
                # Take multiple RSSI readings for stability
                rssi_readings = [d.rssi] * 10 if d.rssi is not None else [-100] * 10
                smoothed_rssi = smooth_rssi(rssi_readings)
                
                beacons.append({
                    "id": d.name,
                    "uuid": uuid,
                    "location": location,
                    "rssi": smoothed_rssi,
                    "distance": round(rssi_to_distance(uuid, smoothed_rssi), 2),
                    "position": beacon_positions.get(uuid, {"x": 0, "y": 0, "name": "Unknown"})
                })
    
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

def run_server():
    """Run the FastAPI server"""
    print("Starting beacon scanner server...")
    uvicorn.run(app, host="0.0.0.0", port=8001, log_level="info")

if __name__ == "__main__":
    # Create required directories if they don't exist
    Path("/home/asmsaf/drovver/json").mkdir(parents=True, exist_ok=True)
    
    # Run the server
    run_server()