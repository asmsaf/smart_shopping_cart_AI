#!/usr/bin/env python3
import time
import gpiod
import statistics
import sys

class HX711_Diagnostic:
    def __init__(self, dout_pin=6, pd_sck_pin=5, verbose=True):
        """Initialize HX711 with conservative timing for troubleshooting"""
        self.verbose = verbose
        self.print_log("Initializing HX711 diagnostic tool...")
        
        # Open the GPIO chip
        try:
            self.chip = gpiod.Chip('gpiochip0')
            self.print_log("GPIO chip opened successfully")
        except Exception as e:
            self.print_log(f"Failed to open GPIO chip: {e}", error=True)
            sys.exit(1)
        
        # Set up pins
        self.dout_pin = dout_pin
        self.pd_sck_pin = pd_sck_pin
        
        # Configure lines
        try:
            self.dout_line = self.chip.get_line(self.dout_pin)
            self.dout_line.request(consumer="HX711_DIAG", type=gpiod.LINE_REQ_DIR_IN)
            
            self.pd_sck_line = self.chip.get_line(self.pd_sck_pin)
            self.pd_sck_line.request(consumer="HX711_DIAG", type=gpiod.LINE_REQ_DIR_OUT)
            
            self.print_log(f"GPIO lines configured: DOUT on pin {self.dout_pin}, PD_SCK on pin {self.pd_sck_pin}")
        except Exception as e:
            self.print_log(f"Failed to configure GPIO lines: {e}", error=True)
            if 'chip' in dir(self):
                self.chip.close()
            sys.exit(1)
        
        # Reset the HX711
        self.reset()
    
    def print_log(self, message, error=False):
        """Print log messages based on verbosity"""
        if self.verbose or error:
            print(message)
    
    def reset(self):
        """Reset the HX711 by power cycling (toggling PD_SCK)"""
        try:
            self.print_log("Performing HX711 reset sequence...")
            
            # Power down
            self.pd_sck_line.set_value(1)
            time.sleep(0.2)  # Extended time for stable power down
            
            # Power up
            self.pd_sck_line.set_value(0)
            time.sleep(0.2)  # Extended time for stable power up
            
            self.print_log("HX711 reset completed")
        except Exception as e:
            self.print_log(f"Failed to reset HX711: {e}", error=True)
    
    def is_ready(self):
        """Check if HX711 is ready (DOUT goes low when data is ready)"""
        try:
            return self.dout_line.get_value() == 0
        except Exception as e:
            self.print_log(f"Failed to check if HX711 is ready: {e}", error=True)
            return False
    
    def wait_ready(self, timeout=10):
        """Wait for HX711 to become ready with timeout in seconds"""
        start_time = time.time()
        self.print_log("Waiting for HX711 to become ready...")
        
        while not self.is_ready():
            if time.time() - start_time > timeout:
                self.print_log(f"Timeout waiting for HX711 after {timeout} seconds", error=True)
                return False
            time.sleep(0.05)  # 50ms delay - reduced polling frequency
            
        elapsed = time.time() - start_time
        self.print_log(f"HX711 became ready after {elapsed:.2f} seconds")
        return True
    
    def read_raw(self, gain=128, timing_factor=1):
        """Read raw data with specified gain and adjustable timing
        
        Parameters:
        - gain: 128, 64 (Channel A) or 32 (Channel B)
        - timing_factor: multiply default delays by this factor (1-10)
        """
        if timing_factor < 1:
            timing_factor = 1
        
        # Calculate timing based on factor
        clock_delay = 0.00001 * timing_factor  # Base: 10µs
        
        # Wait for HX711 to be ready
        if not self.wait_ready():
            self.print_log("Error: HX711 not ready - check connections", error=True)
            return None
        
        # Initialize value
        value = 0
        raw_bits = []  # Store individual bits for analysis
        
        try:
            # Read 24 bits
            for i in range(24):
                # Rising edge with extended delay
                self.pd_sck_line.set_value(1)
                time.sleep(clock_delay)
                
                # Read bit
                bit = self.dout_line.get_value()
                raw_bits.append(bit)
                value = (value << 1) | bit
                
                # Falling edge with extended delay
                self.pd_sck_line.set_value(0)
                time.sleep(clock_delay)
            
            # Determine gain setting for next reading
            if gain == 128:
                pulses = 3  # Channel A, gain 128
            elif gain == 64:
                pulses = 2  # Channel A, gain 64
            elif gain == 32:
                pulses = 1  # Channel B, gain 32
            else:
                pulses = 3  # Default: Channel A, gain 128
            
            # Additional pulses to set gain/channel for next reading
            for _ in range(pulses):
                self.pd_sck_line.set_value(1)
                time.sleep(clock_delay)
                self.pd_sck_line.set_value(0)
                time.sleep(clock_delay)
            
            # Convert 2's complement
            if value & 0x800000:
                value = -((value ^ 0xffffff) + 1)
            
            # Analyze bit pattern
            self.analyze_reading(value, raw_bits)
            
            return value
            
        except Exception as e:
            self.print_log(f"Error reading from HX711: {e}", error=True)
            return None
    
    def analyze_reading(self, value, bits):
        """Analyze reading to help diagnose issues"""
        # Check for all 1s or all 0s
        all_ones = all(bit == 1 for bit in bits)
        all_zeros = all(bit == 0 for bit in bits)
        
        # Check for patterns
        repeating = len(set(bits)) <= 2 and (bits.count(0) <= 2 or bits.count(1) <= 2)
        
        # Output analysis
        if value == -1 or all_ones:
            self.print_log("DIAGNOSTIC: Reading shows all 1s (0xFFFFFF) - likely NO LOAD CELL CONNECTED", error=True)
        elif value == 0 or all_zeros:
            self.print_log("DIAGNOSTIC: Reading shows all 0s - likely SHORT CIRCUIT in load cell wiring", error=True)
        elif repeating:
            self.print_log("DIAGNOSTIC: Reading shows repeating pattern - likely SIGNAL INTERFERENCE", error=True)
        elif value == 8388607:  # 2^23 - 1
            self.print_log("DIAGNOSTIC: Reading at maximum positive value - likely OVERFLOW", error=True)
        elif value == -8388608:  # -2^23
            self.print_log("DIAGNOSTIC: Reading at maximum negative value - likely UNDERFLOW", error=True)
    
    def perform_clock_test(self):
        """Test if clock line is functioning properly"""
        self.print_log("\nPerforming clock line test...")
        
        try:
            # Reset HX711 state
            self.reset()
            
            # Test various clock frequencies
            for delay in [0.0001, 0.0005, 0.001, 0.005]:
                self.print_log(f"\nTesting with clock delay of {delay*1000:.1f}ms:")
                
                # Toggle clock 10 times
                for i in range(10):
                    self.pd_sck_line.set_value(1)
                    time.sleep(delay)
                    self.pd_sck_line.set_value(0)
                    time.sleep(delay)
                
                # Check if HX711 responds
                if self.is_ready():
                    self.print_log("  Result: HX711 is ready (DOUT is LOW)")
                else:
                    self.print_log("  Result: HX711 is not ready (DOUT is HIGH)")
            
            self.print_log("Clock test completed")
            self.reset()  # Reset again after test
            
        except Exception as e:
            self.print_log(f"Clock test failed: {e}", error=True)
    
    def perform_extensive_test(self):
        """Run extensive diagnostic tests"""
        self.print_log("\n=== HX711 EXTENSIVE DIAGNOSTIC TEST ===")
        
        # 1. Check if HX711 responds to reset
        self.print_log("\n1. Testing reset response...")
        self.reset()
        time.sleep(0.5)
        
        dout_after_reset = self.dout_line.get_value()
        self.print_log(f"   DOUT value after reset: {dout_after_reset}")
        self.print_log(f"   HX711 {'is' if dout_after_reset == 1 else 'is NOT'} in expected state after reset")
        
        # 2. Check if HX711 ever goes ready
        self.print_log("\n2. Checking if HX711 ever becomes ready...")
        ready = self.wait_ready(timeout=3)
        if ready:
            self.print_log("   SUCCESS: HX711 became ready")
        else:
            self.print_log("   FAILURE: HX711 never became ready - check power and connections", error=True)
        
        # 3. Test different timing parameters
        self.print_log("\n3. Testing different timing parameters...")
        
        for timing in [1, 3, 10]:
            self.print_log(f"\n   With timing factor {timing}:")
            value = self.read_raw(gain=128, timing_factor=timing)
            if value is not None:
                self.print_log(f"   Reading: {value}")
                if value == -1 or value == 8388607:
                    self.print_log("   WARNING: Invalid reading detected")
            else:
                self.print_log("   FAILURE: Could not get reading", error=True)
        
        # 4. Test all gain settings
        self.print_log("\n4. Testing all gain settings...")
        
        for gain in [128, 64, 32]:
            channel = "A" if gain in [128, 64] else "B"
            self.print_log(f"\n   Channel {channel}, Gain {gain}:")
            value = self.read_raw(gain=gain, timing_factor=5)
            if value is not None:
                self.print_log(f"   Reading: {value}")
            else:
                self.print_log("   FAILURE: Could not get reading", error=True)
        
        # 5. Perform clock test
        self.perform_clock_test()
        
        self.print_log("\nExtensive diagnostic test completed")
    
    def check_wiring_guide(self):
        """Display wiring guide for troubleshooting"""
        self.print_log("\n=== HX711 WIRING GUIDE ===")
        self.print_log("""
HX711 to Raspberry Pi connections:
  - VCC → 5V (Pin 2 or 4)
  - GND → GND (Pin 6, 9, 14, 20, 25, 30, 34, or 39)
  - DT (DOUT) → GPIO 6 (or your configured pin)
  - SCK (PD_SCK) → GPIO 5 (or your configured pin)

HX711 to Load Cell connections (4-wire):
  - E+ → RED wire (Excitation+)
  - E- → BLACK wire (Excitation-)
  - A+ → WHITE wire (Signal+) 
  - A- → GREEN wire (Signal-)
  
Note: Load cell wire colors may vary by manufacturer.
      Some load cells use: RED, BLACK, WHITE, GREEN
      Others use: RED, BLACK, BLUE, WHITE
      
Common issues:
  1. All readings = -1: No load cell connected or E+/E- wires reversed
  2. All readings = 0: Short circuit in wiring
  3. Unstable readings: Signal interference, poor connections
  4. No response: Power issues, wrong GPIO pins
        """)
    
    def cleanup(self):
        """Clean up GPIO resources"""
        try:
            if hasattr(self, 'dout_line'):
                self.dout_line.release()
            if hasattr(self, 'pd_sck_line'):
                self.pd_sck_line.release()
            if hasattr(self, 'chip'):
                self.chip.close()
            self.print_log("GPIO resources cleaned up")
        except Exception as e:
            self.print_log(f"Error during cleanup: {e}", error=True)


