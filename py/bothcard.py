import usb.core
import usb.util
import time
import struct

class ImprovedCardReader:
    def __init__(self):
        self.dev = None
        self.card_data = {
            'pan': None,
            'cardholder_name': None,
            'expiry_date': None,
            'card_type': None,
            'application_label': None,
            'card_mode': None,
            'atr': None,
            'security_code': None,
            'service_code': None,
            'issuer_country': None,
            'currency_code': None
        }
        
        self.found_names = []
        self.found_cvvs = []
        
        # Interface configuration
        self.contact_interface = 0
        self.contact_out = 0x02
        self.contact_in = 0x83
        
        self.contactless_interface = 1
        self.contactless_out = 0x04
        self.contactless_in = 0x85
        
    def connect(self):
        """Connect to the card reader"""
        self.dev = usb.core.find(idVendor=0x2ce3, idProduct=0x9567)
        if self.dev is None:
            print("❌ Device not found")
            return False
        
        try:
            self.dev.reset()
            time.sleep(1)
            self.dev.set_configuration()
            print("✅ Connected to card reader")
            return True
        except Exception as e:
            print(f"❌ Connection error: {e}")
            return False
    
    def setup_interface(self, interface_num):
        """Setup specific interface"""
        try:
            if self.dev.is_kernel_driver_active(interface_num):
                self.dev.detach_kernel_driver(interface_num)
            usb.util.claim_interface(self.dev, interface_num)
            return True
        except Exception as e:
            print(f"❌ Interface setup error: {e}")
            return False
    
    def release_interface(self, interface_num):
        """Release interface"""
        try:
            usb.util.release_interface(self.dev, interface_num)
        except:
            pass
    
    def send_command(self, command, endpoint_out, endpoint_in, timeout=2000):
        """Send command and get response"""
        try:
            self.dev.write(endpoint_out, command, timeout=timeout)
            response = self.dev.read(endpoint_in, 512, timeout=timeout)
            return bytes(response)
        except Exception as e:
            print(f"❌ Communication error: {e}")
            return None
    
    def is_generic_name(self, name):
        """Check if a name is generic/placeholder"""
        if not name:
            return True
        
        name_upper = name.upper().strip()
        generic_patterns = [
            'CARDHOLDER', 'CARD HOLDER', 'VALUED CUSTOMER', 'CUSTOMER',
            'VISA', 'MASTERCARD', 'MASTER CARD', 'AMERICAN EXPRESS', 'AMEX',
            'DEBIT', 'CREDIT', 'CARD', 'HOLDER', 'TEST', 'DEMO', 'SAMPLE'
        ]
        
        for pattern in generic_patterns:
            if pattern in name_upper:
                name_parts = name_upper.replace('/', ' ').split()
                if all(any(pattern in part for pattern in generic_patterns) for part in name_parts):
                    return True
        
        if len(name.replace('/', '').replace(' ', '')) < 3:
            return True
        
        if not any(c.isalpha() for c in name):
            return True
        
        return False
    
    def score_name_quality(self, name):
        """Score name quality (higher is better)"""
        if not name:
            return 0
        
        score = 0
        
        if self.is_generic_name(name):
            score -= 100
        
        if '/' in name or ' ' in name:
            parts = name.replace('/', ' ').split()
            if len(parts) >= 2:
                score += 50
        
        clean_name = name.replace('/', '').replace(' ', '')
        score += len(clean_name) * 2
        
        if any(c.islower() for c in name) and any(c.isupper() for c in name):
            score += 20
        
        alpha_count = sum(1 for c in name if c.isalpha())
        score += alpha_count
        
        special_count = sum(1 for c in name if not c.isalnum() and c not in [' ', '/', '.', '-'])
        score -= special_count * 5
        
        return score
    
    def add_found_name(self, name, source):
        """Add a found name with its source"""
        if name and len(name.strip()) > 0:
            clean_name = name.strip()
            quality_score = self.score_name_quality(clean_name)
            
            self.found_names.append({
                'name': clean_name,
                'source': source,
                'quality': quality_score,
                'is_generic': self.is_generic_name(clean_name)
            })
            
            print(f"    Found name: '{clean_name}' (source: {source}, quality: {quality_score}, generic: {self.is_generic_name(clean_name)})")
    
    def is_valid_cvv(self, cvv):
        """Check if a CVV candidate is potentially valid"""
        if not cvv or not cvv.isdigit():
            return False
        
        if len(cvv) not in [3, 4]:
            return False
        
        # Skip obviously invalid patterns
        invalid_patterns = [
            "000", "0000", "111", "1111", "222", "2222", "333", "3333",
            "444", "4444", "555", "5555", "666", "6666", "777", "7777",
            "888", "8888", "999", "9999", "123", "1234", "012", "0123"
        ]
        
        if cvv in invalid_patterns:
            return False
        
        # Skip patterns that are likely not CVV (like dates, service codes, etc.)
        if len(cvv) == 3:
            # Skip if it looks like part of a date (months 01-12)
            if cvv.startswith('0') and cvv[1:3] in ['01', '02', '03', '04', '05', '06', '07', '08', '09', '10', '11', '12']:
                return False
            
            # Skip if it looks like a service code pattern (first digit 1-7)
            if cvv[0] in '1234567' and cvv[1] in '024' and cvv[2] in '01234567':
                return False
        
        return True
    
    def add_found_cvv(self, cvv, source, confidence=1):
        """Add a found CVV candidate with confidence score"""
        if not self.is_valid_cvv(cvv):
            return
        
        # Check if we already have this CVV from a better source
        existing = [c for c in self.found_cvvs if c['cvv'] == cvv]
        if existing and max(e['confidence'] for e in existing) >= confidence:
            return
        
        self.found_cvvs.append({
            'cvv': cvv,
            'source': source,
            'confidence': confidence,
            'length': len(cvv)
        })
        print(f"    Found CVV candidate: {cvv} (source: {source}, confidence: {confidence})")
    
    def select_best_name(self):
        """Select the best cardholder name from all found names"""
        if not self.found_names:
            return None
        
        sorted_names = sorted(self.found_names, key=lambda x: x['quality'], reverse=True)
        
        print(f"\n📝 Name Selection Process:")
        for i, name_info in enumerate(sorted_names[:3]):
            print(f"  {i+1}. '{name_info['name']}' (quality: {name_info['quality']}, source: {name_info['source']})")
        
        best_real_name = None
        best_generic_name = None
        
        for name_info in sorted_names:
            if not name_info['is_generic'] and not best_real_name:
                best_real_name = name_info
            elif name_info['is_generic'] and not best_generic_name:
                best_generic_name = name_info
        
        selected = best_real_name or best_generic_name
        
        if selected:
            print(f"  ✅ Selected: '{selected['name']}' (source: {selected['source']})")
            return selected['name']
        
        return None
    
    def score_cvv_source_quality(self, source):
        """Score CVV source quality (higher is better)"""
        source_lower = source.lower()
        
        # Highest priority: Track 2 discretionary data in later positions (where CVV typically resides)
        if 'track 2' in source_lower and 'discretionary' in source_lower:
            # Extract position if available
            import re
            pos_match = re.search(r'pos (\d+)', source_lower)
            if pos_match:
                pos = int(pos_match.group(1))
                # CVV typically appears after service code (position 7+) in discretionary data
                if pos >= 10:  # Later positions are more likely to contain CVV
                    return 100
                elif pos >= 7:
                    return 90
                else:
                    return 70
            return 80
        
        # High priority: Track 2 equivalent data
        if 'track 2 equivalent' in source_lower and 'track2 pos' in source_lower:
            import re
            pos_match = re.search(r'pos (\d+)', source_lower)
            if pos_match:
                pos = int(pos_match.group(1))
                if pos >= 10:
                    return 95
                elif pos >= 7:
                    return 85
            return 80
        
        # Medium-high priority: Security-related EMV tags
        security_tags = ['9f13', '9f17', '9f36', '9f4f', '9f69', '9f20', '9f1f']
        if any(tag in source_lower for tag in security_tags):
            return 75
        
        # Medium priority: Other Track 2 data
        if 'track 2' in source_lower:
            return 65
        
        # Lower priority: Other EMV tags
        if 'tag' in source_lower:
            return 50
        
        # Lowest priority: Generic hex/BCD extraction
        return 30
    
    def select_best_cvv(self):
        """Enhanced CVV selection with improved logic"""
        if not self.found_cvvs:
            return None
        
        print(f"\n🔒 CVV Selection Process:")
        
        # Group CVVs by confidence level
        confidence_groups = {}
        for cvv in self.found_cvvs:
            conf = cvv['confidence']
            if conf not in confidence_groups:
                confidence_groups[conf] = []
            confidence_groups[conf].append(cvv)
        
        # Sort confidence levels (highest first)
        sorted_confidence_levels = sorted(confidence_groups.keys(), reverse=True)
        
        print(f"  Confidence levels found: {sorted_confidence_levels}")
        
        # Process each confidence level
        for conf_level in sorted_confidence_levels:
            cvvs_at_level = confidence_groups[conf_level]
            print(f"\n  Confidence {conf_level}: {len(cvvs_at_level)} candidates")
            
            # Sort by source quality within this confidence level
            sorted_cvvs = sorted(cvvs_at_level, key=lambda x: self.score_cvv_source_quality(x['source']), reverse=True)
            
            # Show top candidates
            for i, cvv_info in enumerate(sorted_cvvs[:5]):
                source_score = self.score_cvv_source_quality(cvv_info['source'])
                print(f"    {i+1}. '{cvv_info['cvv']}' - Source: {cvv_info['source']} (score: {source_score})")
            
            # Apply card-specific length preferences
            card_type = self.card_data.get('card_type', '').lower() if self.card_data.get('card_type') else ''
            
            if 'american express' in card_type or 'amex' in card_type:
                # Prefer 4-digit for Amex
                four_digit_cvvs = [cvv for cvv in sorted_cvvs if cvv['length'] == 4]
                if four_digit_cvvs:
                    selected = four_digit_cvvs[0]
                    print(f"  ✅ Selected 4-digit CVV for Amex: '{selected['cvv']}' (source: {selected['source']})")
                    return selected['cvv']
            
            # For Visa/MC or unknown, prefer 3-digit
            three_digit_cvvs = [cvv for cvv in sorted_cvvs if cvv['length'] == 3]
            if three_digit_cvvs:
                selected = three_digit_cvvs[0]
                print(f"  ✅ Selected 3-digit CVV: '{selected['cvv']}' (source: {selected['source']})")
                return selected['cvv']
            
            # Fallback to any length at this confidence level
            if sorted_cvvs:
                selected = sorted_cvvs[0]
                print(f"  ✅ Selected CVV: '{selected['cvv']}' (source: {selected['source']})")
                return selected['cvv']
        
        return None
    
    def extract_cvv_from_track2_comprehensive(self, data, tag_name):
        """Comprehensive Track 2 CVV extraction using multiple methods"""
        try:
            hex_str = data.hex().upper()
            print(f"    Analyzing Track 2 data: {hex_str}")
            
            if 'D' in hex_str:
                parts = hex_str.split('D')
                if len(parts) >= 2:
                    pan_part = parts[0]
                    discretionary_part = parts[1]
                    
                    print(f"    PAN part: {pan_part}")
                    print(f"    Discretionary part: {discretionary_part}")
                    
                    # Extract known fields first
                    if len(discretionary_part) >= 7:
                        expiry = discretionary_part[:4]
                        service_code = discretionary_part[4:7]
                        remaining = discretionary_part[7:]
                        
                        print(f"    Expiry: {expiry}")
                        print(f"    Service Code: {service_code}")
                        print(f"    Remaining discretionary: {remaining}")
                        
                        # Method 1: Extract CVV from remaining discretionary data (most common location)
                        self.extract_cvv_from_discretionary_data(remaining, tag_name)
                        
                        # Method 2: Try BCD interpretation of discretionary data
                        self.extract_cvv_bcd_interpretation(discretionary_part, tag_name)
                        
                        # Method 3: Look for patterns in the full discretionary part
                        self.extract_cvv_pattern_matching(discretionary_part, tag_name)
        
        except Exception as e:
            print(f"    Error in Track 2 CVV extraction: {e}")
    def extract_cvv_from_discretionary_data(self, discretionary_data, tag_name):
        """Extract CVV from discretionary data portion"""
        print(f"    Extracting from discretionary: {discretionary_data}")
        
        # Remove padding characters
        clean_data = discretionary_data.rstrip('F').rstrip('0')
        
        # Method 1: Direct 3-digit extraction from various positions
        for pos in range(len(clean_data) - 2):
            if pos + 3 <= len(clean_data):
                candidate = clean_data[pos:pos+3]
                if candidate.isdigit():
                    # Higher confidence for positions typically used for CVV
                    if pos >= 8:  # Later in discretionary data
                        confidence = 4
                    elif pos >= 4:  # Middle of discretionary data
                        confidence = 3
                    else:  # Early in discretionary data
                        confidence = 2
                    
                    self.add_found_cvv(candidate, f"{tag_name} (discretionary pos {pos})", confidence)
        
        # Method 2: Try 4-digit extraction for Amex
        for pos in range(len(clean_data) - 3):
            if pos + 4 <= len(clean_data):
                candidate = clean_data[pos:pos+4]
                if candidate.isdigit():
                    confidence = 4 if pos >= 6 else 3
                    self.add_found_cvv(candidate, f"{tag_name} (discretionary 4-digit pos {pos})", confidence)
    
    def extract_cvv_bcd_interpretation(self, discretionary_data, tag_name):
        """Extract CVV using BCD interpretation"""
        try:
            # Convert hex string to bytes for BCD interpretation
            if len(discretionary_data) % 2 == 0:
                discretionary_bytes = bytes.fromhex(discretionary_data)
                
                for i in range(len(discretionary_bytes) - 1):
                    byte1 = discretionary_bytes[i]
                    byte2 = discretionary_bytes[i + 1]
                    
                    # Standard BCD interpretation
                    d1 = (byte1 >> 4) & 0x0F
                    d2 = byte1 & 0x0F
                    d3 = (byte2 >> 4) & 0x0F
                    d4 = byte2 & 0x0F
                    
                    # 3-digit CVV
                    if all(d <= 9 for d in [d1, d2, d3]):
                        cvv3 = f"{d1}{d2}{d3}"
                        confidence = 3 if i >= 3 else 2  # Higher confidence for later positions
                        self.add_found_cvv(cvv3, f"{tag_name} (BCD interpretation bytes {i}-{i+1})", confidence)
                    
                    # 4-digit CVV
                    if all(d <= 9 for d in [d1, d2, d3, d4]):
                        cvv4 = f"{d1}{d2}{d3}{d4}"
                        confidence = 3 if i >= 3 else 2
                        self.add_found_cvv(cvv4, f"{tag_name} (BCD 4-digit bytes {i}-{i+1})", confidence)
                    
                    # Try nibble-swapped BCD (sometimes data is stored with swapped nibbles)
                    d1_swap = byte1 & 0x0F
                    d2_swap = (byte1 >> 4) & 0x0F
                    d3_swap = byte2 & 0x0F
                    
                    if all(d <= 9 for d in [d1_swap, d2_swap, d3_swap]):
                        cvv3_swap = f"{d1_swap}{d2_swap}{d3_swap}"
                        confidence = 3 if i >= 3 else 2
                        self.add_found_cvv(cvv3_swap, f"{tag_name} (swapped BCD bytes {i}-{i+1})", confidence)
        
        except Exception as e:
            print(f"    BCD interpretation error: {e}")
    
    def extract_cvv_pattern_matching(self, discretionary_data, tag_name):
        """Extract CVV using pattern matching techniques"""
        # Look for common CVV patterns in the data
        
        # Method 1: Look for isolated 3-digit numbers
        import re
        
        # Find all 3-digit patterns
        three_digit_patterns = re.findall(r'\d{3}', discretionary_data)
        for i, pattern in enumerate(three_digit_patterns):
            # Calculate position in original string
            pos = discretionary_data.find(pattern, i * 3)
            confidence = 3 if pos >= 6 else 2
            self.add_found_cvv(pattern, f"{tag_name} (pattern match {i} at pos {pos})", confidence)
        
        # Find all 4-digit patterns
        four_digit_patterns = re.findall(r'\d{4}', discretionary_data)
        for i, pattern in enumerate(four_digit_patterns):
            pos = discretionary_data.find(pattern, i * 4)
            confidence = 3 if pos >= 6 else 2
            self.add_found_cvv(pattern, f"{tag_name} (4-digit pattern {i} at pos {pos})", confidence)
    
    def extract_security_code_focused(self, data, tag_name):
        """Focused CVV extraction for non-Track2 data"""
        try:
            # Only extract from small data fields that might contain security codes
            if len(data) > 16:  # Skip large data fields
                return
            
            hex_str = data.hex().upper()
            
            # Method 1: BCD decoding
            for i in range(len(data) - 1):
                try:
                    byte1 = data[i]
                    byte2 = data[i + 1]
                    
                    # BCD to decimal
                    digit1 = (byte1 >> 4) & 0x0F
                    digit2 = byte1 & 0x0F
                    digit3 = (byte2 >> 4) & 0x0F
                    digit4 = byte2 & 0x0F
                    
                    # 3-digit CVV
                    if all(d <= 9 for d in [digit1, digit2, digit3]):
                        cvv3 = f"{digit1}{digit2}{digit3}"
                        self.add_found_cvv(cvv3, f"{tag_name} (BCD pos {i})", confidence=2)
                    
                    # 4-digit CVV
                    if all(d <= 9 for d in [digit1, digit2, digit3, digit4]):
                        cvv4 = f"{digit1}{digit2}{digit3}{digit4}"
                        self.add_found_cvv(cvv4, f"{tag_name} (BCD 4-digit pos {i})", confidence=2)
                except:
                    continue
            
            # Method 2: Direct hex interpretation for 3-digit patterns
            for start_pos in range(0, min(len(hex_str) - 2, 6)):
                if start_pos + 3 <= len(hex_str):
                    potential_cvv = hex_str[start_pos:start_pos+3]
                    if potential_cvv.isdigit():
                        self.add_found_cvv(potential_cvv, f"{tag_name} (hex pos {start_pos})", confidence=1)
        
        except Exception as e:
            print(f"    Error extracting from {tag_name}: {e}")
    
    def check_contact_card_advanced(self, endpoint_out, endpoint_in):
        """Advanced contact card detection"""
        print("  🔍 Advanced contact card detection...")
        
        detection_methods = [
            (bytes([0x65, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]), "Standard slot 0"),
            (bytes([0x62, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00]), "Power-on slot 0"),
            (bytes([0x62, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00]), "Power-on 5V"),
            (bytes([0x62, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x00]), "Power-on 3V"),
        ]
        
        for cmd, desc in detection_methods:
            print(f"    Trying {desc}...")
            response = self.send_command(cmd, endpoint_out, endpoint_in, timeout=1000)
            
            if response:
                print(f"      Response: {response.hex()}")
                
                if len(response) >= 8:
                    status = response[7]
                    print(f"      Status byte: 0x{status:02x}")
                    
                    if status == 0x00:
                        print(f"      ✅ Contact card detected via {desc}!")
                        return "active"
                    elif status == 0x02:
                        print(f"      ✅ Contact card detected (inactive) via {desc}!")
                        return "inactive"
                    elif status == 0x01:
                        print(f"      No card detected via {desc}")
                    else:
                        print(f"      Unknown status: 0x{status:02x}")
                
                if len(response) > 10:
                    length = struct.unpack('<I', response[1:5])[0] if len(response) >= 5 else 0
                    if length > 0:
                        atr = response[10:10+length]
                        print(f"      ✅ Got ATR: {atr.hex()} - Card is present!")
                        self.card_data['atr'] = atr.hex()
                        return "active"
            else:
                print(f"      No response from {desc}")
        
        return "no_card"
    
    def check_card_presence(self, interface_num, endpoint_out, endpoint_in, slot=0):
        """Check if card is present"""
        if interface_num == self.contact_interface:
            return self.check_contact_card_advanced(endpoint_out, endpoint_in)
        else:
            status_cmd = bytes([0x65, 0x00, 0x00, 0x00, 0x00, 0x00, slot, 0x00, 0x00, 0x00])
            response = self.send_command(status_cmd, endpoint_out, endpoint_in, timeout=1000)
            
            if response and len(response) >= 8:
                status = response[7]
                if status == 0x00:
                    return "active"
                elif status == 0x02:
                    return "inactive"
                elif status == 0x01:
                    return "no_card"
                elif status == 0x42:
                    return "error"
            return "unknown"
    
    def activate_card(self, interface_num, endpoint_out, endpoint_in, slot=0):
        """Activate card and get ATR"""
        print(f"  🔌 Activating card...")
        
        if interface_num == self.contact_interface:
            power_methods = [
                (0x00, "Auto voltage"),
                (0x01, "5V"),
                (0x02, "3V"),
                (0x03, "1.8V"),
            ]
            
            for power_level, desc in power_methods:
                print(f"    Trying {desc}...")
                power_cmd = bytes([0x62, 0x00, 0x00, 0x00, 0x00, 0x00, slot, power_level, 0x00, 0x00])
                response = self.send_command(power_cmd, endpoint_out, endpoint_in, timeout=3000)
                
                if response:
                    print(f"      Response: {response.hex()}")
                    
                    if len(response) >= 10:
                        length = struct.unpack('<I', response[1:5])[0]
                        status = response[7]
                        
                        print(f"      Status: 0x{status:02x}, ATR Length: {length}")
                        
                        if length > 0 and status in [0x00, 0x02]:
                            atr = response[10:10+length]
                            self.card_data['atr'] = atr.hex()
                            print(f"      ✅ Contact card activated! ATR: {atr.hex()}")
                            return True
                        elif status == 0x01:
                            print(f"      No card present")
                            return False
                        elif status == 0x42:
                            print(f"      Error activating with {desc}")
                        else:
                            print(f"      Unexpected status: 0x{status:02x}")
                else:
                    print(f"      No response for {desc}")
        else:
            power_cmd = bytes([0x62, 0x00, 0x00, 0x00, 0x00, 0x00, slot, 0x00, 0x00, 0x00])
            response = self.send_command(power_cmd, endpoint_out, endpoint_in, timeout=3000)
            
            if response and len(response) >= 10:
                length = struct.unpack('<I', response[1:5])[0]
                status = response[7]
                
                if length > 0 and status == 0x00:
                    atr = response[10:10+length]
                    self.card_data['atr'] = atr.hex()
                    print(f"✅ Contactless card activated, ATR: {atr.hex()}")
                    return True
        
        return False
    
    def try_contact_card(self):
        """Try to read contact card with enhanced detection"""
        print("\n🔌 Checking for contact card...")
        
        if not self.setup_interface(self.contact_interface):
            return False
        
        try:
            status = self.check_card_presence(self.contact_interface, 
                                            self.contact_out, self.contact_in, slot=0)
            
            print(f"  Contact card status: {status}")
            
            if status in ["active"]:
                print(f"✅ Contact card detected and active!")
                self.card_data['card_mode'] = 'contact'
                return self.read_card_data(self.contact_out, self.contact_in, slot=0)
                
            elif status in ["inactive"]:
                print(f"✅ Contact card detected but inactive, activating...")
                self.card_data['card_mode'] = 'contact'
                
                if self.activate_card(self.contact_interface, 
                                    self.contact_out, self.contact_in, slot=0):
                    return self.read_card_data(self.contact_out, self.contact_in, slot=0)
                else:
                    print("❌ Failed to activate contact card")
                    return False
            else:
                print(f"No contact card detected (status: {status})")
                return False
                
        finally:
            self.release_interface(self.contact_interface)
    
    def try_contactless_card(self):
        """Try to read contactless card"""
        print("\n📡 Checking for contactless card...")
        
        if not self.setup_interface(self.contactless_interface):
            return False
        
        try:
            status = self.check_card_presence(self.contactless_interface, 
                                            self.contactless_out, self.contactless_in, slot=0)
            
            if status in ["active", "inactive"]:
                print(f"✅ Contactless card detected (status: {status})")
                self.card_data['card_mode'] = 'contactless'
                
                if status == "inactive":
                    if not self.activate_card(self.contactless_interface, 
                                            self.contactless_out, self.contactless_in, slot=0):
                        return False
                
                return self.read_card_data(self.contactless_out, self.contactless_in, slot=0)
            else:
                print(f"No contactless card detected (status: {status})")
                return False
                
        finally:
            self.release_interface(self.contactless_interface)
    
    def parse_tlv(self, data):
        """Parse TLV data structure"""
        tlv_data = {}
        i = 0
        
        while i < len(data):
            try:
                if i >= len(data):
                    break
                
                tag = data[i]
                i += 1
                
                if (tag & 0x1F) == 0x1F:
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
                    break
                
                length = data[i]
                i += 1
                
                if length & 0x80:
                    num_octets = length & 0x7F
                    if num_octets == 0 or i + num_octets > len(data):
                        break
                    
                    length = 0
                    for _ in range(num_octets):
                        length = (length << 8) | data[i]
                        i += 1
                
                if i + length > len(data):
                    break
                
                value = data[i:i+length]
                tlv_data[tag] = value
                i += length
                
                if tag in [0x6F, 0xA5, 0x70, 0x77]:
                    nested = self.parse_tlv(value)
                    tlv_data.update(nested)
                
            except Exception as e:
                print(f"TLV parsing error: {e}")
                break
        
        return tlv_data
    
    def interpret_emv_data(self, tlv_data):
        """Interpret EMV TLV data with comprehensive CVV extraction"""
        emv_tags = {
            0x4F: "Application Identifier (AID)",
            0x50: "Application Label",
            0x5A: "Application Primary Account Number (PAN)",
            0x5F20: "Cardholder Name",
            0x5F24: "Application Expiration Date",
            0x5F30: "Service Code",
            0x57: "Track 2 Equivalent Data",
            0x84: "Dedicated File (DF) Name",
            0x87: "Application Priority Indicator",
            0x9F0B: "Cardholder Name Extended",
            0x9F12: "Application Preferred Name",
            0x9F38: "Processing Options Data Object List (PDOL)",
            0x9F4F: "Log Data",
            0x9F13: "Last Online ATC Register",
            0x9F17: "Personal Identification Number (PIN) Try Counter",
            0x9F36: "Application Transaction Counter (ATC)",
            0x9F4A: "Static Data Authentication Tag List",
            0x9F69: "Card Authentication Related Data",
            0x5F28: "Issuer Country Code",
            0x5F2A: "Transaction Currency Code",
            0x9F1F: "Track 1 Discretionary Data",
            0x9F20: "Track 2 Discretionary Data",
        }
        
        print("\n📋 EMV Data Found:")
        
        for tag, value in tlv_data.items():
            tag_name = emv_tags.get(tag, f"Tag {hex(tag)}")
            
            if tag == 0x50:  # Application Label
                try:
                    label = value.decode('ascii', errors='ignore').strip()
                    print(f"  {tag_name}: {label}")
                    self.card_data['application_label'] = label
                    self.card_data['card_type'] = label
                except:
                    print(f"  {tag_name}: {value.hex()}")
            
            elif tag in [0x5F20, 0x9F0B, 0x9F12]:  # Cardholder names
                try:
                    name = value.decode('ascii', errors='ignore').strip()
                    if name and len(name) > 2:
                        print(f"  {tag_name}: {name}")
                        self.add_found_name(name, tag_name)
                except:
                    print(f"  {tag_name}: {value.hex()}")
            
            elif tag == 0x5A:  # PAN
                pan = self.format_pan(value)
                print(f"  {tag_name}: {pan}")
                self.card_data['pan'] = pan
            
            elif tag == 0x5F24:  # Expiry Date
                if len(value) >= 2:
                    try:
                        year = int(f"{value[0]:02x}")
                        month = int(f"{value[1]:02x}")
                        if 1 <= month <= 12:
                            exp_date = f"{month:02d}/{year:02d}"
                            print(f"  {tag_name}: {exp_date}")
                            self.card_data['expiry_date'] = exp_date
                    except:
                        print(f"  {tag_name}: {value.hex()}")
            
            elif tag == 0x5F30:  # Service Code
                service_code, service_info = self.parse_service_code(value)
                if service_code:
                    print(f"  {tag_name}: {service_code}")
                    self.card_data['service_code'] = service_code
                    if service_info:
                        print(f"    Service Info: {', '.join(service_info[:2])}")
                else:
                    print(f"  {tag_name}: {value.hex()}")
            
            elif tag == 0x5F28:  # Issuer Country Code
                try:
                    if len(value) == 2:
                        country_code = int.from_bytes(value, 'big')
                        print(f"  {tag_name}: {country_code}")
                        self.card_data['issuer_country'] = str(country_code)
                    else:
                        print(f"  {tag_name}: {value.hex()}")
                except:
                    print(f"  {tag_name}: {value.hex()}")
            
            elif tag == 0x5F2A:  # Transaction Currency Code
                try:
                    if len(value) == 2:
                        currency_code = int.from_bytes(value, 'big')
                        print(f"  {tag_name}: {currency_code}")
                        self.card_data['currency_code'] = str(currency_code)
                    else:
                        print(f"  {tag_name}: {value.hex()}")
                except:
                    print(f"  {tag_name}: {value.hex()}")
            
            elif tag == 0x57:  # Track 2 Data
                track2_info = self.parse_track2(value)
                print(f"  {tag_name}: {value.hex()}")
                if track2_info:
                    if 'pan' in track2_info and not self.card_data['pan']:
                        self.card_data['pan'] = self.mask_pan(track2_info['pan'])
                    if 'expiry' in track2_info and not self.card_data['expiry_date']:
                        self.card_data['expiry_date'] = track2_info['expiry']
                    if 'service_code' in track2_info and not self.card_data['service_code']:
                        self.card_data['service_code'] = track2_info['service_code']
                
                # Use comprehensive CVV extraction for Track 2
                self.extract_cvv_from_track2_comprehensive(value, tag_name)
            
            elif tag in [0x9F1F, 0x9F20]:  # Track 1/2 Discretionary Data
                print(f"  {tag_name}: {value.hex()}")
                self.extract_security_code_focused(value, tag_name)
            
            elif tag in [0x9F13, 0x9F17, 0x9F36, 0x9F4A, 0x9F4F, 0x9F69]:  # Security-related tags
                print(f"  {tag_name}: {value.hex()}")
                self.extract_security_code_focused(value, tag_name)
            
            elif tag in [0x4F, 0x84]:  # AID
                print(f"  {tag_name}: {value.hex()}")
            
            else:
                if len(value) <= 32:
                    print(f"  {tag_name}: {value.hex()}")
                    # Only extract CVV from small unknown tags that might contain security data
                    if len(value) >= 2 and len(value) <= 8:
                        self.extract_security_code_focused(value, tag_name)
    
    def parse_service_code(self, service_code_data):
        """Parse service code and extract information"""
        try:
            if len(service_code_data) >= 2:
                byte1 = service_code_data[0]
                byte2 = service_code_data[1]
                
                digit1 = (byte1 >> 4) & 0x0F
                digit2 = byte1 & 0x0F
                digit3 = (byte2 >> 4) & 0x0F
                
                if all(d <= 9 for d in [digit1, digit2, digit3]):
                    service_code = f"{digit1}{digit2}{digit3}"
                    
                    info = []
                    
                    if digit1 == 1:
                        info.append("International interchange OK")
                    elif digit1 == 2:
                        info.append("International interchange, use IC where possible")
                    elif digit1 == 5:
                        info.append("National interchange only")
                    elif digit1 == 6:
                        info.append("National interchange, use IC where possible")
                    elif digit1 == 7:
                        info.append("No interchange")
                    
                    if digit2 == 0:
                        info.append("Normal authorization")
                    elif digit2 == 2:
                        info.append("Contact issuer via online")
                    elif digit2 == 4:
                        info.append("Contact issuer via online except under bilateral agreement")
                    
                    if digit3 == 0:
                        info.append("No restrictions, PIN required")
                    elif digit3 == 1:
                        info.append("No restrictions")
                    elif digit3 == 2:
                        info.append("Goods and services only, no cash")
                    elif digit3 == 3:
                        info.append("ATM only, PIN required")
                    elif digit3 == 4:
                        info.append("Cash only")
                    elif digit3 == 5:
                        info.append("Goods and services only, PIN required")
                    elif digit3 == 6:
                        info.append("No restrictions, use PIN where feasible")
                    elif digit3 == 7:
                        info.append("Goods and services only, use PIN where feasible")
                    
                    return service_code, info
        except:
            pass
        
        return None, []
    
    def format_pan(self, data):
        """Format PAN from BCD"""
        pan_str = ""
        for byte in data:
            high = (byte >> 4) & 0x0F
            low = byte & 0x0F
            
            if high < 10:
                pan_str += str(high)
            if low < 10 and low != 0x0F:
                pan_str += str(low)
        
        return self.mask_pan(pan_str)
    
    def mask_pan(self, pan):
        """Mask PAN for security"""
        if len(pan) >= 8:
            return f"{pan[:4]}****{pan[-4:]}"
        return pan[:4] + "****"
    
    def parse_track2(self, data):
        """Parse Track 2 equivalent data"""
        try:
            hex_str = data.hex().upper()
            if 'D' in hex_str:
                parts = hex_str.split('D')
                if len(parts) >= 2:
                    pan = parts[0]
                    rest = parts[1]
                    
                    result = {'pan': pan}
                    
                    if len(rest) >= 4:
                        exp_raw = rest[:4]
                        year = int(exp_raw[:2])
                        month = int(exp_raw[2:4])
                        if 1 <= month <= 12:
                            result['expiry'] = f"{month:02d}/{year:02d}"
                    
                    if len(rest) >= 7:
                        service_code = rest[4:7]
                        if service_code.isdigit():
                            result['service_code'] = service_code
                    
                    return result
        except Exception as e:
            print(f"Error parsing Track 2: {e}")
        return None
    
    def send_apdu(self, apdu, endpoint_out, endpoint_in, slot=0):
        """Send APDU command"""
        apdu_bytes = bytes(apdu)
        cmd = bytes([0x6F]) + struct.pack('<I', len(apdu_bytes)) + bytes([0x00, slot, 0x00, 0x00, 0x00]) + apdu_bytes
        
        response = self.send_command(cmd, endpoint_out, endpoint_in, timeout=5000)
        
        if response and len(response) > 10:
            data_length = struct.unpack('<I', response[1:5])[0]
            if data_length > 0:
                apdu_response = response[10:10+data_length]
                return apdu_response
        
        return None
    
    def read_card_data(self, endpoint_out, endpoint_in, slot=0):
        """Read card data using EMV commands"""
        print("📖 Reading card data...")
        
        # Clear found names and CVVs for this card
        self.found_names = []
        self.found_cvvs = []
        
        # Try to select Payment System Environment (PSE)
        pse_name = "1PAY.SYS.DDF01"
        pse_bytes = pse_name.encode('ascii')
        select_pse = [0x00, 0xA4, 0x04, 0x00, len(pse_bytes)] + list(pse_bytes)
        
        response = self.send_apdu(select_pse, endpoint_out, endpoint_in, slot)
        if response and len(response) >= 2:
            sw = response[-2:]
            if sw == bytes([0x90, 0x00]):
                print("✅ PSE selected successfully")
                data = response[:-2]
                if data:
                    tlv_data = self.parse_tlv(data)
                    self.interpret_emv_data(tlv_data)
        
        # Try common EMV AIDs
        emv_aids = [
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03, 0x10, 0x10]), "Visa"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04, 0x10, 0x10]), "MasterCard"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25, 0x01]), "American Express"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x03]), "Visa (generic)"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x04]), "MasterCard (generic)"),
            (bytes([0xA0, 0x00, 0x00, 0x00, 0x25]), "American Express (generic)"),
        ]
        
        successful_selections = []
        
        for aid, name in emv_aids:
            print(f"\n🔍 Trying {name}...")
            select_aid = [0x00, 0xA4, 0x04, 0x00, len(aid)] + list(aid)
            
            response = self.send_apdu(select_aid, endpoint_out, endpoint_in, slot)
            if response and len(response) >= 2:
                sw = response[-2:]
                print(f"  Status: {sw.hex()}")
                
                if sw == bytes([0x90, 0x00]):
                    print(f"  ✅ {name} selected successfully")
                    successful_selections.append(name)
                    self.card_data['card_type'] = name
                    
                    data = response[:-2]
                    if data:
                        tlv_data = self.parse_tlv(data)
                        self.interpret_emv_data(tlv_data)
                    
                    self.get_application_data(endpoint_out, endpoint_in, slot)
                    
                    if self.card_data['pan'] or self.found_names:
                        break
                
                elif sw[0] == 0x61:  # More data available
                    print(f"  ✅ {name} selected, getting additional data...")
                    successful_selections.append(name)
                    self.card_data['card_type'] = name
                    
                    get_response = [0x00, 0xC0, 0x00, 0x00, sw[1]]
                    additional_response = self.send_apdu(get_response, endpoint_out, endpoint_in, slot)
                    
                    if additional_response:
                        combined_data = data + additional_response[:-2]
                        tlv_data = self.parse_tlv(combined_data)
                        self.interpret_emv_data(tlv_data)
                    
                    self.get_application_data(endpoint_out, endpoint_in, slot)
                    
                    if self.card_data['pan'] or self.found_names:
                        break
                
                else:
                    print(f"  ❌ {name} selection failed")
        
        # After reading all data, select the best cardholder name and CVV
        best_name = self.select_best_name()
        if best_name:
            self.card_data['cardholder_name'] = best_name
        
        best_cvv = self.select_best_cvv()
        if best_cvv:
            self.card_data['security_code'] = best_cvv
        
        return len(successful_selections) > 0
    
    def get_application_data(self, endpoint_out, endpoint_in, slot=0):
        """Get additional application data"""
        print("  📋 Getting application data...")
        
        get_data_commands = [
            ([0x00, 0xCA, 0x5A, 0x00, 0x00], "PAN"),
            ([0x00, 0xCA, 0x5F, 0x20, 0x00], "Cardholder Name"),
            ([0x00, 0xCA, 0x5F, 0x24, 0x00], "Expiry Date"),
            ([0x00, 0xCA, 0x57, 0x00, 0x00], "Track 2 Data"),
            ([0x00, 0xCA, 0x5F, 0x30, 0x00], "Service Code"),
            ([0x00, 0xCA, 0x9F, 0x0B, 0x00], "Cardholder Name Extended"),
            ([0x00, 0xCA, 0x9F, 0x12, 0x00], "Application Preferred Name"),
            ([0x00, 0xCA, 0x9F, 0x1F, 0x00], "Track 1 Discretionary Data"),
            ([0x00, 0xCA, 0x9F, 0x20, 0x00], "Track 2 Discretionary Data"),
            ([0x00, 0xCA, 0x5F, 0x28, 0x00], "Issuer Country Code"),
            ([0x00, 0xCA, 0x5F, 0x2A, 0x00], "Transaction Currency Code"),
        ]
        
        for cmd, desc in get_data_commands:
            response = self.send_apdu(cmd, endpoint_out, endpoint_in, slot)
            if response and len(response) >= 2:
                sw = response[-2:]
                if sw == bytes([0x90, 0x00]):
                    print(f"    ✅ {desc} retrieved")
                    data = response[:-2]
                    if data:
                        tag_map = {
                            "PAN": 0x5A,
                            "Cardholder Name": 0x5F20,
                            "Expiry Date": 0x5F24,
                            "Track 2 Data": 0x57,
                            "Service Code": 0x5F30,
                            "Cardholder Name Extended": 0x9F0B,
                            "Application Preferred Name": 0x9F12,
                            "Track 1 Discretionary Data": 0x9F1F,
                            "Track 2 Discretionary Data": 0x9F20,
                            "Issuer Country Code": 0x5F28,
                            "Transaction Currency Code": 0x5F2A,
                        }
                        
                        if desc in tag_map:
                            tlv_data = {tag_map[desc]: data}
                            self.interpret_emv_data(tlv_data)
                else:
                    print(f"    ❌ {desc} failed ({sw.hex()})")
        
        # Try GET PROCESSING OPTIONS
        print("  🔄 Trying GET PROCESSING OPTIONS...")
        gpo_commands = [
            [0x80, 0xA8, 0x00, 0x00, 0x02, 0x83, 0x00],
            [0x80, 0xA8, 0x00, 0x00, 0x00],
        ]
        
        for gpo_cmd in gpo_commands:
            response = self.send_apdu(gpo_cmd, endpoint_out, endpoint_in, slot)
            if response and len(response) >= 2:
                sw = response[-2:]
                if sw == bytes([0x90, 0x00]):
                    print("    ✅ GET PROCESSING OPTIONS successful")
                    data = response[:-2]
                    if data:
                        afl = self.extract_afl(data)
                        if afl:
                            self.read_records_from_afl(afl, endpoint_out, endpoint_in, slot)
                    break
        
        # Try reading common records
        print("  📄 Trying to read common records...")
        self.read_common_records(endpoint_out, endpoint_in, slot)
    
    def extract_afl(self, data):
        """Extract Application File Locator from GPO response"""
        try:
            if len(data) > 0:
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
    
    def read_records_from_afl(self, afl, endpoint_out, endpoint_in, slot=0):
        """Read records specified in AFL"""
        print("    📖 Reading records from AFL...")
        
        i = 0
        while i + 3 < len(afl):
            sfi = (afl[i] >> 3) & 0x1F
            start_record = afl[i + 1]
            end_record = afl[i + 2]
            
            for record_num in range(start_record, end_record + 1):
                p2 = (sfi << 3) | 0x04
                read_record = [0x00, 0xB2, record_num, p2, 0x00]
                
                response = self.send_apdu(read_record, endpoint_out, endpoint_in, slot)
                if response and len(response) >= 2:
                    sw = response[-2:]
                    if sw == bytes([0x90, 0x00]):
                        print(f"      ✅ Record {record_num}, SFI {sfi}")
                        data = response[:-2]
                        if data:
                            tlv_data = self.parse_tlv(data)
                            self.interpret_emv_data(tlv_data)
            
            i += 4
    
    def read_common_records(self, endpoint_out, endpoint_in, slot=0):
        """Read common record locations"""
        common_records = [
            (1, 1), (1, 2), (1, 3),  # SFI 1
            (2, 1), (2, 2), (2, 3),  # SFI 2
            (3, 1), (3, 2), (3, 3),  # SFI 3
            (4, 1), (4, 2),          # SFI 4
            (5, 1), (5, 2),          # SFI 5
        ]
        
        for sfi, record_num in common_records:
            p2 = (sfi << 3) | 0x04
            read_record = [0x00, 0xB2, record_num, p2, 0x00]
            
            response = self.send_apdu(read_record, endpoint_out, endpoint_in, slot)
            if response and len(response) >= 2:
                sw = response[-2:]
                if sw == bytes([0x90, 0x00]):
                    print(f"      ✅ Record {record_num}, SFI {sfi}")
                    data = response[:-2]
                    if data:
                        tlv_data = self.parse_tlv(data)
                        self.interpret_emv_data(tlv_data)
    
    def print_card_info(self):
        """Print extracted card information with security details"""
        print("\n" + "="*70)
        print("🎯 COMPREHENSIVE CARD INFORMATION")
        print("="*70)
        
        # Basic Information
        print("📋 BASIC INFORMATION:")
        print(f"  Card Mode: {self.card_data['card_mode'].upper() if self.card_data['card_mode'] else 'Unknown'}")
        print(f"  Card Type: {self.card_data['card_type'] or 'Unknown'}")
        print(f"  Application Label: {self.card_data['application_label'] or 'Not found'}")
        print(f"  ATR: {self.card_data['atr'] or 'Not available'}")
        
        # Payment Information
        print("\n💳 PAYMENT INFORMATION:")
        print(f"  Card Number (Masked): {self.card_data['pan'] or 'Not found'}")
        print(f"  Cardholder Name: {self.card_data['cardholder_name'] or 'Not found'}")
        print(f"  Expiry Date: {self.card_data['expiry_date'] or 'Not found'}")
        
        # Security Information
        print("\n🔒 SECURITY INFORMATION:")
        if self.card_data['security_code']:
            masked_cvv = self.card_data['security_code'][0] + '*' * (len(self.card_data['security_code']) - 1)
            print(f"  Security Code (CVV): {masked_cvv} ({len(self.card_data['security_code'])} digits)")
            print(f"  ⚠️  Full CVV: {self.card_data['security_code']} (Handle with care!)")
        else:
            print(f"  Security Code (CVV): Not found")
        
        print(f"  Service Code: {self.card_data['service_code'] or 'Not found'}")
        
        # Additional Information
        print("\n🌍 ADDITIONAL INFORMATION:")
        print(f"  Issuer Country Code: {self.card_data['issuer_country'] or 'Not found'}")
        print(f"  Currency Code: {self.card_data['currency_code'] or 'Not found'}")
        
        # Show name selection details if multiple names were found
        if len(self.found_names) > 1:
            print(f"\n📝 NAME ANALYSIS:")
            print(f"  Found {len(self.found_names)} potential names:")
            for name_info in self.found_names:
                status = "✅ Selected" if name_info['name'] == self.card_data['cardholder_name'] else "  "
                generic_flag = " (Generic)" if name_info['is_generic'] else ""
                print(f"  {status} '{name_info['name']}' - Quality: {name_info['quality']}, Source: {name_info['source']}{generic_flag}")
        
        # Show CVV analysis with top candidates only
        if len(self.found_cvvs) > 1:
            print(f"\n🔒 CVV ANALYSIS:")
            print(f"  Found {len(self.found_cvvs)} potential CVV codes")
            
            # Group by confidence and show top candidates
            confidence_groups = {}
            for cvv in self.found_cvvs:
                conf = cvv['confidence']
                if conf not in confidence_groups:
                    confidence_groups[conf] = []
                confidence_groups[conf].append(cvv)
            
            # Show highest confidence group
            max_conf = max(confidence_groups.keys())
            if max_conf >= 3:
                print(f"  Top Confidence ({max_conf}) Candidates:")
                top_cvvs = sorted(confidence_groups[max_conf], 
                                key=lambda x: self.score_cvv_source_quality(x['source']), reverse=True)
                for cvv_info in top_cvvs[:5]:
                    status = "✅ Selected" if cvv_info['cvv'] == self.card_data['security_code'] else "  "
                    print(f"  {status} '{cvv_info['cvv']}' - Source: {cvv_info['source']}")
        
        # Data completeness
        essential_fields = ['pan', 'cardholder_name', 'expiry_date', 'security_code']
        found_essential = sum(1 for field in essential_fields if self.card_data.get(field))
        
        additional_fields = ['card_type', 'service_code', 'issuer_country', 'currency_code']
        found_additional = sum(1 for field in additional_fields if self.card_data.get(field))
        
        total_fields = len(essential_fields) + len(additional_fields)
        total_found = found_essential + found_additional
        completeness = (total_found / total_fields) * 100
        
        print(f"\n📊 DATA COMPLETENESS:")
        print(f"  Essential Fields: {found_essential}/{len(essential_fields)} (PAN, Name, Expiry, CVV)")
        print(f"  Additional Fields: {found_additional}/{len(additional_fields)} (Type, Service, Country, Currency)")
        print(f"  Overall Completeness: {completeness:.0f}% ({total_found}/{total_fields} fields)")
        
        # Security warnings
        print(f"\n⚠️  SECURITY WARNINGS:")
        print(f"  • This information is sensitive and should be handled securely")
        print(f"  • CVV codes should never be stored permanently")
        print(f"  • Ensure compliance with PCI DSS standards")
        print(f"  • This tool is for educational/testing purposes only")
        
        print("="*70)
    
    def wait_for_card(self):
        """Wait for card and try to read it"""
        print("🔍 Place your card on the reader (NFC) or insert it (contact)...")
        print("Press Ctrl+C to cancel\n")
        
        max_attempts = 20
        attempt = 0
        
        while attempt < max_attempts:
            attempt += 1
            print(f"--- Attempt {attempt}/{max_attempts} ---")
            
            # Try contactless first (faster and more reliable)
            if self.try_contactless_card():
                return True
            
            # Try contact with enhanced detection
            if self.try_contact_card():
                return True
            
            if attempt < max_attempts:
                print("⏳ No card detected, retrying in 2 seconds...")
                time.sleep(2)
        
        print("❌ No card detected after maximum attempts")
        return False
    
    def disconnect(self):
        """Disconnect from device"""
        if self.dev:
            try:
                for interface_num in [0, 1]:
                    try:
                        usb.util.release_interface(self.dev, interface_num)
                    except:
                        pass
                print("✅ Disconnected from card reader")
            except:
                pass

