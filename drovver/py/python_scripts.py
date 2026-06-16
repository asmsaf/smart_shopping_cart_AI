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
import subprocess
import re

import numpy as np
from scipy.spatial import distance
import heapq
from pydantic import BaseModel
import os
import random
import serial
from gpiozero import OutputDevice
# Add card reader imports
from bothcard import ImprovedCardReader
import smtplib
from email.mime.text import MIMEText
from email.mime.multipart import MIMEMultipart
from datetime import datetime
import qrcode
import io
import base64
from typing import List, Dict, Any, Optional, Tuple
from fastapi import FastAPI, HTTPException, Form, Query, Request
from smartcard.System import readers
from smartcard.util import toHexString
from smartcard.Exceptions import CardConnectionException
import socket
import requests as _reg_requests
import threading
from fastapi.responses import StreamingResponse, JSONResponse
import queue
import pyaudio
import tempfile
from concurrent.futures import ThreadPoolExecutor
import cv2
from picamera2 import Picamera2
from concurrent.futures import ThreadPoolExecutor
import cv2
from picamera2 import Picamera2
from hailo_platform import (
    HEF, VDevice, ConfigureParams, InputVStreamParams,
    OutputVStreamParams, InferVStreams, FormatType, HailoStreamInterface
)




# Single FastAPI app instance
app = FastAPI(title="Smart Shopping Cart Beacon Tracker")


HAILO_HEF_PATH = "/home/asmsaf/drovver/py/yolov8m.hef"
MAX_COLLECT_FRAMES = 60
MAX_COLLECT_SECONDS = 15.0
COLLECT_POLL_INTERVAL = 0.9  # seconds
MIN_NON_WHITE_RATIO = 0.15  # at least 15% of the crop should be "product"
MIN_STD_DEV = 10.0          # overall pixel intensity std-dev


MIN_HAILO_SCORE = 0.40   # candidates below this are treated as "no real product"
TOP_K_IMAGES = 8
DIVERSITY_MIN_HAMMING = 8  # out of 64 bits - higher = stricter de-dup

MIN_SOLIDITY = 0.78
MAX_SKIN_RATIO = 0.30
STILL_FRAME_DIFF_THRESH = 6.0

# Configure CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
    allow_credentials=True,
)

# Add email configuration at the top of your file
EMAIL_CONFIG = {
    "smtp_server": "smtp.gmail.com",
    "smtp_port": 587,
    "sender_email": "ali.safari.mog@gmail.com",  # Replace with your email
    "sender_password": "xkdh xgxx cwuw fgtu",   # Replace with your app password
    "sender_name": "Smart Shopping Cart"
    
    #"smtp_server": "mail.drovver.com",
    #"smtp_port": 465,
    #"sender_email": "admin@drovver.com",  # Replace with your email
    #"sender_password": "937PeteryApt=-",   # Replace with your app password
    #"sender_name": "Smart Shopping Cart"    
}

# ==================== MODBUS RTU LOAD CELL CONFIGURATION ====================

LOADCELL_CONFIG = {
    "port": "/dev/ttyUSB0",
    "baudrate": 115200,  # ← Changed from 9600
    "timeout": 2.0,
    "default_address": 0x01,  # ← Changed from 0x01
    "software_version": 0x12,
}

# MODBUS RTU Register Addresses
MODBUS_REGISTERS = {
    "weighing_data": 0x0001,
    "zero_data": 0x0001,
    "tare_data": 0x0007,
    "gravity": 0x0009,
    "identification_rate": 0x000B,
    "filter_param": 0x000D,
    "address_setting": 0x000F,
}

#relay1 = OutputDevice(26)
#relay2 = OutputDevice(6)
#relay3 = OutputDevice(5)

relay1 = OutputDevice(14)
relay2 = OutputDevice(2)
relay3 = OutputDevice(3)

# ── Configuration ─────────────────────────────────────────────────────────
CLOUD_API_BASE  = "http://pos.aptinet.com:3002"
CART_SERIAL_FILE = "/proc/cpuinfo"   # used to derive cart code on Pi


_camera_frames = {"camera1": None, "camera2": None}
_camera_locks = {"camera1": threading.Lock(), "camera2": threading.Lock()}

_CAMERA_INDEX = {"camera1": 0, "camera2": 1}
_picams = {}          # name -> Picamera2 instance
_picam_locks = {}      # name -> threading.Lock, guards mode switches
_preview_configs = {}
_still_configs = {}
_running = True

_CAMERA_VIDEO_PARAMS = {
    "camera1": {"width": "1920", "height": "1080",  "quality": "99", "framerate": "10"},
    "camera2": {"width": "1024", "height": "768", "quality": "60", "framerate": "10"},
}
# Map camera_id → rpicam-vid camera index
# Adjust these indices to match your physical wiring
# ── Audio config (must match Android) ────────────────────────────
SAMPLE_RATE = 16000
CHANNELS = 1
FORMAT = pyaudio.paInt16

# In-memory storage for active shopping carts
active_cart_products: Dict[str, List[Dict]] = {}
cart_last_updated: Dict[str, float] = {}
cart_summary: Dict[str, Dict] = {}




_pending_learning_frames = {}
MIN_CROP_DIM = 150  # pixels, tune based on your camera distance/FOV

# --------------------------------------------------------------------------
# HAILO DETECTOR (loaded once, reused for the lifetime of the process)
# --------------------------------------------------------------------------
 
class HailoDetector:
    """Thin wrapper around the stock yolov8m.hef used purely as a
    'is there a real object in this crop' quality gate. The Hailo-8
    only supports one active inference context at a time, so all
    access goes through self._lock.
    """
 
    def __init__(self, hef_path: str):
        self.hef = HEF(hef_path)
        self.target = VDevice()  # kept open for process lifetime
        configure_params = ConfigureParams.create_from_hef(
            self.hef, interface=HailoStreamInterface.PCIe
        )
        self.network_group = self.target.configure(self.hef, configure_params)[0]
        self.network_group_params = self.network_group.create_params()
 
        self.input_info = self.hef.get_input_vstream_infos()[0]
        self.output_info = self.hef.get_output_vstream_infos()[0]
        self.height, self.width = self.input_info.shape[0], self.input_info.shape[1]
 
        self.input_vstreams_params = InputVStreamParams.make(
            self.network_group, quantized=True, format_type=FormatType.UINT8
        )
        self.output_vstreams_params = OutputVStreamParams.make(
            self.network_group, quantized=False, format_type=FormatType.FLOAT32
        )
 
        self._lock = threading.Lock()
 
    def _preprocess(self, frame_bgr):
        rgb = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB)
        resized = cv2.resize(rgb, (self.width, self.height))
        return np.expand_dims(resized, axis=0).astype(np.uint8)
 
    @staticmethod
    def _max_score(output):
        best = 0.0
        for dets in output:          # per class
            for det in dets:          # per detection
                s = float(det[4])
                if s > best:
                    best = s
        return best
 
    def score_batch(self, crops):
        """Run inference on a list of BGR crops in a single activation.
        Returns a list of max-confidence scores (0.0 if nothing detected)."""
        if not crops:
            return []
 
        scores = []
        with self._lock:
            with InferVStreams(self.network_group, self.input_vstreams_params,
                                self.output_vstreams_params) as infer_pipeline:
                with self.network_group.activate(self.network_group_params):
                    for crop in crops:
                        input_data = {self.input_info.name: self._preprocess(crop)}
                        results = infer_pipeline.infer(input_data)
                        output = results[self.output_info.name][0]  # (num_classes, N, 5)
                        scores.append(self._max_score(output))
        return scores
 
 
# Instantiate ONCE at module load - this opens the Hailo VDevice.
hailo_detector = HailoDetector(HAILO_HEF_PATH)


# --------------------------------------------------------------------------
# FRAME COLLECTION
# --------------------------------------------------------------------------
 
async def _collect_after_frames(stop_event: asyncio.Event,
                                 max_frames=MAX_COLLECT_FRAMES,
                                 max_duration=MAX_COLLECT_SECONDS,
                                 poll_interval=COLLECT_POLL_INTERVAL):
    """Poll the cached camera1 frame and collect distinct frames from the
    moment scan-start fires until scan-complete sets stop_event - not on a
    fixed timer. max_frames/max_duration are just safety ceilings in case
    scan-complete is never called (dropped client, crash, etc.)."""
    frames = []
    last_bytes = None
    start = time.time()

    while (
        not stop_event.is_set()
        and len(frames) < max_frames
        and (time.time() - start) < max_duration
    ):
        jpg_bytes = _get_cached_frame("camera1")
        if jpg_bytes is not None and jpg_bytes != last_bytes:
            last_bytes = jpg_bytes
            arr = np.frombuffer(jpg_bytes, np.uint8)
            frame = cv2.imdecode(arr, cv2.IMREAD_COLOR)
            if frame is not None:
                frames.append(frame)

        # Wake immediately when stop_event fires instead of sleeping out
        # the full poll_interval - keeps scan-complete latency low.
        try:
            await asyncio.wait_for(stop_event.wait(), timeout=poll_interval)
        except asyncio.TimeoutError:
            pass  # normal poll tick

    # One last grab right at the moment of completion, in case the most
    # recent frame hasn't been picked up by a poll tick yet.
    if len(frames) < max_frames:
        jpg_bytes = _get_cached_frame("camera1")
        if jpg_bytes is not None and jpg_bytes != last_bytes:
            arr = np.frombuffer(jpg_bytes, np.uint8)
            frame = cv2.imdecode(arr, cv2.IMREAD_COLOR)
            if frame is not None:
                frames.append(frame)

    return frames

# --------------------------------------------------------------------------
# QUALITY / DIVERSITY HELPERS
# --------------------------------------------------------------------------
 
def _sharpness_score(crop):
    """Variance of Laplacian - higher = sharper / less motion blur."""
    gray = cv2.cvtColor(crop, cv2.COLOR_BGR2GRAY)
    return cv2.Laplacian(gray, cv2.CV_64F).var()

def _cutout_validity(crop):
    """Returns (non_white_ratio, std_dev) for an extract_product_cutout
    result. Low values on both => likely a false-positive cutout
    (near-empty mask -> almost entirely white)."""
    near_white = np.all(crop >= 250, axis=2)
    non_white_ratio = 1.0 - (np.count_nonzero(near_white) / near_white.size)
    std_dev = float(crop.std())
    return non_white_ratio, std_dev
# --------------------------------------------------------------------------
# HEAVY PROCESSING (runs in a worker thread, NOT the event loop)
# --------------------------------------------------------------------------
 
def _process_candidates(before_frame, after_frames):
    """CPU-heavy: cutout extraction + Hailo inference over all collected
    frames. Called via asyncio.to_thread so it doesn't block other
    requests. Returns the validated/scored candidate list."""
 
    candidates = []
    for after_frame in after_frames:
        crop = extract_product_cutout(before_frame, after_frame, debug=False)
        if crop is not None:
            candidates.append({"crop": crop})
 
    if not candidates:
        return []
 
    hailo_scores = hailo_detector.score_batch([c["crop"] for c in candidates])
 
    validated = []
    for cand, hscore in zip(candidates, hailo_scores):
        non_white_ratio, std_dev = _cutout_validity(cand["crop"])
 
        print(
            f"    candidate: shape={cand['crop'].shape} "
            f"non_white={non_white_ratio:.3f} std={std_dev:.1f} hailo={hscore:.3f}"
        )
 
        if non_white_ratio < MIN_NON_WHITE_RATIO or std_dev < MIN_STD_DEV:
            continue
 
        cand["hailo_score"] = hscore
        cand["non_white_ratio"] = non_white_ratio
        cand["std_dev"] = std_dev
        cand["sharpness"] = _sharpness_score(cand["crop"])
        validated.append(cand)
 
    if not validated:
        return []
 
    # ---- Quality Ranking ----
    sharp_vals = [c["sharpness"] for c in validated]
    smin, smax = min(sharp_vals), max(sharp_vals)
    srange = max(smax - smin, 1e-6)
 
    nwr_vals = [c["non_white_ratio"] for c in validated]
    nmin, nmax = min(nwr_vals), max(nwr_vals)
    nrange = max(nmax - nmin, 1e-6)
 
    for cand in validated:
        sharp_norm = (cand["sharpness"] - smin) / srange
        nwr_norm = (cand["non_white_ratio"] - nmin) / nrange
        cand["composite"] = (
            0.5 * sharp_norm
            + 0.3 * nwr_norm
            + 0.2 * cand["hailo_score"]  # bonus, often 0 - that's fine
        )
 
    validated.sort(key=lambda c: c["composite"], reverse=True)
    return validated

 
def _avg_hash(crop, hash_size=8):
    """Cheap perceptual hash for near-duplicate detection."""
    gray = cv2.cvtColor(crop, cv2.COLOR_BGR2GRAY)
    resized = cv2.resize(gray, (hash_size, hash_size), interpolation=cv2.INTER_AREA)
    avg = resized.mean()
    return resized > avg  # 8x8 boolean array
 
 
def _hamming_distance(h1, h2):
    return int(np.count_nonzero(h1 != h2))
 
 
def _select_diverse_top_k(ranked_candidates, k=TOP_K_IMAGES, min_hamming=DIVERSITY_MIN_HAMMING):
    """ranked_candidates: list of dicts sorted by 'composite' score (desc),
    each containing 'crop'. Greedily pick up to k images, skipping near
    duplicates of already-selected images. If diversity filtering leaves
    fewer than k, fill remaining slots with next-best regardless."""
    hashes = [_avg_hash(c["crop"]) for c in ranked_candidates]
    selected_idx = []
 
    for i in range(len(ranked_candidates)):
        if all(_hamming_distance(hashes[i], hashes[j]) >= min_hamming for j in selected_idx):
            selected_idx.append(i)
            if len(selected_idx) >= k:
                break
 
    if len(selected_idx) < k:
        for i in range(len(ranked_candidates)):
            if i not in selected_idx:
                selected_idx.append(i)
                if len(selected_idx) >= k:
                    break
 
    return [ranked_candidates[i] for i in selected_idx]
 
 
# --------------------------------------------------------------------------
# UPLOAD
# --------------------------------------------------------------------------
 
def send_product_gallery_to_server(barcode, images):
    """images: list of dicts with 'crop' (np array), 'hailo_score', 'sharpness'."""
    images_b64 = []
    for item in images:
        _, buffer = cv2.imencode(".jpg", item["crop"], [int(cv2.IMWRITE_JPEG_QUALITY), 95])
        images_b64.append({
            "image": base64.b64encode(buffer.tobytes()).decode(),
            "hailo_score": round(item["hailo_score"], 3),
            "sharpness": round(item["sharpness"], 1),
        })
 
    payload = {"barcode": barcode, "images": images_b64}
 
    try:
        r = _reg_requests.post(f"{CLOUD_API_BASE}/learn-product-gallery", json=payload, timeout=30)
        print("LEARN GALLERY:", r.status_code, r.text)
        return r.status_code == 200
    except Exception as e:
        print("ERROR SENDING GALLERY:", e)
        return False


def identify_product_crop(crop):

    try:

        _, buffer = cv2.imencode(
            ".jpg",
            crop
        )

        image_b64 = base64.b64encode(
            buffer.tobytes()
        ).decode()

        payload = {
            "image": image_b64
        }

        r = _reg_requests.post(
            f"{CLOUD_API_BASE}/recognize-product",
            json=payload,
            timeout=20
        )

        print(
            "RECOGNIZE STATUS:",
            r.status_code
        )

        print(
            "RECOGNIZE RESPONSE:",
            r.text
        )

        if r.status_code != 200:
            return None

        data = r.json()

        if not data.get("success"):
            return None

        return data.get("result")

    except Exception as e:

        print(
            "RECOGNITION ERROR:",
            e
        )

        return None

def get_latest_basket_frame():
    jpg_bytes = _get_cached_frame("camera1")
    if jpg_bytes is None:
        return None
    arr = np.frombuffer(jpg_bytes, np.uint8)
    return cv2.imdecode(arr, cv2.IMREAD_COLOR)
    
def extract_product_cutout(before_frame, after_frame, debug=True):

    # --------------------------------------------------
    # PREPROCESS
    # --------------------------------------------------

    gray_before = cv2.cvtColor(before_frame, cv2.COLOR_BGR2GRAY)
    gray_after = cv2.cvtColor(after_frame, cv2.COLOR_BGR2GRAY)

    gray_before = cv2.GaussianBlur(gray_before, (5, 5), 0)
    gray_after = cv2.GaussianBlur(gray_after, (5, 5), 0)

    h, w = gray_before.shape
    frame_area = h * w

    # --------------------------------------------------
    # DETECT NEW OBJECT ONLY
    # (better than absdiff for shopping cart)
    # --------------------------------------------------

    diff = cv2.subtract(gray_after, gray_before)

    mean_diff = diff.mean()

    thresh_val = max(
        20,
        min(
            50,
            int(mean_diff * 4)
        )
    )

    _, mask = cv2.threshold(
        diff,
        thresh_val,
        255,
        cv2.THRESH_BINARY
    )

    # --------------------------------------------------
    # CLEANUP
    # --------------------------------------------------

    kernel = np.ones((7, 7), np.uint8)

    mask = cv2.morphologyEx(
        mask,
        cv2.MORPH_CLOSE,
        kernel,
        iterations=2
    )

    mask = cv2.dilate(
        mask,
        kernel,
        iterations=1
    )

    # --------------------------------------------------
    # REMOVE BORDER NOISE
    # --------------------------------------------------

    border = 20

    mask[:border, :] = 0
    mask[-border:, :] = 0
    mask[:, :border] = 0
    mask[:, -border:] = 0

    # --------------------------------------------------
    # KEEP ONLY LARGE CONNECTED COMPONENTS
    # --------------------------------------------------

    num_labels, labels, stats, _ = cv2.connectedComponentsWithStats(mask)

    clean_mask = np.zeros_like(mask)

    components = []

    for i in range(1, num_labels):

        area = stats[i, cv2.CC_STAT_AREA]

        if area < 3000:
            continue

        x = stats[i, cv2.CC_STAT_LEFT]
        y = stats[i, cv2.CC_STAT_TOP]
        cw = stats[i, cv2.CC_STAT_WIDTH]
        ch = stats[i, cv2.CC_STAT_HEIGHT]

        if area > frame_area * 0.5:
            continue

        aspect = cw / max(ch, 1)

        if aspect > 4.0 or aspect < 0.2:
            continue

        cx = x + cw / 2
        cy = y + ch / 2

        dist_from_center = np.sqrt(
            (cx - w / 2) ** 2 +
            (cy - h / 2) ** 2
        )

        score = area - dist_from_center * 2

        components.append(
            (
                score,
                area,
                x,
                y,
                cw,
                ch,
                i
            )
        )

    if not components:
        return None

    # --------------------------------------------------
    # BEST COMPONENT
    # --------------------------------------------------

    (
        _,
        area,
        x,
        y,
        cw,
        ch,
        label_id
    ) = max(components, key=lambda c: c[0])

    clean_mask[labels == label_id] = 255

    # --------------------------------------------------
    # FILL SMALL HOLES
    # --------------------------------------------------

    clean_mask = cv2.morphologyEx(
        clean_mask,
        cv2.MORPH_CLOSE,
        np.ones((11, 11), np.uint8),
        iterations=1
    )

    # --------------------------------------------------
    # WHITE BACKGROUND
    # --------------------------------------------------

    white_bg = np.full_like(after_frame, 255)

    cutout = np.where(
        clean_mask[..., None] > 0,
        after_frame,
        white_bg
    )

    # --------------------------------------------------
    # TIGHT CROP
    # --------------------------------------------------

    margin = max(
        8,
        int(min(cw, ch) * 0.05)
    )

    x1 = max(0, x - margin)
    y1 = max(0, y - margin)

    x2 = min(w, x + cw + margin)
    y2 = min(h, y + ch + margin)

    cutout = cutout[y1:y2, x1:x2]

    if cutout.size == 0:
        return None

    # --------------------------------------------------
    # OPTIONAL UPSCALE FOR CLIP
    # --------------------------------------------------

    target_size = 512

    hh, ww = cutout.shape[:2]

    scale = target_size / max(hh, ww)

    if scale > 1:

        cutout = cv2.resize(
            cutout,
            None,
            fx=scale,
            fy=scale,
            interpolation=cv2.INTER_CUBIC
        )

    # --------------------------------------------------
    # DEBUG
    # --------------------------------------------------

    if debug:

        cv2.imwrite(
            "/home/asmsaf/product_learning/debug_diff.jpg",
            diff
        )

        cv2.imwrite(
            "/home/asmsaf/product_learning/debug_mask.jpg",
            clean_mask
        )

        cv2.imwrite(
            "/home/asmsaf/product_learning/debug_cutout.jpg",
            cutout
        )

    return cutout


