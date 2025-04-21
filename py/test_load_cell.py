import gpiod
import time

class HX711:
    def __init__(self, dout_pin, sck_pin):
        self.chip = gpiod.Chip("gpiochip4")  # Adjust if needed
        self.dout = self.chip.get_line(dout_pin)
        self.sck = self.chip.get_line(sck_pin)
        self.dout.request(consumer="hx711", type=gpiod.LINE_REQ_DIR_IN)
        self.sck.request(consumer="hx711", type=gpiod.LINE_REQ_DIR_OUT)
        self.reference_unit = 1
        self.offset = 0

    def read(self):
        self.sck.set_value(0)
        # Print the initial state of the data pin
        print(f"Initial DT state: {self.dout.get_value()}")
        
        # Wait for data ready (DT low)
        timeout = 0
        while self.dout.get_value() == 1:
            time.sleep(0.01)
            timeout += 1
            if timeout > 100:
                print("Timeout waiting for DT to go low")
                return 8388607
        
        print("DT went low, starting to read data")
        # Read 24 bits
        count = 0
        for i in range(24):
            self.sck.set_value(1)
            time.sleep(0.0001)
            count = count << 1
            self.sck.set_value(0)
            time.sleep(0.0001)
            if self.dout.get_value() == 1:
                count += 1
                
        # Set gain (128)
        self.sck.set_value(1)
        time.sleep(0.0001)
        self.sck.set_value(0)
        count = count ^ 0x800000
        print(f"Raw reading: {count}")
        return count

    def get_weight(self, times=10):
        values = [self.read() for _ in range(times)]
        print(f"Raw values: {values}")
        valid_values = [v for v in values if v != 8388607]
        if valid_values:
            return (sum(valid_values) / len(valid_values) - self.offset) / self.reference_unit
        print("Warning: No valid readings")
        return 0

    def tare(self):
        values = [self.read() for _ in range(10)]
        print(f"Tare values: {values}")
        valid_values = [v for v in values if v != 8388607]
        if valid_values:
            self.offset = sum(valid_values) / len(valid_values)
        else:
            self.offset = 0
            print("Warning: No valid tare readings")

    def reset(self):
        self.sck.set_value(0)
        time.sleep(0.5)
        for _ in range(10):  # Pulse SCK to wake HX711
            self.sck.set_value(1)
            time.sleep(0.0001)
            self.sck.set_value(0)
            time.sleep(0.0001)

DT_PIN = 5   # GPIO 5
SCK_PIN = 6  # GPIO 6
hx = HX711(DT_PIN, SCK_PIN)
hx.reset()
hx.reset()  # Call twice for reliability
hx.tare()
print("Tare complete. Place a known weight on the scale...")
while True:
    try:
        val = hx.get_weight(10)
        print(f"Weight: {val} units")
        time.sleep(1)
    except (KeyboardInterrupt, SystemExit):
        print("Exiting...")
        break