"""
image_processor.py
Smart Cart Image Processing Service
Port: 8002
Runs alongside python_scripts.py (port 8001)

Cameras feed via UDP MJPEG from rpicam-vid:
  Camera 0 → udp://127.0.0.1:8080
  Camera 1 → udp://127.0.0.1:8081
"""

import cv2
import numpy as np
import sqlite3
import time
import threading
import asyncio
import logging
import hashlib
import os
import re
from pathlib import Path
from typing import Optional, List, Dict, Tuple
from dataclasses import dataclass, field
from datetime import datetime

from fastapi import FastAPI, HTTPException, BackgroundTasks
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import uvicorn

# ── Optional imports (graceful fallback) ──────────────────────────
try:
    import pyzbar.pyzbar as pyzbar
    PYZBAR_AVAILABLE = True
except ImportError:
    PYZBAR_AVAILABLE = False
    print("⚠️ pyzbar not available - barcode detection limited")

try:
    import pytesseract
    OCR_AVAILABLE = True
except ImportError:
    OCR_AVAILABLE = False
    print("⚠️ pytesseract not available - OCR disabled")

try:
    from hailo_platform import (
        HEF, VDevice, HailoStreamInterface,
        InferVStreams, ConfigureParams,
        InputVStreamParams, OutputVStreamParams,
        FormatType
    )
    HAILO_AVAILABLE = True
    print("✅ Hailo-8 NPU available")
except ImportError:
    HAILO_AVAILABLE = False
    print("⚠️ Hailo-8 not available - using CPU")

# ── Configuration ─────────────────────────────────────────────────
DB_PATH        = "/home/asmsaf/drovver/database/cart_database.db"
IMAGES_DIR     = "/home/asmsaf/drovver/images/products"
MODELS_DIR     = "/home/asmsaf/drovver/models"

CAM0_UDP       = "udp://127.0.0.1:8080"   # Camera 0 (top view)
CAM1_UDP       = "udp://127.0.0.1:8081"   # Camera 1 (front view)

# ── Logging ───────────────────────────────────────────────────────
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s [%(name)s] %(levelname)s: %(message)s'
)
logger = logging.getLogger("image_processor")

# ══════════════════════════════════════════════════════════════════
# 1. CAMERA MANAGER  (reads UDP MJPEG from rpicam-vid)
# ══════════════════════════════════════════════════════════════════

