from picamera2 import Picamera2
from flask import Flask, Response
import cv2
from threading import Lock
import threading
import time
from datetime import datetime

app = Flask(__name__)

# Camera setup
current_frame = None
frame_lock = Lock()
active_camera_idx = 0  # Start with first camera
last_switch_time = time.time()
streaming_resolution = (640, 480)

# Initialize both cameras with their specific sensor modes
try:
    # Camera 1 (standard/narrow view)
    camera1 = Picamera2(0)
    camera1_config = camera1.create_video_configuration(
         main={"size": (640, 480), "format": "RGB888"},
        raw={"size": (1536, 864)}  # Use sensor's native resolution
    )
    camera1.configure(camera1_config)
    camera1.start()
    
    # Camera 2 (wide view)
    camera2 = Picamera2(1)
    camera2_config = camera2.create_video_configuration(
         main={"size": (640, 480), "format": "RGB888"},
        raw={"size": (1536, 864)}  # Use sensor's native resolution
    )
    camera2.configure(camera2_config)
    camera2.start()
    
    print(f"Initialized both cameras at {streaming_resolution}")
except Exception as e:
    print(f"Camera initialization failed: {e}")
    exit(1)

def capture_frames():
    global current_frame, active_camera_idx, last_switch_time
    while True:
        # Switch cameras every 5 seconds
        current_time = time.time()
        if current_time - last_switch_time >= 8:
            active_camera_idx = 1 - active_camera_idx
            last_switch_time = current_time
            print(f"{datetime.now().strftime('%H:%M:%S')} - Switched to Camera {active_camera_idx + 1}")
        
        try:
            # Capture from active camera
            frame = camera1.capture_array() if active_camera_idx == 0 else camera2.capture_array()
            
            with frame_lock:
                current_frame = frame.copy()
            
            time.sleep(0.0033)  # ~30fps delay
        except Exception as e:
            print(f"Capture error: {e}")
            time.sleep(1)

def generate_frames():
    while True:
        with frame_lock:
            if current_frame is None:
                continue
            frame = current_frame.copy()
        
        # Convert to JPEG with optimization
        ret, buffer = cv2.imencode('.jpg', frame, [
            cv2.IMWRITE_JPEG_QUALITY, 30,
            cv2.IMWRITE_JPEG_PROGRESSIVE, 1,
            cv2.IMWRITE_JPEG_OPTIMIZE, 1
        ])
        if not ret:
            continue
            
        yield (b'--frame\r\n'
               b'Content-Type: image/jpeg\r\n\r\n' + buffer.tobytes() + b'\r\n')

@app.route('/video_feed')
def video_feed():
    return Response(generate_frames(),
                  mimetype='multipart/x-mixed-replace; boundary=frame')

@app.route('/')
def index():
    return """
    <html>
        <head>
            <title>Dual Camera Stream</title>
            <style>
                body { font-family: Arial, sans-serif; margin: 0; padding: 0; overflow: hidden; }
                #video-container { position: relative; width: 100vw; height: 100vh; }
                #video-feed { width: 100%; height: 100%; object-fit: contain; }
                .camera-info {
                    position: absolute;
                    top: 10px;
                    left: 10px;
                    background: rgba(0,0,0,0.7);
                    color: white;
                    padding: 8px 12px;
                    border-radius: 510px;
                    font-size: 18px;
                    z-index: 100;
                }
            </style>
            <script>
                let switchTime = Date.now();
                function updateDisplay() {
                    const now = Date.now();
                    const elapsed = Math.floor((now - switchTime) / 1000);
                    const remaining = 5 - (elapsed % 5);
                    
                    document.getElementById('camera-number').textContent = 
                        remaining <= 1 ? `Switching to Camera ${elapsed % 10 < 5 ? 2 : 1}...` 
                                      : `Camera ${elapsed % 10 < 5 ? 1 : 2}`;
                    
                    if (elapsed % 5 === 0) {
                        switchTime = now;
                        // Force refresh the image to avoid caching
                        document.getElementById('video-feed').src = '/video_feed?t=' + now;
                    }
                    
                    setTimeout(updateDisplay, 1000);
                }
                window.onload = updateDisplay;
            </script>
        </head>
        <body>
            <div id="video-container">
                <img id="video-feed" src="/video_feed">
                <div class="camera-info">
                    Active Camera: <span id="camera-number">1</span>
                </div>
            </div>
        </body>
    </html>
    """

@app.after_request
def add_cors_headers(response):
    response.headers['Access-Control-Allow-Origin'] = '*'
    response.headers['Access-Control-Allow-Methods'] = 'GET, OPTIONS'
    response.headers['Access-Control-Allow-Headers'] = 'Content-Type'
    return response

if __name__ == '__main__':
    # Start capture thread
    threading.Thread(target=capture_frames, daemon=True).start()
    try:
        app.run(host='0.0.0.0', port=8080, threaded=True)
    finally:
        camera1.stop()
        camera2.stop()