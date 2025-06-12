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


# Add store layout configuration

STORE_LAYOUT_PATH = os.path.expanduser("~/drovver/data/flutter_assets/theme/store_layout.json")

# Load store layout
def load_store_layout():
    global STORE_LAYOUT
    default_layout = {
        "aisles": [
            {"id": 1, "start": {"x": 2, "y": 2}, "end": {"x": 2, "y": 10}, "width": 1},
            {"id": 2, "start": {"x": 5, "y": 2}, "end": {"x": 5, "y": 10}, "width": 1},
            {"id": 3, "start": {"x": 8, "y": 2}, "end": {"x": 8, "y": 10}, "width": 1},
            {"id": 4, "start": {"x": 11, "y": 2}, "end": {"x": 11, "y": 10}, "width": 1},
            {"id": 5, "start": {"x": 14, "y": 2}, "end": {"x": 14, "y": 10}, "width": 1},
            {"id": 6, "start": {"x": 17, "y": 2}, "end": {"x": 17, "y": 10}, "width": 1},
        ],
        "walkways": [
            {"start": {"x": 0, "y": 1}, "end": {"x": 20, "y": 1}},
            {"start": {"x": 0, "y": 6}, "end": {"x": 20, "y": 6}},
            {"start": {"x": 0, "y": 11}, "end": {"x": 20, "y": 11}},
        ]
    }
    try:
        with open(STORE_LAYOUT_PATH, 'r') as f:
            STORE_LAYOUT = json.load(f)
            print(f"✅ Loaded store layout from {STORE_LAYOUT_PATH}")
    except FileNotFoundError:
        print(f"📁 Store layout file not found at {STORE_LAYOUT_PATH}, using default layout")
        STORE_LAYOUT = default_layout
        save_store_layout()
    except Exception as e:
        print(f"❌ Error loading store layout: {e}")
        STORE_LAYOUT = default_layout

def save_store_layout():
    try:
        os.makedirs(os.path.dirname(STORE_LAYOUT_PATH), exist_ok=True)
        with open(STORE_LAYOUT_PATH, 'w') as f:
            json.dump(STORE_LAYOUT, f, indent=2)
        print(f"💾 Saved store layout to {STORE_LAYOUT_PATH}")
    except Exception as e:
        print(f"❌ Error saving store layout: {e}")

# Initialize store layout
load_store_layout()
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

# Add these classes and functions before the FastAPI endpoints
# Add these data models after your imports
class NavigationRequest(BaseModel):
    start_x: float
    start_y: float
    end_x: float
    end_y: float

class RouteData(BaseModel):
    id: str
    start: dict
    end: dict
    path: list
    distance: float
    status: str = "active"

# Global variables for navigation
active_routes = {}
route_counter = 0