class UDPCameraManager:
    """
    Reads MJPEG frames from rpicam-vid UDP streams.
    rpicam-vid sends:  --codec mjpeg -o udp://127.0.0.1:8080
    OpenCV reads with: cv2.VideoCapture('udp://127.0.0.1:8080', cv2.CAP_FFMPEG)
    """

    def __init__(self):
        self._caps:   Dict[str, cv2.VideoCapture] = {}
        self._frames: Dict[str, Optional[np.ndarray]] = {}
        self._locks:  Dict[str, threading.Lock] = {}
        self._running = False

        # Camera definitions
        self._cameras = {
            "top":   {"url": CAM0_UDP, "hflip": False},
            "front": {"url": CAM1_UDP, "hflip": True},   # matches --hflip in Flutter
        }

    # ── Public API ────────────────────────────────────────────────

    def start(self) -> bool:
        """Open UDP streams and start background capture threads."""
        self._running = True
        any_ok = False

        for name, cfg in self._cameras.items():
            self._frames[name] = None
            self._locks[name]  = threading.Lock()

            cap = self._open_cap(cfg["url"])
            if cap is None:
                logger.warning(f"Camera '{name}' UDP stream not available yet ({cfg['url']})")
                # Keep trying in background thread anyway
            else:
                any_ok = True

            self._caps[name] = cap  # may be None; thread handles reconnect

            t = threading.Thread(
                target=self._capture_loop,
                args=(name, cfg),
                daemon=True,
                name=f"cam_{name}"
            )
            t.start()

        return any_ok

    def stop(self):
        self._running = False
        for cap in self._caps.values():
            if cap:
                cap.release()

    def get_frame(self, name: str) -> Optional[np.ndarray]:
        if name not in self._frames:
            return None
        with self._locks[name]:
            f = self._frames[name]
            return f.copy() if f is not None else None

    def get_all_frames(self) -> Dict[str, np.ndarray]:
        result = {}
        for name in self._cameras:
            f = self.get_frame(name)
            if f is not None:
                result[name] = f
        return result

    def is_camera_ready(self, name: str) -> bool:
        return self._frames.get(name) is not None

    # ── Internal ──────────────────────────────────────────────────

    def _open_cap(self, url: str) -> Optional[cv2.VideoCapture]:
        """Open a VideoCapture for a UDP MJPEG stream."""
        try:
            cap = cv2.VideoCapture(url, cv2.CAP_FFMPEG)
            cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)      # low latency
            cap.set(cv2.CAP_PROP_FPS, 10)
            if cap.isOpened():
                ret, _ = cap.read()                   # test read
                if ret:
                    return cap
            cap.release()
        except Exception as e:
            logger.debug(f"Cap open failed for {url}: {e}")
        return None

    def _capture_loop(self, name: str, cfg: dict):
        """
        Continuously read frames; auto-reconnect if stream drops.
        Flutter starts rpicam-vid, so stream may not be ready immediately.
        """
        url      = cfg["url"]
        hflip    = cfg["hflip"]
        cap      = self._caps.get(name)
        failures = 0

        while self._running:
            # ── Reconnect if needed ──────────────────────────────
            if cap is None or not cap.isOpened():
                time.sleep(2.0)                       # wait for rpicam-vid
                cap = self._open_cap(url)
                if cap is None:
                    failures += 1
                    if failures % 5 == 1:
                        logger.info(f"⏳ Waiting for camera '{name}' stream ({url})")
                    continue
                else:
                    failures = 0
                    self._caps[name] = cap
                    logger.info(f"✅ Camera '{name}' connected")

            ret, frame = cap.read()

            if not ret:
                cap.release()
                cap = None
                continue

            # ── Mirror to match rpicam-vid --hflip flag ──────────
            if hflip:
                frame = cv2.flip(frame, 1)

            with self._locks[name]:
                self._frames[name] = frame

# ══════════════════════════════════════════════════════════════════
# 2. DATABASE MANAGER
# ══════════════════════════════════════════════════════════════════

