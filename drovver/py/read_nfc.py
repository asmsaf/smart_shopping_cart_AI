import usb.core
import usb.util
import time
import struct

class NFCCardReader:
    def __init__(self):
        self.dev = None
        self.interface = 1  # Contactless interface
        self.endpoint_in = 0x85   # Bulk IN endpoint for contactless
        self.endpoint_out = 0x04  # Bulk OUT endpoint for contactless
        self.endpoint_int = 0x86  # Interrupt endpoint for contactless
        
        # Store extracted card data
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
        """Connect to the NFC reader device"""
        # Find the device
        self.dev = usb.core.find(idVendor=0x2ce3, idProduct=0x9567)
        if self.dev is None:
            print("Device not found")
            return False
        
        print("Device found:")
        print(f"  Vendor ID: {hex(self.dev.idVendor)}")
        print(f"  Product ID: {hex(self.dev.idProduct)}")
        
        try:
            # Check if kernel driver is active
            if self.dev.is_kernel_driver_active(self.interface):
                print("Detaching kernel driver...")
                self.dev.detach_kernel_driver(self.interface)
            
            # Set configuration
            self.dev.set_configuration()
            
            # Claim the interface
            usb.util.claim_interface(self.dev, self.interface)
            print("Successfully connected to NFC reader")
            return True
            
        except usb.core.USBError as e:
            print(f"USB Error: {e}")
            return False
        except Exception as e:
            print(f"Error: {e}")
            return False
    
    def send_command(self, command):
        """Send a command to the NFC reader"""
        try:
            # Write command to bulk out endpoint
            bytes_written = self.dev.write(self.endpoint_out, command)
            print(f"Sent {bytes_written} bytes: {command.hex()}")
            
            # Read response from bulk in endpoint
            response = self.dev.read(self.endpoint_in, 1024, timeout=5000)
            response_bytes = bytes(response)  # Convert array to bytes
            print(f"Received {len(response_bytes)} bytes: {response_bytes.hex()}")
            return response_bytes
            
        except usb.core.USBTimeoutError:
            print("Timeout waiting for response")
            return None
        except usb.core.USBError as e:
            print(f"USB Error during communication: {e}")
            return None
    
    def wait_for_card_and_activate(self):
        """Wait for card and activate it - force proceed even with errors"""
        print("Waiting for card... Place your card on the reader.")
        print("Press Ctrl+C to cancel")
        
        # Poll for card
        poll_count = 0
        while True:
            poll_count += 1
            if poll_count % 10 == 1:
                print(f"Polling for card... (attempt {poll_count})")
            
            status_response = self.get_slot_status()
            if status_response and self.parse_slot_status(status_response) == "card_present":
                print("Card detected! Attempting activation...")
                break
            
            time.sleep(0.5)
        
        # Try power on with different voltages
        power_levels = [(0x00, "Auto"), (0x01, "5V"), (0x02, "3V"), (0x03, "1.8V")]
        
        atr_data = None
        for power_level, power_name in power_levels:
            print(f"Trying power level: {power_name}")
            
            power_on_cmd = bytes([
                0x62, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, power_level, 0x00, 0x00
            ])
            
            response = self.send_command(power_on_cmd)
            if response and len(response) >= 10:
                length = struct.unpack('<I', response[1:5])[0]
                status = response[7]
                
                print(f"Power-on response - Status: {hex(status)}, Length: {length}")
                
                if length > 0:
                    atr_data = response[10:10+length]
                    print(f"ATR received: {atr_data.hex()}")
                    # Proceed regardless of status - we got ATR data
                    break
            
            time.sleep(0.2)
        
        if atr_data:
            print(f"✓ Card activated with ATR: {atr_data.hex()}")
            return True
        else:
            print("✗ Could not activate card")
            # Force proceed anyway for testing
            print("⚠ Proceeding anyway to test communication...")
            return True
    
    def get_slot_status(self):
        """Get the status of the card slot"""
        status_cmd = bytes([0x65, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00])
        return self.send_command(status_cmd)
    
    def parse_slot_status(self, response):
        """Parse slot status response"""
        if len(response) >= 8:
            status = response[7]
            return "card_present" if status == 0x00 else "card_not_present"
        return "unknown"
    
    def send_apdu(self, apdu_bytes):
        apdu = bytes(apdu_bytes)
        print(f"Sending APDU: {apdu.hex()}")
        cmd = bytes([0x6F]) + struct.pack('<I', len(apdu)) + bytes([0x00, 0x02, 0x00, 0x00, 0x00]) + apdu
        response = self.send_command(cmd)
        if response:
            print(f"Raw response: {response.hex()}")
            if len(response) > 10:
                data_length = struct.unpack('<I', response[1:5])[0]
                ccid_status = response[7]
                print(f"CCID Status: {hex(ccid_status)}, Data Length: {data_length}")
                apdu_response = response[10:10+data_length]
                print(f"APDU Response: {apdu_response.hex()}")
                return apdu_response
            else:
                print(f"Invalid response length: {len(response)}")
        else:
            print("No response received")
        return None
    
    def parse_tlv(self, data, offset=0):
        """Parse TLV (Tag-Length-Value) data structure with enhanced error handling"""
        tlv_data = {}
        i = offset
        
        while i < len(data):
            try:
                if i >= len(data):
                    break
                    
                # Parse tag (support multi-byte tags)
                tag = data[i]
                i += 1
                
                if tag & 0x1F == 0x1F:  # Multi-byte tag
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
                    print(f"TLV parsing error: incomplete tag at offset {i}")
                    break
                
                # Parse length
                length = data[i]
                i += 1
                
                if length & 0x80:  # Long form length
                    num_length_bytes = length & 0x7F
                    if num_length_bytes == 0 or i + num_length_bytes > len(data):
                        print(f"TLV parsing error: invalid length at offset {i}")
                        break
                    length = 0
                    for _ in range(num_length_bytes):
                        length = (length << 8) | data[i]
                        i += 1
                
                if i + length > len(data):
                    print(f"TLV parsing error: length {length} exceeds data at offset {i}")
                    break
                
                # Extract value
                value = data[i:i+length]
                tlv_data[tag] = value
                i += length
                
                # Recursively parse constructed tags
                if tag in [0x6F, 0xA5, 0x70, 0x77, 0xBF0C]:
                    nested_tlv = self.parse_tlv(value)
                    tlv_data.update(nested_tlv)
                    
            except Exception as e:
                print(f"TLV parsing error at offset {i}: {e}")
                break
        
        return tlv_data

    def simulate_amex_transaction(self):
        """Try to simulate a transaction to trigger data exposure"""
        print("Attempting AMEX transaction simulation...")
        
        # Try to select the AMEX AID again
        select_amex = [0x00, 0xA4, 0x04, 0x00, 0x07] + list(bytes.fromhex('A00000002501'))
        self.send_apdu(select_amex)
        
        # Try to get processing options with PDOL
        gpo = [0x80, 0xA8, 0x00, 0x00, 0x02, 0x83, 0x00]
        self.send_apdu(gpo)
        
        # Try to read records with different SFI values
        for sfi in range(1, 10):
            for rec in range(1, 4):
                cmd = [0x00, 0xB2, rec, (sfi << 3) | 4, 0x00]
                self.send_apdu(cmd)

    def handle_amex_errors(self, sw1, sw2):
        """Special handling for AMEX error responses"""
        if sw1 == 0x69 and sw2 == 0x85:
            print("AMEX security condition not satisfied - authentication required")
        elif sw1 == 0x6A and sw2 == 0x86:
            print("AMEX invalid P1/P2 parameters - try different values")
        elif sw1 == 0x6D and sw2 == 0x00:
            print("AMEX instruction not supported - try different command class")
    def test_card_communication(self):
        """Test basic card communication"""
        print("\n=== Testing Card Communication ===")
        
        # Clear previous card data
        self.card_data = {
            'pan': None,
            'cardholder_name': None,
            'expiry_date': None,
            'card_type': None,
            'is_debit': False,
            'is_credit': False,
            'application_label': None
        }
        
        # Test 1: Simple SELECT command
        print("\n1. Testing basic SELECT command...")
        response = self.send_apdu([0x00, 0xA4, 0x04, 0x00, 0x00])
        if response:
            self.analyze_response("Basic SELECT", response)
        
        # Test 2: Try to select Payment System Environment (PSE)
        print("\n2. Testing Payment System Environment (PSE)...")
        pse_name = "1PAY.SYS.DDF01"
        pse_bytes = pse_name.encode('ascii')
        select_pse = [0x00, 0xA4, 0x04, 0x00, len(pse_bytes)] + list(pse_bytes)
        response = self.send_apdu(select_pse)
        if response:
            self.analyze_response("PSE SELECT", response)
            
        # Test 3: Try common EMV AIDs
        print("\n3. Testing EMV Application IDs...")
        emv_aids = [
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03, 0x10, 0x10]), "Visa"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04, 0x10, 0x10]), "MasterCard"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25, 0x01]), "American Express"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25, 0x01, 0x04, 0x00]), "American Express v2"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25, 0x01, 0x05, 0x00]), "American Express v3"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25, 0x10, 0x10]), "American Express v4"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25]), "American Express (short)"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03, 0x20, 0x10]), "Visa Debit"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04, 0x30, 0x60]), "MasterCard Maestro"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03]), "Visa (generic)"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04]), "MasterCard (generic)"),
            
        ]
        
        successful_apps = []
        
        for aid, card_type in emv_aids:
            print(f"\nTrying {card_type}: {aid.hex()}")
            select_aid = [0x00, 0xA4, 0x04, 0x00, len(aid)] + list(aid)
            response = self.send_apdu(select_aid)
            
            if response:
                success = self.analyze_response(f"{card_type} SELECT", response)
                if success:
                    successful_apps.append(card_type)
                    self.card_data['card_type'] = card_type
                    self.read_application_data(card_type)
        
        if "american express" in self.card_data.get('card_type', '').lower():
            self.simulate_amex_transaction()
            self.try_amex_alternative_data()

        if successful_apps:
            print(f"\n✓ Successfully found: {', '.join(successful_apps)}")
            self.print_extracted_card_info()
        else:
            print("\n⚠ No EMV applications found - might be magnetic stripe only")

    def try_amex_alternative_data(self):
        """Attempt alternative data extraction methods for American Express cards"""
        print("  🔍 Attempting alternative AMEX data extraction...")
        
        get_data_commands = [
            ([0x00, 0xCA, 0x5F, 0x20, 0x00], "Get Cardholder Name (5F20) - Alternative"),
            ([0x00, 0xCA, 0x9F, 0x0B, 0x00], "Get Extended Name (9F0B) - Alternative"),
            ([0x00, 0xCA, 0x9F, 0x12, 0x00], "Get Preferred Name (9F12) - Alternative"),
            ([0x00, 0xCA, 0x9F, 0x1F, 0x00], "Get Track 1 Data (9F1F) - Alternative"),
        ]
        
        for cmd, desc in get_data_commands:
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(f"  {desc}", response)
                if not success and response[-2:] == bytes([0x69, 0x85]):
                    print("  Authentication required, attempting AMEX authentication...")
                    if self.try_amex_authentication():
                        response = self.send_apdu(cmd)
                        if response:
                            self.analyze_response(f"  {desc} (post-auth)", response)
                time.sleep(0.1)
        
        # Try limited set of AMEX-specific record patterns
        amex_record_patterns = [
            (1, 2),  # SFI 2, Record 1 (known to work)
            (2, 2),  # SFI 2, Record 2
            (1, 3),  # SFI 3, Record 1
            (2, 3),  # SFI 3, Record 2
        ]
        
        print("  📖 Trying alternative AMEX record patterns for name...")
        for record_num, sfi in amex_record_patterns:
            p2 = (sfi << 3) | 0x04
            cmd = [0x00, 0xB2, record_num, p2, 0x00]
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(f"  Read Record {record_num}, SFI {sfi}", response)
                if not success and response[-2:] == bytes([0x69, 0x85]):
                    print(f"  Authentication required for Record {record_num}, SFI {sfi}, attempting AMEX authentication...")
                    if self.try_amex_authentication():
                        response = self.send_apdu(cmd)
                        if response:
                            self.analyze_response(f"  Read Record {record_num}, SFI {sfi} (post-auth)", response)
                time.sleep(0.1)

    def try_amex_authentication(self):
        """Attempt AMEX-specific authentication"""
        print("  🔐 Trying AMEX authentication...")
        
        challenges = [
            bytes([0x00]*8),  # Null challenge
            bytes([0x12, 0x34, 0x56, 0x78, 0x90, 0xAB, 0xCD, 0xEF]),  # Test pattern
            bytes([0x01, 0x23, 0x45, 0x67, 0x89, 0xAB, 0xCD, 0xEF]),  # Alternate pattern
        ]
        
        auth_commands = [
            ([0x00, 0x88, 0x00, 0x00, 0x08] + list(challenge), f"Internal Auth - Challenge {challenge.hex()}") for challenge in challenges
        ] + [
            ([0x84, 0x88, 0x00, 0x00, 0x08] + list(challenges[0]), "Internal Auth - AMEX Class 84"),
            ([0x00, 0x2A, 0x8E, 0x80, 0x08] + list(challenges[0]), "Compute Checksum - Basic"),
            ([0x84, 0x2A, 0x8E, 0x80, 0x08] + list(challenges[0]), "Compute Checksum - AMEX Class 84"),
        ]
        
        for cmd, desc in auth_commands:
            print(f"  Attempting {desc}...")
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(f"  {desc}", response)
                if success:
                    print("  Authentication successful, retrying data extraction...")
                    self.read_application_data("American Express")
                    return True
                else:
                    print(f"  {desc} failed with status: {response[-2:].hex()}")
        print("  ✗ AMEX authentication failed, protected data may be inaccessible")
        return False

    def analyze_response(self, command_name, response):
        """Analyze APDU response"""
        if len(response) < 2:
            print(f"  ✗ {command_name}: Invalid response (length {len(response)})")
            return False
        
        status_word = response[-2:]
        data = response[:-2] if len(response) > 2 else b''
        
        sw1, sw2 = status_word[0], status_word[1]
        print(f"  Status Word: {status_word.hex()} ", end="")
        
        if status_word == bytes([0x90, 0x00]):
            print("(SUCCESS)")
            if data:
                print(f"  Data ({len(data)} bytes): {data.hex()}")
                self.parse_emv_response_data(data)
            return True
        elif sw1 == 0x61:
            print(f"(SUCCESS - {sw2} bytes available)")
            if data:
                print(f"  Data ({len(data)} bytes): {data.hex()}")
                self.parse_emv_response_data(data)
            get_response = self.send_apdu([0x00, 0xC0, 0x00, 0x00, sw2])
            if get_response:
                print(f"  Additional data: {get_response.hex()}")
                self.parse_emv_response_data(get_response[:-2])
            return True
        elif status_word == bytes([0x6A, 0x82]):
            print("(File not found)")
        elif status_word == bytes([0x6D, 0x00]):
            print("(Instruction not supported)")
        elif status_word == bytes([0x6E, 0x00]):
            print("(Class not supported)")
        elif status_word == bytes([0x69, 0x85]):
            print("(Security condition not satisfied)")
            if "american express" in self.card_data.get('card_type', '').lower():
                self.handle_amex_errors(sw1, sw2)
        else:
            print(f"(Error: SW1={hex(sw1)}, SW2={hex(sw2)})")
        
        if data:
            print(f"  Partial data ({len(data)} bytes): {data.hex()}")
        return False
    
    def parse_emv_response_data(self, data):
        """Parse EMV response data using proper TLV parsing"""
        if len(data) < 2:
            return
        
        try:
            tlv_data = self.parse_tlv(data)
            
            for tag, value in tlv_data.items():
                self.interpret_emv_tag(tag, value)
                
        except Exception as e:
            print(f"  Error parsing TLV data: {e}")
    
    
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
            0x9F12: "Application Preferred Name",
            0x9F1F: "Track 1 Discretionary Data",
            0x9F6E: "AMEX Card Data Block",
            0x9F7C: "AMEX Customer Data",
        }
        
        tag_name = tag_meanings.get(tag, f"Unknown Tag {hex(tag)}")
        
        if tag == 0x50:  # Application Label
            try:
                label = value.decode('ascii', errors='ignore').strip()
                print(f"    {tag_name}: '{label}'")
                self.card_data['application_label'] = label
                
                # Check for cardholder name in application label
                if '/' in label and not self.card_data.get('cardholder_name'):
                    parts = label.split('/')
                    potential_name = parts[-1].strip()
                    if (potential_name and 
                        len(potential_name) > 2 and
                        any(c.isalpha() for c in potential_name) and
                        potential_name.upper() not in ['DEBIT', 'CREDIT', 'VISA', 'MASTERCARD', 'AMERICAN EXPRESS']):
                        self.card_data['cardholder_name'] = potential_name
                        print(f"    Extracted name from label: '{potential_name}'")
                
                # Determine card type
                label_lower = label.lower()
                if 'debit' in label_lower or 'maestro' in label_lower:
                    self.card_data['is_debit'] = True
                elif ('credit' in label_lower or 
                    'visa' in label_lower or 
                    'mastercard' in label_lower or 
                    'express' in label_lower or 
                    'american express' in label_lower):
                    self.card_data['is_credit'] = True
            except:
                print(f"    {tag_name}: {value.hex()} (decoding failed)")
        
        elif tag in [0x5F20, 0x9F0B, 0x9F12]:  # Cardholder Name, Extended Name, Preferred Name
            try:
                name = value.decode('ascii', errors='ignore').strip()
                name = ' '.join(name.split())
                name = ''.join(c for c in name if c.isprintable() and c not in '%^=/')
                if (name and 
                    len(name) > 2 and 
                    any(c.isalpha() for c in name)):
                    if name.upper() in ['CARDHOLDER', 'AMERICAN EXPRESS', 'VALUED CUSTOMER']:
                        print(f"    {tag_name}: '{name}' (generic)")
                        if not self.card_data.get('cardholder_name'):
                            self.card_data['cardholder_name'] = name
                            print(f"    Using generic name as cardholder name: '{name}'")
                    else:
                        print(f"    {tag_name}: '{name}'")
                        self.card_data['cardholder_name'] = name
                else:
                    print(f"    {tag_name}: '{name}' (invalid or empty)")
            except:
                print(f"    {tag_name}: {value.hex()} (decoding failed)")
        
        elif tag == 0x5A:  # PAN
            pan = self.format_pan(value)
            print(f"    {tag_name}: {pan}")
            self.card_data['pan'] = pan
        
        elif tag == 0x5F24:  # Expiry Date
            if len(value) >= 2:
                try:
                    year = int(f"{value[0]:02x}")
                    month = int(f"{value[1]:02x}")
                    if 1 <= month <= 12 and 0 <= year <= 99:
                        exp_date = f"{month:02d}/{year:02d}"
                        print(f"    {tag_name}: {exp_date}")
                        self.card_data['expiry_date'] = exp_date
                    else:
                        print(f"    {tag_name}: {value.hex()} (invalid date)")
                except:
                    print(f"    {tag_name}: {value.hex()} (decoding failed)")
            else:
                print(f"    {tag_name}: {value.hex()} (invalid length)")
        
        elif tag == 0x5F30:  # Service Code
            try:
                service_code = int(value.hex())
                print(f"    {tag_name}: {service_code}")
                if service_code // 100 in [1, 2]:
                    self.card_data['is_credit'] = True
                elif service_code // 100 in [5, 6]:
                    self.card_data['is_debit'] = True
            except:
                print(f"    {tag_name}: {value.hex()} (decoding failed)")
        
        elif tag == 0x57:  # Track 2 Equivalent Data
            track2_data = self.parse_track2_data(value)
            if not track2_data and self.card_data.get('card_type', '').lower().startswith('american express'):
                track2_data = self.parse_amex_track2(value)
            if track2_data:
                if track2_data.get('pan') and not self.card_data['pan']:
                    self.card_data['pan'] = self.format_pan_string(track2_data['pan'])
                    print(f"    Track 2 PAN: {self.card_data['pan']}")
                if track2_data.get('expiry') and not self.card_data['expiry_date']:
                    self.card_data['expiry_date'] = track2_data['expiry']
                    print(f"    Track 2 Expiry: {self.card_data['expiry_date']}")
                if 'service_code' in track2_data:
                    service_code = track2_data['service_code']
                    print(f"    Track 2 Service Code: {service_code}")
                    if service_code // 100 in [1, 2]:
                        self.card_data['is_credit'] = True
                    elif service_code // 100 in [5, 6]:
                        self.card_data['is_debit'] = True
            print(f"    {tag_name}: {value.hex()}")
        
        elif tag == 0x9F1F:  # Track 1 Discretionary Data
            print(f"    {tag_name}: {value.hex()}")
            try:
                track1_str = value.decode('ascii', errors='ignore')
                if '^' in track1_str and not self.card_data.get('cardholder_name'):
                    parts = track1_str.split('^')
                    if len(parts) >= 2:
                        name = parts[1].strip()
                        name = ' '.join(name.split())
                        name = ''.join(c for c in name if c.isprintable() and c not in '%^=/')
                        if (name and 
                            len(name) > 2 and 
                            any(c.isalpha() for c in name)):
                            if name.upper() in ['CARDHOLDER', 'AMERICAN EXPRESS', 'VALUED CUSTOMER']:
                                print(f"    Track 1 Name: '{name}' (generic)")
                                if not self.card_data.get('cardholder_name'):
                                    self.card_data['cardholder_name'] = name
                                    print(f"    Using generic Track 1 name as cardholder name: '{name}'")
                            else:
                                self.card_data['cardholder_name'] = name
                                print(f"    Extracted cardholder name from Track 1: '{name}'")
            except:
                print(f"    {tag_name}: {value.hex()} (decoding failed)")
        
        elif tag in [0x9F6E, 0x9F7C]:  # AMEX proprietary tags
            print(f"    {tag_name}: {value.hex()}")
            try:
                potential_data = value.decode('ascii', errors='ignore').strip()
                potential_data = ' '.join(potential_data.split())
                if (potential_data and 
                    len(potential_data) > 3 and 
                    any(c.isalpha() for c in potential_data)):
                    if potential_data.upper() in ['AMERICAN EXPRESS', 'CARDHOLDER', 'VALUED CUSTOMER']:
                        print(f"    Potential name in {tag_name}: '{potential_data}' (generic)")
                        if not self.card_data.get('cardholder_name'):
                            self.card_data['cardholder_name'] = potential_data
                            print(f"    Using generic name from {tag_name} as cardholder name: '{potential_data}'")
                    else:
                        print(f"    Potential name in {tag_name}: '{potential_data}'")
                        self.card_data['cardholder_name'] = potential_data
                        print(f"    ✓ Using as cardholder name")
            except:
                print(f"    {tag_name}: {value.hex()} (decoding failed)")
        else:
            if len(value) < 32:
                print(f"    {tag_name}: {value.hex()}")

    def force_amex_data_extraction(self):
        """Force attempt to extract AMEX data using all possible methods"""
        print("  🔍 Force extracting AMEX data...")
        
        # Try every possible GET DATA combination for common tags
        important_tags = [0x5A, 0x5F20, 0x5F24, 0x57, 0x9F0B, 0x42]
        
        for tag in important_tags:
            # Try different ways to request the same tag
            variants = [
                [0x00, 0xCA, (tag >> 8) & 0xFF, tag & 0xFF],
                [0x80, 0xCA, (tag >> 8) & 0xFF, tag & 0xFF], 
                [0x00, 0xCA, (tag >> 8) & 0xFF, tag & 0xFF, 0x00],
                [0x80, 0xCA, (tag >> 8) & 0xFF, tag & 0xFF, 0x00],
            ]
            
            for variant in variants:
                if len(variant) == 4 and tag > 0xFF:
                    continue  # Skip single byte commands for multi-byte tags
                
                response = self.send_apdu(variant)
                if response:
                    self.analyze_response(f"    Force GET DATA {hex(tag)}", response)

    def format_pan(self, data):
        """Format PAN (Primary Account Number) with masking"""
        pan_str = ""
        for byte in data:
            high_nibble = (byte >> 4) & 0x0F
            low_nibble = byte & 0x0F
            
            if high_nibble < 10:
                pan_str += str(high_nibble)
            if low_nibble < 10 and low_nibble != 0x0F:
                pan_str += str(low_nibble)
        
        # Mask for security (show first 4 and last 4)
        if len(pan_str) >= 8:
            masked = f"{pan_str[:4]}****{pan_str[-4:]}"
        else:
            masked = pan_str[:4] + "****"
            
        return masked  # ADD THIS LINE - was missing!
            
    def parse_track2_data(self, data):
        """Parse Track 2 equivalent data to extract PAN and expiry"""
        try:
            # Track 2 format: PAN=expiry_date=service_code=discretionary_data
            # Encoded in BCD, separator is 'D' (0xD)
            hex_str = data.hex().upper()
            
            if 'D' in hex_str:
                parts = hex_str.split('D')
                if len(parts) >= 2:
                    pan = parts[0]
                    rest = parts[1]
                    
                    if len(rest) >= 4:
                        expiry_raw = rest[:4]  # YYMM
                        year = int(expiry_raw[:2])
                        month = int(expiry_raw[2:4])
                        expiry = f"{month:02d}/{year:02d}"
                        
                        return {
                            'pan': pan,
                            'expiry': expiry
                        }
        except:
            pass
        return None
    
    def format_pan_string(self, pan_string):
        """Format PAN string with masking"""
        # Remove any non-digit characters and pad with 'F'
        clean_pan = ''.join(c for c in pan_string if c.isdigit())
        
        # Mask for security (show first 4 and last 4)
        if len(clean_pan) >= 8:
            return f"{clean_pan[:4]}****{clean_pan[-4:]}"
        else:
            return clean_pan[:4] + "****"
    
    def read_application_data(self, card_type):
        """Read additional data from selected application"""
        print(f"  📖 Reading {card_type} application data...")
        
        get_data_commands = [
            ([0x00, 0xCA, 0x5A, 0x00, 0x00], "Get PAN (5A)"),
            ([0x00, 0xCA, 0x5F, 0x20, 0x00], "Get Cardholder Name (5F20)"),
            ([0x00, 0xCA, 0x5F, 0x24, 0x00], "Get Expiry Date (5F24)"),
            ([0x00, 0xCA, 0x57, 0x00, 0x00], "Get Track 2 Equivalent (57)"),
            ([0x00, 0xCA, 0x5F, 0x30, 0x00], "Get Service Code (5F30)"),
            ([0x00, 0xCA, 0x9F, 0x0B, 0x00], "Get Extended Name (9F0B)"),
            ([0x00, 0xCA, 0x9F, 0x12, 0x00], "Get Preferred Name (9F12)"),
            ([0x00, 0xCA, 0x9F, 0x1F, 0x00], "Get Track 1 Data (9F1F)"),
        ]
        
        for cmd, desc in get_data_commands:
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(f"  {desc}", response)
                if not success and response[-2:] == bytes([0x69, 0x85]) and "american express" in card_type.lower():
                    print("  Authentication required, attempting AMEX authentication...")
                    if self.try_amex_authentication():
                        response = self.send_apdu(cmd)
                        if response:
                            self.analyze_response(f"  {desc} (post-auth)", response)
                time.sleep(0.1)
        
        print("  📖 Trying GET PROCESSING OPTIONS variants...")
        gpo_commands = [
            ([0x80, 0xA8, 0x00, 0x00, 0x02, 0x83, 0x00], "GPO - Basic"),
            ([0x80, 0xA8, 0x00, 0x00, 0x04, 0x83, 0x02, 0x00, 0x00], "GPO - Extended"),
            ([0x80, 0xA8, 0x00, 0x00, 0x00], "GPO - No data"),
        ]
        
        afl_data = None
        for cmd, desc in gpo_commands:
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(f"  {desc}", response)
                if success and response and len(response) > 2:
                    data = response[:-2]
                    if len(data) > 2:
                        afl_data = self.extract_afl(data)
                        if afl_data:
                            break
        
        # Prioritize known successful record for AMEX
        if "american express" in card_type.lower():
            print("  📖 Trying known AMEX record for name...")
            cmd = [0x00, 0xB2, 0x01, 0x0C, 0x00]  # SFI 2, Record 1
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response("  Read Record SFI 2, Record 1", response)
                if not success and response[-2:] == bytes([0x69, 0x85]):
                    print("  Authentication required for SFI 2, Record 1, attempting AMEX authentication...")
                    if self.try_amex_authentication():
                        response = self.send_apdu(cmd)
                        if response:
                            self.analyze_response("  Read Record SFI 2, Record 1 (post-auth)", response)
        
        self.read_emv_records(afl_data)
        
        if "american express" in card_type.lower():
            self.try_amex_specific_commands()
            self.try_amex_alternative_data()
        
        # Final attempt to find name if still missing
        if not self.card_data.get('cardholder_name') and "american express" in card_type.lower():
            print("  🔍 Final attempt to find AMEX cardholder name...")
            name_commands = [
                ([0x00, 0xCA, 0x5F, 0x20, 0x00], "Get Cardholder Name (5F20)"),
                ([0x00, 0xCA, 0x9F, 0x0B, 0x00], "Get Extended Name (9F0B)"),
                ([0x00, 0xCA, 0x9F, 0x12, 0x00], "Get Preferred Name (9F12)"),
            ]
            for cmd, desc in name_commands:
                response = self.send_apdu(cmd)
                if response:
                    self.analyze_response(f"  {desc}", response)
                    time.sleep(0.1)

    def extract_afl(self, data):
        """Extract Application File Locator from GPO response"""
        try:
            # AFL is usually in format 80 and contains file references
            if data[0] == 0x80:  # Format 1
                if len(data) > 2:
                    afl_length = data[1]
                    if len(data) >= 2 + afl_length:
                        return data[2:2+afl_length]
            elif data[0] == 0x77:  # Format 2 (TLV)
                tlv_data = self.parse_tlv(data)
                return tlv_data.get(0x94)  # AFL tag
        except:
            pass
        return None
    
    def read_emv_records(self, afl_data):
        """Read EMV records using AFL or common patterns"""
        print("  📖 Reading EMV application records...")
        
        records_to_try = []
        
        # Parse AFL data if available
        if afl_data and len(afl_data) >= 4:
            print(f"  Using AFL data: {afl_data.hex()}")
            i = 0
            while i + 3 < len(afl_data):
                sfi = (afl_data[i] >> 3) & 0x1F
                start_record = afl_data[i + 1]
                end_record = afl_data[i + 2]
                for record_num in range(start_record, end_record + 1):
                    records_to_try.append((record_num, sfi))
                i += 4
        else:
            # Try common and AMEX-specific patterns
            print("  No AFL data, trying common and AMEX-specific record patterns...")
            records_to_try = [
                (1, 1), (2, 1), (3, 1),  # SFI 1
                (1, 2), (2, 2), (3, 2),  # SFI 2
                (1, 3), (2, 3), (3, 3),  # SFI 3
                (1, 4), (2, 4), (3, 4),  # SFI 4
                (1, 5), (2, 5), (3, 5),  # SFI 5
            ]
        
        # Try reading records
        for record_num, sfi in records_to_try:
            p2 = (sfi << 3) | 0x04
            cmd = [0x00, 0xB2, record_num, p2, 0x00]
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(f"  Read Record {record_num}, SFI {sfi}", response)
                if success:
                    time.sleep(0.1)
        
        # If no success, try AMEX-specific P2 values directly
        if not (self.card_data['pan'] and self.card_data['expiry_date'] and self.card_data['cardholder_name']):
            print("  📖 Trying AMEX-specific direct P2 values...")
            direct_p2_patterns = [
                (1, 0x1C), (2, 0x1C), (3, 0x1C),  # P2 = 0x1C (SFI 3)
                (1, 0x24), (2, 0x24), (3, 0x24),  # P2 = 0x24 (SFI 4)
                (1, 0x2C), (2, 0x2C), (3, 0x2C),  # P2 = 0x2C (SFI 5)
            ]
            for record_num, p2 in direct_p2_patterns:
                cmd = [0x00, 0xB2, record_num, p2, 0x00]
                response = self.send_apdu(cmd)
                if response:
                    success = self.analyze_response(f"  Read Record {record_num}, P2 {hex(p2)}", response)
                    if success:
                        time.sleep(0.1)
    
    def try_amex_specific_commands(self):
        """Try American Express specific commands with enhanced data extraction"""
        print("  📖 Enhanced American Express data extraction...")
        
        commands = [
            # Standard EMV tags with AMEX-specific variations
            ([0x00, 0xCA, 0x5A, 0x00, 0x00], "Get PAN (5A)"),
            ([0x00, 0xCA, 0x5F, 0x20, 0x00], "Get Cardholder Name (5F20)"),
            ([0x00, 0xCA, 0x5F, 0x24, 0x00], "Get Expiry Date (5F24)"),
            ([0x00, 0xCA, 0x57, 0x00, 0x00], "Get Track 2 Equivalent (57)"),
            ([0x00, 0xCA, 0x9F, 0x0B, 0x00], "Get Extended Name (9F0B)"),
            ([0x00, 0xCA, 0x9F, 0x12, 0x00], "Get Preferred Name (9F12)"),
            ([0x00, 0xCA, 0x9F, 0x1F, 0x00], "Get Track 1 Data (9F1F)"),
            
            # AMEX proprietary commands
            ([0x80, 0xCA, 0x9F, 0x6E, 0x00], "Get Card Data Block (9F6E)"),
            ([0x80, 0xCA, 0x9F, 0x7C, 0x00], "Get Customer Data (9F7C)"),
            ([0x84, 0xCA, 0x5F, 0x20, 0x00], "Get Name - AMEX Class 84"),
            ([0x84, 0xCA, 0x5A, 0x00, 0x00], "Get PAN - AMEX Class 84"),
            ([0x84, 0xCA, 0x5F, 0x24, 0x00], "Get Expiry - AMEX Class 84"),
            
            # AMEX record reading with specific SFI values
            ([0x00, 0xB2, 0x01, 0x1C, 0x00], "Read Record - SFI 3, Rec 1"),
            ([0x00, 0xB2, 0x02, 0x1C, 0x00], "Read Record - SFI 3, Rec 2"),
            ([0x00, 0xB2, 0x01, 0x24, 0x00], "Read Record - SFI 4, Rec 1"),
            ([0x00, 0xB2, 0x02, 0x24, 0x00], "Read Record - SFI 4, Rec 2"),
            
            # AMEX authentication commands
            ([0x00, 0x88, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], "Internal Auth - Zero challenge"),
            ([0x80, 0x2A, 0x8E, 0x80, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00], "Compute Checksum"),
        ]
        
        for cmd, desc in commands:
            response = self.send_apdu(cmd)
            if response:
                success = self.analyze_response(desc, response)
                if success:
                    time.sleep(0.1)  # Small delay to avoid overwhelming the card
                    
    def parse_amex_track2(self, data):
        """Special parsing for AMEX Track 2 data"""
        try:
            hex_str = data.hex().upper()
            
            for sep in ['D', 'F', 'E', '=', '3D', '3F', '3E']:
                if sep in hex_str:
                    parts = hex_str.split(sep)
                    if len(parts) >= 2:
                        pan = parts[0]
                        rest = parts[1]
                        if len(pan) >= 10:  # AMEX PANs are typically 15 digits
                            if len(rest) >= 4:
                                expiry_raw = rest[:4]
                                try:
                                    year = int(expiry_raw[:2])
                                    month = int(expiry_raw[2:4])
                                    if 1 <= month <= 12 and 0 <= year <= 99:
                                        return {
                                            'pan': پن,
                                            'expiry': f"{month:02d}/{year:02d}"
                                        }
                                except ValueError:
                                    pass
                            return {'pan': pan}
            
            # Try raw BCD parsing
            if len(hex_str) >= 16:
                pan = hex_str[:15]
                if len(hex_str) >= 19:
                    expiry_raw = hex_str[15:19]
                    try:
                        year = int(expiry_raw[:2])
                        month = int(expiry_raw[2:4])
                        if 1 <= month <= 12 and 0 <= year <= 99:
                            return {
                                'pan': pan,
                                'expiry': f"{month:02d}/{year:02d}"
                            }
                    except ValueError:
                        pass
                return {'pan': pan}
        except Exception as e:
            print(f"Error parsing AMEX Track 2: {e}")
        return None

    def print_extracted_card_info(self):
        """Print the extracted card information in a formatted way"""
        print("\n" + "="*60)
        print("🎯 EXTRACTED CARD INFORMATION")
        print("="*60)
        
        print(f"Card Type: {self.card_data['card_type'] or 'Unknown'}")
        print(f"Application Label: {self.card_data['application_label'] or 'Not found'}")
        
        card_category = []
        if self.card_data['is_debit']:
            card_category.append("DEBIT")
        if self.card_data['is_credit']:
            card_category.append("CREDIT")
        if not card_category:
            card_category.append("Unknown")
            
        print(f"Card Category: {' / '.join(card_category)}")
        print(f"Cardholder Name: {self.card_data['cardholder_name'] or 'Not found'}")
        print(f"Card Number (Masked): {self.card_data['pan'] or 'Not found'}")
        print(f"Expiry Date: {self.card_data['expiry_date'] or 'Not found'}")
        
        print("="*60)
    
    def disconnect(self):
        """Disconnect from the device"""
        if self.dev:
            try:
                usb.util.release_interface(self.dev, self.interface)
                print("Device disconnected")
            except:
                pass

def main():
    reader = NFCCardReader()
    
    if not reader.connect():
        return
    
    try:
        # Wait for card and activate (force proceed)
        if reader.wait_for_card_and_activate():
            print("\n" + "="*50)
            print("🎉 Proceeding to read card data...")
            print("="*50)
            reader.test_card_communication()
        else:
            print("Could not establish basic communication")
    
    except KeyboardInterrupt:
        print("\nOperation cancelled by user")
    
    finally:
        reader.disconnect()

if __name__ == "__main__":
    main()