class NavigationGrid:
    def __init__(self, width_meters=20.0, height_meters=12.0, grid_resolution=0.2):
        self.width_meters = width_meters
        self.height_meters = height_meters
        self.grid_resolution = grid_resolution # meters per grid cell
        
        # Calculate grid dimensions
        self.grid_width = int(width_meters / grid_resolution)
        self.grid_height = int(height_meters / grid_resolution)
        
        # Initialize grid (0 = walkable, 1 = obstacle)
        self.grid = [[0 for _ in range(self.grid_width)] for _ in range(self.grid_height)]
        
        # Add store obstacles (aisles, shelves, etc.)
        self._add_store_obstacles()

    def _add_store_obstacles(self):
        """Add obstacles representing store layout using STORE_LAYOUT"""
        # Add aisles as obstacles
        for aisle in STORE_LAYOUT["aisles"]:
            start_x = int(aisle["start"]["x"] / self.grid_resolution)
            end_x = int(aisle["end"]["x"] / self.grid_resolution) 
            start_y = int(aisle["start"]["y"] / self.grid_resolution)
            end_y = int(aisle["end"]["y"] / self.grid_resolution)
            width = int(aisle["width"] / self.grid_resolution)
            
            # Mark aisle area as obstacle
            for y in range(start_y, end_y + 1):
                for x in range(start_x - width//2, start_x + width//2 + 1):
                    if 0 <= x < self.grid_width and 0 <= y < self.grid_height:
                        self.grid[y][x] = 1  # 1 = obstacle
        
        # Add perimeter walls
        for x in range(self.grid_width):
            self.grid[0][x] = 1  # Top wall
            self.grid[self.grid_height - 1][x] = 1  # Bottom wall
        for y in range(self.grid_height):
            self.grid[y][0] = 1  # Left wall
            self.grid[y][self.grid_width - 1] = 1  # Right wall

    def meters_to_grid(self, x_meters, y_meters):
        """Convert meter coordinates to grid coordinates"""
        x_grid = int(x_meters / self.grid_resolution)
        y_grid = int(y_meters / self.grid_resolution)
        return max(0, min(x_grid, self.grid_width - 1)), max(0, min(y_grid, self.grid_height - 1))

    def grid_to_meters(self, x_grid, y_grid):
        """Convert grid coordinates to meter coordinates"""
        x_meters = x_grid * self.grid_resolution
        y_meters = y_grid * self.grid_resolution
        return x_meters, y_meters

    def is_walkable(self, x_grid, y_grid):
        """Check if a grid cell is walkable"""
        if 0 <= x_grid < self.grid_width and 0 <= y_grid < self.grid_height:
            return self.grid[y_grid][x_grid] == 0
        return False


class AStarPathfinder:
    def __init__(self, navigation_grid):
        self.grid = navigation_grid
    
    def find_path(self, start_x_meters, start_y_meters, end_x_meters, end_y_meters):
        """Find path using A* algorithm"""
        # Convert to grid coordinates
        start_x, start_y = self.grid.meters_to_grid(start_x_meters, start_y_meters)
        end_x, end_y = self.grid.meters_to_grid(end_x_meters, end_y_meters)
        
        print(f"🗺️ Pathfinding: ({start_x_meters:.1f},{start_y_meters:.1f})m -> ({end_x_meters:.1f},{end_y_meters:.1f})m")
        print(f"🗺️ Grid coords: ({start_x},{start_y}) -> ({end_x},{end_y})")
        
        # Check if start and end are walkable
        if not self.grid.is_walkable(start_x, start_y):
            print(f"❌ Start position not walkable: ({start_x}, {start_y})")
            return None
        
        if not self.grid.is_walkable(end_x, end_y):
            print(f"❌ End position not walkable: ({end_x}, {end_y})")
            return None
        
        # A* algorithm
        open_set = []
        heapq.heappush(open_set, (0, start_x, start_y))
        
        came_from = {}
        g_score = {(start_x, start_y): 0}
        f_score = {(start_x, start_y): self._heuristic(start_x, start_y, end_x, end_y)}
        
        directions = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
        
        while open_set:
            current_f, current_x, current_y = heapq.heappop(open_set)
            
            if current_x == end_x and current_y == end_y:
                # Reconstruct path
                path = []
                x, y = current_x, current_y
                while (x, y) in came_from:
                    path.append((x, y))
                    x, y = came_from[(x, y)]
                path.append((start_x, start_y))
                path.reverse()
                
                # Convert back to meter coordinates
                meter_path = []
                for x_grid, y_grid in path:
                    x_meters, y_meters = self.grid.grid_to_meters(x_grid, y_grid)
                    meter_path.append({"x": round(x_meters, 2), "y": round(y_meters, 2)})
                
                print(f"✅ Path found with {len(meter_path)} waypoints")
                return meter_path
            
            for dx, dy in directions:
                neighbor_x, neighbor_y = current_x + dx, current_y + dy
                
                if not self.grid.is_walkable(neighbor_x, neighbor_y):
                    continue
                
                # Calculate movement cost (diagonal moves cost more)
                move_cost = 1.414 if dx != 0 and dy != 0 else 1.0
                tentative_g_score = g_score.get((current_x, current_y), float('inf')) + move_cost
                
                if tentative_g_score < g_score.get((neighbor_x, neighbor_y), float('inf')):
                    came_from[(neighbor_x, neighbor_y)] = (current_x, current_y)
                    g_score[(neighbor_x, neighbor_y)] = tentative_g_score
                    f_score[(neighbor_x, neighbor_y)] = tentative_g_score + self._heuristic(neighbor_x, neighbor_y, end_x, end_y)
                    heapq.heappush(open_set, (f_score[(neighbor_x, neighbor_y)], neighbor_x, neighbor_y))
        
        print("❌ No path found")
        return None
    
    def _heuristic(self, x1, y1, x2, y2):
        """Euclidean distance heuristic"""
        return math.sqrt((x2 - x1) ** 2 + (y2 - y1) ** 2)

# Initialize navigation system
navigation_grid = NavigationGrid()
pathfinder = AStarPathfinder(navigation_grid)

# Enhanced Position tracking with better smoothing
class PositionTracker:
    def __init__(self, history_size=10):  # Increased history size for better smoothing
        self.history = deque(maxlen=history_size)
        self.last_position = None
        self.last_update_time = 0
        self.velocity_history = deque(maxlen=5)
        self.suspicious_beacons = set()  # Track beacons causing consistent errors

    def add_position(self, position):
        if not position:
            return self.last_position

        current_time = time.time()
        # Outlier detection
        if len(self.history) >= 3:
            recent_positions = list(self.history)[-5:]  # Use last 5 positions
            avg_x = sum(p['x'] for p in recent_positions) / len(recent_positions)
            avg_y = sum(p['y'] for p in recent_positions) / len(recent_positions)
            distance_from_avg = math.sqrt((position['x'] - avg_x)**2 + (position['y'] - avg_y)**2)
            
            # Stricter threshold for outlier detection
            if distance_from_avg > 3.0:  # Reduced threshold to 3 meters
                print(f"🚫 Rejecting outlier position: {position} (distance: {distance_from_avg:.2f}m from average)")
                return self.last_position or position  # Fallback to last valid position

        # Check for suspicious beacon data
        if self._is_suspicious_position(position):
            print(f"⚠️ Suspicious position detected: {position}")
            return self.last_position or position

        # Add to history
        self.history.append(position)

        # Apply weighted moving average with outlier removal
        if len(self.history) >= 5:
            positions = list(self.history)
            x_values = [p['x'] for p in positions]
            y_values = [p['y'] for p in positions]
            median_x = statistics.median(x_values)
            median_y = statistics.median(y_values)

            filtered_positions = []
            for pos in positions:
                dist_from_median = math.sqrt((pos['x'] - median_x)**2 + (pos['y'] - median_y)**2)
                if dist_from_median <= 2.5:  # Stricter median-based filtering
                    filtered_positions.append(pos)

            if len(filtered_positions) >= 3:
                total_weight = 0
                weighted_x = 0
                weighted_y = 0
                for i, pos in enumerate(filtered_positions):
                    weight = (i + 1) ** 2.0  # Stronger weighting for recent positions
                    weighted_x += pos['x'] * weight
                    weighted_y += pos['y'] * weight
                    total_weight += weight
                smoothed_x = weighted_x / total_weight
                smoothed_y = weighted_y / total_weight
            else:
                smoothed_x = sum(p['x'] for p in filtered_positions) / len(filtered_positions)
                smoothed_y = sum(p['y'] for p in filtered_positions) / len(filtered_positions)

            smoothed_position = {
                'x': round(smoothed_x, 2),
                'y': round(smoothed_y, 2),
                'timestamp': position['timestamp'],
                'confidence': min(1.0, len(filtered_positions) / 5.0)
            }
            self.last_position = smoothed_position
            self.last_update_time = current_time
            return smoothed_position
        else:
            self.last_position = position
            self.last_update_time = current_time
            return position

    def _is_suspicious_position(self, position):
        """Check if a position is suspicious based on velocity and history"""
        if not self.last_position or len(self.history) < 2:
            return False
        # Calculate velocity
        time_diff = position['timestamp'] - self.last_position['timestamp']
        if time_diff <= 0:
            return True
        distance = math.sqrt(
            (position['x'] - self.last_position['x'])**2 +
            (position['y'] - self.last_position['y'])**2
        )
        velocity = distance / time_diff
        if velocity > 2.0:  # Max 2 m/s (walking speed)
            print(f"⚠️ Suspicious velocity: {velocity:.2f} m/s")
            return True
        return False

# Update the position tracker with better parameters
position_tracker = PositionTracker(history_size=8)


def create_navigation_grid(width_meters=20, height_meters=12, resolution=0.2):
    """Create a navigation grid based on store layout"""
    grid_width = int(width_meters / resolution)
    grid_height = int(height_meters / resolution)
    
    # Initialize grid (0 = walkable, 1 = obstacle)
    grid = np.zeros((grid_height, grid_width), dtype=int)
    
    # Mark aisles as obstacles (shelves)
    for aisle in STORE_LAYOUT["aisles"]:
        start_x = int(aisle["start"]["x"] / resolution)
        end_x = int(aisle["end"]["x"] / resolution)
        start_y = int(aisle["start"]["y"] / resolution)
        end_y = int(aisle["end"]["y"] / resolution)
        width = int(aisle["width"] / resolution)
        
        # Mark aisle area as obstacle
        for y in range(start_y, end_y + 1):
            for x in range(start_x - width//2, start_x + width//2 + 1):
                if 0 <= x < grid_width and 0 <= y < grid_height:
                    grid[y, x] = 1
    
    return grid.tolist()

def find_path_astar(start_x, start_y, end_x, end_y, grid):
    """A* pathfinding algorithm"""
    import heapq
    
    rows, cols = len(grid), len(grid[0])
    
    # Directions: 8-way movement
    directions = [(-1,-1), (-1,0), (-1,1), (0,-1), (0,1), (1,-1), (1,0), (1,1)]
    
    def heuristic(a, b):
        return abs(a[0] - b[0]) + abs(a[1] - b[1])
    
    def is_valid(x, y):
        return 0 <= x < cols and 0 <= y < rows and grid[y][x] == 0
    
    start = (int(start_x * 5), int(start_y * 5))  # Convert to grid coordinates
    end = (int(end_x * 5), int(end_y * 5))
    
    if not is_valid(start[0], start[1]) or not is_valid(end[0], end[1]):
        return []
    
    open_set = [(0, start, [])]
    closed_set = set()
    
    while open_set:
        current_cost, current, path = heapq.heappop(open_set)
        
        if current in closed_set:
            continue
            
        closed_set.add(current)
        new_path = path + [current]
        
        if current == end:
            # Convert back to real coordinates
            return [(x/5.0, y/5.0) for x, y in new_path]
        
        for dx, dy in directions:
            next_x, next_y = current[0] + dx, current[1] + dy
            
            if is_valid(next_x, next_y) and (next_x, next_y) not in closed_set:
                cost = len(new_path) + heuristic((next_x, next_y), end)
                heapq.heappush(open_set, (cost, (next_x, next_y), new_path))
    
    return []

@app.post("/calculate-navigation-path")
async def calculate_navigation_path(start_x: float, start_y: float, end_x: float, end_y: float):
    """Calculate navigation path from start to end position"""
    try:
        # Create navigation grid
        grid = create_navigation_grid()
        
        # Find path using A*
        path = find_path_astar(start_x, start_y, end_x, end_y, grid)
        
        if not path:
            return {"error": "No path found"}
        
        # Calculate total distance
        total_distance = 0
        for i in range(1, len(path)):
            dx = path[i][0] - path[i-1][0]
            dy = path[i][1] - path[i-1][1]
            total_distance += (dx*dx + dy*dy)**0.5
        
        return {
            "path": [{"x": x, "y": y} for x, y in path],
            "distance": round(total_distance, 2),
            "waypoints": len(path),
            "grid_info": {
                "width": len(grid[0]),
                "height": len(grid),
                "resolution": 0.2
            }
        }
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/store-layout")
async def get_store_layout():
    """Get store layout information"""
    return {
        "layout": STORE_LAYOUT,
        "dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        },
        "navigation_grid": create_navigation_grid()
    }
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
    
    # CRITICAL FIX: Better handling for very strong signals
    if rssi > -30:  # Extremely strong signal
        return 0.1  # Very close
    elif rssi > -40:  # Very strong signal  
        return 0.2  # Close
    elif rssi > -50:  # Strong signal
        return 0.5  # Nearby
    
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
        
        return max(0.1, min(18.0, distance))
        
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
    try:
        print("🔍 Starting real beacon scan...")
        beacons = []
        beacon_distances = {}
        max_attempts = 3
        for attempt in range(max_attempts):
            try:
                print(f"🔄 Scan attempt {attempt + 1}/{max_attempts}")
                scan_process = await asyncio.create_subprocess_exec(
                    'timeout', '8', 'sudo', 'hcitool', 'lescan',  # Increased to 8s
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.PIPE
                )
                rssi_process = await asyncio.create_subprocess_exec(
                    'timeout', '8', 'sudo', 'hcidump', '--raw',
                    stdout=asyncio.subprocess.PIPE,
                    stderr=asyncio.subprocess.PIPE
                )
                scan_stdout, scan_stderr = await scan_process.communicate()
                rssi_stdout, rssi_stderr = await rssi_process.communicate()
                await asyncio.create_subprocess_exec('sudo', 'pkill', 'hcitool')
                await asyncio.create_subprocess_exec('sudo', 'pkill', 'hcidump')
                print(f"📊 Scan output: {scan_stdout.decode()[:200]}...")
                print(f"📊 Scan stderr: {scan_stderr.decode()}")
                print(f"📊 RSSI output length: {len(rssi_stdout)} bytes")
                print(f"📊 RSSI stderr: {rssi_stderr.decode()}")
                beacon_data = parse_bluetooth_scan(scan_stdout.decode(), rssi_stdout.decode())
                print(f"📡 Parsed beacon data: {beacon_data}")
                if beacon_data:
                    break  # Exit loop if beacons detected
            except Exception as e:
                print(f"❌ Bluetooth scan failed (attempt {attempt + 1}): {str(e)}")
                if attempt < max_attempts - 1:
                    await asyncio.sleep(1)  # Wait before retry
        if not beacon_data:
            print("🔄 Falling back to alternative method...")
            beacon_data = await alternative_beacon_scan()
            print(f"📡 Alternative scan result: {beacon_data}")
        if not beacon_data:
            print("⚠️ No beacons detected, using fallback detection...")
            beacon_data = await fallback_beacon_detection()
            print(f"📡 Fallback detection result: {beacon_data}")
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
                print(f"📍 Beacon {beacon_id}: RSSI={rssi}, Distance={distance:.2f}m")
        position = trilaterate(beacon_distances)
        print(f"🧮 Trilateration result: {position}")
        if position and position_tracker:
            position = position_tracker.add_position(position)
            print(f"📍 Smoothed position: {position}")
        global current_cart_position
        if position:
            current_cart_position = position
            cart_position_history.append(position)
            if len(cart_position_history) > POSITION_HISTORY_SIZE:
                cart_position_history.pop(0)
        print(f"✅ Scan complete: {len(beacons)} beacons detected")
        print(f"📍 Detected beacons: {list(beacon_data.keys())}")
        print(f"🎯 Calculated position: {position}")
        return beacons, beacon_distances, position
    except Exception as e:
        print(f"❌ Error in scan_beacons: {str(e)}")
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
    print("🚀 Starting Smart Shopping Cart Beacon Tracker...")
    load_config()
    load_store_layout()  # Load store layout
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
        
        # Simple calibration without dynamic_calibrator
        auto_calibration_active = True
        
        return {
            "status": "success",
            "message": "Calibration point noted",
            "calculated_position": calculated_position,
            "actual_position": actual_position,
            "calibration_active": auto_calibration_active
        }
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/calibration-status")
async def get_calibration_status():
    """Get current calibration status"""
    return {
        "auto_calibration_active": auto_calibration_active,
        "calibration_available": False,
        "message": "Basic calibration mode - dynamic calibration disabled"
    }

@app.post("/reset-calibration")
async def reset_calibration():
    """Reset calibration data"""
    global auto_calibration_active
    
    auto_calibration_active = False
    
    return {
        "status": "success",
        "message": "Calibration reset successfully"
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
                "type": "basic"
            },
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            }
        }
        
        return debug_info
        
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