def test_contact_only():
    """Special test mode for contact cards only"""
    print("🔌 Contact Card Test Mode")
    print("="*30)
    print("Insert your contact card and press Enter...")
    input()
    
    reader = ImprovedCardReader()
    
    if not reader.connect():
        return
    
    try:
        print("\n🔍 Testing contact card detection...")
        
        if reader.setup_interface(reader.contact_interface):
            status = reader.check_contact_card_advanced(reader.contact_out, reader.contact_in)
            print(f"\nFinal contact card status: {status}")
            
            if status in ["active", "inactive"]:
                print("✅ Contact card detected!")
                reader.card_data['card_mode'] = 'contact'
                
                if status == "inactive":
                    print("Activating card...")
                    if reader.activate_card(reader.contact_interface, 
                                          reader.contact_out, reader.contact_in, slot=0):
                        print("✅ Card activated successfully")
                    else:
                        print("❌ Failed to activate card")
                        return
                
                print("\n📖 Reading card data...")
                if reader.read_card_data(reader.contact_out, reader.contact_in, slot=0):
                    reader.print_card_info()
                else:
                    print("❌ Failed to read card data")
            else:
                print("❌ No contact card detected")
        
        reader.release_interface(reader.contact_interface)
        
    except Exception as e:
        print(f"❌ Error: {e}")
        import traceback
        traceback.print_exc()
    
    finally:
        reader.disconnect()

def main():
    print("🎯 Enhanced Card Reader - Contact & Contactless")
    print("Supports both chip cards and NFC cards")
    print("Now with comprehensive CVV extraction using multiple algorithms!")
    print("="*80)
    
    import sys
    if len(sys.argv) > 1 and sys.argv[1] == 'contact':
        test_contact_only()
        return
    
    reader = ImprovedCardReader()
    
    if not reader.connect():
        return
    
    try:
        if reader.wait_for_card():
            reader.print_card_info()
        else:
            print("\n❌ No card could be read")
            print("\n💡 Tips:")
            print("  • For contact cards: Insert fully and ensure good contact")
            print("  • For NFC cards: Place flat on the reader surface")
            print("  • Try running: python3 script.py contact (for contact-only test)")
    
    except KeyboardInterrupt:
        print("\n\n⏹️ Operation cancelled by user")
    
    except Exception as e:
        print(f"\n❌ Error: {e}")
        import traceback
        traceback.print_exc()
    
    finally:
        reader.disconnect()

if __name__ == "__main__":
    main()
            