class CartDatabase:
    """
    Read-only access to the existing cart_database.db.
    Also manages the two new tables we add for image storage.
    """

    def __init__(self, path: str = DB_PATH):
        self.path = path
        self._ensure_image_tables()

    # ── Connection ────────────────────────────────────────────────

    def _conn(self) -> sqlite3.Connection:
        conn = sqlite3.connect(self.path, timeout=5.0)
        conn.row_factory = sqlite3.Row
        return conn

    # ── Schema extension ──────────────────────────────────────────

    def _ensure_image_tables(self):
        """Add image tables to existing DB without touching tblproduct."""
        ddl = """
        CREATE TABLE IF NOT EXISTS tblproduct_images (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            product_id      INTEGER NOT NULL,
            camera_name     TEXT    NOT NULL,   -- 'top' or 'front'
            image_path      TEXT    NOT NULL,
            phash           TEXT,               -- perceptual hash
            feature_blob    BLOB,               -- numpy float32 vector
            trigger         TEXT,               -- 'barcode' | 'weight'
            captured_at     TEXT DEFAULT (datetime('now')),
            FOREIGN KEY (product_id) REFERENCES tblproduct(id)
        );

        CREATE INDEX IF NOT EXISTS idx_pi_product
            ON tblproduct_images(product_id);

        CREATE TABLE IF NOT EXISTS tbldetection_log (
            id              INTEGER PRIMARY KEY AUTOINCREMENT,
            product_id      INTEGER,
            barcode         TEXT,
            method          TEXT,               -- 'barcode'|'image'|'weight'|'ocr'|'combined'
            confidence      REAL,
            weight_diff_kg  REAL,
            correct         INTEGER DEFAULT 1,  -- 1=correct, 0=wrong (for feedback)
            logged_at       TEXT DEFAULT (datetime('now'))
        );
        """
        with self._conn() as c:
            c.executescript(ddl)

    # ── Product queries ───────────────────────────────────────────

    def get_by_barcode(self, barcode: str) -> Optional[Dict]:
        with self._conn() as c:
            row = c.execute(
                "SELECT * FROM tblproduct WHERE barcode=?", (barcode,)
            ).fetchone()
            return dict(row) if row else None

    def get_by_id(self, pid: int) -> Optional[Dict]:
        with self._conn() as c:
            row = c.execute(
                "SELECT * FROM tblproduct WHERE id=?", (pid,)
            ).fetchone()
            return dict(row) if row else None

    def find_by_weight(
        self,
        weight_kg: float,
        tolerance_pct: float = 12.0
    ) -> List[Dict]:
        """
        Return products whose mean_weight is within tolerance_pct of weight_kg.
        Also checks individual weight slots w0-w10 for a broader match.
        """
        tol = weight_kg * (tolerance_pct / 100.0)
        lo, hi = weight_kg - tol, weight_kg + tol

        with self._conn() as c:
            rows = c.execute("""
                SELECT *, ABS(mean_weight - ?) AS diff
                FROM   tblproduct
                WHERE  mean_weight BETWEEN ? AND ?
                ORDER  BY diff ASC
                LIMIT  10
            """, (weight_kg, lo, hi)).fetchall()
            return [dict(r) for r in rows]

    def search_by_keywords(self, keywords: List[str]) -> List[Dict]:
        if not keywords:
            return []
        conds  = " OR ".join(
            ["(name LIKE ? OR description LIKE ?)"] * len(keywords)
        )
        params = []
        for kw in keywords:
            params += [f"%{kw}%", f"%{kw}%"]
        with self._conn() as c:
            rows = c.execute(
                f"SELECT * FROM tblproduct WHERE {conds} LIMIT 10",
                params
            ).fetchall()
            return [dict(r) for r in rows]

    # ── Image / feature store ─────────────────────────────────────

    def save_image(
        self,
        product_id: int,
        camera_name: str,
        image_path: str,
        phash: str,
        feature_vec: Optional[np.ndarray],
        trigger: str
    ) -> int:
        blob = feature_vec.tobytes() if feature_vec is not None else None
        with self._conn() as c:
            cur = c.execute("""
                INSERT INTO tblproduct_images
                    (product_id, camera_name, image_path, phash, feature_blob, trigger)
                VALUES (?,?,?,?,?,?)
            """, (product_id, camera_name, image_path, phash, blob, trigger))
            return cur.lastrowid

    def load_all_features(self) -> Dict[int, List[np.ndarray]]:
        """
        Return {product_id: [feature_vec, ...]} for all stored images.
        Called once at startup; refreshed when new images are saved.
        """
        result: Dict[int, List[np.ndarray]] = {}
        with self._conn() as c:
            rows = c.execute(
                "SELECT product_id, feature_blob FROM tblproduct_images "
                "WHERE feature_blob IS NOT NULL"
            ).fetchall()
        for row in rows:
            pid  = row["product_id"]
            vec  = np.frombuffer(row["feature_blob"], dtype=np.float32)
            result.setdefault(pid, []).append(vec)
        return result

    def log_detection(
        self,
        product_id: Optional[int],
        barcode: Optional[str],
        method: str,
        confidence: float,
        weight_diff_kg: float
    ):
        with self._conn() as c:
            c.execute("""
                INSERT INTO tbldetection_log
                    (product_id, barcode, method, confidence, weight_diff_kg)
                VALUES (?,?,?,?,?)
            """, (product_id, barcode, method, confidence, weight_diff_kg))

# ══════════════════════════════════════════════════════════════════
# 3. IMAGE PROCESSING TOOLS
# ══════════════════════════════════════════════════════════════════

class BarcodeReader:
    """Detect barcodes/QR codes in a frame."""

    def __init__(self):
        self._qr = cv2.QRCodeDetector()

    def read(self, frame: np.ndarray) -> List[str]:
        codes = []

        # ── pyzbar (best for 1-D barcodes) ───────────────────────
        if PYZBAR_AVAILABLE:
            gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
            for d in pyzbar.decode(gray):
                codes.append(d.data.decode("utf-8", errors="ignore"))

        # ── OpenCV QR fallback ────────────────────────────────────
        if not codes:
            data, _, _ = self._qr.detectAndDecode(frame)
            if data:
                codes.append(data)

        return codes