def main():
    """Run diagnostic tool"""
    try:
        # Create diagnostic instance
        hx = HX711_Diagnostic(dout_pin=6, pd_sck_pin=5)
        
        print("\n========== HX711 DIAGNOSTIC TOOL ==========")
        print("This tool will help diagnose issues with your HX711 load cell amplifier.")
        
        # Menu loop
        while True:
            print("\nPlease select a test to run:")
            print("1. Basic connectivity test")
            print("2. Run extensive diagnostic tests")
            print("3. Read raw values (conservative timing)")
            print("4. Read raw values (very slow timing)")
            print("5. Show wiring guide")
            print("6. Reset HX711")
            print("0. Exit")
            
            choice = input("\nEnter your choice (0-6): ")
            
            if choice == '0':
                print("Exiting...")
                break
            elif choice == '1':
                # Basic connectivity
                print("\nRunning basic connectivity test...")
                
                print("\nChecking DOUT pin...")
                dout_value = hx.dout_line.get_value()
                print(f"DOUT value: {dout_value} (Should be 1 when idle)")
                
                print("\nToggling clock line...")
                hx.pd_sck_line.set_value(1)
                time.sleep(0.1)
                hx.pd_sck_line.set_value(0)
                time.sleep(0.1)
                
                print("\nChecking if HX711 becomes ready...")
                if hx.wait_ready(timeout=3):
                    print("SUCCESS: HX711 became ready")
                else:
                    print("ERROR: HX711 did not become ready")
                
            elif choice == '2':
                # Extensive tests
                hx.perform_extensive_test()
                
            elif choice == '3':
                # Read values with conservative timing
                print("\nReading raw values with conservative timing...")
                print("Press Ctrl+C to stop")
                
                try:
                    count = 0
                    while count < 10:  # Read 10 values
                        value = hx.read_raw(gain=128, timing_factor=3)
                        if value is not None:
                            print(f"Reading {count+1}: {value}")
                        else:
                            print(f"Reading {count+1}: Failed")
                        count += 1
                        time.sleep(1)
                except KeyboardInterrupt:
                    print("\nStopped by user")
                
            elif choice == '4':
                # Read values with very slow timing
                print("\nReading raw values with VERY slow timing...")
                print("Press Ctrl+C to stop")
                
                try:
                    count = 0
                    while count < 5:  # Read 5 values
                        value = hx.read_raw(gain=128, timing_factor=10)
                        if value is not None:
                            print(f"Reading {count+1}: {value}")
                        else:
                            print(f"Reading {count+1}: Failed")
                        count += 1
                        time.sleep(1)
                except KeyboardInterrupt:
                    print("\nStopped by user")
                
            elif choice == '5':
                # Show wiring guide
                hx.check_wiring_guide()
                
            elif choice == '6':
                # Reset HX711
                print("\nResetting HX711...")
                hx.reset()
                print("Reset completed")
                
            else:
                print("Invalid choice, please try again")
        
        # Clean up
        hx.cleanup()
        print("\nDiagnostic tool closed")
        
    except KeyboardInterrupt:
        print("\nDiagnostic tool stopped by user")
    except Exception as e:
        print(f"Error: {e}")
    finally:
        if 'hx' in locals():
            hx.cleanup()


if __name__ == "__main__":
    main()