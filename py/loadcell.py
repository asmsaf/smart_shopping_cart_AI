#!/usr/bin/env python3
"""
Load Cell Detection using HX711 amplifier and Raspberry Pi
With added diagnostics to troubleshoot communication issues
"""

import time
from gpiozero import DigitalInputDevice, DigitalOutputDevice

# GPIO Pins
DT_PIN =  6  # Data pin
SCK_PIN = 5


# Clock pin

def test_hx711_response():
    """Test if the HX711 is responding to clock signals"""
    print("\n=== HX711 Response Test ===")
    print(f"Using DT_PIN={DT_PIN}, SCK_PIN={SCK_PIN}")
    
    try:
        test_output = DigitalOutputDevice(SCK_PIN)
        test_input = DigitalInputDevice(DT_PIN)
        
        # HX711 should pull DOUT low when ready for reading
        print(f"Initial DOUT state: {test_input.value} (should be 1 initially, then go to 0 when ready)")
        
        # Give HX711 time to pull DOUT low if it's working
        print("Waiting for DOUT to go low (this may take a few seconds)...")
        timeout = time.time() + 5.0
        while test_input.value and time.time() < timeout:
            time.sleep(0.1)
            
        if test_input.value:
            print("WARNING: DOUT did not go low. HX711 may not be powered or connected properly.")
        else:
            print("DOUT went low! HX711 is responding.")
        
        # Toggle clock a few times and observe DOUT
        print("\nToggling clock and observing DOUT:")
        for i in range(25):  # Need 24 clock pulses for a complete reading
            test_output.on()
            time.sleep(0.001)
            dout_value = test_input.value
            test_output.off()
            time.sleep(0.001)
            print(f"DOUT after clock {i+1}: {dout_value}")
        
        # After 24 clock pulses, DOUT should go high again
        print(f"\nFinal DOUT state: {test_input.value} (should be 1 if 24+ clock pulses were sent)")
        
        test_output.close()
        test_input.close()
        print("Test completed")
        
        return True
    except Exception as e:
        print(f"Test failed with error: {e}")
        return False