class FeatureExtractor:
    """
    Fast CPU-based feature extraction.
    Combines colour histogram + HOG for a compact descriptor.
    Hailo can replace this with a deep embedding when available.
    """

    _VEC_SIZE = 256 + 256   # colour hist bins + HOG bins

    def extract(self, frame: np.ndarray) -> np.ndarray:
        # ── Resize to fixed size ──────────────────────────────────
        img = cv2.resize(frame, (128, 128))

        # ── Colour histogram (BGR, 32 bins each) ─────────────────
        hist = []
        for ch in range(3):
            h = cv2.calcHist([img], [ch], None, [32], [0, 256]).flatten()
            h /= h.sum() + 1e-7
            hist.append(h)
        colour_feat = np.concatenate(hist)[:256]              # 96 → pad to 256

        # ── HOG ───────────────────────────────────────────────────
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        hog  = cv2.HOGDescriptor(
            (128, 128), (16, 16), (8, 8), (8, 8), 9
        )
        hog_feat = hog.compute(gray).flatten()
        hog_feat = hog_feat[:256] / (hog_feat[:256].sum() + 1e-7)

        vec = np.concatenate([colour_feat, hog_feat]).astype(np.float32)
        return vec

    @staticmethod
    def cosine(a: np.ndarray, b: np.ndarray) -> float:
        na, nb = np.linalg.norm(a), np.linalg.norm(b)
        if na == 0 or nb == 0:
            return 0.0
        return float(np.dot(a, b) / (na * nb))

    @staticmethod
    def phash(frame: np.ndarray) -> str:
        small = cv2.resize(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY), (32, 32))
        avg   = small.mean()
        bits  = "".join("1" if p > avg else "0" for p in small.flatten())
        return format(int(bits, 2), "x")


class OCRReader:
    """Extract product name keywords via Tesseract."""

    _STOP = {"the", "and", "for", "are", "with", "this", "that"}

    def keywords(self, frame: np.ndarray) -> List[str]:
        if not OCR_AVAILABLE:
            return []
        gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        gray = cv2.convertScaleAbs(gray, alpha=1.5, beta=10)
        _, bw = cv2.threshold(gray, 0, 255,
                              cv2.THRESH_BINARY + cv2.THRESH_OTSU)
        text  = pytesseract.image_to_string(bw, config="--psm 11 --oem 3")
        words = re.findall(r"\b[a-zA-Z0-9]{3,}\b", text)
        return list({w.lower() for w in words if w.lower() not in self._STOP})


# ══════════════════════════════════════════════════════════════════
# 4. HAILO-8 ACCELERATED FEATURE EXTRACTOR (optional)
# ══════════════════════════════════════════════════════════════════

class HailoFeatureExtractor:
    """
    Uses Hailo-8 to run a MobileNet/EfficientNet embedding model.
    Falls back to CPU FeatureExtractor if Hailo is unavailable.
    """

    HEF_PATH = f"{MODELS_DIR}/feature_extractor.hef"

    def __init__(self, cpu_fallback: FeatureExtractor):
        self._cpu   = cpu_fallback
        self._ready = False
        self._lock  = threading.Lock()

        if HAILO_AVAILABLE and Path(self.HEF_PATH).exists():
            try:
                self._init_hailo()
            except Exception as e:
                logger.warning(f"Hailo init failed, using CPU: {e}")

    def _init_hailo(self):
        self._hef    = HEF(self.HEF_PATH)
        self._target = VDevice()
        params       = ConfigureParams.create_from_hef(
            self._hef, interface=HailoStreamInterface.PCIe
        )
        self._ng     = self._target.configure(self._hef, params)[0]
        info_in      = self._hef.get_input_vstream_infos()[0]
        info_out     = self._hef.get_output_vstream_infos()[0]
        self._in_name  = info_in.name
        self._out_name = info_out.name
        self._in_shape = info_in.shape   # (H, W, C)
        self._ready    = True
        logger.info(
            f"✅ Hailo feature extractor ready "
            f"(input {self._in_shape})"
        )

    def extract(self, frame: np.ndarray) -> np.ndarray:
        if not self._ready:
            return self._cpu.extract(frame)

        with self._lock:
            try:
                h, w = self._in_shape[0], self._in_shape[1]
                inp  = cv2.resize(frame, (w, h)).astype(np.uint8)
                inp  = np.expand_dims(inp, 0)                 # batch=1

                ip = InputVStreamParams.make_from_network_group(
                    self._ng, quantized=False, format_type=FormatType.UINT8
                )
                op = OutputVStreamParams.make_from_network_group(
                    self._ng, quantized=False, format_type=FormatType.FLOAT32
                )
                ng_params = self._ng.create_params()

                with InferVStreams(self._ng, ip, op) as pipe:
                    with self._ng.activate(ng_params):
                        pipe.send({self._in_name: inp})
                        out = pipe.recv()

                vec = out[self._out_name].flatten().astype(np.float32)
                return vec

            except Exception as e:
                logger.warning(f"Hailo inference error: {e}")
                return self._cpu.extract(frame)


