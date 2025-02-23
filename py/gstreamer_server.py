import gi
gi.require_version('Gst', '1.0')
from gi.repository import Gst
from flask import Flask, request
import subprocess

app = Flask(__name__)
player1 = None
player2 = None

class GStreamerPlayer:
    def __init__(self, device, port):
        Gst.init(None)
        self.pipeline = Gst.parse_launch(f'v4l2src device={device} ! videoconvert ! jpegenc ! rtpjpegpay ! udpsink host=127.0.0.1 port={port}')

    def start(self):
        self.pipeline.set_state(Gst.State.PLAYING)

    def stop(self):
        self.pipeline.set_state(Gst.State.NULL)

@app.route('/startCamera', methods=['POST'])
def start_camera():
    global player1, player2
    if player1 is None:
        player1 = GStreamerPlayer('/dev/video0', 5000)
        player1.start()
    if player2 is None:
        player2 = GStreamerPlayer('/dev/video1', 5001)
        player2.start()
    return 'Camera started', 200

@app.route('/stopCamera', methods=['POST'])
def stop_camera():
    global player1, player2
    if player1:
        player1.stop()
        player1 = None
    if player2:
        player2.stop()
        player2 = None
    return 'Camera stopped', 200

if __name__ == '__main__':
    app.run(host='127.0.0.1', port=5001)