class SimpleHX711:
    def __init__(self, dout_pin, pd_sck_pin, gain=128):
        """
        Initialize SimpleHX711 with the specified pins using gpiozero
        
        Args:
            dout_pin (int): The GPIO pin number for data output
            pd_sck_pin (int): The GPIO pin number for clock input
            gain (int): Amplification factor (128 or 64). 128 is default for channel A
        """
        self.pd_sck = DigitalOutputDevice(pd_sck_pin)
        self.dout = DigitalInputDevice(dout_pin)
        
        # Set the gain factor; default is 128
        # Valid options are 128 or 64
        self.gain = gain
        
        # The value returned by the HX711 that corresponds to 0 weight
        self.offset = 0
        
        # The value returned by the HX711 that corresponds to 1 unit (e.g., 1g)
        self.reference_unit = 1
        
        # Initialize the HX711
        self.reset()

    def reset(self):
        """
        Reset the HX711 (power down and power up)
        """
        self.pd_sck.off()
        time.sleep(0.1)
        self.pd_sck.on()
        time.sleep(0.1)
        self.pd_sck.off()
        time.sleep(0.1)

    def read(self):
        """
        Read raw value from the HX711
        
        Returns:
            int: raw reading from HX711
        """
        # Wait for the HX711 to be ready (DOUT goes low)
        timeout = time.time() + 5.0  # 5 second timeout
        while self.dout.value and time.time() < timeout:
            time.sleep(0.001)  # Slightly longer delay
            
        if time.time() >= timeout:
            print("WARNING: Timeout waiting for HX711 to be ready")
            return 0
            
        # Read 24 bits of data
        data = 0
        for i in range(24):
            self.pd_sck.on()
            time.sleep(0.000005)  # 5 microsecond delay
            data = (data << 1) | self.dout.value
            self.pd_sck.off()
            time.sleep(0.000005)  # 5 microsecond delay
            
        # Set the gain for the next reading
        for i in range(self.gain // 64):
            self.pd_sck.on()
            time.sleep(0.000005)  # 5 microsecond delay
            self.pd_sck.off()
            time.sleep(0.000005)  # 5 microsecond delay
            
        # Convert 2's complement to signed int
        if data & 0x800000:
            data = data - 0x1000000
            
        return data
    
    def read_average(self, times=5):
        """
        Take multiple readings and return the average
        
        Args:
            times (int): Number of readings to average
            
        Returns:
            float: Average of readings
        """
        total = 0
        successful_readings = 0
        
        for i in range(times):
            reading = self.read()
            if reading != 0:  # Skip readings that timed out
                total += reading
                successful_readings += 1
            time.sleep(0.1)
            
        if successful_readings == 0:
            return 0
            
        return total / successful_readings
    
    def set_offset(self, offset):
        """
        Set the offset value for tare weight
        
        Args:
            offset (int): The offset value to set
        """
        self.offset = offset
        
    def get_offset(self):
        """
        Get the current offset value
        
        Returns:
            int: The current offset value
        """
        return self.offset
        
    def set_reference_unit(self, reference_unit):
        """
        Set the reference unit for scale calibration
        
        Args:
            reference_unit (float): The reference unit value to set
        """
        self.reference_unit = reference_unit
        
    def get_reference_unit(self):
        """
        Get the current reference unit
        
        Returns:
            float: The current reference unit value
        """
        return self.reference_unit
        
    def get_weight(self, times=5):
        """
        Get the current weight in calibrated units
        
        Args:
            times (int): Number of readings to average
            
        Returns:
            float: Weight in calibrated units
        """
        value = self.read_average(times) - self.offset
        if self.reference_unit == 0:
            return 0
        return value / self.reference_unit


def setup_hx711():
    """Initialize the SimpleHX711 module"""
    try:
        print(f"Initializing HX711 with DT_PIN={DT_PIN}, SCK_PIN={SCK_PIN}")
        # Create an instance of SimpleHX711
        hx = SimpleHX711(dout_pin=DT_PIN, pd_sck_pin=SCK_PIN)
        
        # Apply tare, assuming no weight on the scale
        print("Please ensure the scale is empty for tare calibration...")
        time.sleep(2)
        
        # Tare the scale (set the current weight as zero)
        offset = hx.read_average(5)  # Take average of 5 readings
        hx.set_offset(offset)
        
        print("HX711 initialized successfully!")
        return hx
    
    except Exception as e:
        print(f"Error setting up HX711: {e}")
        raise

def calibrate(hx):
    """Calibrate the scale with a known weight"""
    input("Place a known weight on the scale and press Enter...")
    reading = hx.read_average(5)  # Average of 5 readings
    actual_weight = float(input("Enter the actual weight in grams: "))
    
    # Calculate and set the reference unit
    reference_unit = (reading - hx.get_offset()) / actual_weight
    hx.set_reference_unit(reference_unit)
    print(f"Calibration complete! Reference unit: {reference_unit}")
    
    # Save the reference unit for future use
    try:
        with open("calibration.txt", "w") as f:
            f.write(str(reference_unit))
        print("Calibration saved to file 'calibration.txt'")
    except Exception as e:
        print(f"Warning: Could not save calibration: {e}")
    
    return reference_unit

def read_continuous(hx, interval=1.0, duration=None):
    """Read weight continuously"""
    print("\nReading weight measurements... Press CTRL+C to exit.")
    start_time = time.time()
    
    try:
        while True:
            # Read weight
            weight = hx.get_weight(3)  # Average of 3 readings
            print(f"Weight: {weight:.2f} g")
            
            # Check if duration has passed
            if duration and (time.time() - start_time > duration):
                print(f"Measurement duration of {duration} seconds completed.")
                break
                
            time.sleep(interval)
            
    except KeyboardInterrupt:
        print("\nWeight measurement stopped by user.")
    
    except Exception as e:
        print(f"Error reading weight: {e}")

def check_connections():
    """Check if the GPIO pins are accessible"""
    try:
        print("Testing GPIO connections...")
        test_output = DigitalOutputDevice(SCK_PIN)
        test_input = DigitalInputDevice(DT_PIN)
        
        # Test toggling the output
        test_output.on()
        time.sleep(0.1)
        test_output.off()
        
        test_output.close()
        test_input.close()
        
        print("GPIO connections test passed!")
        return True
    except Exception as e:
        print(f"GPIO connection test failed: {e}")
        print("Please check your connections and ensure you have permission to access GPIO.")
        return False

def try_different_pins():
    """Ask user if they want to try different pins"""
    global DT_PIN, SCK_PIN
    
    print("\n=== Try Different GPIO Pins ===")
    print("Current pins: DT_PIN={}, SCK_PIN={}".format(DT_PIN, SCK_PIN))
    
    try_new = input("Would you like to try different GPIO pins? (y/n): ").lower()
    if try_new == 'y':
        try:
            new_dt = int(input("Enter new DT_PIN number: "))
            new_sck = int(input("Enter new SCK_PIN number: "))
            
            DT_PIN = new_dt
            SCK_PIN = new_sck
            print(f"Changed to DT_PIN={DT_PIN}, SCK_PIN={SCK_PIN}")
            return True
        except ValueError:
            print("Invalid input. Using original pins.")
    
    return False

def main():
    print("Load Cell Measurement System")
    print("----------------------------")
    
    # First run the diagnostic test
    print("\nRunning diagnostic test to check HX711 response...")
    test_result = test_hx711_response()
    
    if not test_result:
        print("\nDiagnostic test indicates problems with HX711 communication.")
        print("Please check the following:")
        print("1. Is the HX711 properly powered? (3.3V or 5V)")
        print("2. Is the ground connection secure?")
        print("3. Are the DT and SCK pins correctly connected?")
        print("4. Is the load cell properly connected to the HX711?")
        
        # Offer to try different pins
        try_different_pins()
        
        # Ask user if they want to continue anyway
        cont = input("Continue with the program anyway? (y/n): ").lower()
        if cont != 'y':
            print("Exiting program.")
            return
    
    # Check connections
    if not check_connections():
        print("Cannot proceed due to GPIO connection issues.")
        return
    
    try:
        # Initialize HX711
        hx = setup_hx711()
        
        # Check if calibration file exists
        try:
            with open("calibration.txt", "r") as f:
                reference_unit = float(f.read().strip())
                hx.set_reference_unit(reference_unit)
                print(f"Loaded calibration: reference unit = {reference_unit}")
        except FileNotFoundError:
            # Perform calibration
            print("\nNo calibration file found. Let's calibrate the scale.")
            reference_unit = calibrate(hx)
        
        # Start continuous reading
        read_continuous(hx)
    
    except Exception as e:
        print(f"An error occurred: {e}")
        print("If you're seeing permission errors, try running with sudo.")

if __name__ == "__main__":
    main()