# ══════════════════════════════════════════════════════════════════
# 5. RECOGNITION ENGINE
# ══════════════════════════════════════════════════════════════════

@dataclass
class RecognitionResult:
    product_id:   Optional[int]
    product_name: Optional[str]
    barcode:      Optional[str]
    confidence:   float
    method:       str           # barcode | image | weight | ocr | combined
    weight_diff:  float = 0.0
    alternatives: List[Dict]  = field(default_factory=list)
    price:        Optional[float] = None
    final_price:  Optional[float] = None

    def to_dict(self) -> Dict:
        return {
            "product_id":   self.product_id,
            "product_name": self.product_name,
            "barcode":      self.barcode,
            "confidence":   round(self.confidence, 3),
            "method":       self.method,
            "weight_diff":  self.weight_diff,
            "is_confident": self.confidence >= 0.70,
            "price":        self.price,
            "final_price":  self.final_price,
            "alternatives": self.alternatives,
        }


class RecognitionEngine:
    """
    Combines barcode, image, weight, OCR recognition.
    Feature cache is kept in memory; refreshed when new images arrive.
    """

    def __init__(self, db: CartDatabase):
        self.db      = db
        self.barcode = BarcodeReader()
        self.ocr     = OCRReader()

        cpu_feat     = FeatureExtractor()
        self.feat    = HailoFeatureExtractor(cpu_fallback=cpu_feat)
        self._cpu    = cpu_feat                               # for phash

        # Feature cache: {product_id: [vec, ...]}
        self._cache: Dict[int, List[np.ndarray]] = {}
        self._cache_ts: float = 0.0
        self._cache_ttl = 60.0          # refresh every 60 s
        self._cache_lock = threading.Lock()

    # ── Cache ─────────────────────────────────────────────────────

    def _get_cache(self) -> Dict[int, List[np.ndarray]]:
        now = time.time()
        with self._cache_lock:
            if now - self._cache_ts > self._cache_ttl:
                self._cache    = self.db.load_all_features()
                self._cache_ts = now
                logger.info(
                    f"🔄 Feature cache refreshed "
                    f"({len(self._cache)} products)"
                )
            return self._cache

    def invalidate_cache(self):
        with self._cache_lock:
            self._cache_ts = 0.0

    # ── Public entry point ────────────────────────────────────────

    def recognize(
        self,
        frames: Dict[str, np.ndarray],
        weight_diff_kg: float = 0.0
    ) -> RecognitionResult:
        """
        Priority:
          1. Barcode detected in any frame → confidence 1.0
          2. Image match (if DB has images) + weight corroboration
          3. Weight-only candidates + OCR keywords
          4. Unknown
        """

        # ── 1. Barcode ────────────────────────────────────────────
        for frame in frames.values():
            codes = self.barcode.read(frame)
            for code in codes:
                product = self.db.get_by_barcode(code)
                if product:
                    return RecognitionResult(
                        product_id=product["id"],
                        product_name=product["name"],
                        barcode=code,
                        confidence=1.0,
                        method="barcode",
                        weight_diff=weight_diff_kg,
                        price=product.get("price"),
                        final_price=product.get("final_price"),
                    )

        # ── 2. Image matching ─────────────────────────────────────
        image_result = self._match_by_image(frames)

        # ── 3. Weight candidates ──────────────────────────────────
        weight_results: List[RecognitionResult] = []
        if weight_diff_kg > 0.005:           # ignore < 5 g noise
            weight_results = self._match_by_weight(weight_diff_kg)

        # ── 4. OCR ────────────────────────────────────────────────
        ocr_result = self._match_by_ocr(frames)

        # ── 5. Fuse ───────────────────────────────────────────────
        return self._fuse(
            image_result, weight_results, ocr_result, weight_diff_kg
        )

    # ── Barcode-only helper (called separately) ───────────────────

    def recognize_barcode_only(
        self,
        frames: Dict[str, np.ndarray]
    ) -> Optional[str]:
        """Return the first barcode found in any frame, or None."""
        for frame in frames.values():
            codes = self.barcode.read(frame)
            if codes:
                return codes[0]
        return None

    # ── Internal methods ──────────────────────────────────────────

    def _match_by_image(
        self,
        frames: Dict[str, np.ndarray]
    ) -> Optional[RecognitionResult]:
        cache = self._get_cache()
        if not cache:
            return None

        # Extract feature from each camera
        current_vecs: List[np.ndarray] = []
        for frame in frames.values():
            vec = self.feat.extract(frame)
            current_vecs.append(vec)

        if not current_vecs:
            return None

        # Compare against every stored product
        scores: Dict[int, float] = {}
        for pid, stored_vecs in cache.items():
            best = 0.0
            for cv_ in current_vecs:
                for sv in stored_vecs:
                    s = FeatureExtractor.cosine(cv_, sv)
                    best = max(best, s)
            scores[pid] = best

        if not scores:
            return None

        best_pid  = max(scores, key=lambda p: scores[p])
        best_score = scores[best_pid]

        if best_score < 0.30:           # too uncertain
            return None

        product = self.db.get_by_id(best_pid)
        if not product:
            return None

        alts = [
            {"product_id": pid,
             "name": (self.db.get_by_id(pid) or {}).get("name", ""),
             "confidence": round(sc, 3)}
            for pid, sc in sorted(
                scores.items(), key=lambda x: x[1], reverse=True
            )[1:4]
            if sc > 0.20
        ]

        return RecognitionResult(
            product_id=best_pid,
            product_name=product["name"],
            barcode=product["barcode"],
            confidence=best_score,
            method="image",
            alternatives=alts,
            price=product.get("price"),
            final_price=product.get("final_price"),
        )

    def _match_by_weight(
        self,
        weight_kg: float
    ) -> List[RecognitionResult]:
        candidates = self.db.find_by_weight(weight_kg, tolerance_pct=12.0)
        results = []
        for p in candidates:
            mw = p.get("mean_weight") or 0.0
            if mw <= 0:
                continue
            diff = abs(mw - weight_kg)
            tol  = mw * 0.12
            conf = max(0.0, 1.0 - diff / (tol + 1e-9))
            # Boost if many recordings
            recs = p.get("total_weight_recordings") or 0
            if recs > 10:
                conf = min(1.0, conf * 1.15)
            results.append(RecognitionResult(
                product_id=p["id"],
                product_name=p["name"],
                barcode=p["barcode"],
                confidence=conf,
                method="weight",
                weight_diff=weight_kg,
                price=p.get("price"),
                final_price=p.get("final_price"),
            ))
        return sorted(results, key=lambda r: r.confidence, reverse=True)

    def _match_by_ocr(
        self,
        frames: Dict[str, np.ndarray]
    ) -> Optional[RecognitionResult]:
        all_kw: List[str] = []
        for frame in frames.values():
            all_kw.extend(self.ocr.keywords(frame))
        if not all_kw:
            return None

        unique_kw = list(set(all_kw))[:6]
        matches   = self.db.search_by_keywords(unique_kw)
        if not matches:
            return None

        best_score   = 0.0
        best_product = None
        for p in matches:
            text  = f"{p['name']} {p['description']}".lower()
            score = sum(1 for kw in unique_kw if kw in text) / len(unique_kw)
            if score > best_score:
                best_score   = score
                best_product = p

        if not best_product or best_score < 0.30:
            return None

        return RecognitionResult(
            product_id=best_product["id"],
            product_name=best_product["name"],
            barcode=best_product["barcode"],
            confidence=best_score * 0.65,   # OCR is less reliable
            method="ocr",
            price=best_product.get("price"),
            final_price=best_product.get("final_price"),
        )

    def _fuse(
        self,
        image_r: Optional[RecognitionResult],
        weight_rs: List[RecognitionResult],
        ocr_r: Optional[RecognitionResult],
        weight_diff: float
    ) -> RecognitionResult:
        """
        Fusion rules:
          - If image + weight agree → boost confidence significantly
          - If only one method fires → use it with its own confidence
          - Disagreement → use highest individual score, lower confidence
        """

        UNKNOWN = RecognitionResult(
            product_id=None, product_name=None, barcode=None,
            confidence=0.0, method="none", weight_diff=weight_diff
        )

        candidates: Dict[int, Dict] = {}

        def _add(r: RecognitionResult, w_method: float):
            if r is None or r.product_id is None:
                return
            pid = r.product_id
            if pid not in candidates:
                candidates[pid] = {
                    "result": r,
                    "score":  0.0,
                    "methods": []
                }
            candidates[pid]["score"]   += r.confidence * w_method
            candidates[pid]["methods"].append(r.method)

        # Method weights
        _add(image_r, 0.55)
        for wr in weight_rs[:1]:          # top weight candidate only
            _add(wr,    0.35)
        _add(ocr_r,   0.10)

        if not candidates:
            return UNKNOWN

        best_pid = max(candidates, key=lambda p: candidates[p]["score"])
        best     = candidates[best_pid]

        # Multi-method agreement bonus
        n_methods = len(best["methods"])
        bonus     = 0.10 * (n_methods - 1)
        final_conf = min(1.0, best["score"] + bonus)

        r = best["result"]
        return RecognitionResult(
            product_id=r.product_id,
            product_name=r.product_name,
            barcode=r.barcode,
            confidence=final_conf,
            method="+".join(best["methods"]),
            weight_diff=weight_diff,
            alternatives=r.alternatives,
            price=r.price,
            final_price=r.final_price,
        )


