import usb.core
import usb.util
import time
from datetime import datetime

class SmartCardReader:
    def __init__(self):
        self.dev = usb.core.find(idVendor=0x2ce3, idProduct=0x9567)
        if self.dev is None:
            raise ValueError("Device not found")
        self.contact_ep_in = None
        self.contact_ep_out = None
        self.nfc_ep_in = None
        self.nfc_ep_out = None
        self._setup_interfaces()
        
        # Card type detection patterns
        self.card_type_patterns = {
            'debit': [
                b'\x84\x07\xA0\x00\x00\x00\x04\x10\x10',  # Mastercard Debit
                b'\x84\x07\xA0\x00\x00\x00\x03\x10\x10',  # Visa Debit
                b'\x84\x07\xA0\x00\x00\x00\x25\x01\x04',  # American Express Debit
            ],
            'credit': [
                b'\x84\x07\xA0\x00\x00\x00\x04\x10\x20',  # Mastercard Credit
                b'\x84\x07\xA0\x00\x00\x00\x03\x10\x20',  # Visa Credit
                b'\x84\x07\xA0\x00\x00\x00\x25\x01\x01',  # American Express Credit
            ]
        }

    def _setup_interfaces(self):
        # Detach kernel drivers
        for cfg in self.dev:
            for intf in cfg:
                if self.dev.is_kernel_driver_active(intf.bInterfaceNumber):
                    self.dev.detach_kernel_driver(intf.bInterfaceNumber)
        
        # Set configuration
        self.dev.set_configuration()
        
        # Get endpoints for both interfaces
        cfg = self.dev.get_active_configuration()
        
        # Interface 0 - Contact Smart Card
        intf_contact = cfg[(0,0)]
        self.contact_ep_in = usb.util.find_descriptor(
            intf_contact,
            custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_IN
        )
        self.contact_ep_out = usb.util.find_descriptor(
            intf_contact,
            custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_OUT
        )
        
        # Interface 1 - Contactless NFC
        intf_nfc = cfg[(1,0)]
        self.nfc_ep_in = usb.util.find_descriptor(
            intf_nfc,
            custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_IN
        )
        self.nfc_ep_out = usb.util.find_descriptor(
            intf_nfc,
            custom_match=lambda e: usb.util.endpoint_direction(e.bEndpointAddress) == usb.util.ENDPOINT_OUT
        )

    def get_card_application_data(self, interface_type='nfc'):
        """Get application data to determine card type"""
        try:
            # Select Payment System Environment (PSE) for contactless
            SELECT_PSE = [0x00, 0xA4, 0x04, 0x00, 0x0E, 0x32, 0x50, 0x41, 0x59, 0x2E, 0x53, 0x59, 0x53, 0x2E, 0x44, 0x44, 0x46, 0x30, 0x31, 0x00]
            
            ep_out = self.nfc_ep_out if interface_type == 'nfc' else self.contact_ep_out
            ep_in = self.nfc_ep_in if interface_type == 'nfc' else self.contact_ep_in
            
            # Send SELECT PSE command
            print(f"{datetime.now().strftime('%H:%M:%S')} - Sending SELECT PSE command")
            ep_out.write(SELECT_PSE)
            time.sleep(0.1)  # Small delay for card response
            response = ep_in.read(255, timeout=1000)
            
            if response and len(response) >= 2:
                print(f"{datetime.now().strftime('%H:%M:%S')} - SELECT PSE Response: {' '.join([f'{x:02X}' for x in response])}")
                # Check for success (90 00)
                if response[-2:] == [0x90, 0x00]:
                    # Read application record
                    READ_RECORD = [0x00, 0xB2, 0x01, 0x0C, 0x00]
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Sending READ RECORD command")
                    ep_out.write(READ_RECORD)
                    time.sleep(0.1)
                    app_data = ep_in.read(255, timeout=1000)
                    print(f"{datetime.now().strftime('%H:%M:%S')} - READ RECORD Response: {' '.join([f'{x:02X}' for x in app_data])}")
                    
                    if app_data and len(app_data) >= 2 and app_data[-2:] == [0x90, 0x00]:
                        return app_data
            else:
                print(f"{datetime.now().strftime('%H:%M:%S')} - Invalid or no response from SELECT PSE")
        except Exception as e:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Error in get_card_application_data: {e}")
        
        # Try direct AID selection if PSE fails
        for card_type, patterns in self.card_type_patterns.items():
            for aid in patterns:
                try:
                    SELECT_AID = [0x00, 0xA4, 0x04, 0x00, len(aid)] + list(aid)
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Trying direct AID selection: {' '.join([f'{x:02X}' for x in aid])}")
                    ep_out.write(SELECT_AID)
                    time.sleep(0.1)
                    response = ep_in.read(255, timeout=1000)
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Direct AID Response: {' '.join([f'{x:02X}' for x in response])}")
                    
                    if response and len(response) >= 2 and response[-2:] == [0x90, 0x00]:
                        return response
                except Exception as e:
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Direct AID selection failed: {e}")
                    continue
        
        return None

    def analyze_card_type(self, data):
        """Analyze card type from application data or UID"""
        if not data or len(data) == 0:
            return "Unknown"

        # Check against known AID patterns
        for card_type, patterns in self.card_type_patterns.items():
            for pattern in patterns:
                pattern_len = len(pattern)
                if len(data) >= pattern_len and data[:pattern_len] == pattern:
                    return card_type.capitalize()

        # Fallback to UID-based analysis (less reliable)
        hex_string = ''.join([f'{x:02X}' for x in data])
        print(f"{datetime.now().strftime('%H:%M:%S')} - Analyzing data: {hex_string}")
        
        if len(data) >= 4:
            first_byte = data[0]
            if first_byte == 0x04:  # ISO14443 Type A
                if len(data) > 1:
                    second_byte = data[1]
                    if second_byte in [0x00, 0x01, 0x02, 0x03]:
                        return "Debit (Uncertain)"
                    elif second_byte in [0x10, 0x11, 0x12, 0x13]:
                        return "Credit (Uncertain)"
        
        return "Payment Card (Type Unknown)"

    def get_detailed_card_info(self, interface_type='nfc'):
        """Get detailed card information for type detection"""
        try:
            # Try different APDU commands to get card information
            commands = [
                [0x00, 0xA4, 0x04, 0x00, 0x07, 0xA0, 0x00, 0x00, 0x00, 0x04, 0x10, 0x10],  # Mastercard
                [0x00, 0xA4, 0x04, 0x00, 0x07, 0xA0, 0x00, 0x00, 0x00, 0x03, 0x10, 0x10],  # Visa
                [0x00, 0xA4, 0x04, 0x00, 0x07, 0xA0, 0x00, 0x00, 0x00, 0x25, 0x01, 0x01],  # Amex
            ]
            
            for cmd in commands:
                try:
                    if interface_type == 'nfc':
                        self.nfc_ep_out.write(cmd)
                        response = self.nfc_ep_in.read(255, timeout=500)
                    else:
                        self.contact_ep_out.write(cmd)
                        response = self.contact_ep_in.read(255, timeout=500)
                    
                    if response and len(response) > 2:
                        # Check if response indicates success (90 00)
                        if response[-2:] == [0x90, 0x00]:
                            return self.analyze_card_type(response)
                except:
                    continue
        except:
            pass
        return "Unknown"

    def read_contact_card(self):
        """Read from contact interface (EMV chip)"""
        GET_UID = [0xFF, 0xCA, 0x00, 0x00, 0x00]  # May need adjustment
        try:
            self.contact_ep_out.write(GET_UID)
            data = self.contact_ep_in.read(16, timeout=100)
            return data
        except usb.core.USBError as e:
            if e.errno == 110:  # Timeout
                return None
            raise

    def read_nfc_card(self):
        """Read from contactless interface (NFC)"""
        # Different commands may be needed for NFC
        WAKEUP = [0xFF, 0x00, 0x00, 0x00, 0x04, 0xD4, 0x4A, 0x01, 0x00]
        try:
            self.nfc_ep_out.write(WAKEUP)
            data = self.nfc_ep_in.read(32, timeout=100)
            return data
        except usb.core.USBError as e:
            if e.errno == 110:  # Timeout
                return None
            raise

    def read_card_data_after_detection(self, interface_type='nfc'):
        """Read actual card data after card is detected"""
        print(f"{datetime.now().strftime('%H:%M:%S')} - Trying to read card data from {interface_type} interface...")
        
        try:
            # Try application data first
            app_data = self.get_card_application_data(interface_type)
            if app_data:
                return app_data

            # Fallback to basic commands
            ep_out = self.nfc_ep_out if interface_type == 'nfc' else self.contact_ep_out
            ep_in = self.nfc_ep_in if interface_type == 'nfc' else self.contact_ep_in
            
            commands = [
                ([0xFF, 0xCA, 0x00, 0x00, 0x00], "Get UID", 500),
                ([0x00, 0xA4, 0x04, 0x00, 0x00], "Select Root", 500),
            ]
            
            for cmd, desc, timeout in commands:
                try:
                    print(f"{datetime.now().strftime('%H:%M:%S')} - Trying: {desc}")
                    ep_out.write(cmd)
                    time.sleep(0.1)
                    response = ep_in.read(255, timeout=timeout)
                    print(f"{datetime.now().strftime('%H:%M:%S')} - {desc} Response: {' '.join([f'{x:02X}' for x in response])}")
                    
                    if response and len(response) > 2 and response[-2:] == [0x90, 0x00]:
                        return response
                except Exception as e:
                    print(f"{datetime.now().strftime('%H:%M:%S')} - {desc} failed: {e}")
                    continue
        except Exception as e:
            print(f"{datetime.now().strftime('%H:%M:%S')} - Error reading card data: {e}")
        
        return None

    def monitor_cards(self):
        print(f"{datetime.now().strftime('%H:%M:%S')} - Monitoring started (Ctrl+C to stop)")
        last_contact_state = None
        last_nfc_state = None
        
        try:
            while True:
                # Check contact interface
                contact_data = self.read_contact_card()
                if contact_data:
                    hex_data = ' '.join([f'{x:02X}' for x in contact_data])
                    print(f"{datetime.now().strftime('%H:%M:%S')} - EMV Card: {hex_data}")
                    
                    if hex_data == '50 03' and last_contact_state != '50 03':
                        print(f"{datetime.now().strftime('%H:%M:%S')} - EMV Card detected, reading card data...")
                        time.sleep(0.2)
                        card_data = self.read_card_data_after_detection('contact')
                        if card_data:
                            card_type = self.analyze_card_type(card_data)
                            print(f"{datetime.now().strftime('%H:%M:%S')} - EMV Card Type: {card_type}")
                            print(f"{datetime.now().strftime('%H:%M:%S')} - Card Data: {' '.join([f'{x:02X}' for x in card_data])}")
                        else:
                            print(f"{datetime.now().strftime('%H:%M:%S')} - EMV Card Type: Unable to read card data")
                            print(f"{datetime.now().strftime('%H:%M:%S')} - EMV Card Type: Payment Card (Unable to determine Debit/Credit)")
                    
                    last_contact_state = hex_data
                    time.sleep(0.5)
                
                # Check NFC interface
                nfc_data = self.read_nfc_card()
                if nfc_data:
                    hex_data = ' '.join([f'{x:02X}' for x in nfc_data])
                    print(f"{datetime.now().strftime('%H:%M:%S')} - NFC Card: {hex_data}")
                    
                    if hex_data == '50 03' and last_nfc_state != '50 03':
                        print(f"{datetime.now().strftime('%H:%M:%S')} - NFC Card detected, reading card data...")
                        time.sleep(0.2)
                        card_data = self.read_card_data_after_detection('nfc')
                        if card_data:
                            card_type = self.analyze_card_type(card_data)
                            print(f"{datetime.now().strftime('%H:%M:%S')} - NFC Card Type: {card_type}")
                            print(f"{datetime.now().strftime('%H:%M:%S')} - Card Data: {' '.join([f'{x:02X}' for x in card_data])}")
                        else:
                            print(f"{datetime.now().strftime('%H:%M:%S')} - NFC Card Type: Unable to read card data")
                            print(f"{datetime.now().strftime('%H:%M:%S')} - NFC Card Type: Payment Card (Unable to determine Debit/Credit)")
                    
                    last_nfc_state = hex_data
                    time.sleep(0.5)
                
                time.sleep(0.1)
        except KeyboardInterrupt:
            print("\nMonitoring stopped")
            usb.util.dispose_resources(self.dev)

if __name__ == '__main__':
    reader = SmartCardReader()
    reader.monitor_cards()