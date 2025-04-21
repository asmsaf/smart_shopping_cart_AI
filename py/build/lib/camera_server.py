#!/usr/bin/env python3
import http.server
import socketserver
import subprocess
import threading
import time
import os

# Configuration
PORT = 8081
CAMERA0_STREAM_PORT = 8082
CAMERA1_STREAM_PORT = 8083
ACTIVE_CAMERA = 0  # Start with camera 0

def start_camera_stream(camera_id, port):
    """Start streaming from the specified camera to the given port."""
    cmd = [
        "rpicam-vid",
        "--camera", str(camera_id),
        "--width", "640",
        "--height", "480",
        "--codec", "mjpeg",
        "--inline",
        "--listen", "-o", f"tcp://0.0.0.0:{port}"
    ]
    return subprocess.Popen(cmd)

# Start both camera streams
camera0_process = start_camera_stream(0, CAMERA0_STREAM_PORT)
camera1_process = start_camera_stream(1, CAMERA1_STREAM_PORT)

class CameraHandler(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        """Handle GET requests."""
        global ACTIVE_CAMERA
        
        if self.path == '/':
            # Main page with auto-refresh between cameras
            self.send_response(200)
            self.send_header('Content-type', 'text/html')
            self.end_headers()
            
            html = f"""
            <!DOCTYPE html>
            <html>
            <head>
                <title>Raspberry Pi Camera Feed</title>
                <meta http-equiv="refresh" content="5">
                <style>
                    body {{ display: flex; justify-content: center; align-items: center; height: 100vh; margin: 0; }}
                    .container {{ text-align: center; }}
                    img {{ max-width: 640px; max-height: 480px; border: 2px solid #333; }}
                </style>
            </head>
            <body>
                <div class="container">
                    <h2>Camera {ACTIVE_CAMERA} Feed</h2>
                    <img src="http://localhost:{CAMERA0_STREAM_PORT if ACTIVE_CAMERA == 0 else CAMERA1_STREAM_PORT}" alt="Camera Feed">
                </div>
            </body>
            </html>
            """
            
            # Toggle active camera for next request
            ACTIVE_CAMERA = 1 if ACTIVE_CAMERA == 0 else 0
            
            self.wfile.write(html.encode())
        else:
            # Return 404 for any other path
            self.send_response(404)
            self.end_headers()
            self.wfile.write(b'Not found')

# Start the web server
with socketserver.TCPServer(("", PORT), CameraHandler) as httpd:
    print(f"Serving camera feed at http://localhost:{PORT}")
    httpd.serve_forever()