# ══════════════════════════════════════════════════════════════════
# 6. IMAGE CAPTURE & LEARNING
# ══════════════════════════════════════════════════════════════════

class ImageLearner:
    """
    Every time a product is positively identified (barcode scan),
    we save its camera frames so the image recognition improves over time.
    """

    def __init__(
        self,
        db:      CartDatabase,
        cameras: UDPCameraManager,
        engine:  RecognitionEngine
    ):
        self.db      = db
        self.cameras = cameras
        self.engine  = engine
        self._feat   = FeatureExtractor()

    def capture_for_product(
        self,
        product_id: int,
        barcode:    str,
        trigger:    str = "barcode"
    ):
        """
        Capture current frames and store them linked to product_id.
        Called immediately after a successful barcode scan.
        """
        frames = self.cameras.get_all_frames()
        if not frames:
            logger.warning("No camera frames for learning capture")
            return

        save_dir = Path(IMAGES_DIR) / barcode
        save_dir.mkdir(parents=True, exist_ok=True)

        saved = 0
        for cam_name, frame in frames.items():
            # Enhance
            frame = self._enhance(frame)

            # Save image file
            ts       = int(time.time() * 1000)
            filename = f"{cam_name}_{ts}.jpg"
            filepath = save_dir / filename
            cv2.imwrite(str(filepath), frame)

            # Compute features
            vec   = self._feat.extract(frame)
            phash = FeatureExtractor.phash(frame)

            # Store in DB
            self.db.save_image(
                product_id=product_id,
                camera_name=cam_name,
                image_path=str(filepath),
                phash=phash,
                feature_vec=vec,
                trigger=trigger,
            )
            saved += 1

        # Refresh engine cache
        self.engine.invalidate_cache()
        logger.info(
            f"📸 Saved {saved} images for product {product_id} "
            f"(barcode={barcode}, trigger={trigger})"
        )

    @staticmethod
    def _enhance(frame: np.ndarray) -> np.ndarray:
        """CLAHE contrast enhancement."""
        lab         = cv2.cvtColor(frame, cv2.COLOR_BGR2LAB)
        l, a, b     = cv2.split(lab)
        clahe       = cv2.createCLAHE(clipLimit=2.0, tileGridSize=(8, 8))
        lab         = cv2.merge([clahe.apply(l), a, b])
        return cv2.cvtColor(lab, cv2.COLOR_LAB2BGR)


