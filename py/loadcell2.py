import time
from gpiozero import DigitalInputDevice, DigitalOutputDevice

# Change these to your connected pins
DT_PIN = 5  # Data pin 
SCK_PIN = 6  # Clock pin

def read_hx711():
    # Set up the pins
    dt = DigitalInputDevice(DT_PIN)
    sck = DigitalOutputDevice(SCK_PIN, initial_value=False)
    
    # Wait for the HX711 to be ready
    while dt.value:
        time.sleep(0.000001)
    
    # Read 24 bits of data
    count = 0
    for i in range(24):
        sck.on()
        time.sleep(0.000001)
        count = count << 1
        if dt.value:
            count += 1
        sck.off()
        time.sleep(0.000001)
    
    # Set the channel and gain (25th pulse)
    sck.on()
    time.sleep(0.000001)
    sck.off()
    time.sleep(0.000001)
    
    # Convert to signed value
    if count & 0x800000:
        count = count - 0x1000000
    
    return count

def main():
    print("HX711 Test Program - gpiozero version")
    print("Press Ctrl+C to exit")
    
    try:
        # Take some initial readings
        print("Taking readings:")
        print("-" * 30)
        
        for i in range(20):
            value = read_hx711()
            print(f"Reading {i+1}: {value}")
            time.sleep(0.5)
            
    except KeyboardInterrupt:
        print("\nProgram terminated by user")

if __name__ == "__main__":
    main()
    
    
    