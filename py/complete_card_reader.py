
import usb.core
import usb.util
import struct
import time
import threading
from typing import Optional, List, Dict, Callable
from dataclasses import dataclass

@dataclass
class CardEvent:
    event_type: str
    timestamp: float
    data: dict

class CCIDCardReader:
    """Enhanced CCID Card Reader with ACS-specific NFC detection"""
    
    # CCID Message Types
    PC_TO_RDR_ICCPOWERON = 0x62
    PC_TO_RDR_ICCPOWEROFF = 0x63
    PC_TO_RDR_GETSLOTSTATUS = 0x65
    PC_TO_RDR_XFRBLOCK = 0x6F
    PC_TO_RDR_GETPARAMETERS = 0x6C
    PC_TO_RDR_SETPARAMETERS = 0x61
    PC_TO_RDR_ESCAPE = 0x6B
    PC_TO_RDR_ICCCLOCK = 0x6E
    PC_TO_RDR_T0APDU = 0x6A
    PC_TO_RDR_SECURE = 0x69
    PC_TO_RDR_MECHANICAL = 0x71
    PC_TO_RDR_ABORT = 0x72
    PC_TO_RDR_SETDATARATEANDCLOCK = 0x73
    RDR_TO_PC_DATABLOCK = 0x80
    RDR_TO_PC_SLOTSTATUS = 0x81
    RDR_TO_PC_PARAMETERS = 0x82
    RDR_TO_PC_ESCAPE = 0x83
    RDR_TO_PC_NOTIFYSLOTCHANGE = 0x50

    # ACS-Specific NFC Commands
    NFC_ENABLE_COMMANDS = [
        {'cmd': PC_TO_RDR_ESCAPE, 'data': [0xFF, 0x00, 0x00, 0x00, 0x04, 0xD4, 0x32, 0x01, 0x01], 'name': 'ACS RF Field On'},
        {'cmd': PC_TO_RDR_ESCAPE, 'data': [0xFF, 0x00, 0x51, 0x48, 0x01], 'name': 'Standard NFC Enable'},
        {'cmd': PC_TO_RDR_ESCAPE, 'data': [0xFF, 0x00, 0x51, 0x00, 0x01], 'name': 'Alt NFC Enable 1'},
        {'cmd': PC_TO_RDR_ESCAPE, 'data': [0xFF, 0x00, 0x00, 0x00, 0x04, 0xD4, 0x32, 0x01, 0x00], 'name': 'ACS RF Field Off'},
        {'cmd': PC_TO_RDR_ESCAPE, 'data': [0x80, 0x01, 0x00], 'name': 'HID NFC Enable'},
    ]
    
    NFC_DETECT_COMMANDS = [
    {'cmd': PC_TO_RDR_XFRBLOCK, 'data': [0xFF, 0x00, 0x00, 0x00, 0x04, 0xD4, 0x4A, 0x01, 0x00], 'name': 'ACS Poll Type A'},
    {'cmd': PC_TO_RDR_XFRBLOCK, 'data': [0xFF, 0x00, 0x00, 0x00, 0x04, 0xD4, 0x4A, 0x02, 0x00], 'name': 'ACS Poll Type B'},
    {'cmd': PC_TO_RDR_XFRBLOCK, 'data': [0xFF, 0xCA, 0x00, 0x00, 0x00], 'name': 'Get UID'},
    {'cmd': PC_TO_RDR_XFRBLOCK, 'data': [0xFF, 0x00, 0x00, 0x00, 0x03, 0xD4, 0x60, 0x04], 'name': 'FeliCa Poll'},
    {'cmd': PC_TO_RDR_ESCAPE, 'data': [0xFF, 0x00, 0x00, 0x00, 0x03, 0xD4, 0x02, 0x00], 'name': 'NXP Poll'},
]
    
    # Status codes
    STATUS_MESSAGES = {
        0x00: "Card present and active",
        0x01: "Card present but inactive",
        0x02: "No card present",
        0x40: "Card present but not powered",
        0x42: "No card present (slot empty)"
    }
    
    # EMV Application IDs
    EMV_AIDS = {
        'A0000000031010': 'Visa Credit/Debit',
        'A0000000032010': 'Visa Credit',
        'A0000000032020': 'Visa Debit',
        'A0000000033010': 'Visa Electron',
        'A0000000034010': 'Visa Interlink',
        'A0000000035010': 'Visa Plus',
        'A0000000041010': 'MasterCard Credit/Debit',
        'A0000000042010': 'MasterCard Credit',
        'A0000000042020': 'MasterCard Debit',
        'A0000000043010': 'MasterCard Maestro',
        'A0000000043060': 'MasterCard Cirrus',
        'A000000025010': 'American Express',
        'A00000002501014': 'American Express',
        'A0000001523010': 'Discover',
        'A0000001524010': 'Discover',
        'A0000000651010': 'JCB',
        'A000000333010101': 'UnionPay Credit',
        'A000000333010102': 'UnionPay Debit',
        'A000000333010103': 'UnionPay Quasi-Credit',
    }
    
    def __init__(self):
        self.device = None
        self.ep_in = None
        self.ep_out = None
        self.ep_interrupt = None
        self.seq = 0
        self.slot = 0
        self.connected = False
        self.monitoring = False
        self.monitor_thread = None
        self.event_callbacks = []
        self.last_status = None
        self.card_atr = None
        self.nfc_enabled = False
        self.nfc_field_active = False
        self.nfc_card_atr = None
        self.nfc_card_present = False
        self.card_info = {}

    def add_event_callback(self, callback: Callable[[CardEvent], None]):
        """Add callback for card events"""
        self.event_callbacks.append(callback)

    def _fire_event(self, event_type: str, data: dict = None):
        """Fire event to all callbacks"""
        event = CardEvent(event_type, time.time(), data or {})
        for callback in self.event_callbacks:
            try:
                callback(event)
            except Exception as e:
                print(f"Event callback error: {e}")

    def connect(self) -> bool:
        """Connect to the CCID device"""
        print("🔍 Connecting to EMV Smartcard Reader...")
        self.device = usb.core.find(idVendor=0x2ce3, idProduct=0x9567)
        if not self.device:
            print("❌ Device not found")
            return False
            
        try:
            try:
                manufacturer = usb.util.get_string(self.device, self.device.iManufacturer)
                product = usb.util.get_string(self.device, self.device.iProduct)
                print(f"✅ Found: {manufacturer} {product}")
            except:
                print("✅ Found: Generic EMV Smartcard Reader")
                
            for cfg in self.device:
                for intf in cfg:
                    try:
                        if self.device.is_kernel_driver_active(intf.bInterfaceNumber):
                            self.device.detach_kernel_driver(intf.bInterfaceNumber)
                    except:
                        pass
                        
            self.device.set_configuration()
            cfg = self.device.get_active_configuration()
            intf = cfg[(0,0)]
            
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
                
            print(f"✅ Endpoints: OUT=0x{self.ep_out.bEndpointAddress:02x}, IN=0x{self.ep_in.bEndpointAddress:02x}")
            if self.ep_interrupt:
                print(f"   Interrupt: 0x{self.ep_interrupt.bEndpointAddress:02x}")
                
            self.connected = True
            self._fire_event('reader_connected', {'device': 'EMV Smartcard Reader'})
            
            self._detect_nfc_capability()
            return True
            
        except Exception as e:
            print(f"❌ Connection failed: {e}")
            return False

    def _detect_nfc_capability(self):
        """Enhanced NFC capability detection with ACS-specific commands"""
        print("\n🔍 Detecting NFC capabilities...")
        
        # Try ACS RF Field On first
        rf_on_cmd = self.NFC_ENABLE_COMMANDS[0]  # ACS RF Field On
        print(f"   Trying: {rf_on_cmd['name']}")
        response = self._send_ccid_command(
            rf_on_cmd['cmd'], 
            bytes(rf_on_cmd['data']),
            verbose=True
        )
        
        if response and len(response) >= 10:
            status = response[7]
            print(f"   Response status: 0x{status:02x}")
            
            if status in [0x00, 0x90]:
                print(f"✅ NFC enabled using: {rf_on_cmd['name']}")
                self.nfc_enabled = True
                self.nfc_field_active = True
                self._fire_event('nfc_enabled', {'method': rf_on_cmd['name']})
                return
                
            elif status == 0x42:
                print(f"   ⚠️ No NFC card or field not active (status 0x42)")
            else:
                print(f"   ⚠️ Unexpected status: 0x{status:02x}")
        
        # Try other NFC enable commands
        for nfc_cmd in self.NFC_ENABLE_COMMANDS[1:]:
            try:
                print(f"   Trying: {nfc_cmd['name']}")
                response = self._send_ccid_command(
                    nfc_cmd['cmd'], 
                    bytes(nfc_cmd['data']),
                    verbose=True
                )
                
                if response and len(response) >= 10:
                    status = response[7]
                    print(f"   Response status: 0x{status:02x}")
                    
                    if status in [0x00, 0x90]:
                        print(f"✅ NFC enabled using: {nfc_cmd['name']}")
                        self.nfc_enabled = True
                        self.nfc_field_active = True
                        self._fire_event('nfc_enabled', {'method': nfc_cmd['name']})
                        return
                    elif status == 0x42:
                        print(f"   ⚠️ No NFC card or field not active (status 0x42)")
                    else:
                        print(f"   ⚠️ Unexpected status: 0x{status:02x}")
                        
            except Exception as e:
                print(f"   Failed: {e}")
                continue
                
        print("⚠️ NFC not detected with standard commands, assuming support for testing")
        self.nfc_enabled = True
        self.nfc_field_active = True
        self._fire_event('nfc_enabled', {'method': 'Assumed'})
        
        # Test detection commands
        for detect_cmd in self.NFC_DETECT_COMMANDS:
            for _ in range(3):  # Retry 3 times
                try:
                    print(f"   Trying: {detect_cmd['name']} (retry {_+1}/3)")
                    response = self._send_ccid_command(
                        detect_cmd['cmd'],
                        bytes(detect_cmd['data']),
                        verbose=True
                    )
                    
                    if response and len(response) >= 10:
                        status = response[7]
                        if status in [0x00, 0x90]:
                            print(f"✅ NFC detection possible with: {detect_cmd['name']}")
                            self.nfc_enabled = True
                            self.nfc_field_active = True
                            self._fire_event('nfc_enabled', {'method': detect_cmd['name']})
                            return
                        elif status == 0x42:
                            print(f"   ⚠️ No NFC card detected (status 0x42)")
                        else:
                            print(f"   ⚠️ Unexpected status: 0x{status:02x}")
                            
                    time.sleep(0.5)  # Wait before retry
                    
                except Exception as e:
                    print(f"   Failed: {e}")
                    continue
                
        print("⚠️ NFC capability detection inconclusive")

    def _send_ccid_command(self, message_type: int, data: bytes = b'',
                           specific: List[int] = None, verbose: bool = False) -> Optional[bytes]:
        """Send CCID command and get response"""
        if not self.connected:
            return None
            
        self.seq = (self.seq + 1) % 256
        if specific is None:
            specific = [0, 0, 0]
            
        header = bytearray(10)
        header[0] = message_type
        header[1:5] = struct.pack('<L', len(data))
        header[5] = self.slot
        header[6] = self.seq
        header[7] = specific[0]
        header[8] = specific[1]
        header[9] = specific[2]
        
        command = bytes(header) + data
        
        if verbose:
            print(f"📤 CCID 0x{message_type:02x}: {[hex(x) for x in command[:10]]} + {data.hex()}")
            
        try:
            sent = self.ep_out.write(command, timeout=20000)
            response = self.ep_in.read(64, timeout=20000)
            if verbose and response:
                print(f"📥 Full Response: {[hex(x) for x in response]}")
                print(f"   Status: 0x{response[7]:02x}, Error: 0x{response[8]:02x}")
                if response[7] not in self.STATUS_MESSAGES:
                    print(f"   ⚠️ Unknown status code: 0x{response[7]:02x}")
                if response[8] != 0x00:
                    print(f"   ⚠️ Error code: 0x{response[8]:02x} (check reader documentation)")
           # if verbose and len(response) >= 10:
           #     print(f"📥 Response: {[hex(x) for x in response[:min(20, len(response))]]}")
           #     print(f"   Status: 0x{response[7]:02x}, Error: 0x{response[8]:02x}")
                
            return bytes(response)
            
        except Exception as e:
            if verbose:
                print(f"❌ Command failed: {e}")
            return None

    def get_slot_status(self, verbose: bool = False) -> Dict:
        """Get current slot status"""
        response = self._send_ccid_command(self.PC_TO_RDR_GETSLOTSTATUS, verbose=verbose)
        if response and len(response) >= 10:
            status = response[7]
            error = response[8]
            result = {
                'status_code': status,
                'error_code': error,
                'status_text': self.STATUS_MESSAGES.get(status, f"Unknown (0x{status:02x})"),
                'card_present': status in [0x00, 0x01, 0x40],
                'card_active': status == 0x00,
                'raw_response': list(response)
            }
            return result
        return {
            'status_code': 0xFF,
            'error_code': 0xFF,
            'status_text': 'Communication failed',
            'card_present': False,
            'card_active': False
        }

    def enhanced_nfc_detection(self, verbose: bool = False) -> Dict:
        """Enhanced NFC card detection with ACS-specific commands"""
        if not self.nfc_enabled:
            return {'success': False, 'message': 'NFC not enabled'}
            
        if not self.nfc_field_active:
            self._detect_nfc_capability()
            
        if verbose:
            print("🔍 Enhanced NFC card detection...")
        
        # Ensure RF field is on
        rf_on_cmd = self.NFC_ENABLE_COMMANDS[0]
        self._send_ccid_command(rf_on_cmd['cmd'], bytes(rf_on_cmd['data']), verbose=verbose)
        time.sleep(0.5)  # Wait for field to stabilize
        
        for detect_cmd in self.NFC_DETECT_COMMANDS:
            for _ in range(3):  # Retry 3 times
                try:
                    if verbose:
                        print(f"   Trying: {detect_cmd['name']} (retry {_+1}/3)")
                    
                    response = self._send_ccid_command(
                        detect_cmd['cmd'],
                        bytes(detect_cmd['data']),
                        verbose=verbose
                    )
                    
                    if response and len(response) >= 10:
                        status = response[7]
                        if status in [0x00, 0x90]:
                            data_length = struct.unpack('<L', response[1:5])[0]
                            card_data = response[10:10+data_length] if data_length > 0 and len(response) > 10 else []
                            
                            result = {
                                'success': True,
                                'method': detect_cmd['name'],
                                'card_present': True,
                                'card_data': list(card_data),
                                'card_data_hex': ''.join([f"{x:02x}" for x in card_data]) if card_data else None,
                                'uid': None,
                                'uid_hex': None,
                                'atr': None,
                                'message': f'NFC card detected via {detect_cmd["name"]}'
                            }
                            
                            if len(card_data) >= 4:
                                result['uid'] = list(card_data[:min(10, len(card_data))])
                                result['uid_hex'] = ''.join([f"{x:02x}" for x in result['uid']])
                                
                            if verbose:
                                print(f"✅ NFC card found: {result['card_data_hex'] or 'No data'}")
                                
                            self.nfc_card_present = True
                            self._fire_event('nfc_card_detected', result)
                            return result
                        elif status == 0x42:
                            if verbose:
                                print(f"   ⚠️ No NFC card detected (status 0x42)")
                        else:
                            if verbose:
                                print(f"   ⚠️ Unexpected status: 0x{status:02x}")
                            
                    time.sleep(0.5)  # Wait before retry
                    
                except Exception as e:
                    if verbose:
                        print(f"   Failed: {e}")
                    continue
                
        return {'success': False, 'message': 'No NFC card detected'}

    def power_on_card(self, voltage: int = 0, verbose: bool = False) -> Dict:
        """Power on contact card and return detailed result"""
        if verbose:
            print(f"🔌 Powering on contact card (voltage={voltage})...")
            
        response = self._send_ccid_command(self.PC_TO_RDR_ICCPOWERON,
                                          specific=[voltage, 0, 0], verbose=verbose)
        
        result = {
            'success': False,
            'voltage': voltage,
            'atr': None,
            'atr_hex': None,
            'status_code': None,
            'error_code': None,
            'message': ''
        }
        
        if response and len(response) >= 10:
            status = response[7]
            error = response[8]
            result['status_code'] = status
            result['error_code'] = error
            
            if status == 0x00:
                atr_length = struct.unpack('<L', response[1:5])[0]
                if atr_length > 0 and len(response) > 10:
                    atr = response[10:10+atr_length]
                    result['atr'] = list(atr)
                    result['atr_hex'] = ''.join([f"{x:02x}" for x in atr])
                    result['success'] = True
                    result['message'] = f'Card powered on successfully (ATR: {atr_length} bytes)'
                    self.card_atr = atr
                    
                    if verbose:
                        print(f"✅ ATR: {result['atr_hex']}")
                        
                    card_type = self._analyze_atr(atr)
                    result['card_type'] = card_type
                    
                else:
                    result['success'] = True
                    result['message'] = 'Card powered on (no ATR)'
                    
                self._fire_event('card_powered_on', result)
                
            elif status == 0x42:
                result['message'] = 'No card present'
            elif status == 0x01:
                result['message'] = 'Card present but inactive'
            else:
                result['message'] = f'Power on failed (status: 0x{status:02x}, error: 0x{error:02x})'
                
        return result

    def _analyze_atr(self, atr: bytes) -> Dict:
        """Analyze ATR to determine card type"""
        atr_hex = ''.join([f"{x:02x}" for x in atr])
        
        if atr_hex.startswith('3b'):
            return {'protocol': 'T=0', 'type': 'Contact card detected'}
        elif atr_hex.startswith('3f'):
            return {'protocol': 'T=1', 'type': 'Contact card detected'}
        else:
            return {'protocol': 'Unknown', 'type': 'Unknown card type'}

    def send_apdu(self, apdu: List[int], verbose: bool = False) -> Dict:
        """Send APDU and return detailed result"""
        if verbose:
            print(f"💳 APDU: {[hex(x) for x in apdu]}")
            
        result = {
            'success': False,
            'apdu_sent': apdu,
            'response': None,
            'response_hex': None,
            'sw1': None,
            'sw2': None,
            'status_word': None,
            'message': ''
        }
        
        apdu_bytes = bytes(apdu)
        response = self._send_ccid_command(self.PC_TO_RDR_XFRBLOCK, apdu_bytes, verbose=verbose)
        
        if response and len(response) >= 10:
            status = response[7]
            error = response[8]
            
            if status == 0x00:
                data_length = struct.unpack('<L', response[1:5])[0]
                if data_length > 0 and len(response) > 10:
                    apdu_response = list(response[10:10+data_length])
                    result['response'] = apdu_response
                    result['response_hex'] = ''.join([f"{x:02x}" for x in apdu_response])
                    result['success'] = True
                    
                    if len(apdu_response) >= 2:
                        result['sw1'] = apdu_response[-2]
                        result['sw2'] = apdu_response[-1]
                        result['status_word'] = f"{result['sw1']:02x}{result['sw2']:02x}"
                        
                        if result['sw1'] == 0x90 and result['sw2'] == 0x00:
                            result['message'] = 'Success'
                        elif result['sw1'] == 0x61:
                            result['message'] = f'More data available ({result["sw2"]} bytes)'
                        elif result['sw1'] == 0x6A and result['sw2'] == 0x82:
                            result['message'] = 'File not found'
                        elif result['sw1'] == 0x6E and result['sw2'] == 0x00:
                            result['message'] = 'Class not supported'
                        else:
                            result['message'] = f'Status: {result["status_word"]}'
                            
                    if verbose:
                        print(f"✅ Response: {result['response_hex']} ({result['message']})")
                else:
                    result['success'] = True
                    result['message'] = 'Command executed (no response data)'
            else:
                result['message'] = f'APDU failed (status: 0x{status:02x}, error: 0x{error:02x})'
        else:
            result['message'] = 'Communication failed'
            
        return result

    def get_card_type_info(self, verbose: bool = False) -> Dict:
        """Determine card type (Visa, MasterCard, etc.) and account type (Credit/Debit)"""
        if verbose:
            print("🔍 Analyzing card type...")
            
        result = {
            'success': False,
            'card_brand': 'Unknown',
            'account_type': 'Unknown',
            'applications': [],
            'pan': None,
            'expiry': None,
            'cardholder_name': None,
            'message': ''
        }
        
        pse_command = [0x00, 0xA4, 0x04, 0x00, 0x0E] + [0x32, 0x50, 0x41, 0x59, 0x2E, 0x53, 0x59, 0x53, 0x2E, 0x44, 0x44, 0x46, 0x30, 0x31]
        pse_result = self.send_apdu(pse_command, verbose=verbose)
        
        if pse_result['success'] and pse_result['sw1'] == 0x90:
            if verbose:
                print("✅ PSE selected successfully")
                
            applications = self._read_applications(verbose=verbose)
            result['applications'] = applications
            
            for app in applications:
                if 'aid' in app:
                    app_result = self._select_application(app['aid'], verbose=verbose)
                    if app_result['success']:
                        card_info = self._get_card_details(verbose=verbose)
                        if card_info['success']:
                            result.update(card_info)
                            result['success'] = True
                            break
        else:
            if verbose:
                print("⚠️ PSE not available, trying common AIDs...")
                
            for aid_hex, brand in self.EMV_AIDS.items():
                aid_bytes = bytes.fromhex(aid_hex)
                select_cmd = [0x00, 0xA4, 0x04, 0x00, len(aid_bytes)] + list(aid_bytes)
                select_result = self.send_apdu(select_cmd, verbose=verbose)
                
                if select_result['success'] and select_result['sw1'] == 0x90:
                    if verbose:
                        print(f"✅ Found application: {brand}")
                        
                    result['card_brand'] = brand.split()[0]
                    if 'Credit' in brand:
                        result['account_type'] = 'Credit'
                    elif 'Debit' in brand:
                        result['account_type'] = 'Debit'
                    else:
                        result['account_type'] = 'Unknown'
                        
                    result['applications'].append({'aid': aid_hex, 'name': brand})
                    
                    card_info = self._get_card_details(verbose=verbose)
                    if card_info['success']:
                        result.update(card_info)
                        
                    result['success'] = True
                    result['message'] = f'Detected {brand}'
                    break
                    
        if not result['success']:
            result['message'] = 'Could not determine card type'
            
        return result

    def _read_applications(self, verbose: bool = False) -> List[Dict]:
        """Read applications from PSE"""
        applications = []
        
        for record in range(1, 10):
            read_cmd = [0x00, 0xB2, record, 0x0C, 0x00]
            read_result = self.send_apdu(read_cmd, verbose=verbose)
            
            if read_result['success'] and read_result['sw1'] == 0x90:
                if verbose:
                    print(f"✅ Read record {record}: {read_result['response_hex']}")
                    
                aid = self._extract_aid_from_tlv(read_result['response'])
                if aid:
                    applications.append({'aid': aid, 'record': record})
            else:
                break
                
        return applications

    def _extract_aid_from_tlv(self, data: List[int]) -> Optional[str]:
        """Extract AID from TLV data"""
        try:
            i = 0
            while i < len(data):
                tag = data[i]
                if i + 1 >= len(data):
                    break
                    
                length = data[i + 1]
                if i + 2 + length > len(data):
                    break
                    
                value = data[i + 2:i + 2 + length]
                
                if tag == 0x4F:
                    return ''.join([f"{x:02x}" for x in value]).upper()
                    
                i += 2 + length
                
        except Exception:
            pass
            
        return None

    def _select_application(self, aid: str, verbose: bool = False) -> Dict:
        """Select application by AID"""
        try:
            aid_bytes = bytes.fromhex(aid)
            select_cmd = [0x00, 0xA4, 0x04, 0x00, len(aid_bytes)] + list(aid_bytes)
            return self.send_apdu(select_cmd, verbose=verbose)
        except Exception as e:
            return {'success': False, 'message': f'Invalid AID: {e}'}

    def _get_card_details(self, verbose: bool = False) -> Dict:
        """Get detailed card information"""
        result = {
            'success': False,
            'pan': None,
            'expiry': None,
            'cardholder_name': None,
            'service_code': None
        }
        
        gpo_cmd = [0x80, 0xA8, 0x00, 0x00, 0x02, 0x83, 0x00]
        gpo_result = self.send_apdu(gpo_cmd, verbose=verbose)
        
        if gpo_result['success'] and gpo_result['sw1'] == 0x90:
            if verbose:
                print("✅ Get Processing Options successful")
                
            data_elements = [
                {'tag': [0x5A], 'name': 'PAN', 'desc': 'Primary Account Number'},
                {'tag': [0x5F, 0x24], 'name': 'EXPIRY', 'desc': 'Expiry Date'},
                {'tag': [0x5F, 0x20], 'name': 'CARDHOLDER', 'desc': 'Cardholder Name'},
                {'tag': [0x5F, 0x30], 'name': 'SERVICE', 'desc': 'Service Code'},
            ]
            
            for element in data_elements:
                if len(element['tag']) == 1:
                    get_data_cmd = [0x80, 0xCA, element['tag'][0], 0x00, 0x00]
                else:
                    get_data_cmd = [0x80, 0xCA, element['tag'][0], element['tag'][1], 0x00]
                
                data_result = self.send_apdu(get_data_cmd, verbose=verbose)
                
                if data_result['success'] and data_result['sw1'] == 0x90:
                    if verbose:
                        print(f"✅ {element['desc']}: {data_result['response_hex']}")
                    
                    if element['name'] == 'PAN':
                        result['pan'] = self._parse_pan(data_result['response'])
                    elif element['name'] == 'EXPIRY':
                        result['expiry'] = self._parse_expiry(data_result['response'])
                    elif element['name'] == 'CARDHOLDER':
                        result['cardholder_name'] = self._parse_cardholder_name(data_result['response'])
                    elif element['name'] == 'SERVICE':
                        result['service_code'] = self._parse_service_code(data_result['response'])
                        
            self._read_afl_records(verbose=verbose)
            
            result['success'] = True
            
        return result

    def _parse_pan(self, data: List[int]) -> Optional[str]:
        """Parse Primary Account Number from BCD format"""
        try:
            if not data:
                return None
            pan = ""
            for byte in data:
                high_nibble = (byte >> 4) & 0x0F
                low_nibble = byte & 0x0F
                if high_nibble <= 9:
                    pan += str(high_nibble)
                if low_nibble <= 9:
                    pan += str(low_nibble)
                else:
                    break
            return pan if len(pan) >= 13 else None
        except Exception:
            return None

    def _parse_expiry(self, data: List[int]) -> Optional[str]:
        """Parse expiry date from BCD format (YYMM)"""
        try:
            if len(data) < 2:
                return None
                
            year = ((data[0] >> 4) & 0x0F) * 10 + (data[0] & 0x0F)
            month = ((data[1] >> 4) & 0x0F) * 10 + (data[1] & 0x0F)
            
            if month < 1 or month > 12:
                return None
                
            return f"{year:02d}/{month:02d}"
        except Exception:
            return None

    def _parse_cardholder_name(self, data: List[int]) -> Optional[str]:
        """Parse cardholder name from ASCII data"""
        try:
            if not data:
                return None
                
            name = ''.join([chr(byte) for byte in data if 32 <= byte <= 126])
            return name.strip() if name else None
        except Exception:
            return None

    def _parse_service_code(self, data: List[int]) -> Optional[str]:
        """Parse service code from BCD format"""
        try:
            if len(data) < 2:
                return None
                
            service_code = ""
            for byte in data:
                high_nibble = (byte >> 4) & 0x0F
                low_nibble = byte & 0x0F
                
                if high_nibble <= 9:
                    service_code += str(high_nibble)
                if low_nibble <= 9:
                    service_code += str(low_nibble)
                    
            return service_code if len(service_code) == 3 else None
        except Exception:
            return None

    def _read_afl_records(self, verbose: bool = False):
        """Read Application File Locator records"""
        pass

    def monitor_cards(self, poll_interval: float = 0.1, verbose: bool = False):
        """Monitor for card insertion/removal and NFC cards"""
        if self.monitoring:
            return
            
        self.monitoring = True
        
        def monitor_loop():
            last_contact_status = None
            last_nfc_status = None
            
            while self.monitoring:
                try:
                    # Check contact card status
                    contact_status = self.get_slot_status(verbose=verbose)
                    
                    if contact_status != last_contact_status:
                        if verbose:
                            print(f"📱 Contact card status: {contact_status['status_text']}")
                            
                        if contact_status['card_present'] and not (last_contact_status and last_contact_status['card_present']):
                            self._fire_event('card_inserted', contact_status)
                            power_result = self.power_on_card(verbose=verbose)
                            if power_result['success']:
                                card_type = self.get_card_type_info(verbose=verbose)
                                self._fire_event('card_analyzed', card_type)
                                
                        elif not contact_status['card_present'] and (last_contact_status and last_contact_status['card_present']):
                            self._fire_event('card_removed', contact_status)
                            
                        last_contact_status = contact_status
                    
                    # Check NFC if enabled
                    if self.nfc_enabled:
                        # Ensure RF field is on
                        rf_on_cmd = self.NFC_ENABLE_COMMANDS[0]
                        self._send_ccid_command(rf_on_cmd['cmd'], bytes(rf_on_cmd['data']), verbose=verbose)
                        nfc_status = self.enhanced_nfc_detection(verbose=verbose)
                        
                        if nfc_status != last_nfc_status:
                            if nfc_status['success'] and not (last_nfc_status and last_nfc_status['success']):
                                if verbose:
                                    print(f"📱 NFC card detected: {nfc_status.get('card_data_hex', 'N/A')}")
                                self._fire_event('nfc_card_inserted', nfc_status)
                                
                            elif not nfc_status['success'] and (last_nfc_status and last_nfc_status['success']):
                                if verbose:
                                    print("📱 NFC card removed")
                                self._fire_event('nfc_card_removed', {})
                                
                            last_nfc_status = nfc_status
                    
                    # Check interrupt endpoint
                    if self.ep_interrupt:
                        try:
                            data = self.ep_interrupt.read(8, timeout=10)
                            if verbose:
                                print(f"🔔 Interrupt data: {[hex(x) for x in data]}")
                            if data[0] == self.RDR_TO_PC_NOTIFYSLOTCHANGE:
                                slot_status = data[1] if len(data) > 1 else 0
                                if slot_status & 0x01:
                                    print("🔔 Interrupt: Contact card inserted")
                                    self._fire_event('card_inserted', {'message': 'Contact card detected via interrupt'})
                                else:
                                    print("🔔 Interrupt: Contact card removed")
                                    self._fire_event('card_removed', {'message': 'Contact card removed via interrupt'})
                            else:
                                print(f"🔔 Unknown interrupt: 0x{data[0]:02x}, data: {[hex(x) for x in data[1:]]}")
                                if data[0] in [0x80, 0x81, 0x82, 0x83, 0xFF] or len(data) > 1:
                                    self.nfc_card_present = True
                                    self._fire_event('nfc_card_inserted', {'message': f'NFC card detected via interrupt 0x{data[0]:02x}'})
                                    nfc_status = self.enhanced_nfc_detection(verbose=True)
                                    if nfc_status['success']:
                                        self._fire_event('nfc_card_detected', nfc_status)
                        except usb.core.USBTimeoutError:
                            pass
                        except Exception as e:
                            if verbose:
                                print(f"Interrupt error: {e}")
                    
                    time.sleep(poll_interval)
                    
                except Exception as e:
                    if verbose:
                        print(f"❌ Monitor error: {e}")
                    time.sleep(poll_interval)
                    
        self.monitor_thread = threading.Thread(target=monitor_loop, daemon=True)
        self.monitor_thread.start()
        
        if verbose:
            print("🔄 Card monitoring started")

    def stop_monitoring(self):
        """Stop card monitoring"""
        self.monitoring = False
        if self.monitor_thread:
            self.monitor_thread.join(timeout=2)
        print("⏹️ Card monitoring stopped")

    def disconnect(self):
        """Disconnect from device"""
        self.stop_monitoring()
        
        if self.device:
            try:
                # Turn off RF field
                if self.nfc_enabled:
                    rf_off_cmd = self.NFC_ENABLE_COMMANDS[3]  # ACS RF Field Off
                    self._send_ccid_command(rf_off_cmd['cmd'], bytes(rf_off_cmd['data']))
                usb.util.dispose_resources(self.device)
                self.device = None
                self.connected = False
                self._fire_event('reader_disconnected', {})
                print("🔌 Disconnected from reader")
            except Exception as e:
                print(f"❌ Disconnect error: {e}")

    def get_device_info(self) -> Dict:
        """Get device information"""
        if not self.device:
            return {'connected': False}
            
        try:
            info = {
                'connected': self.connected,
                'vendor_id': f"0x{self.device.idVendor:04x}",
                'product_id': f"0x{self.device.idProduct:04x}",
                'manufacturer': 'Unknown',
                'product': 'Unknown',
                'nfc_enabled': self.nfc_enabled,
                'nfc_field_active': self.nfc_field_active,
                'endpoints': {
                    'out': f"0x{self.ep_out.bEndpointAddress:02x}" if self.ep_out else None,
                    'in': f"0x{self.ep_in.bEndpointAddress:02x}" if self.ep_in else None,
                    'interrupt': f"0x{self.ep_interrupt.bEndpointAddress:02x}" if self.ep_interrupt else None
                }
            }
            
            try:
                info['manufacturer'] = usb.util.get_string(self.device, self.device.iManufacturer)
                info['product'] = usb.util.get_string(self.device, self.device.iProduct)
            except:
                pass
                
            return info
            
        except Exception as e:
            return {'connected': False, 'error': str(e)}

    def run_comprehensive_test(self, verbose: bool = True):
        """Run comprehensive test of all reader capabilities"""
        print("🧪 Running comprehensive CCID reader test...")
        
        # Test 1: Device info
        print("\n1️⃣ Device Information:")
        device_info = self.get_device_info()
        for key, value in device_info.items():
            print(f"   {key}: {value}")
        
        # Test 2: Slot status
        print("\n2️⃣ Slot Status:")
        status = self.get_slot_status(verbose=verbose)
        print(f"   Status: {status['status_text']}")
        print(f"   Card present: {status['card_present']}")
        print(f"   Card active: {status['card_active']}")
        
        # Test 3: Contact card test
        print("\n3️⃣ Contact Card Test:")
        if status['card_present']:
            power_result = self.power_on_card(verbose=verbose)
            if power_result['success']:
                print(f"   ✅ Card powered on: {power_result['message']}")
                if power_result['atr']:
                    print(f"   ATR: {power_result['atr_hex']}")
                    
                card_type = self.get_card_type_info(verbose=verbose)
                if card_type['success']:
                    print(f"   ✅ Card type: {card_type['card_brand']} {card_type['account_type']}")
                    if card_type['pan']:
                        print(f"   PAN: {card_type['pan'][:4]}****{card_type['pan'][-4:]}")
                    if card_type['expiry']:
                        print(f"   Expiry: {card_type['expiry']}")
                    if card_type['cardholder_name']:
                        print(f"   Cardholder: {card_type['cardholder_name']}")
                else:
                    print(f"   ⚠️ Card type detection: {card_type['message']}")
            else:
                print(f"   ❌ Power on failed: {power_result['message']}")
        else:
            print("   ⚠️ No contact card present")
        
        # Test 4: NFC test
        print("\n4️⃣ NFC Test (hold NFC card to reader for 10 seconds):")
        if self.nfc_enabled:
            print("   ✅ NFC enabled")
            for i in range(10):  # Try for 10 seconds
                print(f"   Attempt {i+1}/10...")
                nfc_result = self.enhanced_nfc_detection(verbose=verbose)
                if nfc_result['success']:
                    print(f"   ✅ NFC card detected: {nfc_result['message']}")
                    if nfc_result.get('uid_hex'):
                        print(f"   UID: {nfc_result['uid_hex']}")
                    break
                else:
                    print(f"   ⚠️ No NFC card: {nfc_result['message']}")
                time.sleep(1)
        else:
            print("   ❌ NFC not enabled")
        
        print("\n✅ Comprehensive test completed")

def event_handler(event: CardEvent):
    """Example event handler"""
    timestamp = time.strftime("%H:%M:%S", time.localtime(event.timestamp))
    print(f"🔔 [{timestamp}] Event: {event.event_type}")
    if event.data:
        for key, value in event.data.items():
            if key in ['card_data', 'response', 'atr', 'uid', 'raw_response']:
                continue
            print(f"   {key}: {value}")

def main():
    print("🎯 Complete EMV Card Reader Test (Contact & NFC)")
    print("=" * 40)
    reader = CCIDCardReader()
    reader.add_event_callback(event_handler)
    
    try:
        if not reader.connect():
            print("❌ Failed to connect to reader")
            return

        print("\n📍 Insert a contact card or hold an NFC card near the reader and press Enter...")
        input()
        reader.run_comprehensive_test(verbose=True)
        
        print("\n🔄 Starting card monitoring (press Ctrl+C to stop)...")
        reader.monitor_cards(poll_interval=0.5, verbose=True)
        
        while True:
            time.sleep(1)
            
    except KeyboardInterrupt:
        print("\n⏹️ Stopping...")
    except Exception as e:
        print(f"❌ Error: {e}")
    finally:
        reader.disconnect()

if __name__ == "__main__":
    main()
