import RPi.GPIO as GPIO

try:
    print("Setting up GPIO...")
    GPIO.setmode(GPIO.BCM)
    GPIO.setup(18, GPIO.OUT)  # Use GPIO 18 (physical pin 12)
    print("GPIO setup successful.")
except RuntimeError as e:
    print(f"Error: {e}")
finally:
    GPIO.cleanup()