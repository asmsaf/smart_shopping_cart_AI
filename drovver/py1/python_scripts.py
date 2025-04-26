import asyncio
from bleak import BleakScanner
from fastapi import FastAPI
import uvicorn
import statistics
import json
from pathlib import Path
import bleak.exc
from fastapi.middleware.cors import CORSMiddleware

app = FastAPI()
scan_lock = asyncio.Lock()

# Beacon calibration data
BEACON_CALIBRATION = {
    "D5D7": {"tx_power": -45, "n": 3.5},
    "D54E": {"tx_power": -45, "n": 2.0}
}

# Load beacon positions
beacon_positions_path = Path("/home/asmsaf/drovver/json/beacon_positions.json")
BEACON_POSITIONS = {}
if beacon_positions_path.exists():
    with open(beacon_positions_path) as f:
        BEACON_POSITIONS = json.load(f)

def smooth_rssi(rssi_values):
    return statistics.mean(rssi_values)

def rssi_to_distance(beacon_id, rssi):
    beacon_key = beacon_id.split("-")[1]
    config = BEACON_CALIBRATION.get(beacon_key, {"tx_power": -45, "n": 2.5})
    return 10 ** ((config["tx_power"] - rssi) / (10 * config["n"]))

def calculate_position(beacon_distances):
    x = sum(pos['x'] for pos in beacon_distances.values()) / len(beacon_distances)
    y = sum(pos['y'] for pos in beacon_distances.values()) / len(beacon_distances)
    return x, y

async def safe_scan():
    """Handle scanning with proper error recovery"""
    try:
        async with scan_lock:
            # Try with shorter timeout first
            try:
                return await BleakScanner.discover(timeout=2.0)
            except bleak.exc.BleakDBusError as e:
                if "InProgress" in str(e):
                    await asyncio.sleep(1)
                    return await BleakScanner.discover(timeout=5.0)
                raise
    except Exception as e:
        print(f"Scanning failed: {str(e)}")
        return []

@app.get("/beacons")
async def get_bacons():
    try:
        devices = await safe_scan()
        if not devices:
            return {"beacons": [], "carts": [], "status": "no_devices"}
        
        beacons = []
        carts = []
        
        for d in devices:
            # Process beacons
            if d.name and d.name.startswith("CP28"):
                parts = d.name.split("-")
                if len(parts) >= 2:
                    uuid = parts[1].strip()
                    rssi = d.metadata.get('rssi', -70)  # Updated RSSI handling
                    smoothed_rssi = smooth_rssi([rssi] * 5)
                    
                    beacons.append({
                        "id": d.name,
                        "uuid": uuid,
                        "rssi": smoothed_rssi,
                        "distance": round(rssi_to_distance(d.name, smoothed_rssi), 2),
                        "x": BEACON_POSITIONS.get(uuid, {}).get("x", 0),
                        "y": BEACON_POSITIONS.get(uuid, {}).get("y", 0)
                    })
            
            # Process carts
            elif d.name and d.name.startswith("Carts:"):
                beacon_signals = {}
                for b in devices:
                    if b.name and b.name.startswith("CP28"):
                        rssi = b.metadata.get('rssi')
                        if rssi is not None:
                            beacon_id = b.name.split("-")[1]
                            if beacon_id in BEACON_POSITIONS:
                                distance = rssi_to_distance(b.name, rssi)
                                beacon_signals[beacon_id] = {
                                    "x": BEACON_POSITIONS[beacon_id]["x"],
                                    "y": BEACON_POSITIONS[beacon_id]["y"],
                                    "distance": distance
                                }
                
                if len(beacon_signals) >= 3:
                    x, y = calculate_position(beacon_signals)
                    nearest = min(beacon_signals.items(), key=lambda x: x[1]['distance'])
                    
                    carts.append({
                        "id": d.name,
                        "x": x,
                        "y": y,
                        "nearest_beacon": nearest[0],
                        "distance": nearest[1]['distance']
                    })

        return {"beacons": beacons, "carts": carts}
    
    except Exception as e:
        return {"error": str(e), "status": "failed"}

if __name__ == "__main__":
    app.add_middleware(
        CORSMiddleware,
        allow_origins=["*"],
        allow_methods=["*"],
        allow_headers=["*"],
    )
    uvicorn.run(app, host="0.0.0.0", port=8001)