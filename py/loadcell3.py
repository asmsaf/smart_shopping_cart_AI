from gpiozero import DigitalInputDevice, DigitalOutputDevice
from time import sleep

class HX711:
    def __init__(self, dout_pin, pd_sck_pin):
        self.dout = DigitalInputDevice(dout_pin)
        self.pd_sck = DigitalOutputDevice(pd_sck_pin)
        self.pd_sck.off()  # Initialize SCK low
    
    def read_raw(self):
        # Wait until DOUT is ready (low)
        while self.dout.value == 1:
            sleep(0.001)
        
        # Read 24 bits
        raw_value = 0
        for _ in range(24):
            self.pd_sck.on()
            sleep(0.001)
            raw_value = (raw_value << 1) | self.dout.value
            self.pd_sck.off()
            sleep(0.001)
        
        # Set gain=128 (Channel A)
        self.pd_sck.on()
        sleep(0.001)
        self.pd_sck.off()
        
        # Convert to signed 24-bit integer
        return raw_value - 0x1000000 if raw_value & 0x800000 else raw_value

# Usage
hx = HX711(dout_pin=5, pd_sck_pin=6)
print("Raw value:", hx.read_raw())