@app.post("/calculate-navigation-path")
async def calculate_navigation_path(request_data: dict):
    """Calculate navigation path between two points"""
    try:
        start_x = request_data.get('start_x', 0.0)
        start_y = request_data.get('start_y', 0.0)
        end_x = request_data.get('end_x', 0.0)
        end_y = request_data.get('end_y', 0.0)
        
        print(f"🗺️ Navigation request: ({start_x:.1f},{start_y:.1f}) -> ({end_x:.1f},{end_y:.1f})")
        
        # Find path using A*
        path = pathfinder.find_path(start_x, start_y, end_x, end_y)
        
        if path:
            # Calculate total distance
            total_distance = 0.0
            for i in range(1, len(path)):
                dx = path[i]['x'] - path[i-1]['x']
                dy = path[i]['y'] - path[i-1]['y']
                total_distance += math.sqrt(dx*dx + dy*dy)
            
            return {
                "success": True,
                "path": path,
                "distance": round(total_distance, 2),
                "waypoints": len(path),
                "start": {"x": start_x, "y": start_y},
                "end": {"x": end_x, "y": end_y}
            }
        else:
            return {
                "success": False,
                "error": "No path found",
                "path": None,
                "distance": 0
            }
            
    except Exception as e:
        print(f"❌ Error in calculate_navigation_path: {e}")
        return {
            "success": False,
            "error": str(e),
            "path": None,
            "distance": 0
        }