def extract_new_product(before_frame, after_frame, debug=True):
    # Slight blur to suppress sensor noise before diffing
    gray1 = cv2.GaussianBlur(cv2.cvtColor(before_frame, cv2.COLOR_BGR2GRAY), (5, 5), 0)
    gray2 = cv2.GaussianBlur(cv2.cvtColor(after_frame, cv2.COLOR_BGR2GRAY), (5, 5), 0)
 
    diff = cv2.absdiff(gray1, gray2)
 
    mean_diff = diff.mean()
    thresh_val = max(25, min(60, int(mean_diff * 3)))
    _, thresh = cv2.threshold(diff, thresh_val, 255, cv2.THRESH_BINARY)
 
    kernel = np.ones((7, 7), np.uint8)
    thresh = cv2.morphologyEx(thresh, cv2.MORPH_CLOSE, kernel, iterations=2)
    thresh = cv2.dilate(thresh, kernel, iterations=1)
 
    border = 15
    h, w = thresh.shape
    thresh[:border, :] = 0
    thresh[-border:, :] = 0
    thresh[:, :border] = 0
    thresh[:, -border:] = 0
 
    contours, _ = cv2.findContours(thresh, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    if not contours:
        return None
 
    frame_area = h * w
 
    # ---- pass 1: cheap geometric filters only ----
    # (bounding boxes are computed BEFORE anything references them now -
    # this is the line that used to crash/no-op due to the ordering bug)
    candidates = []
    for c in contours:
        area = cv2.contourArea(c)
        if area < 3000:
            continue
 
        x, y, cw, ch = cv2.boundingRect(c)
 
        if area > frame_area * 0.5:
            continue
 
        aspect = cw / ch if ch > 0 else 0
        if aspect > 4.0 or aspect < 0.2:
            continue
 
        candidates.append((area, x, y, cw, ch, c))
 
    if not candidates:
        return None
 
    # ---- pass 2: reject hand/arm-like blobs, walk biggest-first ----
    candidates.sort(key=lambda t: t[0], reverse=True)
 
    chosen = None
    for area, x, y, cw, ch, c in candidates:
        if _touches_border(x, y, cw, ch, w, h, border=15):
            if debug:
                print(f"  skip contour @({x},{y}) {cw}x{ch}: touches border")
            continue
 
        comp_mask = np.zeros_like(thresh)
        cv2.drawContours(comp_mask, [c], -1, 255, thickness=cv2.FILLED)
 
        is_handlike, skin_ratio, solidity = _blob_is_handlike(comp_mask, after_frame)
        if is_handlike:
            if debug:
                print(f"  skip contour @({x},{y}) {cw}x{ch}: "
                      f"skin={skin_ratio:.2f} solidity={solidity:.2f}")
            continue
 
        if debug:
            print(f"  accept contour @({x},{y}) {cw}x{ch}: "
                  f"skin={skin_ratio:.2f} solidity={solidity:.2f}")
        chosen = (area, x, y, cw, ch)
        break
 
    if chosen is None:
        return None
 
    area, x, y, cw, ch = chosen
 
    # Scale margin with object size instead of fixed 40px
    margin = max(15, int(min(cw, ch) * 0.15))
 
    x1 = max(0, x - margin)
    y1 = max(0, y - margin)
    x2 = min(after_frame.shape[1], x + cw + margin)
    y2 = min(after_frame.shape[0], y + ch + margin)
 
    crop = after_frame[y1:y2, x1:x2]
 
    if crop.size == 0:
        return None
 
    if debug:
        cv2.imwrite("/tmp/debug_thresh.jpg", thresh)
        cv2.imwrite("/tmp/debug_before.jpg", before_frame)
        cv2.imwrite("/tmp/debug_after.jpg", after_frame)
        cv2.imwrite("/tmp/debug_crop.jpg", crop)
 
    return crop


def send_product_crop_to_server(barcode, crop):
    _, buffer = cv2.imencode(".jpg", crop)
    image_b64 = base64.b64encode(buffer.tobytes()).decode()
    payload = {"barcode": barcode, "image": image_b64}
    try:
        r = _reg_requests.post(f"{CLOUD_API_BASE}/learn-product-image", json=payload, timeout=20)
        print("LEARN IMAGE:", r.status_code, r.text)
        return r.status_code == 200
    except Exception as e:
        print("ERROR SENDING IMAGE:", e)
        return False

def _contour_solidity(component_mask):
    """contour_area / convex_hull_area for the largest contour in a binary
    mask. Close to 1.0 for a roughly-convex product silhouette; noticeably
    lower for a hand/forearm shape with finger gaps."""
    contours, _ = cv2.findContours(component_mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    if not contours:
        return 0.0
    c = max(contours, key=cv2.contourArea)
    area = cv2.contourArea(c)
    if area <= 0:
        return 0.0
    hull = cv2.convexHull(c)
    hull_area = cv2.contourArea(hull)
    if hull_area <= 0:
        return 0.0
    return float(area / hull_area)
 



def _skin_ratio(crop):
    """Fraction of pixels matching a skin-tone heuristic in YCrCb space.
    Not a hard reject by itself (wood/tan products would false-positive) -
    use as a penalty term alongside your other quality signals."""
    ycrcb = cv2.cvtColor(crop, cv2.COLOR_BGR2YCrCb)
    lower = np.array([0, 135, 85], dtype=np.uint8)
    upper = np.array([255, 180, 135], dtype=np.uint8)
    mask = cv2.inRange(ycrcb, lower, upper)
    return float(np.count_nonzero(mask)) / mask.size
 
 
def _touches_border(x, y, cw, ch, w, h, border=20, pad=4):
    """True if the bbox runs right up against the (already-blanked) frame
    edge - almost always means an arm/hand is still reaching into frame,
    rather than a self-contained placed object."""
    return (
        x <= border + pad or
        y <= border + pad or
        (x + cw) >= w - border - pad or
        (y + ch) >= h - border - pad
    )


def _component_skin_ratio(component_mask, region_bgr):
    """Skin-tone fraction computed ONLY over this component's own pixels,
    so the ratio isn't diluted by background or by a white-fill that
    hasn't been applied yet. Distinct from the existing whole-crop
    _skin_ratio(), which is better suited for scoring a final candidate
    image rather than gating an individual blob."""
    obj_pixels = int(np.count_nonzero(component_mask))
    if obj_pixels == 0:
        return 0.0
    ycrcb = cv2.cvtColor(region_bgr, cv2.COLOR_BGR2YCrCb)
    lower = np.array([0, 135, 85], dtype=np.uint8)
    upper = np.array([255, 180, 135], dtype=np.uint8)
    skin_mask = cv2.inRange(ycrcb, lower, upper)
    skin_mask = cv2.bitwise_and(skin_mask, component_mask)
    skin_pixels = int(np.count_nonzero(skin_mask))
    return skin_pixels / obj_pixels


def _blob_is_handlike(component_mask, region_bgr):
    """Combined shape + skin-tone gate for a single connected component.
    Returns (is_handlike, skin_ratio, solidity) so callers can log the
    actual numbers while tuning thresholds."""
    solidity = _contour_solidity(component_mask)
    skin_ratio = _component_skin_ratio(component_mask, region_bgr)
    is_handlike = (solidity < MIN_SOLIDITY) or (skin_ratio > MAX_SKIN_RATIO)
    return is_handlike, skin_ratio, solidity


def _select_settled_frames(after_frames, max_count=5, still_thresh=STILL_FRAME_DIFF_THRESH):
    """From the sequence of frames collected during a scan, return the
    trailing run of frames where the scene has stopped changing - i.e.
    the point after the customer's hand has been withdrawn and only the
    placed product remains. Falls back to just the last frame if the
    scene never visibly settles within the collection window, which is
    still at least as good as today's "use every frame" behavior."""
    if len(after_frames) <= 1:
        return after_frames
 
    grays = [cv2.cvtColor(f, cv2.COLOR_BGR2GRAY) for f in after_frames]
    settled_from = len(after_frames) - 1  # default: trust only the last frame
 
    for i in range(len(grays) - 1, 0, -1):
        diff = cv2.absdiff(grays[i], grays[i - 1]).mean()
        if diff <= still_thresh:
            settled_from = i - 1
        else:
            break
 
    settled = after_frames[settled_from:]
    if not settled:
        settled = after_frames[-1:]
    return settled[-max_count:] if len(settled) > max_count else settled



@app.post("/product-scan-start")
async def product_scan_start(request: Request):
    data = await request.json()
    barcode = data.get("barcode")

    frame_before = get_latest_basket_frame()
    if frame_before is None:
        return {"success": False, "error": "Basket camera not ready"}

    print("SCAN STARTED:", barcode, "frame shape:", frame_before.shape)

    stop_event = asyncio.Event()
    collection_task = asyncio.create_task(_collect_after_frames(stop_event))

    _pending_learning_frames[barcode] = {
        "before": frame_before,
        "task": collection_task,
        "stop_event": stop_event,
    }
    return {"success": True}



@app.post("/product-scan-complete")
async def product_scan_complete(request: Request):
    data = await request.json()
    barcode = data.get("barcode")
 
    pending = _pending_learning_frames.pop(barcode, None)
    if pending is None:
        return {"success": False, "error": "No before frame"}
 
    before_frame = pending["before"]
 
    pending["stop_event"].set()
    after_frames = await pending["task"]
 
    print(f"SCAN COMPLETE: {barcode} - collected {len(after_frames)} after-frames")
 
    if not after_frames:
        return {"success": False, "error": "No frames captured after scan"}
 
    # NEW: focus extraction on the trailing run of frames where motion
    # has actually stopped (hand withdrawn), instead of every collected
    # frame including ones mid-placement.
    settled_frames = _select_settled_frames(after_frames)
    print(f"  using {len(settled_frames)} settled frame(s) out of {len(after_frames)} collected")
 
    # ---- Difference Detection -> Candidate Crops ----
    candidates = []
    for after_frame in settled_frames:
        crop = extract_new_product(before_frame, after_frame, debug=False)
        if crop is not None:
            candidates.append({"crop": crop})
 
    print(f"  {len(candidates)} candidate crops from {len(settled_frames)} settled frames")
 
    if not candidates:
        return {"success": False, "error": "Could not detect a new product"}
 
    # ---- Hailo scoring (ranking signal only - NOT a hard gate) ----
    # hailo_detector wraps a stock COCO-trained yolov8m.hef. COCO has no
    # "retail product box" class, so its confidence on arbitrary packaging
    # is unreliable and very orientation-dependent: the same box lying on
    # its side vs. standing on end presents completely different visual
    # features to a model that's never seen that box before, so a real,
    # cleanly-extracted product photo can legitimately score near 0.
    #
    # Requiring score >= MIN_HAILO_SCORE as a hard gate (the old behavior)
    # throws away perfectly good crops the moment Hailo doesn't happen to
    # recognize the object - which is the common case for most store
    # products, not the exception, and is what caused every candidate to
    # get rejected here even though extraction worked fine.
    #
    # extract_new_product() already rejects hands/arms/noise via its own
    # border/solidity/skin-ratio checks before a crop is ever returned, so
    # that is the real "is this a placed object" gate now. Hailo is kept
    # purely as a ranking signal: when it does recognize something, that
    # candidate gets nudged up; when it scores 0 (very common), nothing
    # is lost and the candidate still gets uploaded.
    scores = hailo_detector.score_batch([c["crop"] for c in candidates])
    for cand, score in zip(candidates, scores):
        cand["hailo_score"] = score
 
    print(f"  hailo scores: {[round(s, 3) for s in scores]} (informational only - not used to reject)")
 
    validated = candidates
 
    # ---- Quality Ranking ----
    for cand in validated:
        cand["sharpness"] = _sharpness_score(cand["crop"])
        cand["skin_ratio"] = _skin_ratio(cand["crop"])  # tie-breaker penalty
 
    sharpness_vals = [c["sharpness"] for c in validated]
    smin, smax = min(sharpness_vals), max(sharpness_vals)
    srange = max(smax - smin, 1e-6)
 
    for cand in validated:
        sharpness_norm = (cand["sharpness"] - smin) / srange
        skin_penalty = min(cand["skin_ratio"] * 2.0, 1.0)
        cand["composite"] = (
            0.55 * sharpness_norm
            + 0.3 * cand["hailo_score"]  # bonus when Hailo does recognize something
            - 0.25 * skin_penalty
        )
 
    validated.sort(key=lambda c: c["composite"], reverse=True)
 
    # ---- Top Diverse Images ----
    top_images = _select_diverse_top_k(validated, k=TOP_K_IMAGES)
 
    for c in top_images:
        print(f"  selected crop {c['crop'].shape} hailo={c['hailo_score']:.2f} "
              f"sharpness={c['sharpness']:.1f} skin={c['skin_ratio']:.2f} "
              f"composite={c['composite']:.3f}")
 
    gallery_payload = [
        {
            "crop": resize_for_transmission(c["crop"], max_dim=800),
            "hailo_score": c["hailo_score"],
            "sharpness": c["sharpness"],
        }
        for c in top_images
    ]
 
    ok = send_product_gallery_to_server(barcode, gallery_payload)
 
    prediction = identify_product_crop(gallery_payload[0]["crop"])
    print("PREDICTION:", prediction)
 
    cv2.imwrite(f"/tmp/debug_best_{barcode}.jpg", top_images[0]["crop"])
 
    return {
        "success": ok,
        "prediction": prediction,
        "images_uploaded": len(gallery_payload),
        "hailo_scores": [round(c["hailo_score"], 3) for c in top_images],
    }








def resize_for_transmission(crop, max_dim=800):
    h, w = crop.shape[:2]
    scale = max_dim / max(h, w)
    if scale < 1:
        crop = cv2.resize(crop, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_AREA)
    return crop

# Cleanup old carts (older than 30 minutes)
def cleanup_old_carts():
    now = time.time()
    to_remove = [cart for cart, ts in cart_last_updated.items() if now - ts > 1800]
    for cart in to_remove:
        active_cart_products.pop(cart, None)
        cart_last_updated.pop(cart, None)



def _get_local_ip() -> str:
    """Return the Pi's LAN IP address (not 127.0.0.1)."""
    try:
        # Connect to an external address (no data sent) just to
        # discover which local interface the OS would use.
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
            s.connect(("8.8.8.8", 80))
            return s.getsockname()[0]
    except Exception:
        return "127.0.0.1"


def _read_cart_serial() -> str:
    """
    Read Raspberry Pi CPU serial from /proc/cpuinfo.
    Falls back to hostname if not found.
    
    Example: "d017ba1037980cbb" → returns "37980CBB" (last 8 chars, uppercase)
    """
    try:
        with open("/proc/cpuinfo") as f:
            for line in f:
                if line.startswith("Serial"):
                    # line looks like: "Serial\t\t: d017ba1037980cbb"
                    serial = line.split(":")[1].strip()
                    code   = serial[-8:].upper()
                    print(f"✅ Cart serial: {serial} → code: {code}")
                    return serial
    except Exception as e:
        print(f"⚠️ Could not read serial: {e}")

    fallback = socket.gethostname()
    print(f"⚠️ Using hostname as cart code: {fallback}")
    return fallback


def _register_with_cloud():
    """
    POST our current IP to the cloud api.py so it can proxy
    camera requests to us.  Retries up to 5 times on failure.
    """
    cart_code = _read_cart_serial()
    cart_ip   = _get_local_ip()

    for attempt in range(1, 6):
        try:
            resp = _reg_requests.post(
                f"{CLOUD_API_BASE}/api/cart/register",
                json={"cartCode": cart_code, "cartIp": cart_ip},
                timeout=10,
            )
            if resp.status_code == 200 and resp.json().get("success"):
                print(f"✅ Registered with cloud: {cart_code} @ {cart_ip}")
                return
            print(f"⚠️ Registration attempt {attempt} failed: {resp.text[:80]}")
        except Exception as exc:
            print(f"⚠️ Registration attempt {attempt} error: {exc}")

        import time as _t
        _t.sleep(5 * attempt)   # exponential back-off

    print("❌ Could not register with cloud after 5 attempts – "
          "camera proxy will not work until next restart")
# ── Single-frame capture (uses rpicam-jpeg) ────────────────────────────────


# ── Helper: get cached frame (or None) ────────────────────────────────────

# ── Helper: build JSON snapshot response ──────────────────────────────────


# ══════════════════════════════════════════════════════════════════════════════
# ENDPOINT 1 – Single camera snapshot (JSON + base64)
# GET /camera/{camera_id}/snapshot
# camera_id: "camera1" | "camera2"
# ══════════════════════════════════════════════════════════════════════════════




# ══════════════════════════════════════════════════════════════════════════════
# ENDPOINT 2 – Both cameras snapshot in one call
# GET /camera/both/snapshot
# ══════════════════════════════════════════════════════════════════════════════
def _mjpeg_reader(camera_id: str, cam_index: int, stop_event: threading.Event):
    params = _CAMERA_VIDEO_PARAMS.get(camera_id, _CAMERA_VIDEO_PARAMS["camera1"])

    while not stop_event.is_set():
        print(f"▶️ [{camera_id}] Starting rpicam-vid (index {cam_index})...")
        try:
            proc = subprocess.Popen(
                [
                    "rpicam-vid",
                    "--camera",    str(cam_index),
                    "-t",          "0",
                    "--width",     params["width"],
                    "--height",    params["height"],
                    "--framerate", params["framerate"],
                    "--codec",     "mjpeg",
                    "--quality",   params["quality"],
                    "--nopreview",
                    "--denoise",   "cdn_fast",
                    "--hflip",
                    "-o",          "-",
                ],
                stdout=subprocess.PIPE,
                stderr=subprocess.DEVNULL,
            )

            buf = b""
            while not stop_event.is_set():
                chunk = proc.stdout.read(8192)
                if not chunk:
                    break
                buf += chunk

                while True:
                    start = buf.find(b'\xff\xd8')
                    if start == -1:
                        buf = b""
                        break
                    end = buf.find(b'\xff\xd9', start + 2)
                    if end == -1:
                        buf = buf[start:]
                        break
                    frame = buf[start:end + 2]
                    buf   = buf[end + 2:]
                    if len(frame) > 500:
                        with _camera_locks[camera_id]:
                            _camera_frames[camera_id] = frame

        except Exception as e:
            print(f"❌ [{camera_id}] Reader error: {e}")
        finally:
            try:
                proc.kill()
            except Exception:
                pass

        if not stop_event.is_set():
            print(f"🔄 [{camera_id}] Restarting in 2s...")
            time.sleep(2)

    print(f"⏹️ [{camera_id}] Reader stopped")


_cam_stop_event = threading.Event()

def _start_camera_readers():
    """Call once at startup. Spawns one reader thread per camera."""
    for cam_id, idx in _CAMERA_INDEX.items():
        t = threading.Thread(
            target=_mjpeg_reader,
            args=(cam_id, idx, _cam_stop_event),
            daemon=True,
            name=f"cam-{cam_id}",
        )
        t.start()
        print(f"▶️ Camera reader started: {cam_id} (index {idx})")


def _get_cached_frame(camera_id: str) -> bytes | None:
    with _camera_locks[camera_id]:
        return _camera_frames[camera_id]


def _snapshot_response(camera_id: str) -> dict:
    frame = _get_cached_frame(camera_id)
    if frame is None:
        return {
            "success":   False,
            "camera_id": camera_id,
            "error":     "No frame yet – camera still starting up",
            "timestamp": datetime.now().isoformat(),
        }
    return {
        "success":      True,
        "camera_id":    camera_id,
        "image_base64": base64.b64encode(frame).decode(),
        "content_type": "image/jpeg",
        "size_bytes":   len(frame),
        "timestamp":    datetime.now().isoformat(),
    }

@app.get("/camera/both/snapshot")
def get_both_cameras_snapshot():
    def build(cam_id: str) -> dict:
        frame = _get_cached_frame(cam_id)
        return {
            "label":        "Front – Customer" if cam_id == "camera1" else "Back – Basket",
            "available":    frame is not None,
            "image_base64": base64.b64encode(frame).decode() if frame else None,
            "content_type": "image/jpeg" if frame else None,
            "size_bytes":   len(frame) if frame else 0,
            "error":        None if frame else "No frame yet",
        }
    cameras = {cam: build(cam) for cam in _camera_frames}
    return {"success": any(c["available"] for c in cameras.values()),
            "timestamp": datetime.now().isoformat(), "cameras": cameras}


@app.get("/camera/{camera_id}/snapshot")
def get_camera_snapshot(camera_id: str):
    if camera_id not in _camera_frames:
        raise HTTPException(status_code=400, detail=f"Unknown camera_id: {camera_id!r}")
    return _snapshot_response(camera_id)


def _mjpeg_generator_sync(camera_id: str):
    """
    Pure sync generator — runs in uvicorn's threadpool.
    Keeps connection alive with keep-alive frames.
    """
    boundary = b"--frame\r\nContent-Type: image/jpeg\r\n\r\n"
    keepalive = b"--frame\r\nContent-Type: image/jpeg\r\n\r\n"
    
    # Wait for first frame (up to 5s)
    deadline = time.time() + 5
    while time.time() < deadline:
        frame = _get_cached_frame(camera_id)
        if frame is not None:
            break
        time.sleep(0.1)
    
    last_sent = None
    
    while True:
        frame = _get_cached_frame(camera_id)
        if frame is not None and frame is not last_sent:
            last_sent = frame
            yield boundary + frame + b"\r\n"
        time.sleep(0.05)   # 20 FPS max


@app.get("/camera/{camera_id}/stream")
def stream_camera(camera_id: str):   # ← sync def, not async
    if camera_id not in _camera_frames:
        raise HTTPException(status_code=400, detail=f"Unknown camera_id: {camera_id!r}")
    return StreamingResponse(
        _mjpeg_generator_sync(camera_id),
        media_type="multipart/x-mixed-replace; boundary=frame",
        headers={
            "Cache-Control":     "no-cache",
            "X-Accel-Buffering": "no",
            "Connection":        "keep-alive",
        },
    )

@app.get("/camera/debug")
def camera_debug():
    return {
        "camera1_has_frame": _camera_frames["camera1"] is not None,
        "camera1_size": len(_camera_frames["camera1"]) if _camera_frames["camera1"] else 0,
        "camera2_has_frame": _camera_frames["camera2"] is not None,
        "camera2_size": len(_camera_frames["camera2"]) if _camera_frames["camera2"] else 0,
    }
# ══════════════════════════════════════════════════════════════════════════════
# ENDPOINT 3 – MJPEG live stream (~2 FPS)
# GET /camera/{camera_id}/stream
# Open in <img> tag or Android WebView
# ══════════════════════════════════════════════════════════════════════════════

# Active streaming control


def _mjpeg_generator(camera_id: str):
    """Yield MJPEG frames until client disconnects."""
    boundary = b"--frame\r\nContent-Type: image/jpeg\r\n\r\n"

    _ensure_streaming(camera_id)

    try:
        while True:
            frame = _get_cached_frame(camera_id)
            if frame:
                yield boundary + frame + b"\r\n"
            # ~1.5 FPS – safe for Pi without overloading
            threading.Event().wait(0.65)
    except GeneratorExit:
        pass

@app.get("/camera/{camera_id}/stream")
async def stream_camera(camera_id: str):
    """
    MJPEG live stream for a single camera (~1.5 FPS).
    Safe to open directly in an Android WebView or <img> tag.
    """
    if camera_id not in _CAMERA_INDEX:
        raise HTTPException(status_code=400,
                            detail=f"Unknown camera_id: '{camera_id}'")

    return StreamingResponse(
        _mjpeg_generator(camera_id),
        media_type="multipart/x-mixed-replace; boundary=frame",
        headers={
            "Cache-Control":     "no-cache",
            "X-Accel-Buffering": "no",
        },
    )


# ══════════════════════════════════════════════════════════════════════════════
# ENDPOINT 4 – Camera health check (no capture)
# GET /camera/status
# ══════════════════════════════════════════════════════════════════════════════

@app.get("/camera/status")
async def camera_status():
    """
    Returns which cameras have cached frames and whether
    streaming threads are active.  Does NOT capture new frames.
    """
    status = {}
    for cam_id in _CAMERA_INDEX:
        frame = _get_cached_frame(cam_id)
        with _stream_lock:
            streaming = (
                cam_id in _stream_threads
                and _stream_threads[cam_id].is_alive()
            )
        status[cam_id] = {
            "has_cached_frame": frame is not None,
            "cached_bytes":     len(frame) if frame else 0,
            "streaming":        streaming,
        }

    return {
        "success":   True,
        "timestamp": datetime.now().isoformat(),
        "cameras":   status,
    }

# ====================== AUDIO PLAYBACK ======================

@app.post("/play-audio")
async def play_audio(data: dict):
    try:
        audio_base64 = data.get("audio_base64")
        cart_code    = data.get("cartCode", "unknown")
        audio_format = data.get("format", "m4a")   # Android sends m4a

        if not audio_base64:
            return {"success": False, "error": "No audio data"}

        print(f"🎵 Received audio | cart={cart_code} | format={audio_format} | size={len(audio_base64)} chars")

        audio_bytes = base64.b64decode(audio_base64)

        # Run playback in background so we return 200 immediately
        asyncio.create_task(_play_async(audio_bytes, audio_format, cart_code))

        return {"success": True, "cartCode": cart_code}

    except Exception as e:
        print(f"❌ Audio error: {e}")
        return {"success": False, "error": str(e)}


# ── Background playback ───────────────────────────────────────────────────────

async def _play_async(audio_bytes: bytes, audio_format: str, cart_code: str):
    """Decode and play audio without blocking the API."""
    loop = asyncio.get_event_loop()
    await loop.run_in_executor(
        None, _play_blocking, audio_bytes, audio_format, cart_code
    )

def _get_best_aplay_device() -> str:
    """
    Auto-detect best audio output, verified by actually opening it.
    Priority: USB > 3.5mm > HDMI > default
    """
    try:
        result = subprocess.run(['aplay', '-l'], capture_output=True, text=True)
        lines  = result.stdout.splitlines()

        # Build priority-ordered candidate list
        candidates = []

        for line in lines:
            l = line.lower()
            match = re.search(r'card (\d+).*device (\d+)', line, re.IGNORECASE)
            if not match:
                continue
            card, dev = match.group(1), match.group(2)

            if 'usb' in l:
                candidates.insert(0, (f'plughw:{card},{dev}', 'USB'))
            elif 'bcm2835' in l and 'headphone' in l:
                candidates.append((f'plughw:{card},{dev}', '3.5mm'))
            elif 'hdmi' in l:
                candidates.append((f'plughw:{card},{dev}', 'HDMI'))

        # Always add these fallbacks at the end
        candidates.append(('default', 'default'))
        candidates.append(('pulse',   'pulse'))

        # Test each device with a silent sample
        silent = b'\x00' * 3200   # 0.1s of silence at 16kHz mono s16le

        for device, label in candidates:
            print(f"  🔍 Testing {label}: {device}")
            test = subprocess.run(
                ['aplay', '-D', device,
                 '-f', 'S16_LE', '-r', '16000', '-c', '1', '-'],
                input=silent,
                capture_output=True,
                timeout=5
            )
            if test.returncode == 0:
                print(f"  ✅ Using {label}: {device}")
                return device
            else:
                err = test.stderr.decode().strip().splitlines()
                # Show only last line (actual error, not ALSA spam)
                print(f"  ✗  {label} failed: {err[-1] if err else 'unknown'}")

    except Exception as e:
        print(f"  ⚠️  Device detection error: {e}")

    print("  ⚠️  All devices failed — using default")
    return 'default'


# Cache at startup — no need to detect every playback
_APLAY_DEVICE: str | None = None

def _get_cached_device() -> str:
    global _APLAY_DEVICE
    if _APLAY_DEVICE is None:
        _APLAY_DEVICE = _get_best_aplay_device()
    return _APLAY_DEVICE

def _play_blocking(audio_bytes: bytes, audio_format: str, cart_code: str):
    try:
        print(f"▶️  Playing | format={audio_format} | size={len(audio_bytes)} bytes")

        if audio_format != "pcm_s16le":
            with tempfile.NamedTemporaryFile(
                suffix=f'.{audio_format}', delete=False
            ) as tmp_in:
                tmp_in.write(audio_bytes)
                tmp_in_path = tmp_in.name

            tmp_out_path = tmp_in_path + '.pcm'

            try:
                result = subprocess.run(
                    [
                        'ffmpeg', '-y',
                        '-i', tmp_in_path,
                        '-af', 'lowpass=f=3400,afftdn=nf=-20,volume=70.0',
                        '-f', 's16le',
                        '-ar', '16000',
                        '-ac', '1',
                        tmp_out_path,
                        '-loglevel', 'quiet'
                    ],
                    capture_output=True,
                    timeout=30
                )

                if result.returncode != 0:
                    print(f"❌ ffmpeg error: {result.stderr.decode()[:200]}")
                    return

                with open(tmp_out_path, 'rb') as f:
                    audio_bytes = f.read()

                print(f"  📊 Decoded to {len(audio_bytes)} PCM bytes")

            finally:
                try: os.unlink(tmp_in_path)
                except: pass
                try: os.unlink(tmp_out_path)
                except: pass

        if not audio_bytes:
            print("❌ No PCM data to play")
            return

        # ── Auto-detected device ──────────────────────────────────────
        device = _get_cached_device()
        print(f"  🔊 Playing on device: {device}")

        aplay = subprocess.Popen(
            ['aplay', '-D', device, '-f', 'S16_LE', '-r', '16000', '-c', '1', '-'],
            stdin=subprocess.PIPE,
            stderr=subprocess.PIPE
        )
        _, err = aplay.communicate(audio_bytes)
        if err:
            decoded = err.decode().strip()
            if decoded:
                print(f"  ⚠️  aplay: {decoded[:100]}")

        print(f"✅ Done playing for cart {cart_code}")

    except subprocess.TimeoutExpired:
        print(f"❌ ffmpeg timed out for cart {cart_code}")
    except Exception as e:
        print(f"❌ Playback failed: {e}")
        import traceback
        traceback.print_exc()


def _play_pcm(pcm_bytes: bytes, cart_code: str):
    """Write raw PCM s16le bytes to the speaker via PyAudio."""
    p      = None
    stream = None
    try:
        p = pyaudio.PyAudio()
        stream = p.open(
            format=FORMAT,
            channels=CHANNELS,
            rate=SAMPLE_RATE,
            output=True
        )
        stream.write(pcm_bytes)
    finally:
        if stream:
            stream.stop_stream()
            stream.close()
        if p:
            p.terminate()
# ==================== CHANGE DEVICE ADDRESS PERMANENTLY ====================
# ==================== SHOPPING LIST SYNC ====================

@app.post("/cart/{cart_code}/products")
async def update_cart_products(cart_code: str, payload: dict):
    """Flutter sends products + totals"""
    try:
        products = payload.get("products", [])
        total_price = payload.get("total", 0.0)
        total_weight = payload.get("totalWeight", 0.0)
        weightUnitCode = payload.get("weightUnitCode", 0)
        item_count = len(products)

        # Store everything
        active_cart_products[cart_code] = products
        cart_summary[cart_code] = {
            "total": round(float(total_price), 2),
            "totalWeight": round(float(total_weight), 3),
            "weightUnitCode":weightUnitCode,
            "itemCount": item_count
        }
        cart_last_updated[cart_code] = time.time()

        print(f"✅ Cart {cart_code} updated | "
              f"Items: {item_count} | "
              f"Total: ${total_price:.2f} | "
              f"weightUnitCode: {weightUnitCode} | "
              f"Weight: {total_weight:.3f}kg")

        return {
            "success": True,
            "itemCount": item_count,
            "total": round(float(total_price), 2),
            "totalWeight": round(float(total_weight), 3),
            "weightUnitCode":weightUnitCode,
            "message": "Cart data received"
        }

    except Exception as e:
        print(f"❌ Error updating cart {cart_code}: {e}")
        return {"success": False, "error": str(e)}

@app.get("/cart/{cart_code}/products")
async def get_cart_products(cart_code: str):
    """Android Manager App requests shopping list"""
    try:
        products = active_cart_products.get(cart_code, [])
        summary = cart_summary.get(cart_code, {
            "total": 0.0,
            "totalWeight": 0.0,
            "weightUnitCode": 0,
            "itemCount": 0
        })

        return {
            "success": True,
            "cartCode": cart_code,
            "products": products,
            "total": summary["total"],
            "totalWeight": summary["totalWeight"],
            "weightUnitCode" : summary["weightUnitCode"],
            "itemCount": summary["itemCount"],
            "lastUpdated": cart_last_updated.get(cart_code)
        }

    except Exception as e:
        print(f"❌ Error getting cart {cart_code}: {e}")
        return {"success": False, "error": str(e)}

# ==================== MODBUS RTU CRC16 CALCULATION ====================

def calculate_crc16_modbus(data: bytes) -> bytes:
    """
    Calculate CRC16 for MODBUS RTU protocol
    Polynomial: 0xA001 (reversed 0x8005)
    
    Returns CRC as 2 bytes in little-endian format (low byte first)
    """
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 0x0001:
                crc = (crc >> 1) ^ 0xA001
            else:
                crc >>= 1
    # Return as little-endian (low byte first, then high byte)
    return struct.pack('<H', crc)


def verify_crc16(data: bytes) -> bool:
    """Verify CRC16 of received MODBUS RTU message"""
    if len(data) < 3:
        return False
    received_crc = data[-2:]
    calculated_crc = calculate_crc16_modbus(data[:-2])
    return received_crc == calculated_crc


# ==================== MODBUS RTU RESPONSE PARSERS ====================

def parse_weight_response(response: bytes) -> dict:
    """
    Parse MODBUS RTU weight response
    
    Response format: n 03 04 HG FE DC BA crc16 (9 bytes total)
    """
    if len(response) < 9:
        return {
            "success": False,
            "error": f"Response too short: {len(response)} bytes (expected 9)",
            "raw_response": response.hex() if response else "empty"
        }
    
    # Take first 9 bytes
    response = response[:9]
    
    # Verify CRC
    crc_valid = verify_crc16(response)
    if not crc_valid:
        print(f"⚠️ CRC verification failed for response: {response.hex()}")
    
    address = response[0]
    function_code = response[1]
    byte_count = response[2]
    
    # Check for MODBUS exception response
    if function_code & 0x80:
        exception_code = response[2] if len(response) > 2 else 0
        exception_messages = {
            0x01: "Illegal Function",
            0x02: "Illegal Data Address",
            0x03: "Illegal Data Value",
            0x04: "Slave Device Failure",
            0x05: "Acknowledge",
            0x06: "Slave Device Busy",
        }
        return {
            "success": False,
            "error": f"MODBUS Exception: {exception_messages.get(exception_code, f'Unknown ({exception_code})')}",
            "raw_response": response.hex()
        }
    
    if function_code != 0x03:
        return {
            "success": False,
            "error": f"Unexpected function code: 0x{function_code:02X} (expected 0x03)",
            "raw_response": response.hex()
        }
    
    if byte_count != 0x04:
        return {
            "success": False,
            "error": f"Unexpected byte count: {byte_count} (expected 4)",
            "raw_response": response.hex()
        }
    
    # Parse data bytes
    hg_byte = response[3]
    fe_byte = response[4]
    dc_byte = response[5]
    ba_byte = response[6]
    
    h = (hg_byte >> 4) & 0x0F
    g = hg_byte & 0x0F
    
    is_negative = (h == 1)
    is_stable = (g == 1)
    
    f = (fe_byte >> 4) & 0x0F
    e = fe_byte & 0x0F
    
    weight_raw = (e << 16) | (dc_byte << 8) | ba_byte
    
    if f > 0:
        decimal_divisor = 10 ** f
        weight_value = weight_raw / decimal_divisor
    else:
        weight_value = float(weight_raw)
    
    if is_negative:
        weight_value = -weight_value
    
    #print(f"📊 Weight parsed: HG=0x{hg_byte:02X}, FE=0x{fe_byte:02X}, DC=0x{dc_byte:02X}, BA=0x{ba_byte:02X}")
    #print(f"   → raw={weight_raw}, decimals={f}, negative={is_negative}, stable={is_stable}")
    #print(f"   → final weight: {weight_value:.{f}f} kg")
    
    return {
        "success": True,
        "weight": round(weight_value, f if f > 0 else 3),
        "weight_kg": round(weight_value, f if f > 0 else 3),
        "weight_g": round(weight_value * 1000, max(0, f - 3)),
        "is_negative": is_negative,
        "is_stable": is_stable,
        "decimal_places": f,
        "raw_value": weight_raw,
        "address": address,
        "crc_valid": crc_valid,
        "raw_response": response.hex()
    }


# ==================== MODBUS ADDRESS REMAPPER CLASS ====================

class ModbusAddressRemapper:
    """
    Modbus Address Remapper for Raspberry Pi 5
    Allows mapping device addresses so app can use address 1 regardless of actual device address
    """
    
    def __init__(self, port='/dev/ttyUSB0', baudrate=115200, timeout=2.0):
        """
        Initialize Modbus client with address remapping capability
        """
        self.client = ModbusClient(
            port=port,
            baudrate=baudrate,
            timeout=timeout,
            parity='N',
            stopbits=1,
            bytesize=8
        )
        
        self.address_map = {}
        self.port = port
        self.baudrate = baudrate
        self.timeout = timeout
        
    def add_address_mapping(self, app_address: int, actual_address: int):
        """Add address mapping"""
        self.address_map[app_address] = actual_address
        print(f"✅ Mapped: App address {app_address} → Device address {actual_address}")
    
    def get_actual_address(self, app_address: int) -> int:
        """Get the actual device address for an app address"""
        return self.address_map.get(app_address, app_address)
    
    def connect(self) -> bool:
        """Connect to Modbus device"""
        try:
            result = self.client.connect()
            if result:
                print(f"✅ Connected to Modbus device on {self.port}")
            else:
                print(f"❌ Failed to connect to Modbus device on {self.port}")
            return result
        except Exception as e:
            print(f"❌ Connection error: {e}")
            return False
    
    def close(self):
        """Close connection"""
        try:
            self.client.close()
            print("🔌 Modbus connection closed")
        except Exception as e:
            print(f"⚠️ Error closing connection: {e}")


# ==================== CHANGE DEVICE ADDRESS PERMANENTLY ====================

def change_device_address_permanent(current_address: int, new_address: int, 
                                   port: str = None, baudrate: int = None) -> dict:
    """
    Permanently change the Modbus device address
    
    ⚠️ WARNING: Only use when ONE device is connected!
    """
    port = port or LOADCELL_CONFIG["port"]
    baudrate = baudrate or LOADCELL_CONFIG["baudrate"]
    
    if new_address < 1 or new_address > 247:
        return {
            "success": False,
            "error": "New address must be between 1 and 247"
        }
    
    try:
        ser = serial.Serial(port, baudrate, timeout=2, bytesize=8, parity='N', stopbits=1)
        
        # Build address change command
        address_cmd = bytes([
            current_address,
            0x10,
            0x00, 0x0F,
            0x00, 0x02,
            0x04,
            0x00, 0x00, 0x00, new_address
        ])
        
        crc = calculate_crc16_modbus(address_cmd)
        full_cmd = address_cmd + crc
        
        print(f'📤 Changing address {current_address} → {new_address}')
        print(f'   TX: {full_cmd.hex().upper()}')
        
        ser.reset_input_buffer()
        ser.write(full_cmd)
        ser.flush()
        time.sleep(1)
        
        response = b''
        if ser.in_waiting > 0:
            response = ser.read(ser.in_waiting)
            print(f'   RX: {response.hex().upper()}')
        else:
            print(f'   No immediate response (this is normal)')
        
        # Test new address
        time.sleep(0.5)
        ser.reset_input_buffer()
        
        test_cmd = bytes([new_address, 0x03, 0x00, 0x01, 0x00, 0x02])
        test_crc = calculate_crc16_modbus(test_cmd)
        test_full = test_cmd + test_crc
        
        print(f'🔍 Testing new address {new_address}...')
        print(f'   TX: {test_full.hex().upper()}')
        
        ser.write(test_full)
        ser.flush()
        time.sleep(0.3)
        
        test_response = b''
        if ser.in_waiting > 0:
            test_response = ser.read(ser.in_waiting)
            print(f'   RX: {test_response.hex().upper()}')
        
        ser.close()
        
        if test_response and len(test_response) >= 5 and test_response[0] == new_address:
            print(f'✅ CONFIRMED! Device now responds at address {new_address}')
            
            weight_data = parse_weight_response(test_response)
            
            return {
                "success": True,
                "message": f"Device address successfully changed from {current_address} to {new_address}",
                "old_address": current_address,
                "new_address": new_address,
                "confirmed": True,
                "test_response": test_response.hex().upper(),
                "current_weight": weight_data.get("weight", None) if weight_data.get("success") else None,
                "weight_stable": weight_data.get("is_stable", False) if weight_data.get("success") else False,
                "command_sent": full_cmd.hex().upper(),
                "response_received": response.hex().upper() if response else "none (normal for address change)"
            }
        else:
            return {
                "success": False,
                "error": "Address change command sent but device not responding at new address",
                "old_address": current_address,
                "new_address": new_address,
                "confirmed": False,
                "command_sent": full_cmd.hex().upper(),
                "response_received": response.hex().upper() if response else "none",
                "test_response": test_response.hex().upper() if test_response else "none",
                "suggestion": "Device may need power cycle or address change failed"
            }
            
    except serial.SerialException as e:
        return {
            "success": False,
            "error": f"Serial communication error: {str(e)}"
        }
    except Exception as e:
        return {
            "success": False,
            "error": f"Unexpected error: {str(e)}"
        }


# Initialize global Modbus remapper instance
modbus_remapper = ModbusAddressRemapper(
    port=LOADCELL_CONFIG["port"],
    baudrate=LOADCELL_CONFIG["baudrate"],
    timeout=LOADCELL_CONFIG["timeout"]
)


# ==================== AUTO-FIX ADDRESS ON STARTUP ====================

def auto_check_and_fix_address_on_startup():
    """
    Automatically check device address on startup and change to address 1 if needed
    """
    print("\n" + "="*70)
    print("🔍 CHECKING MODBUS DEVICE ADDRESS...")
    print("="*70)
    
    try:
        detected = []
        
        ser = serial.Serial(
            port=LOADCELL_CONFIG["port"],
            baudrate=LOADCELL_CONFIG["baudrate"],
            timeout=0.5,
            bytesize=8,
            parity='N',
            stopbits=1
        )
        
        print("📡 Scanning addresses 1-10...")
        
        for addr in range(1, 11):
            try:
                ser.reset_input_buffer()
                ser.reset_output_buffer()
                
                cmd = bytes([addr, 0x03, 0x00, 0x01, 0x00, 0x02])
                crc = calculate_crc16_modbus(cmd)
                full_cmd = cmd + crc
                
                ser.write(full_cmd)
                ser.flush()
                time.sleep(0.3)
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting)
                    if len(response) >= 5 and response[0] == addr:
                        detected.append(addr)
                        print(f"   ✅ Device found at address {addr}")
            except:
                pass
        
        ser.close()
        
        if not detected:
            print("⚠️  No Modbus devices detected!")
            print("   Please check:")
            print("   - Device is powered on")
            print("   - USB cable is connected to /dev/ttyUSB0")
            print("   - Baudrate is correct (115200)")
            print("="*70 + "\n")
            return False
        
        if len(detected) > 1:
            print(f"⚠️  Multiple devices detected: {detected}")
            print("   Auto-fix only works with ONE device connected")
            print("="*70 + "\n")
            return False
        
        current_addr = detected[0]
        
        if current_addr == 1:
            print("✅ Device is already at address 1 - Ready!")
            LOADCELL_CONFIG["default_address"] = 0x01
            modbus_remapper.address_map.clear()
            print("="*70 + "\n")
            return True
        
        print(f"⚠️  Device is at address {current_addr}, but we need address 1")
        print(f"🔧 Automatically changing address {current_addr} → 1...")
        
        result = change_device_address_permanent(current_addr, 1)
        
        if result.get("success") and result.get("confirmed"):
            print(f"✅ SUCCESS! Device address changed from {current_addr} to 1")
            
            LOADCELL_CONFIG["default_address"] = 0x01
            modbus_remapper.address_map.clear()
            
            if result.get("current_weight") is not None:
                weight = result.get("current_weight")
                stable = result.get("weight_stable", False)
                stable_text = "stable" if stable else "unstable"
                print(f"   Current weight: {weight} kg ({stable_text})")
            
            print("="*70 + "\n")
            return True
        else:
            print(f"❌ FAILED to change address!")
            print(f"   Error: {result.get('error', 'Unknown error')}")
            print("="*70 + "\n")
            return False
            
    except serial.SerialException as e:
        print(f"❌ Serial port error: {e}")
        print(f"   Cannot access {LOADCELL_CONFIG['port']}")
        print("="*70 + "\n")
        return False
    except Exception as e:
        print(f"❌ Unexpected error: {e}")
        print("="*70 + "\n")
        return False


# Run auto-check on startup
print("\n🚀 Starting Smart Shopping Cart System...")
auto_check_and_fix_address_on_startup()

#=====================LED LIGHT========================================
@app.get("/led/purple/on")
async def turn_on_purpel_led():
    """Turn ON the yellow LED"""
    try:
        
        relay1.on()
        relay3.on()
        
        return {"success": True, "message": "purpel LED turned ON", "state": "on"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/led/purple/off")
async def turn_off_purpel_led():
    """Turn OFF the yellow LED"""
    try:
        relay1.off()
        relay3.off()
        return {"success": True, "message": "purpel LED turned OFF", "state": "off"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
        
@app.get("/led/yellow/on")
async def turn_on_yellow_led():
    """Turn ON the yellow LED"""
    try:
        
        relay2.on()
        relay3.on()
        
        return {"success": True, "message": "yellow LED turned ON", "state": "on"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/led/yellow/off")
async def turn_off_yellow_led():
    """Turn OFF the yellow LED"""
    try:
        relay2.off()
        relay3.off()
        return {"success": True, "message": "yellow LED turned OFF", "state": "off"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
@app.get("/led/blue/on")
async def turn_on_blue_led():
    """Turn ON the blue LED"""
    try:
        
        relay1.on()
        print('Relay 1 ON')
        time.sleep(1)
        return {"success": True, "message": "blue LED turned ON", "state": "on"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/led/blue/off")
async def turn_off_blue_led():
    """Turn OFF the blue LED"""
    try:
        relay1.off()
        print('Relay 1 OFF')
        time.sleep(1)
        return {"success": True, "message": "blue LED turned OFF", "state": "off"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
@app.get("/led/green/on")
async def turn_on_green_led():
    """Turn ON the green LED"""
    try:
        
        relay2.on()
        print('Relay 1 ON')
        time.sleep(1)
        return {"success": True, "message": "green LED turned ON", "state": "on"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/led/green/off")
async def turn_off_green_led():
    """Turn OFF the green LED"""
    try:
        relay2.off()
        print('Relay 1 OFF')
        time.sleep(1)
        return {"success": True, "message": "green LED turned OFF", "state": "off"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))
@app.get("/led/red/on")
async def turn_on_red_led():
    """Turn ON the red LED"""
    try:
        
        relay3.on()
        print('Relay 1 ON')
        time.sleep(1)
        return {"success": True, "message": "Red LED turned ON", "state": "on"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))


@app.get("/led/red/off")
async def turn_off_red_led():
    """Turn OFF the red LED"""
    try:
        relay3.off()
        print('Relay 1 OFF')
        time.sleep(1)
        return {"success": True, "message": "Red LED turned OFF", "state": "off"}
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

# ==================== MODBUS RTU CRC16 CALCULATION ====================

def calculate_crc16_modbus(data: bytes) -> bytes:
    """
    Calculate CRC16 for MODBUS RTU protocol
    Polynomial: 0xA001 (reversed 0x8005)
    
    Returns CRC as 2 bytes in little-endian format (low byte first)
    """
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            if crc & 0x0001:
                crc = (crc >> 1) ^ 0xA001
            else:
                crc >>= 1
    # Return as little-endian (low byte first, then high byte)
    return struct.pack('<H', crc)


def verify_crc16(data: bytes) -> bool:
    """Verify CRC16 of received MODBUS RTU message"""
    if len(data) < 3:
        return False
    received_crc = data[-2:]
    calculated_crc = calculate_crc16_modbus(data[:-2])
    return received_crc == calculated_crc


# ==================== MODBUS RTU COMMAND BUILDERS ====================

def build_read_weight_command(address: int = 0x01) -> bytes:
    """
    Build MODBUS RTU read weight command
    
    Command format: n 03 00 01 00 02 crc16
    - n: device address (default 0x01, use 0xFF for broadcast)
    - 03: read holding registers function code
    - 00 01: register address (weighing data)
    - 00 02: number of registers to read (2 registers = 4 bytes)
    
    Example: Address=01 → 01 03 00 01 00 02 95 CB
    """
    command = bytes([address, 0x03, 0x00, 0x01, 0x00, 0x02])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_tare_command(address: int = 0x01) -> bytes:
    """
    Build MODBUS RTU tare zero command (subtraction tare)
    
    Command format: n 10 00 07 00 02 04 00 00 00 01 crc16
    - n: device address
    - 10: write multiple registers function code
    - 00 07: register address (tare data)
    - 00 02: number of registers to write
    - 04: byte count (4 bytes of data)
    - 00 00 00 01: tare parameter (force zero)
    
    Note: This command forces zero regardless of weight or stability.
          Zero point is NOT saved after restart.
    
    Example: Address=01 → 01 10 00 07 00 02 04 00 00 00 01 73 89
    """
    command = bytes([address, 0x10, 0x00, 0x07, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, 0x01])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_zero_calibration_command(address: int = 0x01) -> bytes:
    """
    Build MODBUS RTU zero calibration command
    
    Command format: n 10 00 01 00 02 04 00 00 00 01 crc16
    - This is permanent zero calibration (saved after restart)
    
    Example: Address=01 → 01 10 00 01 00 02 04 00 00 00 01 F3 A3
    """
    command = bytes([address, 0x10, 0x00, 0x01, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, 0x01])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_gravity_command(address: int = 0x01, gravity: float = 9.8066) -> bytes:
    """
    Build MODBUS RTU gravity acceleration command
    
    Command format: n 10 00 09 00 02 04 xx xx xx xx crc16
    - Gravity value: multiply by 10000, remove decimal, convert to 4 bytes (big-endian)
    
    Example: gravity=9.7946 → 97946 = 0x00017E9A
             Command: 01 10 00 09 00 02 04 00 01 7E 9A C3 CE
    """
    gravity_int = int(gravity * 10000)
    gravity_bytes = struct.pack('>I', gravity_int)  # Big-endian 4 bytes
    
    command = bytes([address, 0x10, 0x00, 0x09, 0x00, 0x02, 0x04]) + gravity_bytes
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_filter_param_command(address: int = 0x01, filter_level: int = 2) -> bytes:
    """
    Build MODBUS RTU filter parameter command
    
    Command format: n 10 00 0D 00 02 04 00 00 00 0F crc16
    - F = 0-3 (filter parameter level)
      0 = no filtering (fastest, most noise)
      3 = maximum filtering (slowest, smoothest)
    """
    filter_level = max(0, min(3, filter_level))  # Clamp to 0-3
    command = bytes([address, 0x10, 0x00, 0x0D, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, filter_level])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_identification_rate_command(address: int = 0x01, rate: int = 10) -> bytes:
    """
    Build MODBUS RTU identification rate command
    
    Command format: n 10 00 0B 00 02 04 00 00 00 xx crc16
    - xx = 0-99 (identification rate as multiple of division value)
    """
    rate = max(0, min(99, rate))  # Clamp to 0-99
    command = bytes([address, 0x10, 0x00, 0x0B, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, rate])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_address_setting_command(new_address: int) -> bytes:
    """
    Build MODBUS RTU address setting command
    
    Command format: FF 10 00 0F 00 02 04 00 00 00 nn crc16
    - Uses broadcast address (0xFF) to communicate with any device
    - nn = new address (1-247, cannot be 0)
    
    ⚠️ WARNING: Only use when ONE digital load cell is connected!
    """
    if new_address < 1 or new_address > 247:
        raise ValueError("Address must be between 1 and 247")
    
    command = bytes([0xFF, 0x10, 0x00, 0x0F, 0x00, 0x02, 0x04, 0x00, 0x00, 0x00, new_address])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_read_identification_rate_command(address: int = 0x01) -> bytes:
    """
    Build MODBUS RTU read identification rate command
    
    Command format: n 03 00 0B 00 02 crc16
    Response format: n 03 04 VV 00 00 xx crc16
    - VV = software version number (0x12 = 18)
    - xx = identification rate (0-99)
    """
    command = bytes([address, 0x03, 0x00, 0x0B, 0x00, 0x02])
    crc = calculate_crc16_modbus(command)
    return command + crc


def build_read_filter_param_command(address: int = 0x01) -> bytes:
    """
    Build MODBUS RTU read filter parameter command
    
    Command format: n 03 00 0D 00 02 crc16
    Response format: n 03 04 xx xx xx xx crc16
    """
    command = bytes([address, 0x03, 0x00, 0x0D, 0x00, 0x02])
    crc = calculate_crc16_modbus(command)
    return command + crc


# ==================== MODBUS RTU RESPONSE PARSERS ====================

def parse_weight_response(response: bytes) -> dict:
    """
    Parse MODBUS RTU weight response
    
    Response format: n 03 04 HG FE DC BA crc16 (9 bytes total)
    
    Data bytes breakdown (bytes 3-6, indices 3:7):
    - Byte 3 (HG): 
        H (high nibble) = sign (0=positive, 1=negative)
        G (low nibble) = stability (0=unstable, 1=stable)
    - Byte 4 (FE):
        F (high nibble) = number of decimal places (0-9)
        E (low nibble) = highest nibble of weight data (4 bits)
    - Byte 5 (DC): middle byte of weight data (8 bits)
    - Byte 6 (BA): lowest byte of weight data (8 bits)
    
    Weight calculation:
    - Raw weight = (E << 16) | (DC << 8) | BA  (2.5 bytes = 20 bits max)
    - Final weight = Raw weight / (10 ^ F)
    - If H=1, apply negative sign
    
    Examples from documentation:
    1. Response: 01 03 04 11 30 03 E8 FF BE
       - HG=0x11: H=1 (negative), G=1 (stable)
       - FE=0x30: F=3 (3 decimals), E=0
       - DC=0x03, BA=0xE8
       - Raw = (0<<16) | (3<<8) | 232 = 1000
       - Weight = 1000 / 1000 = 1.000 → -1.000 kg
    
    2. Response: 01 03 04 01 31 D4 C0 F5 50
       - HG=0x01: H=0 (positive), G=1 (stable)
       - FE=0x31: F=3 (3 decimals), E=1
       - DC=0xD4, BA=0xC0
       - Raw = (1<<16) | (212<<8) | 192 = 120000
       - Weight = 120000 / 1000 = 120.000 kg
    """
    if len(response) < 9:
        return {
            "success": False,
            "error": f"Response too short: {len(response)} bytes (expected 9)",
            "raw_response": response.hex() if response else "empty"
        }
    
    # Take first 9 bytes
    response = response[:9]
    
    # Verify CRC
    crc_valid = verify_crc16(response)
    if not crc_valid:
        print(f"⚠️ CRC verification failed for response: {response.hex()}")
        # Continue anyway for debugging, but flag it
    
    address = response[0]
    function_code = response[1]
    byte_count = response[2]
    
    # Check for MODBUS exception response (function code has bit 7 set)
    if function_code & 0x80:
        exception_code = response[2] if len(response) > 2 else 0
        exception_messages = {
            0x01: "Illegal Function",
            0x02: "Illegal Data Address",
            0x03: "Illegal Data Value",
            0x04: "Slave Device Failure",
            0x05: "Acknowledge",
            0x06: "Slave Device Busy",
        }
        return {
            "success": False,
            "error": f"MODBUS Exception: {exception_messages.get(exception_code, f'Unknown ({exception_code})')}",
            "raw_response": response.hex()
        }
    
    if function_code != 0x03:
        return {
            "success": False,
            "error": f"Unexpected function code: 0x{function_code:02X} (expected 0x03)",
            "raw_response": response.hex()
        }
    
    if byte_count != 0x04:
        return {
            "success": False,
            "error": f"Unexpected byte count: {byte_count} (expected 4)",
            "raw_response": response.hex()
        }
    
    # Parse data bytes (indices 3, 4, 5, 6)
    hg_byte = response[3]  # HG
    fe_byte = response[4]  # FE
    dc_byte = response[5]  # DC
    ba_byte = response[6]  # BA
    
    # Extract sign and stability from HG byte
    h = (hg_byte >> 4) & 0x0F  # High nibble - sign (0=positive, 1=negative)
    g = hg_byte & 0x0F         # Low nibble - stability (0=unstable, 1=stable)
    
    is_negative = (h == 1)
    is_stable = (g == 1)
    
    # Extract decimal places and high nibble of weight from FE byte
    f = (fe_byte >> 4) & 0x0F  # High nibble - decimal places
    e = fe_byte & 0x0F         # Low nibble - highest nibble of weight (4 bits)
    
    # Combine weight bytes: E (4 bits) + DC (8 bits) + BA (8 bits) = 20 bits
    weight_raw = (e << 16) | (dc_byte << 8) | ba_byte
    
    # Apply decimal places
    if f > 0:
        decimal_divisor = 10 ** f
        weight_value = weight_raw / decimal_divisor
    else:
        weight_value = float(weight_raw)
    
    # Apply sign
    if is_negative:
        weight_value = -weight_value
    
    #print(f"📊 Weight parsed: HG=0x{hg_byte:02X}, FE=0x{fe_byte:02X}, DC=0x{dc_byte:02X}, BA=0x{ba_byte:02X}")
    #print(f"   → raw={weight_raw}, decimals={f}, negative={is_negative}, stable={is_stable}")
    #print(f"   → final weight: {weight_value:.{f}f} kg")
    
    return {
        "success": True,
        "weight": round(weight_value, f if f > 0 else 3),
        "weight_kg": round(weight_value, f if f > 0 else 3),
        "weight_g": round(weight_value * 1000, max(0, f - 3)),
        "is_negative": is_negative,
        "is_stable": is_stable,
        "decimal_places": f,
        "raw_value": weight_raw,
        "address": address,
        "crc_valid": crc_valid,
        "raw_response": response.hex()
    }


def parse_write_response(response: bytes, expected_function: int = 0x10) -> dict:
    """
    Parse MODBUS RTU write response
    
    Response format: n 10 HH LL NN MM crc16 (8 bytes total)
    - n: device address
    - 10: function code (write multiple registers)
    - HH LL: starting register address (2 bytes, big-endian)
    - NN MM: number of registers written (2 bytes, big-endian)
    - crc16: 2-byte CRC
    
    Example: 01 10 00 07 00 02 F0 09
    """
    if len(response) < 8:
        return {
            "success": False,
            "error": f"Response too short: {len(response)} bytes (expected 8)",
            "raw_response": response.hex() if response else "empty"
        }
    
    response = response[:8]
    
    # Verify CRC
    crc_valid = verify_crc16(response)
    
    address = response[0]
    function_code = response[1]
    
    # Check for exception response
    if function_code & 0x80:
        exception_code = response[2] if len(response) > 2 else 0
        exception_messages = {
            0x01: "Illegal Function",
            0x02: "Illegal Data Address",
            0x03: "Illegal Data Value",
            0x04: "Slave Device Failure",
        }
        return {
            "success": False,
            "error": f"MODBUS Exception: {exception_messages.get(exception_code, f'Unknown ({exception_code})')}",
            "raw_response": response.hex()
        }
    
    if function_code != expected_function:
        return {
            "success": False,
            "error": f"Unexpected function code: 0x{function_code:02X} (expected 0x{expected_function:02X})",
            "raw_response": response.hex()
        }
    
    register_addr = (response[2] << 8) | response[3]
    register_count = (response[4] << 8) | response[5]
    
    return {
        "success": True,
        "address": address,
        "function_code": function_code,
        "register_address": register_addr,
        "register_count": register_count,
        "crc_valid": crc_valid,
        "raw_response": response.hex()
    }


# ==================== MODBUS RTU SERIAL COMMUNICATION ====================

def send_modbus_command(command: bytes, port: str = None, 
                        baudrate: int = None, timeout: float = None,
                        expected_response_length: int = 9) -> bytes:
    """
    Send MODBUS RTU command and receive response
    
    Args:
        command: Complete MODBUS RTU command with CRC
        port: Serial port device (default: from config)
        baudrate: Serial port baud rate (default: from config)
        timeout: Read timeout in seconds (default: from config)
        expected_response_length: Expected response length in bytes
    
    Returns:
        Response bytes or empty bytes on error
    """
    port = port or LOADCELL_CONFIG["port"]
    baudrate = baudrate or LOADCELL_CONFIG["baudrate"]
    timeout = timeout or LOADCELL_CONFIG["timeout"]
    
    try:
        with serial.Serial(port, baudrate, timeout=timeout, 
                          bytesize=8, parity='N', stopbits=1) as ser:
            # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Small delay for stability
            time.sleep(0.05)
            
            # Send command
            bytes_sent = ser.write(command)
            ser.flush()
            
            print(f"📤 Sent {bytes_sent} bytes: {command.hex().upper()}")
            
            # Wait for response
            time.sleep(0.1)
            
            # Read response with timeout
            response_data = b''
            start_time = time.time()
            
            while time.time() - start_time < timeout:
                if ser.in_waiting > 0:
                    chunk = ser.read(ser.in_waiting)
                    response_data += chunk
                    
                    if len(response_data) >= expected_response_length:
                        break
                
                time.sleep(0.01)
            
            if response_data:
                print(f"📥 Received {len(response_data)} bytes: {response_data.hex().upper()}")
            else:
                print("⚠️ No response received")
            
            return response_data
            
    except serial.SerialException as e:
        print(f"❌ Serial error: {e}")
        return b''
    except Exception as e:
        print(f"❌ Unexpected error: {e}")
        return b''


# Add these endpoints to your FastAPI backend (server.py)
# ==================== EMAIL RECEIPT DATA MODELS ====================

# ===== DISCOUNT MODELS =====

class DiscountDetail(BaseModel):
    per_unit: float = 0.0
    line_total: float = 0.0
    percentage: Optional[float] = None
    has_discount: bool = False


class ItemDiscounts(BaseModel):
    product_discount: DiscountDetail = DiscountDetail()
    coupon_discount: DiscountDetail = DiscountDetail()
    loyalty_discount: DiscountDetail = DiscountDetail()
    total_discount_per_unit: float = 0.0
    total_line_discount: float = 0.0
    has_any_discount: bool = False


class ItemDisplay(BaseModel):
    original_price: Optional[str] = None
    final_price: Optional[str] = None
    line_total: Optional[str] = None
    quantity_line: Optional[str] = None
    product_discount: Optional[str] = None
    coupon_discount: Optional[str] = None
    loyalty_discount: Optional[str] = None
    total_discount: Optional[str] = None


# ===== STORE INFO =====

class StoreInfo(BaseModel):
    name: str = "Store Name"
    address: str = "Store Address"
    phone: str = ""
    logo_url: Optional[str] = None
    logo_base64: Optional[str] = None  # ✅ NEW: Base64 encoded logo
    logo_mime_type: Optional[str] = "image/png"  # ✅ NEW: MIME type


# ===== ITEM INFO (UPDATED) =====

class ItemInfo(BaseModel):
    # Basic info
    name: str
    barcode: Optional[str] = ""
    sku: Optional[str] = ""
    isPlu: bool = False
    isPerEach: bool = False
    
    # Quantity info
    quantity: int = 1
    quantityplu: Optional[int] = 1
    weight: Optional[float] = 0.0
    effective_quantity: Optional[float] = 1.0
    
    # Original pricing
    original_unit_price: float = 0.0
    original_line_total: float = 0.0
    
    # ✅ NEW: Discount details
    discounts: Optional[ItemDiscounts] = None
    
    # Final pricing
    final_unit_price: float = 0.0
    final_line_total: float = 0.0
    
    # Backward compatibility
    unit_price: Optional[float] = None
    total_price: Optional[float] = None
    price: Optional[float] = None
    discount: Optional[float] = 0.0
    discountPrice: Optional[float] = 0.0
    couponPrice: Optional[float] = 0.0
    loyaltyPrice: Optional[float] = 0.0
    
    # Tax info
    has_tax: bool = False
    tax_indicator: Optional[str] = ""
    
    # ✅ NEW: Display-ready strings
    display: Optional[ItemDisplay] = None


# ===== DISCOUNT SUMMARY =====

class DiscountCategorySummary(BaseModel):
    total: float = 0.0
    items_count: int = 0
    label: str = ""


class DiscountSummary(BaseModel):
    product_discounts: DiscountCategorySummary = DiscountCategorySummary(label="Product Discounts")
    coupon_discounts: DiscountCategorySummary = DiscountCategorySummary(label="Coupon Savings")
    loyalty_discounts: DiscountCategorySummary = DiscountCategorySummary(label="Loyalty Discounts")
    total_all_discounts: float = 0.0
    has_discounts: bool = False


# ===== TOTALS INFO (UPDATED) =====

class TotalsInfo(BaseModel):
    original_price: float = 0.0
    subtotal: float = 0.0
    tax_amount: float = 0.0
    total: float = 0.0
    discount_amount: float = 0.0
    
    # ✅ NEW: Discount summary
    discount_summary: Optional[DiscountSummary] = None
    
    # ✅ NEW: You saved
    you_saved: Optional[float] = 0.0
    you_saved_display: Optional[str] = "$0.00"


# ===== OTHER MODELS (UNCHANGED) =====

class TransactionInfo(BaseModel):
    date: str
    time: str
    datetime: str
    timestamp: Optional[str] = None


class CustomerInfo(BaseModel):
    loyalty_code: Optional[str] = ""
    name: Optional[str] = "Guest"
    last_name: Optional[str] = ""
    phone: Optional[str] = ""
    email: Optional[str] = ""
    is_loyalty_member: bool = False


class PaymentInfo(BaseModel):
    payment_type: Optional[str] = "CREDIT_CARD"  # CREDIT_CARD, DEBIT_CARD, CASH
    card_number_masked: str = "**** **** **** ****"
    card_type: str = "Credit Card"
    card_brand: Optional[str] = "Unknown"
    card_entry: str = "Chip"
    datetime: str = ""
    reference_number: str = ""
    authorization_code: Optional[str] = ""
    status: str = "APPROVED"
    cardholder_name: Optional[str] = ""


class MessageInfo(BaseModel):
    primary: str = "THANK YOU"
    secondary: str = "HAVE A NICE DAY"


class QRCodeInfo(BaseModel):
    data: str = ""
    format: str = "json"
    include_in_email: bool = True


class ReceiptMetadata(BaseModel):
    receipt_number: str
    terminal_id: Optional[str] = "TERM001"
    cashier_id: Optional[str] = ""
    version: Optional[str] = "1.0"
    generated_at: Optional[str] = ""


# ===== MAIN EMAIL RECEIPT DATA =====

class EmailReceiptData(BaseModel):
    email: str
    store: StoreInfo
    transaction: TransactionInfo
    customer: CustomerInfo
    items: List[ItemInfo]
    items_count: Optional[int] = 0
    total_quantity: Optional[int] = 0
    totals: TotalsInfo
    payment: PaymentInfo
    message: MessageInfo
    qr_code: QRCodeInfo
    receipt_metadata: ReceiptMetadata


# ==================== QR CODE GENERATION ====================

def generate_qr_code_base64(data: str) -> str:
    """Generate QR code and return as base64 string"""
    try:
        if not data:
            return ""
            
        qr = qrcode.QRCode(
            version=1,
            error_correction=qrcode.constants.ERROR_CORRECT_L,
            box_size=8,
            border=4,
        )
        qr.add_data(data)
        qr.make(fit=True)
        
        img = qr.make_image(fill_color="black", back_color="white")
        buffer = io.BytesIO()
        img.save(buffer, format='PNG')
        buffer.seek(0)
        
        return base64.b64encode(buffer.getvalue()).decode()
    except Exception as e:
        print(f"❌ Error generating QR code: {e}")
        return ""


# ==================== HTML EMAIL GENERATION (UPDATED) ====================

def generate_receipt_html(data: EmailReceiptData) -> str:
    """
    Generate HTML receipt email with full discount details:
    1. Header with logo and store info
    2. Date and Time
    3. Customer info (loyalty code, name)
    4. Items list with discount breakdown
    5. Totals with savings breakdown
    6. Payment info (card details)
    7. Thank you message
    8. QR Code
    """
    
    # Generate QR code
    qr_base64 = generate_qr_code_base64(data.qr_code.data) if data.qr_code.data else ""
    
    # ✅ Prepare logo HTML
    logo_html = ""
    if data.store.logo_base64:
        mime_type = data.store.logo_mime_type or "image/png"
        logo_html = f"""
        <img src="data:{mime_type};base64,{data.store.logo_base64}" 
             alt="{data.store.name}" 
             style="max-width: 120px; max-height: 80px; margin-bottom: 15px; border-radius: 8px;">
        """
    else:
        # Default logo icon
        logo_html = """
        <div style="width: 80px; height: 80px; background-color: white; border-radius: 50%; margin: 0 auto 15px auto; display: flex; align-items: center; justify-content: center; box-shadow: 0 4px 10px rgba(0,0,0,0.2);">
            <span style="font-size: 36px; color: #667eea; font-weight: bold;">🛒</span>
        </div>
        """
    
    # ✅ Build items HTML with discount details
    items_html = ""
    for item in data.items:
        tax_indicator = "(A)" if item.has_tax else ""
        
        # Get effective quantity display
        if item.isPlu:
            if item.isPerEach:
                qty_display = str(item.quantityplu or 1)
            else:
                qty_display = f"{item.weight:.3f}kg" if item.weight else "1"
        else:
            qty_display = str(item.quantity)
        
        # Get discount info
        has_discount = False
        discount_details_html = ""
        
        if item.discounts and item.discounts.has_any_discount:
            has_discount = True
            
            # Build discount breakdown for this item
            discount_lines = []
            
            if item.discounts.product_discount.has_discount:
                discount_lines.append(f"""
                    <span style="color: #e74c3c; font-size: 12px;">
                        Sale: -${item.discounts.product_discount.per_unit:.2f}
                    </span>
                """)
            
            if item.discounts.coupon_discount.has_discount:
                discount_lines.append(f"""
                    <span style="color: #9b59b6; font-size: 12px;">
                        Coupon: -${item.discounts.coupon_discount.per_unit:.2f}
                    </span>
                """)
            
            if item.discounts.loyalty_discount.has_discount:
                discount_lines.append(f"""
                    <span style="color: #3498db; font-size: 12px;">
                        Loyalty: -${item.discounts.loyalty_discount.per_unit:.2f}
                    </span>
                """)
            
            if discount_lines:
                discount_details_html = f"""
                    <div style="margin-top: 4px;">
                        {' '.join(discount_lines)}
                    </div>
                """
        
        # Original vs final price display
        price_html = ""
        if has_discount and item.original_unit_price > item.final_unit_price:
            price_html = f"""
                <span style="text-decoration: line-through; color: #999; font-size: 13px;">
                    ${item.original_unit_price:.2f}
                </span>
                <br>
                <span style="color: #27ae60; font-weight: bold;">
                    ${item.final_unit_price:.2f}
                </span>
            """
        else:
            price_html = f"${item.final_unit_price:.2f}"
        
        # Line total
        line_total = item.final_line_total if item.final_line_total else item.total_price or 0
        
        # Item savings
        item_savings_html = ""
        if has_discount and item.discounts.total_line_discount > 0:
            item_savings_html = f"""
                <div style="color: #e74c3c; font-size: 11px; margin-top: 3px;">
                    You save: ${item.discounts.total_line_discount:.2f}
                </div>
            """
        
        items_html += f"""
        <tr>
            <td style="padding: 12px 8px; text-align: center; border-bottom: 1px solid #e0e0e0; font-size: 16px; font-family: 'Courier New', monospace; vertical-align: top;">
                {qty_display}
            </td>
            <td style="padding: 12px 8px; border-bottom: 1px solid #e0e0e0; font-size: 16px; font-family: 'Courier New', monospace; vertical-align: top;">
                <div style="font-weight: bold;">{item.name}</div>
                {discount_details_html}
            </td>
            <td style="padding: 12px 8px; text-align: right; border-bottom: 1px solid #e0e0e0; font-size: 14px; font-family: 'Courier New', monospace; vertical-align: top;">
                {price_html}
            </td>
            <td style="padding: 12px 8px; text-align: right; border-bottom: 1px solid #e0e0e0; font-size: 16px; font-family: 'Courier New', monospace; font-weight: bold; vertical-align: top;">
                ${line_total:.2f}
                {item_savings_html}
            </td>
            <td style="padding: 12px 8px; text-align: center; border-bottom: 1px solid #e0e0e0; color: #e67e22; font-size: 16px; font-weight: bold; font-family: 'Courier New', monospace; vertical-align: top;">
                {tax_indicator}
            </td>
        </tr>
        """
    
    # ✅ Build discount summary HTML
    discount_summary_html = ""
    if data.totals.discount_summary and data.totals.discount_summary.has_discounts:
        summary = data.totals.discount_summary
        discount_rows = []
        
        if summary.product_discounts.total > 0:
            discount_rows.append(f"""
                <tr>
                    <td style="padding: 6px 0; color: #e74c3c; font-size: 15px;">
                        🏷️ {summary.product_discounts.label} ({summary.product_discounts.items_count} items):
                    </td>
                    <td style="padding: 6px 0; text-align: right; color: #e74c3c; font-size: 15px; font-weight: bold;">
                        -${summary.product_discounts.total:.2f}
                    </td>
                </tr>
            """)
        
        if summary.coupon_discounts.total > 0:
            discount_rows.append(f"""
                <tr>
                    <td style="padding: 6px 0; color: #9b59b6; font-size: 15px;">
                        🎟️ {summary.coupon_discounts.label} ({summary.coupon_discounts.items_count} items):
                    </td>
                    <td style="padding: 6px 0; text-align: right; color: #9b59b6; font-size: 15px; font-weight: bold;">
                        -${summary.coupon_discounts.total:.2f}
                    </td>
                </tr>
            """)
        
        if summary.loyalty_discounts.total > 0:
            discount_rows.append(f"""
                <tr>
                    <td style="padding: 6px 0; color: #3498db; font-size: 15px;">
                        ⭐ {summary.loyalty_discounts.label} ({summary.loyalty_discounts.items_count} items):
                    </td>
                    <td style="padding: 6px 0; text-align: right; color: #3498db; font-size: 15px; font-weight: bold;">
                        -${summary.loyalty_discounts.total:.2f}
                    </td>
                </tr>
            """)
        
        if discount_rows:
            discount_summary_html = f"""
            <tr>
                <td style="padding: 15px 25px;">
                    <div style="background-color: #fef9e7; border: 2px dashed #f39c12; border-radius: 10px; padding: 15px;">
                        <div style="font-size: 16px; font-weight: bold; color: #e67e22; margin-bottom: 12px; text-align: center;">
                            🎉 YOUR SAVINGS
                        </div>
                        <table role="presentation" style="width: 100%; border-collapse: collapse;">
                            {''.join(discount_rows)}
                        </table>
                    </div>
                </td>
            </tr>
            """
    
    # ✅ You saved banner
    you_saved_html = ""
    you_saved = data.totals.you_saved or 0
    if you_saved > 0:
        you_saved_html = f"""
        <tr>
            <td style="padding: 15px 25px;">
                <div style="background: linear-gradient(135deg, #27ae60 0%, #2ecc71 100%); border-radius: 10px; padding: 20px; text-align: center;">
                    <div style="font-size: 18px; color: white; margin-bottom: 5px;">
                        🎊 YOU SAVED TODAY
                    </div>
                    <div style="font-size: 36px; color: white; font-weight: bold;">
                        ${you_saved:.2f}
                    </div>
                </div>
            </td>
        </tr>
        """
    
    # QR code HTML section
    qr_code_html = ""
    if qr_base64 and data.qr_code.include_in_email:
        qr_code_html = f"""
        <tr>
            <td style="padding: 25px; text-align: center;">
                <img src="data:image/png;base64,{qr_base64}" alt="Receipt QR Code" style="max-width: 150px; height: auto; border: 1px solid #e0e0e0; border-radius: 8px;">
                <p style="font-size: 12px; color: #888; margin-top: 10px; font-family: Arial, sans-serif;">Scan for digital receipt</p>
            </td>
        </tr>
        """
    
    # ✅ Payment type display
    payment_type_display = data.payment.card_type
    payment_icon = "💳"
    if data.payment.payment_type == "CASH":
        payment_type_display = "Cash Payment"
        payment_icon = "💵"
    elif data.payment.payment_type == "DEBIT_CARD":
        payment_icon = "💳"
    
    html = f"""
    <!DOCTYPE html>
    <html lang="en">
    <head>
        <meta charset="UTF-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0">
        <title>Receipt - {data.store.name}</title>
    </head>
    <body style="margin: 0; padding: 0; background-color: #f5f5f5; font-family: 'Courier New', Courier, monospace;">
        <table role="presentation" style="width: 100%; border-collapse: collapse;">
            <tr>
                <td align="center" style="padding: 30px 20px;">
                    <table role="presentation" style="width: 100%; max-width: 550px; background-color: white; border-radius: 12px; box-shadow: 0 4px 20px rgba(0,0,0,0.1); overflow: hidden;">
                        
                        <!-- ============================================ -->
                        <!-- 1. HEADER - Logo and Store Info -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 30px 25px; text-align: center; background: linear-gradient(135deg, #667eea 0%, #764ba2 100%);">
                                {logo_html}
                                <div style="font-size: 28px; font-weight: bold; color: white; margin-bottom: 5px; text-shadow: 1px 1px 2px rgba(0,0,0,0.2);">
                                    {data.store.name}
                                </div>
                            </td>
                        </tr>
                        
                        <!-- Store Address Info -->
                        <tr>
                            <td style="padding: 20px 25px; text-align: center; background-color: #fafafa; border-bottom: 2px solid #e0e0e0;">
                                <div style="font-size: 16px; color: #333; line-height: 1.8; font-family: Arial, sans-serif;">
                                    <strong>Thank You for Shopping at</strong><br>
                                    <span style="color: #667eea; font-weight: bold;">{data.store.name}</span><br>
                                    {data.store.address}<br>
                                    {f"Phone: {data.store.phone}" if data.store.phone else ""}
                                </div>
                            </td>
                        </tr>
                        
                        <!-- Divider -->
                        <tr>
                            <td style="padding: 0 25px;">
                                <div style="border-top: 2px dashed #ccc; margin: 0;"></div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 2. DATE AND TIME -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 20px 25px; text-align: center;">
                                <div style="font-size: 20px; color: #333; font-weight: bold; font-family: 'Courier New', monospace;">
                                    {data.transaction.date} &nbsp;&nbsp; {data.transaction.time}
                                </div>
                            </td>
                        </tr>
                        
                        <!-- Divider -->
                        <tr>
                            <td style="padding: 0 25px;">
                                <div style="border-top: 2px dashed #ccc; margin: 0;"></div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 3. CUSTOMER INFO -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 20px 25px;">
                                <table role="presentation" style="width: 100%; border-collapse: collapse;">
                                    <tr>
                                        <td style="padding: 10px 0; color: #666; font-size: 15px; font-family: Arial, sans-serif;">Customer:</td>
                                        <td style="padding: 10px 0; text-align: right; font-weight: bold; color: #333; font-size: 15px; font-family: 'Courier New', monospace;">
                                            {data.customer.name or 'Guest'} {data.customer.last_name or ''}
                                        </td>
                                    </tr>
                                    {"<tr><td style='padding: 10px 0; color: #666; font-size: 15px; font-family: Arial, sans-serif;'>Loyalty Code:</td><td style='padding: 10px 0; text-align: right; font-weight: bold; color: #667eea; font-size: 15px; font-family: Courier New, monospace;'>" + data.customer.loyalty_code + "</td></tr>" if data.customer.loyalty_code else ""}
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Divider -->
                        <tr>
                            <td style="padding: 0 25px;">
                                <div style="border-top: 2px dashed #ccc; margin: 0;"></div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 4. ITEMS LIST (5 Columns: Qty, Item, Unit Price, Total, Tax) -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 20px 25px;">
                                <table role="presentation" style="width: 100%; border-collapse: collapse;">
                                    <thead>
                                        <tr style="background-color: #f8f9fa;">
                                            <th style="padding: 14px 8px; text-align: center; font-weight: bold; border-bottom: 3px solid #667eea; font-size: 13px; color: #333; width: 50px;">Qty</th>
                                            <th style="padding: 14px 8px; text-align: left; font-weight: bold; border-bottom: 3px solid #667eea; font-size: 13px; color: #333;">Item</th>
                                            <th style="padding: 14px 8px; text-align: right; font-weight: bold; border-bottom: 3px solid #667eea; font-size: 13px; color: #333; width: 70px;">Price</th>
                                            <th style="padding: 14px 8px; text-align: right; font-weight: bold; border-bottom: 3px solid #667eea; font-size: 13px; color: #333; width: 80px;">Total</th>
                                            <th style="padding: 14px 8px; text-align: center; font-weight: bold; border-bottom: 3px solid #667eea; font-size: 13px; color: #333; width: 40px;">Tax</th>
                                        </tr>
                                    </thead>
                                    <tbody>
                                        {items_html}
                                    </tbody>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- Divider -->
                        <tr>
                            <td style="padding: 0 25px;">
                                <div style="border-top: 2px dashed #ccc; margin: 0;"></div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 5. DISCOUNT SUMMARY (if any) -->
                        <!-- ============================================ -->
                        {discount_summary_html}
                        
                        <!-- ============================================ -->
                        <!-- 6. TOTALS -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 20px 25px;">
                                <table role="presentation" style="width: 100%; border-collapse: collapse;">
                                    <tr>
                                        <td style="padding: 10px 0; color: #666; font-size: 18px; font-family: Arial, sans-serif;">Original Price:</td>
                                        <td style="padding: 10px 0; text-align: right; font-size: 18px; font-family: 'Courier New', monospace; color: #999; text-decoration: {'line-through' if data.totals.discount_amount > 0 else 'none'};">
                                            ${data.totals.original_price:.2f}
                                        </td>
                                    </tr>
                                    {"<tr><td style='padding: 10px 0; color: #e74c3c; font-size: 18px; font-family: Arial, sans-serif;'>Total Savings:</td><td style='padding: 10px 0; text-align: right; font-size: 18px; font-family: Courier New, monospace; color: #e74c3c; font-weight: bold;'>-$" + f"{data.totals.discount_amount:.2f}" + "</td></tr>" if data.totals.discount_amount > 0 else ""}
                                    <tr>
                                        <td style="padding: 10px 0; color: #666; font-size: 18px; font-family: Arial, sans-serif;">Subtotal:</td>
                                        <td style="padding: 10px 0; text-align: right; font-size: 18px; font-family: 'Courier New', monospace; color: #333;">${data.totals.subtotal:.2f}</td>
                                    </tr>
                                    <tr>
                                        <td style="padding: 10px 0; color: #666; font-size: 18px; font-family: Arial, sans-serif;">Tax:</td>
                                        <td style="padding: 10px 0; text-align: right; font-size: 18px; font-family: 'Courier New', monospace; color: #333;">${data.totals.tax_amount:.2f}</td>
                                    </tr>
                                    <tr style="border-top: 3px double #333;">
                                        <td style="padding: 20px 0 10px 0; font-size: 30px; font-weight: bold; color: #333; font-family: Arial, sans-serif;">TOTAL:</td>
                                        <td style="padding: 20px 0 10px 0; text-align: right; font-size: 30px; font-weight: bold; color: #27ae60; font-family: 'Courier New', monospace;">${data.totals.total:.2f}</td>
                                    </tr>
                                </table>
                            </td>
                        </tr>
                        
                        <!-- You Saved Banner -->
                        {you_saved_html}
                        
                        <!-- Divider -->
                        <tr>
                            <td style="padding: 0 25px;">
                                <div style="border-top: 2px dashed #ccc; margin: 0;"></div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 7. PAYMENT INFO -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 20px 25px;">
                                <div style="background-color: #f8f9fa; border-radius: 8px; padding: 20px;">
                                    <div style="font-size: 16px; font-weight: bold; color: #333; margin-bottom: 15px; font-family: Arial, sans-serif;">
                                        {payment_icon} Payment Details
                                    </div>
                                    <table role="presentation" style="width: 100%; border-collapse: collapse;">
                                        <tr>
                                            <td style="padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;">Payment Method</td>
                                            <td style="padding: 8px 0; text-align: right; font-weight: bold; color: #333; font-size: 14px; font-family: 'Courier New', monospace;">{payment_type_display}</td>
                                        </tr>
                                        {f"<tr><td style='padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;'>Card Number</td><td style='padding: 8px 0; text-align: right; font-weight: bold; color: #333; font-size: 14px; font-family: Courier New, monospace;'>{data.payment.card_number_masked}</td></tr>" if data.payment.payment_type != "CASH" else ""}
                                        {f"<tr><td style='padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;'>Card Brand</td><td style='padding: 8px 0; text-align: right; font-weight: bold; color: #333; font-size: 14px; font-family: Courier New, monospace;'>{data.payment.card_brand}</td></tr>" if data.payment.payment_type != "CASH" and data.payment.card_brand else ""}
                                        <tr>
                                            <td style="padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;">Entry Method</td>
                                            <td style="padding: 8px 0; text-align: right; font-weight: bold; color: #333; font-size: 14px; font-family: 'Courier New', monospace;">{data.payment.card_entry}</td>
                                        </tr>
                                        <tr>
                                            <td style="padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;">Date/Time</td>
                                            <td style="padding: 8px 0; text-align: right; font-weight: bold; color: #333; font-size: 14px; font-family: 'Courier New', monospace;">{data.payment.datetime}</td>
                                        </tr>
                                        <tr>
                                            <td style="padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;">Reference #</td>
                                            <td style="padding: 8px 0; text-align: right; font-weight: bold; color: #333; font-size: 11px; font-family: 'Courier New', monospace; word-break: break-all;">{data.payment.reference_number}</td>
                                        </tr>
                                        <tr>
                                            <td style="padding: 8px 0; color: #666; font-size: 14px; font-family: Arial, sans-serif;">Status</td>
                                            <td style="padding: 8px 0; text-align: right; font-weight: bold; color: #27ae60; font-size: 14px; font-family: 'Courier New', monospace;">✓ {data.payment.status}</td>
                                        </tr>
                                    </table>
                                </div>
                            </td>
                        </tr>
                        
                        <!-- Divider -->
                        <tr>
                            <td style="padding: 0 25px;">
                                <div style="border-top: 2px dashed #ccc; margin: 0;"></div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 8. THANK YOU MESSAGE -->
                        <!-- ============================================ -->
                        <tr>
                            <td style="padding: 35px 25px; text-align: center; background: linear-gradient(135deg, #f5f7fa 0%, #e4e8eb 100%);">
                                <div style="font-size: 32px; font-weight: bold; color: #27ae60; margin-bottom: 10px; text-shadow: 1px 1px 2px rgba(0,0,0,0.1);">
                                    {data.message.primary}
                                </div>
                                <div style="font-size: 20px; font-weight: bold; color: #555;">
                                    {data.message.secondary}
                                </div>
                            </td>
                        </tr>
                        
                        <!-- ============================================ -->
                        <!-- 9. QR CODE -->
                        <!-- ============================================ -->
                        {qr_code_html}
                        
                        <!-- Footer -->
                        <tr>
                            <td style="padding: 20px 25px; text-align: center; background-color: #f8f9fa; border-top: 1px solid #e0e0e0;">
                                <p style="font-size: 12px; color: #999; margin: 0 0 10px 0; font-family: Arial, sans-serif;">
                                    Receipt #{data.receipt_metadata.receipt_number}
                                </p>
                                <p style="font-size: 11px; color: #bbb; margin: 0; font-family: Arial, sans-serif;">
                                    This is your official receipt. Please keep it for your records.
                                </p>
                            </td>
                        </tr>
                        
                    </table>
                </td>
            </tr>
        </table>
    </body>
    </html>
    """
    
    return html


# ==================== PLAIN TEXT RECEIPT (UPDATED) ====================

def generate_plain_text_receipt(data: EmailReceiptData) -> str:
    """Generate plain text version of the receipt with discount details"""
    
    lines = []
    
    # Header
    lines.append("=" * 60)
    lines.append(f"{data.store.name:^60}")
    lines.append("")
    lines.append(f"{'Thank You for Shopping':^60}")
    lines.append(f"{data.store.address:^60}")
    if data.store.phone:
        lines.append(f"{'Phone: ' + data.store.phone:^60}")
    lines.append("-" * 60)
    
    # Date/Time
    lines.append(f"{data.transaction.date}   {data.transaction.time:^60}")
    lines.append("-" * 60)
    
    # Customer Info
    name = f"{data.customer.name or 'Guest'} {data.customer.last_name or ''}".strip()
    lines.append(f"Customer: {name:>48}")
    if data.customer.loyalty_code:
        lines.append(f"Loyalty Code: {data.customer.loyalty_code:>44}")
    lines.append("-" * 60)
    
    # Items Header
    lines.append(f"{'Qty':^6} {'Item':<30} {'Price':>10} {'Total':>10}")
    lines.append("-" * 60)
    
    # Items
    for item in data.items:
        # Quantity display
        if item.isPlu:
            qty = str(item.quantityplu) if item.isPerEach else f"{item.weight:.2f}kg"
        else:
            qty = str(item.quantity)
        
        name = item.name[:30]
        unit_price = f"${item.final_unit_price:.2f}"
        total = f"${item.final_line_total:.2f}"
        tax = "(A)" if item.has_tax else ""
        
        lines.append(f"{qty:^6} {name:<30} {unit_price:>10} {total:>10} {tax}")
        
        # Show discounts for this item
        if item.discounts and item.discounts.has_any_discount:
            if item.discounts.product_discount.has_discount:
                lines.append(f"{'':^6}   Sale Discount: -${item.discounts.product_discount.line_total:.2f}")
            if item.discounts.coupon_discount.has_discount:
                lines.append(f"{'':^6}   Coupon Discount: -${item.discounts.coupon_discount.line_total:.2f}")
            if item.discounts.loyalty_discount.has_discount:
                lines.append(f"{'':^6}   Loyalty Discount: -${item.discounts.loyalty_discount.line_total:.2f}")
    
    lines.append("-" * 60)
    
    # Discount Summary
    if data.totals.discount_summary and data.totals.discount_summary.has_discounts:
        lines.append("")
        lines.append("YOUR SAVINGS:")
        summary = data.totals.discount_summary
        if summary.product_discounts.total > 0:
            lines.append(f"  Product Discounts ({summary.product_discounts.items_count} items): -${summary.product_discounts.total:.2f}")
        if summary.coupon_discounts.total > 0:
            lines.append(f"  Coupon Savings ({summary.coupon_discounts.items_count} items): -${summary.coupon_discounts.total:.2f}")
        if summary.loyalty_discounts.total > 0:
            lines.append(f"  Loyalty Discounts ({summary.loyalty_discounts.items_count} items): -${summary.loyalty_discounts.total:.2f}")
        lines.append("-" * 60)
    
    # Totals
    lines.append(f"{'Original Price:':>42} ${data.totals.original_price:>10.2f}")
    if data.totals.discount_amount > 0:
        lines.append(f"{'Total Savings:':>42} -${data.totals.discount_amount:>9.2f}")
    lines.append(f"{'Subtotal:':>42} ${data.totals.subtotal:>10.2f}")
    lines.append(f"{'Tax:':>42} ${data.totals.tax_amount:>10.2f}")
    lines.append("=" * 60)
    lines.append(f"{'TOTAL:':>42} ${data.totals.total:>10.2f}")
    
    # You Saved
    you_saved = data.totals.you_saved or 0
    if you_saved > 0:
        lines.append("")
        lines.append(f"{'*** YOU SAVED: $' + f'{you_saved:.2f}' + ' ***':^60}")
    
    lines.append("-" * 60)
    
    # Payment Info
    lines.append("")
    lines.append("PAYMENT DETAILS")
    lines.append(f"Payment Method: {data.payment.card_type:>42}")
    if data.payment.payment_type != "CASH":
        lines.append(f"Card Number: {data.payment.card_number_masked:>45}")
    lines.append(f"Entry Method: {data.payment.card_entry:>44}")
    lines.append(f"Date/Time: {data.payment.datetime:>47}")
    lines.append(f"Reference #: {data.payment.reference_number:>45}")
    lines.append(f"Status: {data.payment.status:>50}")
    lines.append("-" * 60)
    
    # Thank You
    lines.append("")
    lines.append(f"{data.message.primary:^60}")
    lines.append(f"{data.message.secondary:^60}")
    lines.append("")
    lines.append("=" * 60)
    lines.append(f"Receipt #{data.receipt_metadata.receipt_number:^48}")
    lines.append("=" * 60)
    
    return "\n".join(lines)


# ==================== EMAIL SENDING (UNCHANGED) ====================

def send_receipt_email_smtp(to_email: str, data: EmailReceiptData) -> dict:
    """Send receipt email using SMTP"""
    try:
        # Generate HTML and plain text versions
        html_content = generate_receipt_html(data)
        plain_text_content = generate_plain_text_receipt(data)
        
        # Create message
        msg = MIMEMultipart('alternative')
        msg['Subject'] = f"Receipt from {data.store.name} - {data.transaction.date} - ${data.totals.total:.2f}"
        msg['From'] = f"{EMAIL_CONFIG['sender_name']} <{EMAIL_CONFIG['sender_email']}>"
        msg['To'] = to_email
        
        # Attach plain text version
        text_part = MIMEText(plain_text_content, 'plain', 'utf-8')
        msg.attach(text_part)
        
        # Attach HTML version
        html_part = MIMEText(html_content, 'html', 'utf-8')
        msg.attach(html_part)
        
        # Send email
        server = smtplib.SMTP(EMAIL_CONFIG['smtp_server'], EMAIL_CONFIG['smtp_port'])
        server.starttls()
        server.login(EMAIL_CONFIG['sender_email'], EMAIL_CONFIG['sender_password'])
        server.sendmail(EMAIL_CONFIG['sender_email'], to_email, msg.as_string())
        server.quit()
        
        print(f"✅ Receipt email sent successfully to {to_email}")
        
        return {
            "success": True,
            "message": f"Receipt sent to {to_email}"
        }
        
    except smtplib.SMTPAuthenticationError:
        print("❌ SMTP Authentication failed")
        return {
            "success": False,
            "message": "Email authentication failed. Please check SMTP credentials."
        }
    except smtplib.SMTPRecipientsRefused:
        print(f"❌ Recipient refused: {to_email}")
        return {
            "success": False,
            "message": f"Invalid email address: {to_email}"
        }
    except smtplib.SMTPException as e:
        print(f"❌ SMTP error: {e}")
        return {
            "success": False,
            "message": f"SMTP error: {str(e)}"
        }
    except Exception as e:
        print(f"❌ Email error: {e}")
        import traceback
        traceback.print_exc()
        return {
            "success": False,
            "message": str(e)
        }


# ==================== API ENDPOINT ====================

@app.post("/payment/send-email")
async def send_payment_email_receipt(data: EmailReceiptData):
    """Send comprehensive payment receipt email with discount details"""
    try:
        print(f"📧 Processing receipt email for: {data.email}")
        print(f"   Store: {data.store.name}")
        print(f"   Customer: {data.customer.name}")
        print(f"   Total: ${data.totals.total:.2f}")
        print(f"   Items: {len(data.items)}")
        print(f"   Total Savings: ${data.totals.discount_amount:.2f}")
        
        # Validate email
        import re
        if not re.match(r'^[\w\.-]+@[\w\.-]+\.\w+$', data.email):
            return {
                "success": False,
                "message": "Invalid email format"
            }
        
        # Send email
        result = send_receipt_email_smtp(data.email, data)
        
        if result["success"]:
            print(f"✅ Receipt email sent successfully to {data.email}")
            return {
                "success": True,
                "message": result["message"],
                "receipt_number": data.receipt_metadata.receipt_number
            }
        else:
            print(f"❌ Failed to send receipt email: {result['message']}")
            return {
                "success": False,
                "message": result["message"]
            }
            
    except Exception as e:
        print(f"❌ Error processing receipt email: {e}")
        import traceback
        traceback.print_exc()
        return {
            "success": False,
            "message": f"Error: {str(e)}"
        }
        
        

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
# Card Reader Service Class

class CardReaderService:
    def __init__(self):
        self.reader = ImprovedCardReader()
        self.is_connected = False
    
    def connect_reader(self):
        """Connect to the card reader"""
        try:
            if self.reader.connect():
                self.is_connected = True
                return {"success": True, "message": "Card reader connected"}
            else:
                return {"success": False, "message": "Failed to connect to card reader"}
        except Exception as e:
            return {"success": False, "message": f"Connection error: {str(e)}"}
    
    def disconnect_reader(self):
        """Disconnect from the card reader"""
        try:
            if self.is_connected:
                self.reader.disconnect()
                self.is_connected = False
            return {"success": True, "message": "Card reader disconnected"}
        except Exception as e:
            return {"success": False, "message": f"Disconnection error: {str(e)}"}
    
    def read_card(self):
        """Read card data from NFC or contact card"""
        if not self.is_connected:
            connect_result = self.connect_reader()
            if not connect_result["success"]:
                return connect_result
        
        try:
            # Try contactless first (NFC)
            card_found = False
            
            print("Checking for contactless card...")
            if self.reader.try_contactless_card():
                card_found = True
                print("Contactless card detected and read successfully")
            else:
                print("No contactless card found, checking for contact card...")
                if self.reader.try_contact_card():
                    card_found = True
                    print("Contact card detected and read successfully")
            
            if card_found:
                # Extract card data
                card_data = {
                    "success": True,
                    "card_mode": self.reader.card_data.get('card_mode', 'unknown'),
                    "card_type": self.reader.card_data.get('card_type', 'Unknown'),
                    "pan": self.reader.card_data.get('pan', ''),
                    "cardholder_name": self.reader.card_data.get('cardholder_name', ''),
                    "expiry_date": self.reader.card_data.get('expiry_date', ''),
                    "security_code": self.reader.card_data.get('security_code', ''),
                    "service_code": self.reader.card_data.get('service_code', ''),
                    "application_label": self.reader.card_data.get('application_label', ''),
                    "issuer_country": self.reader.card_data.get('issuer_country', ''),
                    "currency_code": self.reader.card_data.get('currency_code', ''),
                    "atr": self.reader.card_data.get('atr', '')
                }
                
                # Debug logging
                print(f"🔍 Card data extracted:")
                print(f"   Card Type: {card_data['card_type']}")
                print(f"   Application Label: {card_data['application_label']}")
                print(f"   Service Code: {card_data['service_code']}")
                print(f"   PAN: {card_data['pan']}")
                
                # Determine if it's credit or debit based on card type and service code
                is_credit = self.determine_card_category(card_data)
                card_data["is_credit_card"] = is_credit
                
                print(f"🎯 Final determination: {'Credit' if is_credit else 'Debit'} card")
                
                return card_data
            else:
                return {
                    "success": False,
                    "message": "No card detected. Please place your card on the reader or insert it properly."
                }
                
        except Exception as e:
            return {
                "success": False,
                "message": f"Error reading card: {str(e)}"
            }
    
    def determine_card_category(self, card_data):
        """Determine if card is credit or debit based on available information"""
        try:
            # Check application label first (most reliable for debit detection)
            application_label = card_data.get('application_label', '').lower()
            card_type = card_data.get('card_type', '').lower()
            
            # Strong debit indicators in application label or card type
            strong_debit_indicators = [
                'debit', 'checking', 'savings', 'atm', 'maestro', 
                'electron', 'plus', 'interlink', 'star', 'pulse',
                'cirrus', 'visa debit', 'mastercard debit'
            ]
            
            # Strong credit indicators
            strong_credit_indicators = [
                'credit', 'platinum', 'gold', 'premium', 'rewards', 
                'cashback', 'signature', 'infinite', 'world elite',
                'black card', 'centurion'
            ]
            
            combined_text = f"{card_type} {application_label}".lower()
            
            # Check for strong debit indicators first
            for indicator in strong_debit_indicators:
                if indicator in combined_text:
                    print(f"🔍 Debit card detected via indicator: '{indicator}' in '{combined_text}'")
                    return False
            
            # Check for strong credit indicators
            for indicator in strong_credit_indicators:
                if indicator in combined_text:
                    print(f"🔍 Credit card detected via indicator: '{indicator}' in '{combined_text}'")
                    return True
            
            # Check service code (if available)
            service_code = card_data.get('service_code', '')
            if service_code and len(service_code) >= 3:
                # Third digit of service code indicates card type
                third_digit = service_code[2]
                if third_digit in ['2', '3', '4', '5']:  # Usually debit cards
                    print(f"🔍 Debit card detected via service code: {service_code}")
                    return False
                elif third_digit in ['0', '1', '6', '7']:  # Usually credit cards
                    print(f"🔍 Credit card detected via service code: {service_code}")
                    return True
            
            # Additional check for Visa/Mastercard debit patterns
            if 'visa' in combined_text:
                # Look for specific Visa debit patterns
                visa_debit_patterns = ['visa debit', 'visa electron', 'visa plus']
                for pattern in visa_debit_patterns:
                    if pattern in combined_text:
                        print(f"🔍 Visa debit detected via pattern: '{pattern}'")
                        return False
                
                # If it's just "visa" without debit indicators, likely credit
                if not any(indicator in combined_text for indicator in strong_debit_indicators):
                    print(f"🔍 Assuming Visa credit card (no debit indicators found)")
                    return True
            
            if 'mastercard' in combined_text or 'master card' in combined_text:
                # Look for specific Mastercard debit patterns
                mc_debit_patterns = ['mastercard debit', 'maestro', 'cirrus']
                for pattern in mc_debit_patterns:
                    if pattern in combined_text:
                        print(f"🔍 Mastercard debit detected via pattern: '{pattern}'")
                        return False
            
            # Check PAN (Primary Account Number) ranges for debit cards
            pan = card_data.get('pan', '')
            if pan:
                # Remove masking and get first 6 digits (BIN - Bank Identification Number)
                clean_pan = ''.join(filter(str.isdigit, pan))
                if len(clean_pan) >= 6:
                    bin_number = clean_pan[:6]
                    
                    # Some known debit BIN ranges (this is a simplified check)
                    # In production, you'd use a comprehensive BIN database
                    known_debit_bins = [
                        # Visa Debit common ranges
                        '400115', '404117', '404118', '404119', '411111',
                        '422793', '428542', '431940', '451416', '454742',
                        # Mastercard Debit common ranges  
                        '516193', '517805', '520474', '527347', '530990',
                        '531095', '533155', '535825', '536120', '540696'
                    ]
                    
                    if bin_number in known_debit_bins:
                        print(f"🔍 Debit card detected via BIN: {bin_number}")
                        return False
            
            # If we can't determine definitively, check for any mention of "debit"
            if 'debit' in combined_text:
                print(f"🔍 Debit card detected via 'debit' keyword in: '{combined_text}'")
                return False
            
            # Default to credit if uncertain (but log this for debugging)
            print(f"⚠️ Unable to determine card type definitively. Combined text: '{combined_text}'. Defaulting to credit.")
            print(f"   Card data: {card_data}")
            return True
            
        except Exception as e:
            print(f"❌ Error determining card category: {e}")
            # Default to credit if any error occurs
            return True

# Global card reader service instance
card_service = CardReaderService()

# Card Reader API Endpoints
@app.post("/card/connect")
async def connect_card_reader():
    """Connect to the card reader"""
    try:
        result = card_service.connect_reader()
        return result
    except Exception as e:
        return {
            "success": False,
            "message": f"Connection error: {str(e)}"
        }

@app.post("/card/disconnect")
async def disconnect_card_reader():
    """Disconnect from the card reader"""
    try:
        result = card_service.disconnect_reader()
        return result
    except Exception as e:
        return {
            "success": False,
            "message": f"Disconnection error: {str(e)}"
        }

@app.post("/card/read")
async def read_card():
    """Read card data from NFC or contact card"""
    try:
        result = card_service.read_card()
        return result
    except Exception as e:
        return {
            "success": False,
            "message": f"Card reading error: {str(e)}"
        }

@app.get("/card/status")
async def get_card_reader_status():
    """Get card reader connection status"""
    return {
        "connected": card_service.is_connected,
        "reader_available": True,
        "timestamp": time.time()
    }

@app.post("/card/test")
async def test_card_reader():
    """Test card reader functionality"""
    try:
        # Test connection
        connect_result = card_service.connect_reader()
        if not connect_result["success"]:
            return {
                "success": False,
                "message": "Card reader connection test failed",
                "details": connect_result
            }
        
        # Test basic functionality
        return {
            "success": True,
            "message": "Card reader test successful",
            "connected": card_service.is_connected,
            "ready_for_reading": True
        }
        
    except Exception as e:
        return {
            "success": False,
            "message": f"Card reader test failed: {str(e)}"
        }

# Email sending functionality for payment completion

def send_email_smtp(to_email: str, subject: str, html_body: str) -> bool:
    """Send email using SMTP"""
    try:
        from email.mime.text import MIMEText
        from email.mime.multipart import MIMEMultipart
        import smtplib
        
        # Create message
        msg = MIMEMultipart('alternative')
        msg['Subject'] = subject
        msg['From'] = f"{EMAIL_CONFIG['sender_name']} <{EMAIL_CONFIG['sender_email']}>"
        msg['To'] = to_email
        
        # Create HTML part
        html_part = MIMEText(html_body, 'html')
        msg.attach(html_part)
        
        # Create SMTP session
        server = smtplib.SMTP(EMAIL_CONFIG['smtp_server'], EMAIL_CONFIG['smtp_port'])
        server.starttls()  # Enable TLS encryption
        server.login(EMAIL_CONFIG['sender_email'], EMAIL_CONFIG['sender_password'])
        
        # Send email
        text = msg.as_string()
        server.sendmail(EMAIL_CONFIG['sender_email'], to_email, text)
        server.quit()
        
        return True
        
    except smtplib.SMTPAuthenticationError:
        print("❌ SMTP Authentication failed. Check email credentials.")
        return False
    except smtplib.SMTPRecipientsRefused:
        print(f"❌ Recipient email address refused: {to_email}")
        return False
    except smtplib.SMTPException as e:
        print(f"❌ SMTP error: {str(e)}")
        return False
    except Exception as e:
        print(f"❌ General email error: {str(e)}")
        return False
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
        



# Global thread pool for serial I/O
_serial_executor = ThreadPoolExecutor(max_workers=2)

# ══════════════════════════════════════════════════════════════════════
# Background weight reader — reads continuously, caches latest value
# This prevents the HTTP request from ever waiting on serial I/O
# ══════════════════════════════════════════════════════════════════════

class WeightCache:
    def __init__(self):
        self.weight: float = 0.0
        self.is_stable: bool = False
        self.is_negative: bool = False
        self.last_update: float = 0.0
        self.error: str | None = None
        self.lock = threading.Lock()
        self.consecutive_failures: int = 0
    
    def update(self, weight: float, stable: bool, negative: bool):
        with self.lock:
            self.weight    = weight
            self.is_stable = stable
            self.is_negative = negative
            self.last_update = time.time()
            self.error     = None
            self.consecutive_failures = 0
    
    def set_error(self, err: str):
        with self.lock:
            self.error = err
            self.consecutive_failures += 1
            self.last_update = time.time()
    
    def get(self) -> dict:
        with self.lock:
            age = time.time() - self.last_update
            return {
                "weight":      self.weight,
                "is_stable":   self.is_stable,
                "is_negative": self.is_negative,
                "last_update": self.last_update,
                "data_age_ms": round(age * 1000),
                "error":       self.error,
                "failures":    self.consecutive_failures,
            }

# Global cache
_weight_cache = WeightCache()
_weight_reader_stop = threading.Event()

def _weight_reader_thread():
    """
    Runs in background thread.
    Continuously reads weight from Modbus and updates cache.
    Never blocks the HTTP server.
    """
    print("⚖️ Weight reader thread started")
    
    ser = None
    
    while not _weight_reader_stop.is_set():
        try:
            # Open serial if not open
            if ser is None or not ser.is_open:
                ser = serial.Serial(
                    port      = LOADCELL_CONFIG["port"],
                    baudrate  = LOADCELL_CONFIG["baudrate"],
                    timeout   = 0.5,   # Short timeout for serial read
                    bytesize  = 8,
                    parity    = 'N',
                    stopbits  = 1,
                )
                print(f"✅ Serial port opened: {LOADCELL_CONFIG['port']}")
            
            # Build and send command
            address = LOADCELL_CONFIG["default_address"]
            command = build_read_weight_command(address)
            
            ser.reset_input_buffer()
            ser.write(command)
            ser.flush()
            
            # Read response
            response = b''
            deadline = time.time() + 0.8  # 800ms max wait
            
            while time.time() < deadline:
                if ser.in_waiting >= 9:
                    response = ser.read(9)
                    break
                time.sleep(0.01)
            
            if len(response) >= 9:
                result = parse_weight_response(response)
                if result["success"]:
                    _weight_cache.update(
                        weight   = result["weight"],
                        stable   = result["is_stable"],
                        negative = result["is_negative"],
                    )
                else:
                    _weight_cache.set_error(result.get("error", "parse error"))
            else:
                _weight_cache.set_error(
                    f"Short response: {len(response)} bytes"
                )
            
            # Read at ~10Hz (100ms between reads)
            time.sleep(0.1)

        except serial.SerialException as e:
            print(f"❌ Serial error in weight reader: {e}")
            _weight_cache.set_error(str(e))
            # Close and reopen
            try:
                ser.close()
            except Exception:
                pass
            ser = None
            time.sleep(2)  # Wait before retry

        except Exception as e:
            print(f"❌ Unexpected error in weight reader: {e}")
            _weight_cache.set_error(str(e))
            time.sleep(1)
    
    # Cleanup
    if ser and ser.is_open:
        try:
            ser.close()
        except Exception:
            pass
    print("⏹️ Weight reader thread stopped")


def _start_weight_reader():
    """Start background weight reader thread"""
    _weight_reader_stop.clear()
    t = threading.Thread(
        target=_weight_reader_thread,
        daemon=True,
        name="weight-reader",
    )
    t.start()
    print("▶️ Weight reader thread started")
    return t


# ══════════════════════════════════════════════════════════════════════
# REPLACE /weight endpoint — now returns instantly from cache
# ══════════════════════════════════════════════════════════════════════

@app.get("/weight")
async def get_weight(
    address: int = Query(
        default=1, ge=1, le=255,
        description="Load cell address (ignored — uses background reader)"
    )
):
    """
    Returns cached weight — responds in <1ms, never times out.
    Weight is read by background thread at 10Hz.
    """
    data = _weight_cache.get()
    
    # Check data freshness
    age_ms = data["data_age_ms"]
    
    if age_ms > 5000:
        # Data is stale (>5 seconds old) — likely serial error
        return {
            "success":   False,
            "weight":    data["weight"],
            "is_stable": False,
            "error":     f"Stale data ({age_ms}ms old): {data['error']}",
            "data_age_ms": age_ms,
        }
    
    return {
        "success":     True,
        "weight":      data["weight"],
        "is_stable":   data["is_stable"],
        "is_negative": data["is_negative"],
        "data_age_ms": age_ms,
        "address":     address,
    }
    
@app.get("/weight-stable")
async def get_weight_stable(
    address: int = Query(default=1, ge=1, le=255),
    timeout: float = Query(default=5.0, ge=1.0, le=30.0, description="Timeout in seconds"),
    samples: int = Query(default=3, ge=1, le=10, description="Number of stable samples required")
):
    """
    Read weight and wait for stable reading
    
    Parameters:
    - address: Load cell address
    - timeout: Maximum time to wait for stable reading
    - samples: Number of consecutive stable readings required
    """
    try:
        start_time = time.time()
        stable_readings = []
        
        while time.time() - start_time < timeout:
            command = build_read_weight_command(address)
            response = send_modbus_command(command, expected_response_length=9)
            
            if response:
                result = parse_weight_response(response)
                if result["success"] and result["is_stable"]:
                    stable_readings.append(result["weight"])
                    
                    if len(stable_readings) >= samples:
                        # Check if all readings are close
                        if max(stable_readings) - min(stable_readings) < 0.01:
                            avg_weight = sum(stable_readings) / len(stable_readings)
                            return {
                                "success": True,
                                "weight": round(avg_weight, result["decimal_places"]),
                                "is_stable": True,
                                "samples_taken": len(stable_readings),
                                "time_elapsed": round(time.time() - start_time, 2)
                            }
                        else:
                            # Reset if readings vary too much
                            stable_readings = [stable_readings[-1]]
                else:
                    stable_readings = []  # Reset on unstable reading
            
            time.sleep(0.2)
        
        return {
            "success": False,
            "error": "Timeout waiting for stable reading",
            "stable_readings_collected": len(stable_readings)
        }
        
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }
@app.get("/weight-continuous")
async def get_weight_continuous(
    address: int = Query(default=1, ge=1, le=255),
    samples: int = Query(default=5, ge=1, le=20, description="Number of samples to collect")
):
    """
    Read multiple weight samples and return statistics
    
    Returns average, median, min, max, and stability information
    """
    try:
        readings = []
        stable_count = 0
        
        for i in range(samples):
            command = build_read_weight_command(address)
            response = send_modbus_command(
                command,
                expected_response_length=9
            )
            
            if response:
                result = parse_weight_response(response)
                if result["success"]:
                    readings.append(result["weight"])
                    if result["is_stable"]:
                        stable_count += 1
            
            time.sleep(0.1)  # Small delay between readings
        
        if not readings:
            return {
                "success": False,
                "error": "No valid readings obtained"
            }
        
        # Calculate statistics
        avg_weight = sum(readings) / len(readings)
        min_weight = min(readings)
        max_weight = max(readings)
        
        # Use median for more stable result
        sorted_readings = sorted(readings)
        median_weight = sorted_readings[len(sorted_readings) // 2]
        
        return {
            "success": True,
            "weight": round(median_weight, 3),
            "weight_average": round(avg_weight, 3),
            "weight_min": round(min_weight, 3),
            "weight_max": round(max_weight, 3),
            "variance": round(max_weight - min_weight, 4),
            "samples_taken": len(readings),
            "stable_samples": stable_count,
            "stability_ratio": round(stable_count / len(readings), 2),
            "readings": [round(r, 3) for r in readings]
        }
        
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


# ==================== LEGACY WEIGHT ENDPOINT (for compatibility) ====================

@app.get("/weightPlu")
async def get_weight_plu():
    """Legacy endpoint - redirects to /weight"""
    return await get_weight(address=1)

@app.post("/tare")
async def tare_scale(address: int = Query(default=1, ge=1, le=255)):
    """
    Tare the scale (set current weight as zero reference point)
    
    Protocol Details:
    - Function code: 10 (Write Multiple Registers)
    - Register address: 0x0007 (Tare data)
    - Parameter: 0x00000001 (force zero)
    
    Notes:
    - Forces zero regardless of current weight or stability
    - Zero point is NOT saved after restart
    - Use /zero-calibration for permanent zero point
    
    Example Response:
    - tared_weight: Weight that was zeroed out
    - new_weight: Weight after tare (should be ~0)
    """
    try:
        print(f"⚖️ Performing tare on address {address}")
        
        # First, read current weight before taring
        read_command = build_read_weight_command(address)
        read_response = send_modbus_command(
            read_command,
            expected_response_length=9
        )
        
        current_weight = None
        if read_response:
            weight_result = parse_weight_response(read_response)
            if weight_result["success"]:
                current_weight = weight_result["weight"]
                print(f"📊 Current weight before tare: {current_weight} kg")
        
        # Send tare command
        tare_command = build_tare_command(address)
        print(f"📤 Sending tare command: {tare_command.hex().upper()}")
        
        tare_response = send_modbus_command(
            tare_command,
            expected_response_length=8
        )
        
        if tare_response:
            result = parse_write_response(tare_response, expected_function=0x10)
            
            if result["success"]:
                # Wait a bit for tare to take effect
                time.sleep(0.3)
                
                # Verify by reading weight again
                verify_response = send_modbus_command(
                    read_command,
                    expected_response_length=9
                )
                
                new_weight = None
                if verify_response:
                    verify_result = parse_weight_response(verify_response)
                    if verify_result["success"]:
                        new_weight = verify_result["weight"]
                
                return {
                    "success": True,
                    "status": "success",
                    "message": "Tare successful - zero point updated",
                    "tared_weight": current_weight,
                    "new_weight": new_weight,
                    "note": "Zero point is NOT saved after restart",
                    "raw_response": result["raw_response"]
                }
            else:
                return {
                    "success": False,
                    "status": "error",
                    "error": result["error"],
                    "tared_weight": current_weight,
                    "raw_response": result.get("raw_response")
                }
        else:
            return {
                "success": False,
                "status": "error",
                "error": "No response to tare command",
                "tared_weight": current_weight
            }
            
    except Exception as e:
        print(f"❌ Tare error: {e}")
        import traceback
        traceback.print_exc()
        return {
            "success": False,
            "status": "error",
            "error": str(e)
        }

@app.post("/zero-calibration")
async def zero_calibration(address: int = Query(default=1, ge=1, le=255)):
    """
    Perform permanent zero point calibration
    
    Protocol Details:
    - Function code: 10 (Write Multiple Registers)
    - Register address: 0x0001 (Zero data)
    - Parameter: 0x00000001
    
    Notes:
    - This is PERMANENT zero calibration (saved after restart)
    - Different from tare (which is temporary)
    - Scale should be empty when performing this calibration
    """
    try:
        print(f"🔧 Performing zero calibration on address {address}")
        
        # Send zero calibration command
        command = build_zero_calibration_command(address)
        print(f"📤 Sending zero calibration command: {command.hex().upper()}")
        
        response = send_modbus_command(
            command,
            expected_response_length=8
        )
        
        if response:
            result = parse_write_response(response, expected_function=0x10)
            
            if result["success"]:
                return {
                    "success": True,
                    "message": "Zero calibration successful (permanent)",
                    "note": "Zero point is saved and will persist after restart",
                    "raw_response": result["raw_response"]
                }
            else:
                return {
                    "success": False,
                    "error": result["error"],
                    "raw_response": result.get("raw_response")
                }
        else:
            return {
                "success": False,
                "error": "No response to zero calibration command"
            }
            
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }

@app.post("/set-gravity")
async def set_gravity(
    gravity: float = Query(default=9.8066, ge=9.0, le=10.0, description="Gravity acceleration (m/s²)"),
    address: int = Query(default=1, ge=1, le=255)
):
    """
    Set gravity acceleration value for weight calculation
    
    Protocol Details:
    - Function code: 10 (Write Multiple Registers)
    - Register address: 0x0009 (Gravity)
    - Value: gravity × 10000 (keeps 4 decimal places)
    
    Common gravity values:
    - 9.8066 m/s² (standard gravity)
    - 9.7946 m/s² (example from documentation)
    
    Note: Use address=255 (0xFF) for broadcast to all devices
    """
    try:
        print(f"🌍 Setting gravity to {gravity} on address {address}")
        
        command = build_gravity_command(address, gravity)
        print(f"📤 Sending gravity command: {command.hex().upper()}")
        
        response = send_modbus_command(
            command,
            expected_response_length=8
        )
        
        if response:
            result = parse_write_response(response, expected_function=0x10)
            
            if result["success"]:
                return {
                    "success": True,
                    "message": f"Gravity set to {gravity} m/s²",
                    "gravity_value": gravity,
                    "gravity_raw": int(gravity * 10000),
                    "raw_response": result["raw_response"]
                }
            else:
                return {
                    "success": False,
                    "error": result["error"]
                }
        else:
            return {
                "success": False,
                "error": "No response to gravity command"
            }
            
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.post("/set-filter")
async def set_filter_parameter(
    filter_level: int = Query(default=2, ge=0, le=3, description="Filter level 0-3"),
    address: int = Query(default=1, ge=1, le=255)
):
    """
    Set filter parameter for weight readings
    
    Protocol Details:
    - Function code: 10 (Write Multiple Registers)
    - Register address: 0x000D (Filter parameter)
    
    Filter Levels:
    - 0: No filtering (fastest response, most noise)
    - 1: Light filtering
    - 2: Medium filtering (recommended)
    - 3: Heavy filtering (slowest response, smoothest)
    """
    try:
        print(f"🔧 Setting filter to level {filter_level} on address {address}")
        
        command = build_filter_param_command(address, filter_level)
        print(f"📤 Sending filter command: {command.hex().upper()}")
        
        response = send_modbus_command(
            command,
            expected_response_length=8
        )
        
        if response:
            result = parse_write_response(response, expected_function=0x10)
            
            if result["success"]:
                filter_descriptions = {
                    0: "No filtering (fastest, most noise)",
                    1: "Light filtering",
                    2: "Medium filtering (balanced)",
                    3: "Heavy filtering (smoothest, slowest)"
                }
                return {
                    "success": True,
                    "message": f"Filter set to level {filter_level}",
                    "filter_level": filter_level,
                    "description": filter_descriptions[filter_level],
                    "raw_response": result["raw_response"]
                }
            else:
                return {
                    "success": False,
                    "error": result["error"]
                }
        else:
            return {
                "success": False,
                "error": "No response to filter command"
            }
            
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.get("/get-filter")
async def get_filter_parameter(address: int = Query(default=1, ge=1, le=255)):
    """
    Read current filter parameter setting
    """
    try:
        command = build_read_filter_param_command(address)
        response = send_modbus_command(
            command,
            expected_response_length=9
        )
        
        if response and len(response) >= 9:
            # Verify CRC
            crc_valid = verify_crc16(response)
            
            # Parse response: n 03 04 xx xx xx xx crc16
            filter_value = response[6] & 0x0F
            
            filter_descriptions = {
                0: "No filtering",
                1: "Light filtering",
                2: "Medium filtering",
                3: "Heavy filtering"
            }
            
            return {
                "success": True,
                "filter_level": filter_value,
                "description": filter_descriptions.get(filter_value, "Unknown"),
                "crc_valid": crc_valid,
                "raw_response": response.hex()
            }
        else:
            return {
                "success": False,
                "error": "Invalid or no response"
            }
            
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.post("/set-identification-rate")
async def set_identification_rate(
    rate: int = Query(default=10, ge=0, le=99, description="Identification rate (0-99)"),
    address: int = Query(default=1, ge=1, le=255)
):
    """
    Set identification rate (multiple of division value)
    
    Protocol Details:
    - Function code: 10 (Write Multiple Registers)
    - Register address: 0x000B (Identification rate)
    - Value: 0-99
    """
    try:
        print(f"🔧 Setting identification rate to {rate} on address {address}")
        
        command = build_identification_rate_command(address, rate)
        
        response = send_modbus_command(
            command,
            expected_response_length=8
        )
        
        if response:
            result = parse_write_response(response, expected_function=0x10)
            
            if result["success"]:
                return {
                    "success": True,
                    "message": f"Identification rate set to {rate}",
                    "rate": rate,
                    "raw_response": result["raw_response"]
                }
            else:
                return {
                    "success": False,
                    "error": result["error"]
                }
        else:
            return {
                "success": False,
                "error": "No response"
            }
            
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.get("/get-identification-rate")
async def get_identification_rate(address: int = Query(default=1, ge=1, le=255)):
    """
    Read identification rate and software version
    
    Response includes:
    - software_version: Version number (0x12 = 18)
    - identification_rate: Current rate setting (0-99)
    """
    try:
        command = build_read_identification_rate_command(address)
        response = send_modbus_command(
            command,
            expected_response_length=9
        )
        
        if response and len(response) >= 9:
            # Verify CRC
            crc_valid = verify_crc16(response)
            
            # Parse response: n 03 04 VV 00 00 xx crc16
            version = response[3]
            rate = response[6]
            
            return {
                "success": True,
                "software_version": version,
                "software_version_hex": f"0x{version:02X}",
                "identification_rate": rate,
                "crc_valid": crc_valid,
                "raw_response": response.hex()
            }
        else:
            return {
                "success": False,
                "error": "Invalid or no response"
            }
            
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.post("/set-loadcell-address")
async def set_loadcell_address(
    new_address: int = Query(..., ge=1, le=247, description="New address (1-247)")
):
    """
    Set load cell MODBUS address
    
    ⚠️ WARNING: Only use when ONE digital load cell is connected!
    
    Protocol Details:
    - Uses broadcast address (0xFF) to communicate with any device
    - Register address: 0x000F (Address setting)
    - New address must be 1-247 (0 is not allowed)
    
    After setting, the device will respond with the new address.
    """
    try:
        print(f"⚠️ Setting load cell address to {new_address}")
        print("⚠️ WARNING: Only ONE load cell should be connected!")
        
        command = build_address_setting_command(new_address)
        print(f"📤 Sending address setting command: {command.hex().upper()}")
        
        response = send_modbus_command(
            command,
            expected_response_length=8
        )
        
        if response:
            result = parse_write_response(response, expected_function=0x10)
            
            # Response will be from the NEW address
            actual_address = response[0] if response else None
            
            if result["success"]:
                return {
                    "success": True,
                    "message": f"Address changed to {new_address}",
                    "new_address": new_address,
                    "response_from_address": actual_address,
                    "raw_response": result["raw_response"],
                    "note": "Device will now respond to the new address"
                }
            else:
                return {
                    "success": False,
                    "error": result["error"]
                }
        else:
            # No response might be normal if the device is slow to reconfigure
            return {
                "success": True,
                "message": f"Address command sent for address {new_address}",
                "new_address": new_address,
                "note": "No response received - try reading weight with new address to verify"
            }
            
    except ValueError as e:
        return {
            "success": False,
            "error": str(e)
        }
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.get("/loadcell-info")
async def get_loadcell_info(address: int = Query(default=1, ge=1, le=255)):
    """
    Get comprehensive load cell information
    
    Reads multiple parameters:
    - Current weight and stability
    - Software version
    - Filter parameter
    - Identification rate
    """
    try:
        info = {
            "address": address,
            "status": "unknown",
            "weight": None,
            "is_stable": None,
            "software_version": None,
            "filter_level": None,
            "identification_rate": None
        }
        
        # Read weight
        weight_cmd = build_read_weight_command(address)
        weight_resp = send_modbus_command(weight_cmd, expected_response_length=9)
        
        if weight_resp:
            weight_result = parse_weight_response(weight_resp)
            if weight_result["success"]:
                info["weight"] = weight_result["weight"]
                info["is_stable"] = weight_result["is_stable"]
                info["status"] = "connected"
        
        # Read identification rate (includes version)
        id_cmd = build_read_identification_rate_command(address)
        id_resp = send_modbus_command(id_cmd, expected_response_length=9)
        
        if id_resp and len(id_resp) >= 9:
            info["software_version"] = id_resp[3]
            info["identification_rate"] = id_resp[6]
        
        # Read filter parameter
        filter_cmd = build_read_filter_param_command(address)
        filter_resp = send_modbus_command(filter_cmd, expected_response_length=9)
        
        if filter_resp and len(filter_resp) >= 9:
            info["filter_level"] = filter_resp[6] & 0x0F
        
        return {
            "success": info["status"] == "connected",
            "info": info
        }
        
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.get("/scan-loadcells")
async def scan_loadcells(
    start_address: int = Query(default=1, ge=1, le=247),
    end_address: int = Query(default=10, ge=1, le=247)
):
    """
    Scan for connected load cells in address range
    
    Sends read weight command to each address and checks for response.
    """
    try:
        if start_address > end_address:
            start_address, end_address = end_address, start_address
        
        found_devices = []
        
        for addr in range(start_address, end_address + 1):
            print(f"🔍 Scanning address {addr}...")
            
            command = build_read_weight_command(addr)
            response = send_modbus_command(
                command,
                timeout=0.5,  # Short timeout for scanning
                expected_response_length=9
            )
            
            if response and len(response) >= 9:
                result = parse_weight_response(response)
                if result["success"]:
                    found_devices.append({
                        "address": addr,
                        "weight": result["weight"],
                        "is_stable": result["is_stable"]
                    })
                    print(f"✅ Found device at address {addr}")
        
        return {
            "success": True,
            "devices_found": len(found_devices),
            "devices": found_devices,
            "scanned_range": f"{start_address}-{end_address}"
        }
        
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }


@app.post("/modbus-raw")
async def send_raw_modbus_command(
    command_hex: str = Query(..., description="Hex command WITHOUT CRC (CRC will be calculated)")
):
    """
    Send raw MODBUS command for debugging
    
    CRC will be automatically calculated and appended.
    
    Examples:
    - "01 03 00 01 00 02" - Read weight from address 1
    - "01 10 00 07 00 02 04 00 00 00 01" - Tare address 1
    """
    try:
        # Remove spaces and convert to bytes
        command_bytes = bytes.fromhex(command_hex.replace(' ', ''))
        
        # Add CRC
        crc = calculate_crc16_modbus(command_bytes)
        full_command = command_bytes + crc
        
        print(f"📤 Sending raw command: {full_command.hex().upper()}")
        
        response = send_modbus_command(
            full_command,
            expected_response_length=20  # Read up to 20 bytes
        )
        
        return {
            "success": True,
            "command_sent": full_command.hex().upper(),
            "command_without_crc": command_hex.replace(' ', '').upper(),
            "crc_added": crc.hex().upper(),
            "response": response.hex().upper() if response else "no_response",
            "response_length": len(response) if response else 0
        }
        
    except ValueError as e:
        return {
            "success": False,
            "error": f"Invalid hex string: {e}"
        }
    except Exception as e:
        return {
            "success": False,
            "error": str(e)
        }
        

# Add store layout configuration
STORE_LAYOUT_PATH = os.path.expanduser("/home/asmsaf/drovver/data/flutter_assets/theme/store_layout.json")
BEACON_MAC_MAPPING_PATH = "/home/asmsaf/drovver/data/flutter_assets/theme/beacon_mac_mappings.json"  # Load store layout

def load_store_layout():
    global STORE_LAYOUT
    default_layout = {
        "aisles": [
            {"id": 1, "start": {"x": 2, "y": 2}, "end": {"x": 11, "y": 2}, "width": 1},
            {"id": 2, "start": {"x": 2, "y": 5}, "end": {"x": 10, "y": 5}, "width": 1},
            {"id": 3, "start": {"x": 2, "y": 8}, "end": {"x": 10, "y": 8}, "width": 1},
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
            width = int(aisle["width"] / self.grid_resolution) or 1  # Ensure at least 1 cell width

            if start_y == end_y:
                # Horizontal aisle: extend along x-axis, width along y-axis
                for x in range(min(start_x, end_x), max(start_x, end_x) + 1):
                    for y in range(start_y - width//2, start_y + width//2 + 1):
                        if 0 <= x < self.grid_width and 0 <= y < self.grid_height:
                            self.grid[y][x] = 1  # 1 = obstacle
            elif start_x == end_x:
                # Vertical aisle: extend along y-axis, width along x-axis
                for y in range(min(start_y, end_y), max(start_y, end_y) + 1):
                    for x in range(start_x - width//2, start_x + width//2 + 1):
                        if 0 <= x < self.grid_width and 0 <= y < self.grid_height:
                            self.grid[y][x] = 1  # 1 = obstacle
                else:
                    # Warn for invalid (diagonal) aisles
                    print(f"Warning: Aisle {aisle['id']} is neither horizontal nor vertical "
                          f"(start: ({aisle['start']['x']}, {aisle['start']['y']}), "
                          f"end: ({aisle['end']['x']}, {aisle['end']['y']}))")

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

beacon_mac_mappings = {}
# Load configuration files
# Update the load_config function
def load_config():
    global beacon_positions, beacon_calibration, beacon_mac_mappings
    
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
        "D54E": {"tx_power": -51, "n": 2.0},
        "D5D7": {"tx_power": -37, "n": 2.0},
        "EFDB": {"tx_power": -41, "n": 2.0},
        "F168": {"tx_power": -47, "n": 2.0},
        "F1A5": {"tx_power": -47, "n": 2.0}
    }
    
    # Default MAC mappings
    default_mac_mappings = {
        "48872D7AD54E": "D54E",
        "48872D7CF168": "F168",
        "48872D7BEFDB": "EFDB",
        "48872D7AD5D7": "D5D7",
        "48872D7CF1A5": "F1A5"
    }
    
    # Load beacon positions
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
    
    # Load beacon calibration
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
    
    # Load MAC address mappings
    try:
        with open(BEACON_MAC_MAPPING_PATH, 'r') as f:
            beacon_mac_mappings = json.load(f)
        print(f"✅ Loaded beacon MAC mappings: {beacon_mac_mappings}")
    except FileNotFoundError:
        beacon_mac_mappings = default_mac_mappings
        save_beacon_mac_mappings()
        print(f"📁 Created default beacon MAC mappings file")
    except Exception as e:
        print(f"❌ Error loading beacon MAC mappings: {e}")
        beacon_mac_mappings = default_mac_mappings

def save_beacon_mac_mappings():
    try:
        import os
        os.makedirs(os.path.dirname(BEACON_MAC_MAPPING_PATH), exist_ok=True)
        with open(BEACON_MAC_MAPPING_PATH, 'w') as f:
            json.dump(beacon_mac_mappings, f, indent=2)
        print(f"💾 Saved beacon MAC mappings to {BEACON_MAC_MAPPING_PATH}")
    except Exception as e:
        print(f"❌ Error saving beacon MAC mappings: {e}")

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

async def scan_beacons():
    try:
        print("🔍 Starting beacon scan...")
        beacons = []
        beacon_distances = {}
        beacon_mac_mappings = {
            "48872D7AD54E": "D54E",
            "48872D7CF168": "F168",
            "48872D7BEFDB": "EFDB",
            "48872D7AD5D7": "D5D7",
            "48872D7CF1A5": "F1A5"
        }
        known_distances = {
            "F168": 0.5,
            "D54E": 9.0,
            "F1A5": 19.0,
            "D5D7": 18.5,
            "EFDB": 11.0
        }

        # Force simulation
        beacon_data = {}
        print("🎭 Forcing simulation mode...")
        for beacon_id, distance in known_distances.items():
            if beacon_id in beacon_calibration:
                calib = beacon_calibration[beacon_id]
                tx_power = calib["tx_power"]
                n = calib["n"]
                expected_rssi = tx_power - (10 * n * math.log10(distance))
                noise = random.randint(-2, 2)
                beacon_data[beacon_id] = int(expected_rssi + noise)

        print(f"📡 Found {len(beacon_data)} beacons: {list(beacon_data.keys())}")

        # Process beacons
        for beacon_id, rssi in beacon_data.items():
            if beacon_id in beacon_positions:
                distance = rssi_to_distance(beacon_id, rssi)
                beacon_distances[beacon_id] = distance
                beacon_info = {
                    "id": f"CP28-{beacon_id}",
                    "uuid": beacon_id,
                    "location": beacon_positions[beacon_id]["name"],
                    "rssi": rssi,
                    "distance": distance,
                    "position": beacon_positions[beacon_id]
                }
                beacons.append(beacon_info)
                print(f"📍 {beacon_id}: RSSI={rssi}dBm, Distance={distance:.2f}m")

        # Calculate position
        position = trilaterate(beacon_distances)
        if position and position_tracker:
            position = position_tracker.add_position(position)

        global current_cart_position
        if position:
            current_cart_position = position
            cart_position_history.append(position)
            if len(cart_position_history) > POSITION_HISTORY_SIZE:
                cart_position_history.pop(0)

        return beacons, beacon_distances, position

    except Exception as e:
        print(f"❌ Error in scan_beacons: {e}")
        return [], {}, None

# ══════════════════════════════════════════════════════════════════════
# Update startup to start the background reader
# ══════════════════════════════════════════════════════════════════════

@app.on_event("startup")
async def startup_event():
    
    print("🚀 Starting Smart Shopping Cart System...")
    load_config()
    load_store_layout()
    load_history()
    
    # ✅ Start background weight reader
    _start_weight_reader()
    print("✅ Background weight reader started")
    
    # Initialize card reader
    print("🔌 Initializing card reader...")
    try:
        card_service.connect_reader()
        print("✅ Card reader initialized!")
    except Exception as e:
        print(f"⚠️ Card reader initialization failed: {e}")
    
    print("✅ Application initialized successfully!")


@app.on_event("shutdown")
async def shutdown_event():

    print("🛑 Shutting down...")
    # ✅ Stop background weight reader
    _weight_reader_stop.set()
    print("⏹️ Weight reader stop signal sent")
    
    save_history()
    try:
        card_service.disconnect_reader()
    except Exception:
        pass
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
            "card_reader_connected": card_service.is_connected,
            "services": {
                "bluetooth": "active",
                "beacon_scanning": "active" if len(beacons) > 0 else "inactive",
                "positioning": "active" if position else "inactive",
                "card_reader": "active" if card_service.is_connected else "inactive"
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

# Navigation endpoints (keeping existing ones)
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

# Additional utility endpoints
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
            },
            "card_reader_status": {
                "connected": card_service.is_connected,
                "available": True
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

# Main execution
if __name__ == "__main__":
    print("🚀 Starting Smart Shopping Cart System...")
    print(f"📍 Store dimensions: {STORE_WIDTH}m x {STORE_HEIGHT}m")
    print(f"📁 Config files:")
    print(f"   - Beacon positions: {BEACON_CONFIG_PATH}")
    print(f"   - Beacon calibration: {BEACON_CALIBRATION_PATH}")
    print(f"   - Position history: {POSITION_HISTORY_PATH}")
    print(f"   - MAC mappings: {BEACON_MAC_MAPPING_PATH}")
    print("🔌 Card reader integration enabled")
    print("🌐 Starting server on http://localhost:8001")
    _register_with_cloud()
    _start_camera_readers()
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
        try:
            card_service.disconnect_reader()
            print("🔌 Card reader disconnected")
        except:
            pass
        print("✅ Shutdown complete!")