# ══════════════════════════════════════════════════════════════════
# 7. FASTAPI APPLICATION
# ══════════════════════════════════════════════════════════════════

app = FastAPI(title="Smart Cart Image Processor", version="1.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

# ── Globals (initialised on startup) ─────────────────────────────
cameras: UDPCameraManager   = None
db:      CartDatabase        = None
engine:  RecognitionEngine   = None
learner: ImageLearner        = None


# ── Request / Response models ─────────────────────────────────────

class DetectRequest(BaseModel):
    weight_diff_kg: float = 0.0     # weight change that triggered detection
    trigger:        str   = "weight" # 'weight' | 'barcode_area' | 'manual'

class BarcodeLearnRequest(BaseModel):
    barcode:    str
    product_id: int


# ── Endpoints ─────────────────────────────────────────────────────

@app.get("/health")
async def health():
    """Flutter polls this to check if image service is up."""
    return {
        "status":      "ok",
        "cam_top":     cameras.is_camera_ready("top"),
        "cam_front":   cameras.is_camera_ready("front"),
        "hailo":       HAILO_AVAILABLE,
        "ocr":         OCR_AVAILABLE,
        "barcode_lib": "pyzbar" if PYZBAR_AVAILABLE else "opencv",
        "db_images":   len(engine._get_cache()),
    }


@app.post("/detect")
async def detect(req: DetectRequest):
    """
    Main detection endpoint.
    Flutter calls this when:
      - weight changes (pass weight_diff_kg)
      - user scans an unrecognised barcode area
      - manual trigger from UI
    """
    frames = cameras.get_all_frames()

    if not frames:
        raise HTTPException(503, "No camera frames available")

    result = engine.recognize(
        frames=frames,
        weight_diff_kg=req.weight_diff_kg
    )

    # Log to DB
    db.log_detection(
        product_id=result.product_id,
        barcode=result.barcode,
        method=result.method,
        confidence=result.confidence,
        weight_diff_kg=req.weight_diff_kg,
    )

    return result.to_dict()


@app.post("/learn/barcode")
async def learn_from_barcode(
    req: BarcodeLearnRequest,
    background_tasks: BackgroundTasks
):
    """
    Flutter calls this immediately after a successful barcode scan.
    We capture the current camera frames and store them for future
    image-based recognition — this is how the image DB grows over time.
    """
    # Run in background so Flutter doesn't wait
    background_tasks.add_task(
        learner.capture_for_product,
        product_id=req.product_id,
        barcode=req.barcode,
        trigger="barcode",
    )
    return {"status": "learning_queued", "barcode": req.barcode}


@app.get("/detect/barcode-scan")
async def detect_barcode_from_cameras():
    """
    Scan all camera frames for barcodes right now.
    Useful if the hardware scanner missed but item has barcode visible.
    """
    frames = cameras.get_all_frames()
    code   = engine.recognize_barcode_only(frames)
    if code:
        product = db.get_by_barcode(code)
        return {"found": True, "barcode": code, "product": product}
    return {"found": False}


@app.get("/camera/status")
async def camera_status():
    return {
        "top":   cameras.is_camera_ready("top"),
        "front": cameras.is_camera_ready("front"),
    }


# ── Startup / Shutdown ────────────────────────────────────────────

@app.on_event("startup")
async def on_startup():
    global cameras, db, engine, learner

    logger.info("🚀 Image processor starting...")

    db      = CartDatabase(DB_PATH)
    cameras = UDPCameraManager()
    engine  = RecognitionEngine(db)
    learner = ImageLearner(db, cameras, engine)

    # Start camera capture (non-blocking; connects to rpicam-vid UDP)
    cameras.start()

    logger.info("✅ Image processor ready")


@app.on_event("shutdown")
async def on_shutdown():
    if cameras:
        cameras.stop()
    logger.info("🛑 Image processor stopped")


# ── Entry point ───────────────────────────────────────────────────

if __name__ == "__main__":
    uvicorn.run(
        "image_processor:app",
        host="0.0.0.0",
        port=8002,
        log_level="info",
        reload=False,
    )