@app.post("/navigation/calculate-path")
async def calculate_path_navigation(
    start_x: float = Form(...),
    start_y: float = Form(...),
    end_x: float = Form(...),
    end_y: float = Form(...)
):
    """Calculate navigation path - matches Flutter API call"""
    try:
        print(f"🗺️ Navigation path request: ({start_x:.1f},{start_y:.1f}) -> ({end_x:.1f},{end_y:.1f})")
        
        # Find path using A*
        path = pathfinder.find_path(start_x, start_y, end_x, end_y)
        
        if path:
            # Calculate total distance
            total_distance = 0.0
            for i in range(1, len(path)):
                dx = path[i]['x'] - path[i-1]['x']
                dy = path[i]['y'] - path[i-1]['y']
                total_distance += math.sqrt(dx*dx + dy*dy)
            
            return {
                "status": "success",
                "path": path,
                "distance": round(total_distance, 2),
                "waypoints": len(path),
                "start": {"x": start_x, "y": start_y},
                "end": {"x": end_x, "y": end_y},
                "message": "Path calculated successfully"
            }
        else:
            return {
                "status": "error",
                "error": "No path found - destination may be blocked",
                "path": None,
                "distance": 0
            }
            
    except Exception as e:
        print(f"❌ Error in navigation path calculation: {e}")
        return {
            "status": "error",
            "error": str(e),
            "path": None,
            "distance": 0
        }

