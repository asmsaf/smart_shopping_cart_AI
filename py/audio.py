import socketio
from fastapi import FastAPI
from pydub import AudioSegment
from pydub.playback import play
import asyncio
import base64
import io

sio = socketio.AsyncServer(cors_allowed_origins="*")
app = FastAPI()
socket_app = socketio.ASGIApp(sio, app)

# Store active carts if needed
active_audio_tasks = {}

@sio.event
async def connect(sid, environ):
    print(f"Client connected: {sid}")

@sio.event
async def disconnect(sid):
    print(f"Client disconnected: {sid}")

@sio.on("send_audio")
async def handle_audio(sid, data):
    try:
        cart_code = data.get("cartCode")
        audio_base64 = data.get("audio_base64")
        format_type = data.get("format", "wav")   # wav, mp3, etc.

        print(f"Received audio for cart {cart_code}")

        # Decode base64 to bytes
        audio_bytes = base64.b64decode(audio_base64)

        # Convert to playable audio
        audio = AudioSegment.from_file(io.BytesIO(audio_bytes), format=format_type)
        
        # Play audio (you can run this in background if needed)
        asyncio.create_task(play_audio_async(audio))

        await sio.emit("audio_status", {"status": "playing", "cartCode": cart_code})

    except Exception as e:
        print(f"Audio error: {e}")
        await sio.emit("audio_status", {"status": "error", "message": str(e)})


async def play_audio_async(audio: AudioSegment):
    """Play audio without blocking"""
    try:
        play(audio)
    except Exception as e:
        print(f"Playback error: {e}")