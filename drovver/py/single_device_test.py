#!/usr/bin/env python3
import usb.core
import usb.util
import struct
import time
from typing import Optional, List, Tuple

class CCIDCardReader:
    """CCID (Chip Card Interface Device) implementation for EMV card reader"""
    
    # CCID Message Types
    PC_TO_RDR_ICCPOWERON = 0x62
    PC_TO_RDR_ICCPOWEROFF = 0x63
    PC_TO_RDR_GETSLOTSTATUS = 0x65
    PC_TO_RDR_XFRBLOCK = 0x6F
    PC_TO_RDR_GETPARAMETERS = 0x6C
    PC_TO_RDR_RESETPARAMETERS = 0x6D
    PC_TO_RDR_SETPARAMETERS = 0x61
    
    RDR_TO_PC_DATABLOCK = 0x80
    RDR_TO_PC_SLOTSTATUS = 0x81
    RDR_TO_PC_PARAMETERS = 0x82
    RDR_TO_PC_ESCAPE = 0x83
    RDR_TO_PC_NOTIFYSLOTCHANGE = 0x50
    
    def __init__(self):
        self.device = None
        self.ep_in = None
        self.ep_out = None
        self.ep_interrupt = None
        self.seq = 0
        self.slot = 0
        
    def connect(self) -> bool:
        """Connect to the CCID device"""
        print("🔍 Connecting to EMV Smartcard Reader...")
        
        # Find device
        self.device = usb.core.find(idVendor=0x2ce3, idProduct=0x9567)
        if not self.device:
            print("❌ Device not found")
            return False
            
        try:
            manufacturer = usb.util.get_string(self.device, self.device.iManufacturer) if self.device.iManufacturer else "Unknown"
            product = usb.util.get_string(self.device, self.device.iProduct) if self.device.iProduct else "Unknown"
            print(f"✅ Found: {manufacturer} {product}")
        except:
            print("✅ Found: EMV Smartcard Reader")
        
        try:
            # Detach kernel drivers
            for cfg in self.device:
                for intf in cfg:
                    try:
                        if self.device.is_kernel_driver_active(intf.bInterfaceNumber):
                            self.device.detach_kernel_driver(intf.bInterfaceNumber)
                    except:
                        pass
            
            # Set configuration
            self.device.set_configuration()
            cfg = self.device.get_active_configuration()
            
            # Use first interface (interface 0)
            intf = cfg[(0,0)]
            
            # Find endpoints
            for ep in intf:
                if usb.util.endpoint_direction(ep.bEndpointAddress) == usb.util.ENDPOINT_OUT:
                    if ep.bmAttributes & 0x03 == 2:  # Bulk
                        self.ep_out = ep
                elif usb.util.endpoint_direction(ep.bEndpointAddress) == usb.util.ENDPOINT_IN:
                    if ep.bmAttributes & 0x03 == 2:  # Bulk
                        self.ep_in = ep
                    elif ep.bmAttributes & 0x03 == 3:  # Interrupt
                        self.ep_interrupt = ep
            
            if not self.ep_out or not self.ep_in:
                print("❌ Required endpoints not found")
                return False
                
            print(f"✅ Endpoints configured: OUT=0x{self.ep_out.bEndpointAddress:02x}, IN=0x{self.ep_in.bEndpointAddress:02x}")
            if self.ep_interrupt:
                print(f"   Interrupt endpoint: 0x{self.ep_interrupt.bEndpointAddress:02x}")
            
            return True
            
        except Exception as e:
            print(f"❌ Connection failed: {e}")
            return False
    
    def _send_ccid_command(self, message_type: int, data: bytes = b'', 
                          specific: List[int] = None) -> Optional[bytes]:
        """Send CCID command and get response"""
        self.seq = (self.seq + 1) % 256
        
        if specific is None:
            specific = [0, 0, 0]
        
        # Build CCID header (10 bytes total)
        # Format: bMessageType(1) + dwLength(4) + bSlot(1) + bSeq(1) + bSpecific(3)
        header = bytearray(10)
        header[0] = message_type                    # bMessageType
        header[1:5] = struct.pack('<L', len(data))  # dwLength (little endian)
        header[5] = self.slot                       # bSlot
        header[6] = self.seq                        # bSeq
        header[7] = specific[0]                     # bSpecific_0
        header[8] = specific[1]                     # bSpecific_1  
        header[9] = specific[2]                     # bSpecific_2
        
        command = bytes(header) + data
        
        print(f"📤 CCID Command 0x{message_type:02x}: {[hex(x) for x in command[:10]]} + {len(data)} data bytes")
        
        try:
            # Send command
            sent = self.ep_out.write(command, timeout=5000)
            print(f"   Sent: {sent} bytes")
            
            # Read response
            response = self.ep_in.read(64, timeout=5000)
            print(f"📥 Response: {len(response)} bytes - {[hex(x) for x in response[:min(20, len(response))]]}")
            
            # Parse response header
            if len(response) >= 10:
                resp_type = response[0]
                resp_length = struct.unpack('<L', response[1:5])[0]
                resp_slot = response[5]
                resp_seq = response[6]
                resp_status = response[7]
                resp_error = response[8]
                resp_specific = response[9]
                
                print(f"   Type: 0x{resp_type:02x}, Length: {resp_length}, Slot: {resp_slot}, Seq: {resp_seq}")
                print(f"   Status: 0x{resp_status:02x}, Error: 0x{resp_error:02x}, Specific: 0x{resp_specific:02x}")
                
                if resp_length > 0 and len(response) > 10:
                    data_part = response[10:10+resp_length]
                    print(f"   Data: {[hex(x) for x in data_part]}")
            
            return bytes(response)
            
        except usb.core.USBTimeoutError:
            print("⏱️  Timeout waiting for response")
            return None
        except Exception as e:
            print(f"❌ Command failed: {e}")
            return None
    
    def power_on_card(self, voltage: int = 0) -> bool:
        """Power on the ICC (card)
        voltage: 0=Auto, 1=5V, 2=3V, 3=1.8V
        """
        print(f"\n🔌 Powering on card (voltage={voltage})...")
        response = self._send_ccid_command(self.PC_TO_RDR_ICCPOWERON, specific=[voltage, 0, 0])
        
        if response and len(response) >= 10:
            status = response[7]
            error = response[8]
            
            print(f"Power on result: status=0x{status:02x}, error=0x{error:02x}")
            
            if status == 0:  # ICC_PRESENT_ACTIVE
                atr_length = struct.unpack('<L', response[1:5])[0]
                if atr_length > 0 and len(response) > 10:
                    atr = response[10:10+atr_length]
                    print(f"✅ Card powered on! ATR ({atr_length} bytes): {[hex(x) for x in atr]}")
                    return True
                else:
                    print("✅ Card powered on (no ATR data)")
                    return True
            elif status == 1:  # ICC_PRESENT_INACTIVE
                print("⚠️  Card present but inactive")
            elif status == 2:  # ICC_NOT_PRESENT
                print("❌ No card present")
            else:
                print(f"❌ Power on failed: status=0x{status:02x}, error=0x{error:02x}")
                
        return False
    
    def get_slot_status(self) -> dict:
        """Get slot status"""
        print("\n📊 Getting slot status...")
        response = self._send_ccid_command(self.PC_TO_RDR_GETSLOTSTATUS)
        
        if response and len(response) >= 10:
            status = response[7]
            error = response[8]
            clock_status = response[9]
            
            result = {
                'status': status,
                'error': error,
                'clock_status': clock_status,
                'card_present': status in [0, 1],  # Present and active, or present and inactive
                'status_text': self._get_status_text(status)
            }
            
            print(f"📊 Slot status: {result['status_text']} (0x{status:02x})")
            if error != 0:
                print(f"   Error: 0x{error:02x}")
            print(f"   Clock status: 0x{clock_status:02x}")
            
            return result
            
        return {'status': 0xFF, 'error': 0xFF, 'card_present': False, 'status_text': 'Communication failed'}
    
    def send_apdu(self, apdu: List[int]) -> Optional[List[int]]:
        """Send APDU command to card"""
        print(f"\n💳 Sending APDU ({len(apdu)} bytes): {[hex(x) for x in apdu]}")
        
        apdu_bytes = bytes(apdu)
        response = self._send_ccid_command(self.PC_TO_RDR_XFRBLOCK, apdu_bytes)
        
        if response and len(response) >= 10:
            status = response[7]
            error = response[8]
            
            print(f"APDU result: status=0x{status:02x}, error=0x{error:02x}")
            
            if status == 0:  # Success
                data_length = struct.unpack('<L', response[1:5])[0]
                if data_length > 0 and len(response) > 10:
                    apdu_response = list(response[10:10+data_length])
                    print(f"✅ APDU Response ({len(apdu_response)} bytes): {[hex(x) for x in apdu_response]}")
                    
                    # Check SW1 SW2
                    if len(apdu_response) >= 2:
                        sw1, sw2 = apdu_response[-2:]
                        if sw1 == 0x90 and sw2 == 0x00:
                            print("✅ Command successful (9000)")
                        elif sw1 == 0x61:
                            print(f"📋 More data available (61{sw2:02x})")
                        elif sw1 == 0x6A and sw2 == 0x82:
                            print("⚠️  File not found (6A82)")
                        elif sw1 == 0x6E and sw2 == 0x00:
                            print("⚠️  Class not supported (6E00)")
                        else:
                            print(f"⚠️  Status: {sw1:02x}{sw2:02x}")
                    
                    return apdu_response
                else:
                    print("✅ Command sent (no response data)")
                    return []
            else:
                print(f"❌ APDU failed: status=0x{status:02x}, error=0x{error:02x}")
        
        return None
    
    def _get_status_text(self, status: int) -> str:
        """Get human readable status"""
        status_map = {
            0: "Card present and active",
            1: "Card present but inactive", 
            2: "No card present",
            3: "Card present but not powered"
        }
        return status_map.get(status, f"Unknown status (0x{status:02x})")
    
    def test_card_operations(self):
        """Test basic card operations"""
        print("\n🧪 Testing Card Operations")
        print("=" * 30)
        
        # 1. Get slot status
        status = self.get_slot_status()
        
        # 2. Try to power on card (try different voltages if needed)
        powered_on = False
        for voltage in [0, 1, 2]:  # Auto, 5V, 3V
            if self.power_on_card(voltage):
                powered_on = True
                break
            time.sleep(0.5)
        
        if powered_on:
            print("\n🧪 Testing APDU Commands...")
            
            # 3. Test basic APDU commands
            test_apdus = [
                # Basic commands
                [0x00, 0xA4, 0x04, 0x00],  # SELECT (no data)
                [0x00, 0xA4, 0x00, 0x00],  # SELECT MF
                
                # EMV commands
                [0x00, 0xA4, 0x04, 0x00, 0x0E, 0x32, 0x50, 0x41, 0x59, 0x2E, 0x53, 0x59, 0x53, 0x2E, 0x44, 0x44, 0x46, 0x30, 0x31],  # SELECT PSE
                [0x80, 0xA8, 0x00, 0x00, 0x02, 0x83, 0x00],  # GET PROCESSING OPTIONS
                
                # Generic commands
                [0x80, 0xCA, 0x9F, 0x7F, 0x00],  # GET DATA
                [0x00, 0xB2, 0x01, 0x0C, 0x00],  # READ RECORD
            ]
            
            for i, apdu in enumerate(test_apdus):
                print(f"\n--- Test APDU {i+1} ---")
                response = self.send_apdu(apdu)
                time.sleep(0.2)  # Small delay between commands
                
                if response is None:
                    print("Stopping APDU tests due to communication error")
                    break
        else:
            print("❌ Could not power on card - skipping APDU tests")
        
        # 4. Check for card changes
        self._check_card_changes()
    
    def _check_card_changes(self):
        """Check for card insertion/removal notifications"""
        if not self.ep_interrupt:
            print("No interrupt endpoint available for card change notifications")
            return
            
        print("\n👂 Listening for card changes (3 seconds)...")
        try:
            for i in range(3):
                try:
                    data = self.ep_interrupt.read(4, timeout=1000)
                    print(f"🔔 Card change notification: {[hex(x) for x in data]}")
                    
                    # Parse notification
                    if len(data) >= 1:
                        if data[0] == 0x50:  # RDR_to_PC_NotifySlotChange
                            if len(data) >= 2:
                                slot_status = data[1]
                                if slot_status & 0x01:
                                    print("   📥 Card inserted")
                                else:
                                    print("   📤 Card removed")
                        
                except usb.core.USBTimeoutError:
                    print(".", end="", flush=True)
                except Exception as e:
                    print(f"\nInterrupt read error: {e}")
                    break
            print("\n✅ Card change monitoring completed")
        except KeyboardInterrupt:
            print("\nStopped listening")
    
    def disconnect(self):
        """Disconnect from device"""
        if self.device:
            try:
                usb.util.dispose_resources(self.device)
                print("✅ Disconnected from card reader")
            except:
                pass
            self.device = None

def main():
    print("🎯 EMV Smartcard Reader Test")
    print("=" * 35)
    
    reader = CCIDCardReader()
    
    try:
        if reader.connect():
            reader.test_card_operations()
            print("\n✅ Test completed!")
        else:
            print("❌ Failed to connect to card reader")
    finally:
        reader.disconnect()

if __name__ == "__main__":
    main()
