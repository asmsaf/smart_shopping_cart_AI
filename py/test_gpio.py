import RPi.GPIO as GPIO
print("GPIO version:", GPIO.VERSION)
GPIO.setmode(GPIO.BCM)
GPIO.setup(5, GPIO.OUT)
print("GPIO setup successful")
GPIO.cleanup()