import asyncio
from bleak import BleakScanner
from fastapi import FastAPI
import uvicorn
from fastapi.middleware.cors import CORSMiddleware
import statistics  # Import the statistics module

app = FastAPI()

# Beacon calibration data
BEACON_CALIBRATION = {
    "D5D7": {"tx_power": -45, "n": 3.5},  # Living room beacon
    "D54E": {"tx_power": -45, "n": 2.0}   # Sleeping room beacon
}

def smooth_rssi(rssi_values):
    return statistics.mean(rssi_values)

def rssi_to_distance(beacon_id, rssi):
    beacon_key = beacon_id.split("-")[1]
    config = BEACON_CALIBRATION.get(beacon_key, {"tx_power": -45, "n": 2.5})
    return 10 ** ((config["tx_power"] - rssi) / (10 * config["n"]))

@app.get("/beacons")
async def get_bacons():
    devices = await BleakScanner.discover(timeout=5.0)
    beacons = []
    
    for d in devices:
        if d.name and d.name.startswith("CP28"):
            parts = d.name.split("-")
            if len(parts) >= 2:  # Ensure at least two parts (prefix and UUID)
                uuid = parts[1].strip()
                location = parts[2].strip() if len(parts) >= 3 else "Unknown"  # Default location
                
                # Simulate multiple RSSI readings (replace with actual sampling logic)
                rssi_readings = [d.rssi] * 5 # Repeat the same RSSI value 5 times
                smoothed_rssi = smooth_rssi(rssi_readings)
                
                beacons.append({
                    "id": d.name,
                    "uuid": uuid,
                    "location": location,
                    "rssi": smoothed_rssi,
                    "distance": round(rssi_to_distance(d.name, smoothed_rssi), 2)
                })
    
    return {"beacons": beacons}

if __name__ == "__main__":
    uvicorn.run(app, host="0.0.0.0", port=8001)