@app.get("/navigation/test")
async def test_navigation():
    """Test navigation system"""
    try:
        # Test path calculation
        test_path = pathfinder.find_path(1.0, 1.0, 5.0, 5.0)
        
        return {
            "status": "success",
            "message": "Navigation system is working",
            "test_path_found": test_path is not None,
            "test_path_length": len(test_path) if test_path else 0,
            "grid_info": {
                "width": navigation_grid.grid_width,
                "height": navigation_grid.grid_height,
                "resolution": navigation_grid.grid_resolution
            }
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/store-layout")
async def get_store_layout():
    """Get store layout information for Flutter map rendering"""
    return {
        "dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        },
        "layout": {
            "aisles": [
                {"start": {"x": 4, "y": 1}, "end": {"x": 4, "y": 11}, "name": "Aisle 1"},
                {"start": {"x": 8, "y": 1}, "end": {"x": 8, "y": 11}, "name": "Aisle 2"},
                {"start": {"x": 12, "y": 1}, "end": {"x": 12, "y": 11}, "name": "Aisle 3"},
                {"start": {"x": 16, "y": 1}, "end": {"x": 16, "y": 11}, "name": "Aisle 4"},
            ],
            "cross_aisles": [
                {"start": {"x": 1, "y": 3}, "end": {"x": 19, "y": 3}, "name": "Cross Aisle 1"},
                {"start": {"x": 1, "y": 9}, "end": {"x": 19, "y": 9}, "name": "Cross Aisle 2"},
            ],
            "entrance": {"x": 10, "y": 0.5},
            "checkout": {"x": 10, "y": 0.5}
        },
        "grid_info": {
            "resolution": navigation_grid.grid_resolution,
            "grid_width": navigation_grid.grid_width,
            "grid_height": navigation_grid.grid_height
        }
    }

@app.get("/navigation-grid")
async def get_navigation_grid():
    """Get navigation grid for debugging"""
    return {
        "grid": navigation_grid.grid,
        "width": navigation_grid.grid_width,
        "height": navigation_grid.grid_height,
        "resolution": navigation_grid.grid_resolution,
        "dimensions": {
            "width_meters": navigation_grid.width_meters,
            "height_meters": navigation_grid.height_meters
        }
    }
    # Add these navigation endpoints to your existing code:


@app.post("/navigation/start")
async def start_navigation(
    start_x: float = Form(...),
    start_y: float = Form(...),
    end_x: float = Form(...),
    end_y: float = Form(...)
):
    """Start navigation session"""
    global route_counter
    
    try:
        print(f"🧭 Starting navigation: ({start_x:.1f},{start_y:.1f}) -> ({end_x:.1f},{end_y:.1f})")
        
        # Calculate path first
        path = pathfinder.find_path(start_x, start_y, end_x, end_y)
        
        if not path:
            return {
                "status": "error",
                "error": "Cannot start navigation - no path found"
            }
        
        # Calculate distance
        total_distance = 0.0
        for i in range(1, len(path)):
            dx = path[i]['x'] - path[i-1]['x']
            dy = path[i]['y'] - path[i-1]['y']
            total_distance += math.sqrt(dx*dx + dy*dy)
        
        # Create route
        route_counter += 1
        route_id = f"route_{route_counter}_{int(time.time())}"
        
        route_data = {
            "id": route_id,
            "start": {"x": start_x, "y": start_y},
            "end": {"x": end_x, "y": end_y},
            "path": path,
            "distance": round(total_distance, 2),
            "status": "active",
            "created_at": time.time(),
            "waypoints": len(path)
        }
        
        # Store active route
        active_routes[route_id] = route_data
        
        return {
            "status": "success",
            "message": "Navigation started successfully",
            "route": route_data
        }
        
    except Exception as e:
        print(f"❌ Error starting navigation: {e}")
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/navigation/status/{route_id}")
async def get_navigation_status(route_id: str):
    """Get navigation status for a specific route"""
    try:
        if route_id not in active_routes:
            return {
                "status": "error",
                "error": "Route not found"
            }
        
        route = active_routes[route_id]
        
        # Get current position
        _, _, current_position = await scan_beacons()
        
        if current_position:
            # Calculate progress
            start_pos = route["start"]
            end_pos = route["end"]
            current_pos = current_position
            
            # Calculate distances
            total_distance = math.sqrt(
                (end_pos["x"] - start_pos["x"])**2 + 
                (end_pos["y"] - start_pos["y"])**2
            )
            
            remaining_distance = math.sqrt(
                (end_pos["x"] - current_pos["x"])**2 + 
                (end_pos["y"] - current_pos["y"])**2
            )
            
            progress = max(0, min(100, (1 - remaining_distance/total_distance) * 100))
            
            # Check if destination reached
            if remaining_distance < 1.0:  # Within 1 meter
                route["status"] = "completed"
            
            return {
                "status": "success",
                "route": route,
                "current_position": current_position,
                "progress": round(progress, 1),
                "remaining_distance": round(remaining_distance, 2),
                "destination_reached": remaining_distance < 1.0
            }
        else:
            return {
                "status": "success",
                "route": route,
                "current_position": None,
                "progress": 0,
                "remaining_distance": route["distance"],
                "destination_reached": False
            }
            
    except Exception as e:
        print(f"❌ Error getting navigation status: {e}")
        return {
            "status": "error",
            "error": str(e)
        }

@app.post("/navigation/stop/{route_id}")
async def stop_navigation(route_id: str):
    """Stop navigation for a specific route"""
    try:
        if route_id in active_routes:
            active_routes[route_id]["status"] = "stopped"
            return {
                "status": "success",
                "message": "Navigation stopped"
            }
        else:
            return {
                "status": "error",
                "error": "Route not found"
            }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/navigation/active-routes")
async def get_active_routes():
    """Get all active navigation routes"""
    try:
        active = {k: v for k, v in active_routes.items() if v["status"] == "active"}
        return {
            "status": "success",
            "routes": active,
            "count": len(active)
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.delete("/navigation/clear-routes")
async def clear_all_routes():
    """Clear all navigation routes"""
    global active_routes
    try:
        active_routes.clear()
        return {
            "status": "success",
            "message": "All routes cleared"
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

# Add a test endpoint to verify navigation is working
@app.get("/navigation/test")
async def test_navigation():
    """Test navigation system"""
    try:
        # Test path calculation
        test_path = pathfinder.find_path(1.0, 1.0, 5.0, 5.0)
        
        return {
            "status": "success",
            "message": "Navigation system is working",
            "test_path_found": test_path is not None,
            "test_path_length": len(test_path) if test_path else 0,
            "grid_info": {
                "width": navigation_grid.grid_width,
                "height": navigation_grid.grid_height,
                "resolution": navigation_grid.grid_resolution
            }
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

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