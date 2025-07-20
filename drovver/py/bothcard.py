import usb.core
import usb.util
import time
import struct
from datetime import datetime

class EMVCardReader:
    def __init__(self):
        self.dev = None
        self.interface = 0  # Contact interface
        self.endpoint_in = 0x81   # Interrupt IN endpoint for status
        self.endpoint_out = 0x02  # Bulk OUT endpoint
        self.endpoint_data_in = 0x83  # Bulk IN endpoint for data
        self.card_data = {
            'pan': None,
            'cardholder_name': None,
            'expiry_date': None,
            'card_type': None,
            'is_debit': False,
            'is_credit': False,
            'application_label': None
        }
        
    def connect(self):
        """Connect to the EMV reader device"""
        self.dev = usb.core.find(idVendor=0x2ce3, idProduct=0x9567)
        if self.dev is None:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Device not found")
            return False
        
        print(f"{datetime.now().strftime('%H:%M:%S')} - Device found:")
        print(f"{datetime.now().strftime('%H:%M:%S')} -   Vendor ID: {hex(self.dev.idVendor)}")
        print(f"{datetime.now().strftime('%H:%M:%S')} -   Product ID: {hex(self.dev.idProduct)}")
        
        try:
            # Reset device
            print(f"{datetime.now().strftime('%H:%M:%S')} - Resetting device...")
            self.dev.reset()
            time.sleep(1)
            
            # Detach kernel driver
            if self.dev.is_kernel_driver_active(self.interface):
                print(f"{datetime.now().strftime('%H:%M:%S')} - Detaching kernel driver...")
                self.dev.detach_kernel_driver(self.interface)
            
            # Set configuration
            self.dev.set_configuration()
            
            # Claim the interface
            usb.util.claim_interface(self.dev, self.interface)
            
            # Initialize contact slot
            print(f"{datetime.now().strftime('%H:%M:%S')} - Initializing contact slot...")
            init_cmd = bytes([0x6B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])
            response = self.send_command(init_cmd, use_interrupt=False)
            print(f"{datetime.now().strftime('%H:%M:%S')} - Contact slot initialization response: {response.hex() if response else 'None'}")
            
            print(f"{datetime.now().strftime('%H:%M:%S')} - Successfully connected to EMV reader")
            return True
            
        except usb.core.USBError as e:
            print(f"{datetime.now().strftime('%H:%M:%S')} - USB Error: {e}")
            return False
        except Exception as e:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Error: {e}")
            return False
    
    def send_command(self, command, use_interrupt=False):
        """Send a command to the EMV reader"""
        try:
            # Write command to bulk out endpoint
            self.dev.write(self.endpoint_out, command)
            print(f"{datetime.now().strftime('%H:%M:%S')} - Sent {len(command)} bytes: {command.hex()}")
            
            # Read response from appropriate endpoint
            endpoint = self.endpoint_in if use_interrupt else self.endpoint_data_in
            buffer_size = 4 if use_interrupt else 1024
            for attempt in range(3):
                try:
                    response = self.dev.read(endpoint, buffer_size, timeout=500)
                    response_bytes = bytes(response)
                    if use_interrupt and len(response_bytes) < 10:
                        print(f"{datetime.now().strftime('%H:%M:%S')} - Short response ({len(response_bytes)} bytes): {response_bytes.hex()}")
                        if response_bytes == b'\x50\x03':
                            print(f"{datetime.now().strftime('%H:%M:%S')} - Treating 5003 as non-standard status response")
                            return response_bytes
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Received {len(response_bytes)} bytes: {response_bytes.hex()}")
                    return response_bytes
                except usb.core.USBError as e:
                    print(f"{datetime.now().strftime('%H:%M:%S')} - USB Error (attempt {attempt + 1}): {e}")
                    if attempt < 2:
                        time.sleep(0.5)
                        if attempt == 1:
                            print(f"{datetime.now().strftime('%H:%M:%S')} - Resetting device due to USB error...")
                            self.dev.reset()
                            time.sleep(1)
                    else:
                        return None
        except usb.core.USBError as e:
            print(f"{datetime.now().strftime('%H:%M:%S')} - USB Error during write: {e}")
            return None
    
    def wait_for_card_and_activate(self):
        """Wait for card and activate it"""
        print(f"{datetime.now().strftime('%H:%M:%S')} - Waiting for card... Place your card in the reader.")
        print(f"{datetime.now().strftime('%H:%M:%S')} - Press Ctrl+C to cancel")
        
        poll_count = 0
        while True:
            poll_count += 1
            if poll_count % 10 == 1:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Polling for card... (attempt {poll_count})")
            
            status_response = self.get_slot_status()
            status = self.parse_slot_status(status_response)
            if status in ["card_present", "non_standard_response"]:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Card detected! Attempting activation...")
                break
            time.sleep(0.5)
        
        # Try power on with different voltages
        power_levels = [(0x00, "Auto"), (0x01, "5V"), (0x02, "3V"), (0x03, "1.8V")]
        atr_data = None
        for power_level, power_name in power_levels:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Trying power level: {power_name}")
            power_on_cmd = bytes([0x62, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, power_level, 0x00, 0x00])
            response = self.send_command(power_on_cmd, use_interrupt=False)
            if response and len(response) >= 10:
                length = struct.unpack('<I', response[1:5])[0]
                status = response[7]
                print(f"{datetime.now().strftime('%H:%M:%S')} - Power-on response - Status: {hex(status)}, Length: {length}")
                if length > 0:
                    atr_data = response[10:10+length]
                    print(f"{datetime.now().strftime('%H:%M:%S')} - ATR received: {atr_data.hex()}")
                    break
            time.sleep(0.2)
        
        if atr_data:
            print(f"{datetime.now().strftime('%H:%M:%S')} - ✓ Card activated with ATR: {atr_data.hex()}")
            return True
        print(f"{datetime.now().strftime('%H:%M:%S')} - ✗ Could not activate card, proceeding anyway...")
        return True
    
    def get_slot_status(self):
        """Get the status of the card slot"""
        status_cmd = bytes([0x65, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00])
        return self.send_command(status_cmd, use_interrupt=True)
    
    def parse_slot_status(self, response):
        """Parse slot status response"""
        if response is None or len(response) < 2:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Invalid slot status response: {response.hex() if response else 'None'}")
            return "invalid_response"
        if response[:2] == b'\x50\x03':
            print(f"{datetime.now().strftime('%H:%M:%S')} - Non-standard slot status response: 5003")
            return "non_standard_response"
        if len(response) >= 10:
            status = response[7]
            error = response[8] if len(response) > 8 else 0x00
            print(f"{datetime.now().strftime('%H:%M:%S')} - Slot status byte: {hex(status)}, Error byte: {hex(error)}")
            if status == 0x00:
                return "card_present"
            elif status == 0x01:
                return "card_not_present"
            elif status in range(0x40, 0x50):
                return "command_error"
        print(f"{datetime.now().strftime('%H:%M:%S')} - Invalid slot status response: {response.hex()}")
        return "invalid_response"
    
    def send_apdu(self, apdu_bytes):
        """Send APDU command"""
        apdu = bytes(apdu_bytes)
        print(f"{datetime.now().strftime('%H:%M:%S')} - Sending APDU: {apdu.hex()}")
        cmd = bytes([0x6F]) + struct.pack('<I', len(apdu)) + bytes([0x00, 0x02, 0x00, 0x00, 0x00]) + apdu
        response = self.send_command(cmd, use_interrupt=False)
        if response:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Raw response: {response.hex()}")
            if len(response) > 10:
                data_length = struct.unpack('<I', response[1:5])[0]
                ccid_status = response[7]
                print(f"{datetime.now().strftime('%H:%M:%S')} - CCID Status: {hex(ccid_status)}, Data Length: {data_length}")
                apdu_response = response[10:10+data_length]
                print(f"{datetime.now().strftime('%H:%M:%S')} - APDU Response: {apdu_response.hex()}")
                return apdu_response
            else:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Invalid response length: {len(response)}")
        else:
            print(f"{datetime.now().strftime('%H:%M:%S')} - No response received")
        return None
    
    def parse_tlv(self, data, offset=0):
        """Parse TLV (Tag-Length-Value) data structure"""
        tlv_data = {}
        i = offset
        while i < len(data):
            try:
                if i >= len(data):
                    break
                tag = data[i]
                i += 1
                if tag & 0x1F == 0x1F:
                    tag_bytes = [tag]
                    while i < len(data) and (data[i] & 0x80):
                        tag_bytes.append(data[i])
                        i += 1
                    if i < len(data):
                        tag_bytes.append(data[i])
                        i += 1
                    tag = 0
                    for b in tag_bytes:
                        tag = (tag << 8) | b
                if i >= len(data):
                    print(f"{datetime.now().strftime('%H:%M:%S')} - TLV parsing error: incomplete tag at offset {i}")
                    break
                length = data[i]
                i += 1
                if length & 0x80:
                    num_length_bytes = length & 0x7F
                    if num_length_bytes == 0 or i + num_length_bytes > len(data):
                        print(f"{datetime.now().strftime('%H:%M:%S')} - TLV parsing error: invalid length at offset {i}")
                        break
                    length = 0
                    for _ in range(num_length_bytes):
                        length = (length << 8) | data[i]
                        i += 1
                if i + length > len(data):
                    print(f"{datetime.now().strftime('%H:%M:%S')} - TLV parsing error: length {length} exceeds data at offset {i}")
                    break
                value = data[i:i+length]
                tlv_data[tag] = value
                i += length
                if tag in [0x6F, 0xA5, 0x70, 0x77, 0xBF0C]:
                    nested_tlv = self.parse_tlv(value)
                    tlv_data.update(nested_tlv)
            except Exception as e:
                print(f"{datetime.now().strftime('%H:%M:%S')} - TLV parsing error at offset {i}: {e}")
                break
        return tlv_data

    def test_card_communication(self):
        """Test EMV card communication and extract data"""
        print(f"\n{datetime.now().strftime('%H:%M:%S')} - === Testing EMV Card Communication ===")
        self.card_data = {
            'pan': None,
            'cardholder_name': None,
            'expiry_date': None,
            'card_type': None,
            'is_debit': False,
            'is_credit': False,
            'application_label': None
        }
        
        # Test 1: Select PSE
        print(f"\n{datetime.now().strftime('%H:%M:%S')} - Testing Payment System Environment (PSE)...")
        pse_name = "1PAY.SYS.DDF01"
        pse_bytes = pse_name.encode('ascii')
        select_pse = [0x00, 0xA4, 0x04, 0x00, len(pse_bytes)] + list(pse_bytes)
        response = self.send_apdu(select_pse)
        if response:
            self.analyze_response("PSE SELECT", response)
        
        # Test 2: Try common EMV AIDs
        print(f"\n{datetime.now().strftime('%H:%M:%S')} - Testing EMV Application IDs...")
        emv_aids = [
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03, 0x10, 0x10]), "Visa"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04, 0x10, 0x10]), "MasterCard"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25, 0x01]), "American Express"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03, 0x20, 0x10]), "Visa Debit"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04, 0x30, 0x60]), "MasterCard Maestro")
        ]
        successful_apps = []
        for aid, card_type in emv_aids:
            print(f"\n{datetime.now().strftime('%H:%M:%S')} - Trying {card_type}: {aid.hex()}")
            select_aid = [0x00, 0xA4, 0x04, 0x00, len(aid)] + list(aid)
            response = self.send_apdu(select_aid)
            if response:
                success = self.analyze_response(f"{card_type} SELECT", response)
                if success:
                    successful_apps.append(card_type)
                    self.card_data['card_type'] = card_type
                    self.read_application_data(card_type)
        if successful_apps:
            print(f"\n{datetime.now().strftime('%H:%M:%S')} - ✓ Successfully found: {', '.join(successful_apps)}")
            self.print_extracted_card_info()
        else:
            print(f"\n{datetime.now().strftime('%H:%M:%S')} - ⚠ No EMV applications found")
    
    def analyze_response(self, command_name, response):
        """Analyze APDU response"""
        if len(response) < 2:
            print(f"{datetime.now().strftime('%H:%M:%S')} - ✗ {command_name}: Invalid response (length {len(response)})")
            return False
        status_word = response[-2:]
        data = response[:-2] if len(response) > 2 else b''
        sw1, sw2 = status_word[0], status_word[1]
        print(f"{datetime.now().strftime('%H:%M:%S')} - Status Word: {status_word.hex()} ", end="")
        if status_word == bytes([0x90, 0x00]):
            print("(SUCCESS)")
            if data:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Data ({len(data)} bytes): {data.hex()}")
                self.parse_emv_response_data(data)
            return True
        elif sw1 == 0x61:
            print(f"(SUCCESS - {sw2} bytes available)")
            if data:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Data ({len(data)} bytes): {data.hex()}")
                self.parse_emv_response_data(data)
            get_response = self.send_apdu([0x00, 0xC0, 0x00, 0x00, sw2])
            if get_response:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Additional data: {get_response.hex()}")
                self.parse_emv_response_data(get_response[:-2])
            return True
        elif status_word == bytes([0x6A, 0x82]):
            print("(File not found)")
        elif status_word == bytes([0x6D, 0x00]):
            print("(Instruction not supported)")
        elif status_word == bytes([0x6E, 0x00]):
            print("(Class not supported)")
        else:
            print(f"(Error: SW1={hex(sw1)}, SW2={hex(sw2)})")
        if data:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Partial data ({len(data)} bytes): {data.hex()}")
        return False
    
    def parse_emv_response_data(self, data):
        """Parse EMV response data using TLV parsing"""
        if len(data) < 2:
            return
        try:
            tlv_data = self.parse_tlv(data)
            for tag, value in tlv_data.items():
                self.interpret_emv_tag(tag, value)
        except Exception as e:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Error parsing TLV data: {e}")
    
    def interpret_emv_tag(self, tag, value):
        """Interpret common EMV tags and extract card information"""
        tag_meanings = {
            0x4F: "Application ID (AID)",
            0x50: "Application Label",
            0x5A: "Primary Account Number (PAN)",
            0x5F20: "Cardholder Name",
            0x5F24: "Application Expiration Date",
            0x5F30: "Service Code",
            0x57: "Track 2 Equivalent Data",
            0x9F0B: "Cardholder Name Extended",
            0x9F12: "Application Preferred Name"
        }
        tag_name = tag_meanings.get(tag, f"Unknown Tag {hex(tag)}")
        if tag == 0x50:
            try:
                label = value.decode('ascii', errors='ignore').strip()
                print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: '{label}'")
                self.card_data['application_label'] = label
                label_lower = label.lower()
                if 'debit' in label_lower or 'maestro' in label_lower:
                    self.card_data['is_debit'] = True
                elif 'credit' in label_lower or 'visa' in label_lower or 'mastercard' in label_lower:
                    self.card_data['is_credit'] = True
            except:
                print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {value.hex()} (decoding failed)")
        elif tag in [0x5F20, 0x9F0B, 0x9F12]:
            try:
                name = value.decode('ascii', errors='ignore').strip()
                name = ' '.join(name.split())
                name = ''.join(c for c in name if c.isprintable() and c not in '%^=/')
                if name and len(name) > 2 and any(c.isalpha() for c in name):
                    self.card_data['cardholder_name'] = name
                    print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: '{name}'")
            except:
                print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {value.hex()} (decoding failed)")
        elif tag == 0x5A:
            pan = self.format_pan(value)
            print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {pan}")
            self.card_data['pan'] = pan
        elif tag == 0x5F24:
            if len(value) >= 2:
                try:
                    year = int(f"{value[0]:02x}")
                    month = int(f"{value[1]:02x}")
                    if 1 <= month <= 12 and 0 <= year <= 99:
                        exp_date = f"{month:02d}/{year:02d}"
                        print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {exp_date}")
                        self.card_data['expiry_date'] = exp_date
                except:
                    print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {value.hex()} (decoding failed)")
        elif tag == 0x5F30:
            try:
                service_code = int(value.hex())
                print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {service_code}")
                if service_code // 100 in [1, 2]:
                    self.card_data['is_credit'] = True
                elif service_code // 100 in [5, 6]:
                    self.card_data['is_debit'] = True
            except:
                print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {value.hex()} (decoding failed)")
        elif tag == 0x57:
            track2_data = self.parse_track2_data(value)
            if track2_data:
                if track2_data.get('pan') and not self.card_data['pan']:
                    self.card_data['pan'] = self.format_pan_string(track2_data['pan'])
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Track 2 PAN: {self.card_data['pan']}")
                if track2_data.get('expiry') and not self.card_data['expiry_date']:
                    self.card_data['expiry_date'] = track2_data['expiry']
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Track 2 Expiry: {self.card_data['expiry_date']}")
                if 'service_code' in track2_data:
                    service_code = track2_data['service_code']
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Track 2 Service Code: {service_code}")
                    if service_code // 100 in [1, 2]:
                        self.card_data['is_credit'] = True
                    elif service_code // 100 in [5, 6]:
                        self.card_data['is_debit'] = True
            print(f"{datetime.now().strftime('%H:%M:%S')} - {tag_name}: {value.hex()}")
    
    def format_pan(self, data):
        """Format PAN with masking"""
        pan_str = ""
        for byte in data:
            high_nibble = (byte >> 4) & 0x0F
            low_nibble = byte & 0x0F
            if high_nibble < 10:
                pan_str += str(high_nibble)
            if low_nibble < 10 and low_nibble != 0x0F:
                pan_str += str(low_nibble)
        if len(pan_str) >= 8:
            return f"{pan_str[:4]}****{pan_str[-4:]}"
        return pan_str[:4] + "****"
    
    def format_pan_string(self, pan_string):
        """Format PAN string with masking"""
        clean_pan = ''.join(c for c in pan_string if c.isdigit())
        if len(clean_pan) >= 8:
            return f"{clean_pan[:4]}****{clean_pan[-4:]}"
        return clean_pan[:4] + "****"
    
    def parse_track2_data(self, data):
        """Parse Track 2 equivalent data"""
        try:
            hex_str = data.hex().upper()
            if 'D' in hex_str:
                parts = hex_str.split('D')
                if len(parts) >= 2:
                    pan = parts[0]
                    rest = parts[1]
                    if len(rest) >= 4:
                        expiry_raw = rest[:4]
                        year = int(expiry_raw[:2])
                        month = int(expiry_raw[2:4])
                        expiry = f"{month:02d}/{year:02d}"
                        return {'pan': pan, 'expiry': expiry}
                    return {'pan': pan}
        except:
            pass
        return None
    
    def read_application_data(self, card_type):
        """Read additional data from selected application"""
        print(f"{datetime.now().strftime('%H:%M:%S')} - Reading {card_type} application data...")
        get_data_commands = [
            ([0x00, 0xCA, 0x5A, 0x00, 0x00], "Get PAN (5A)"),
            ([0x00, 0xCA, 0x5F, 0x20, 0x00], "Get Cardholder Name (5F20)"),
            ([0x00, 0xCA, 0x5F, 0x24, 0x00], "Get Expiry Date (5F24)"),
            ([0x00, 0xCA, 0x57, 0x00, 0x00], "Get Track 2 Equivalent (57)"),
            ([0x00, 0xCA, 0x5F, 0x30, 0x00], "Get Service Code (5F30)")
        ]
        for cmd, desc in get_data_commands:
            response = self.send_apdu(cmd)
            if response:
                self.analyze_response(desc, response)
            time.sleep(0.1)
        print(f"{datetime.now().strftime('%H:%M:%S')} - Trying GET PROCESSING OPTIONS...")
        gpo_cmd = [0x80, 0xA8, 0x00, 0x00, 0x02, 0x83, 0x00]
        response = self.send_apdu(gpo_cmd)
        afl_data = None
        if response:
            self.analyze_response("GPO", response)
            if response and len(response) > 2:
                afl_data = self.extract_afl(response[:-2])
        self.read_emv_records(afl_data)
    
    def extract_afl(self, data):
        """Extract Application File Locator from GPO response"""
        try:
            if data[0] == 0x80:
                if len(data) > 2:
                    afl_length = data[1]
                    if len(data) >= 2 + afl_length:
                        return data[2:2+afl_length]
            elif data[0] == 0x77:
                tlv_data = self.parse_tlv(data)
                return tlv_data.get(0x94)
        except:
            pass
        return None
    
    def read_emv_records(self, afl_data):
        """Read EMV records using AFL or common patterns"""
        print(f"{datetime.now().strftime('%H:%M:%S')} - Reading EMV application records...")
        records_to_try = []
        if afl_data and len(afl_data) >= 4:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Using AFL data: {afl_data.hex()}")
            i = 0
            while i + 3 < len(afl_data):
                sfi = (afl_data[i] >> 3) & 0x1F
                start_record = afl_data[i + 1]
                end_record = afl_data[i + 2]
                for record_num in range(start_record, end_record + 1):
                    records_to_try.append((record_num, sfi))
                i += 4
        else:
            print(f"{datetime.now().strftime('%H:%M:%S')} - No AFL data, trying common record patterns...")
            records_to_try = [
                (1, 1), (2, 1), (3, 1),
                (1, 2), (2, 2), (3, 2),
                (1, 3), (2, 3), (3, 3)
            ]
        for record_num, sfi in records_to_try:
            p2 = (sfi << 3) | 0x04
            cmd = [0x00, 0xB2, record_num, p2, 0x00]
            response = self.send_apdu(cmd)
            if response:
                self.analyze_response(f"Read Record {record_num}, SFI {sfi}", response)
            time.sleep(0.1)
    
    def print_extracted_card_info(self):
        """Print extracted card information"""
        print(f"\n{datetime.now().strftime('%H:%M:%S')} - " + "="*60)
        print(f"{datetime.now().strftime('%H:%M:%S')} - 🎯 EXTRACTED EMV CARD INFORMATION")
        print(f"{datetime.now().strftime('%H:%M:%S')} - " + "="*60)
        print(f"{datetime.now().strftime('%H:%M:%S')} - Card Type: {self.card_data['card_type'] or 'Unknown'}")
        print(f"{datetime.now().strftime('%H:%M:%S')} - Application Label: {self.card_data['application_label'] or 'Not found'}")
        card_category = []
        if self.card_data['is_debit']:
            card_category.append("DEBIT")
        if self.card_data['is_credit']:
            card_category.append("CREDIT")
        if not card_category:
            card_category.append("Unknown")
        print(f"{datetime.now().strftime('%H:%M:%S')} - Card Category: {' / '.join(card_category)}")
        print(f"{datetime.now().strftime('%H:%M:%S')} - Cardholder Name: {self.card_data['cardholder_name'] or 'Not found'}")
        print(f"{datetime.now().strftime('%H:%M:%S')} - Card Number (Masked): {self.card_data['pan'] or 'Not found'}")
        print(f"{datetime.now().strftime('%H:%M:%S')} - Expiry Date: {self.card_data['expiry_date'] or 'Not found'}")
        print(f"{datetime.now().strftime('%H:%M:%S')} - " + "="*60)
    
    def disconnect(self):
        """Disconnect from the device"""
        if self.dev:
            try:
                usb.util.release_interface(self.dev, self.interface)
                print(f"{datetime.now().strftime('%H:%M:%S')} - Device disconnected")
            except:
                pass

def main():
    reader = EMVCardReader()
    if not reader.connect():
        return
    try:
        if reader.wait_for_card_and_activate():
            print(f"\n{datetime.now().strftime('%H:%M:%S')} - " + "="*50)
            print(f"{datetime.now().strftime('%H:%M:%S')} - 🎉 Proceeding to read EMV card data...")
            print(f"{datetime.now().strftime('%H:%M:%S')} - " + "="*50)
            reader.test_card_communication()
        else:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Could not establish basic communication")
    except KeyboardInterrupt:
        print(f"\n{datetime.now().strftime('%H:%M:%S')} - Operation cancelled by user")
    finally:
        reader.disconnect()

if __name__ == "__main__":
    main()