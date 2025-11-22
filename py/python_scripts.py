import asyncio
from bleak import BleakScanner

import uvicorn
from fastapi.middleware.cors import CORSMiddleware
import statistics
import json
from pathlib import Path
import time
import math
from collections import defaultdict, deque
from pymodbus.client import ModbusSerialClient as ModbusClient
import struct

# Beacon configuration paths
#!/usr/bin/env python3

from typing import Dict, List, Optional, Tuple
import subprocess
import re

import numpy as np
from scipy.spatial import distance
import heapq
from fastapi import FastAPI, HTTPException, Form
from pydantic import BaseModel
import os
import random
import serial

# Add card reader imports
from bothcard import ImprovedCardReader
import smtplib
from email.mime.text import MIMEText
from email.mime.multipart import MIMEMultipart
import os
from datetime import datetime



# Single FastAPI app instance
app = FastAPI(title="Smart Shopping Cart Beacon Tracker")

# Configure CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
    allow_credentials=True,
)

# Add email configuration at the top of your file
EMAIL_CONFIG = {
    "smtp_server": "smtp.gmail.com",
    "smtp_port": 587,
    "sender_email": "ali.safari.mog@gmail.com",  # Replace with your email
    "sender_password": "xkdh xgxx cwuw fgtu",   # Replace with your app password
    "sender_name": "Smart Shopping Cart"
}
# Add these endpoints to your FastAPI backend (server.py)


class CalibrationCommand(BaseModel):
    command: str
    step: str

# Calibration configuration
CALIBRATION_CONFIG = {
    "range": {
        "command": "0581002710BD",
        "description": "Set range (0-10kg)",
        "response_expected": True
    },
    "division": {
        "command": "058200001C8B",
        "description": "Set division value",
        "response_expected": True
    },
    "weight": {
        "command": "058300006473",
        "description": "Set calibration weight (1kg)",
        "response_expected": True
    },
    "zero": {
        "command": "05850000018B",
        "description": "Zero the scale (ensure basket reads zero)",
        "response_expected": True
    },
    "noload": {
        "command": "05A7000000AC",
        "description": "Calibrate no-load (empty scale)",
        "response_expected": True
    },
    "calibrate": {
        "command": "05A1000000A6",
        "description": "Calibrate first section (1kg weight)",
        "response_expected": True
    }
}

def send_calibration_command_serial(hex_command: str, port='/dev/ttyUSB0', baudrate=9600, timeout=3):
    """
    Send calibration command to loadcell via serial port
    
    Args:
        hex_command: Hex string command (e.g., "0581002710BD")
        port: Serial port device
        baudrate: Serial port baud rate
        timeout: Read timeout in seconds
    
    Returns:
        dict with status and response data
    """
    try:
        # Convert hex string to bytes
        command_bytes = bytes.fromhex(hex_command.replace(' ', ''))
        
        print(f"📤 Sending calibration command: {hex_command}")
        
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Send command
            bytes_sent = ser.write(command_bytes)
            ser.flush()
            
            print(f"✓ Sent {bytes_sent} bytes")
            
            # Wait for response
            time.sleep(0.5)
            
            response_data = b''
            start_time = time.time()
            
            while time.time() - start_time < timeout:
                if ser.in_waiting > 0:
                    chunk = ser.read(ser.in_waiting)
                    response_data += chunk
                
                if len(response_data) >= 7:  # Minimum response length
                    break
                
                time.sleep(0.05)
            
            if response_data:
                hex_response = response_data.hex()
                print(f"✓ Received response: {hex_response}")
                
                return {
                    "status": "success",
                    "command": hex_command,
                    "response": hex_response,
                    "bytes_received": len(response_data),
                    "message": "Command sent successfully"
                }
            else:
                print(f"⚠️ No response received")
                return {
                    "status": "success",
                    "command": hex_command,
                    "response": None,
                    "bytes_received": 0,
                    "message": "Command sent (no response expected)"
                }
    
    except serial.SerialException as e:
        print(f"❌ Serial error: {e}")
        return {
            "status": "error",
            "error": f"Serial port error: {str(e)}",
            "command": hex_command
        }
    except ValueError as e:
        print(f"❌ Invalid hex command: {e}")
        return {
            "status": "error",
            "error": f"Invalid command format: {str(e)}",
            "command": hex_command
        }
    except Exception as e:
        print(f"❌ Unexpected error: {e}")
        return {
            "status": "error",
            "error": f"Unexpected error: {str(e)}",
            "command": hex_command
        }

@app.post("/calibrate")
async def calibrate_loadcell(calibration: CalibrationCommand):
    """
    Execute a loadcell calibration step
    
    Request body:
    {
        "command": "0581002710BD",
        "step": "range"
    }
    
    Response:
    {
        "status": "success",
        "step": "range",
        "message": "Calibration step completed",
        "response": "hex_response_data"
    }
    """
    try:
        # Validate command
        if not calibration.command:
            return {
                "status": "error",
                "error": "Command is required"
            }
        
        step_info = CALIBRATION_CONFIG.get(calibration.step)
        if step_info:
            print(f"📋 Executing calibration step: {calibration.step} - {step_info['description']}")
        else:
            print(f"📋 Executing custom calibration command")
        
        # Send command
        result = send_calibration_command_serial(calibration.command)
        
        if result["status"] == "success":
            return {
                "status": "success",
                "step": calibration.step,
                "message": f"Calibration step '{calibration.step}' completed successfully",
                "response": result.get("response"),
                "bytes_received": result.get("bytes_received")
            }
        else:
            return {
                "status": "error",
                "step": calibration.step,
                "error": result.get("error"),
                "message": f"Calibration step '{calibration.step}' failed"
            }
    
    except Exception as e:
        print(f"❌ Calibration error: {e}")
        return {
            "status": "error",
            "error": str(e),
            "message": "Calibration failed"
        }

@app.get("/calibration-info")
async def get_calibration_info():
    """Get available calibration commands and their descriptions"""
    return {
        "calibration_steps": CALIBRATION_CONFIG,
        "total_steps": len(CALIBRATION_CONFIG),
        "sequence": list(CALIBRATION_CONFIG.keys()),
        "instructions": {
            "range": "Sets the measurement range to 0-10kg",
            "division": "Sets the division value for precision",
            "weight": "Sets the calibration weight to 1kg",
            "zero": "Zeros the scale to ensure basket reads zero",
            "noload": "Calibrates the zero point (scale must be empty)",
            "calibrate": "Calibrates with known weight (place 1kg on scale)"
        }
    }

@app.post("/calibration-sequence")
async def run_calibration_sequence():
    """
    Run the complete calibration sequence automatically
    
    Returns progress of each step
    """
    try:
        results = {
            "status": "running",
            "steps_completed": [],
            "steps_failed": [],
            "total_steps": len(CALIBRATION_CONFIG),
            "current_step": 0,
            "message": "Calibration sequence started"
        }
        
        for step_num, (step_key, step_config) in enumerate(CALIBRATION_CONFIG.items(), 1):
            print(f"\n🔧 Running calibration step {step_num}/{len(CALIBRATION_CONFIG)}: {step_key}")
            
            results["current_step"] = step_num
            
            # Special instructions
            if step_key == "noload":
                print("⚠️ IMPORTANT: Ensure scale tray is empty!")
                time.sleep(2)  # Give user time to prepare
            elif step_key == "calibrate":
                print("⚠️ IMPORTANT: Place 1kg weight on scale!")
                time.sleep(2)  # Give user time to prepare
            
            # Send command
            result = send_calibration_command_serial(step_config["command"])
            
            if result["status"] == "success":
                results["steps_completed"].append({
                    "step": step_key,
                    "command": step_config["command"],
                    "response": result.get("response")
                })
                print(f"✓ Step {step_key} completed")
            else:
                results["steps_failed"].append({
                    "step": step_key,
                    "error": result.get("error")
                })
                print(f"✗ Step {step_key} failed: {result.get('error')}")
            
            # Delay between steps
            time.sleep(1)
        
        results["status"] = "completed" if not results["steps_failed"] else "completed_with_errors"
        results["message"] = f"Calibration sequence completed: {len(results['steps_completed'])} successful, {len(results['steps_failed'])} failed"
        
        print(f"\n{'='*50}")
        print(f"Calibration Summary:")
        print(f"✓ Successful: {len(results['steps_completed'])}")
        print(f"✗ Failed: {len(results['steps_failed'])}")
        print(f"{'='*50}\n")
        
        return results
    
    except Exception as e:
        print(f"❌ Calibration sequence error: {e}")
        return {
            "status": "error",
            "error": str(e),
            "message": "Calibration sequence failed"
        }

@app.post("/verify-calibration")
async def verify_calibration():
    """
    Verify calibration by reading weight multiple times
    """
    try:
        print("🔍 Verifying calibration...")
        
        readings = []
        for i in range(5):
            # Use existing weight endpoint
            command_hex = "05a9000000ae"
            result = send_calibration_command_serial(command_hex)
            
            if result["status"] == "success" and result.get("response"):
                weight = hex_to_float(result["response"])
                if weight is not None:
                    readings.append(weight)
                    print(f"   Reading {i+1}: {weight:.4f} kg")
            
            time.sleep(0.5)
        
        if readings:
            avg_weight = sum(readings) / len(readings)
            variance = max(readings) - min(readings)
            
            return {
                "status": "success",
                "readings": readings,
                "average_weight": round(avg_weight, 4),
                "variance": round(variance, 4),
                "stability": "good" if variance < 0.1 else "fair" if variance < 0.5 else "poor",
                "message": f"Calibration verified. Average: {avg_weight:.4f}kg"
            }
        else:
            return {
                "status": "error",
                "error": "Could not read weight for verification",
                "message": "Calibration verification failed"
            }
    
    except Exception as e:
        return {
            "status": "error",
            "error": str(e),
            "message": "Verification failed"
        }
# Card Reader Service Class
class CardReaderService:
    def __init__(self):
        self.reader = ImprovedCardReader()
        self.is_connected = False
    
    def connect_reader(self):
        """Connect to the card reader"""
        try:
            if self.reader.connect():
                self.is_connected = True
                return {"success": True, "message": "Card reader connected"}
            else:
                return {"success": False, "message": "Failed to connect to card reader"}
        except Exception as e:
            return {"success": False, "message": f"Connection error: {str(e)}"}
    
    def disconnect_reader(self):
        """Disconnect from the card reader"""
        try:
            if self.is_connected:
                self.reader.disconnect()
                self.is_connected = False
            return {"success": True, "message": "Card reader disconnected"}
        except Exception as e:
            return {"success": False, "message": f"Disconnection error: {str(e)}"}
    
    def read_card(self):
        """Read card data from NFC or contact card"""
        if not self.is_connected:
            connect_result = self.connect_reader()
            if not connect_result["success"]:
                return connect_result
        
        try:
            # Try contactless first (NFC)
            card_found = False
            
            print("Checking for contactless card...")
            if self.reader.try_contactless_card():
                card_found = True
                print("Contactless card detected and read successfully")
            else:
                print("No contactless card found, checking for contact card...")
                if self.reader.try_contact_card():
                    card_found = True
                    print("Contact card detected and read successfully")
            
            if card_found:
                # Extract card data
                card_data = {
                    "success": True,
                    "card_mode": self.reader.card_data.get('card_mode', 'unknown'),
                    "card_type": self.reader.card_data.get('card_type', 'Unknown'),
                    "pan": self.reader.card_data.get('pan', ''),
                    "cardholder_name": self.reader.card_data.get('cardholder_name', ''),
                    "expiry_date": self.reader.card_data.get('expiry_date', ''),
                    "security_code": self.reader.card_data.get('security_code', ''),
                    "service_code": self.reader.card_data.get('service_code', ''),
                    "application_label": self.reader.card_data.get('application_label', ''),
                    "issuer_country": self.reader.card_data.get('issuer_country', ''),
                    "currency_code": self.reader.card_data.get('currency_code', ''),
                    "atr": self.reader.card_data.get('atr', '')
                }
                
                # Debug logging
                print(f"🔍 Card data extracted:")
                print(f"   Card Type: {card_data['card_type']}")
                print(f"   Application Label: {card_data['application_label']}")
                print(f"   Service Code: {card_data['service_code']}")
                print(f"   PAN: {card_data['pan']}")
                
                # Determine if it's credit or debit based on card type and service code
                is_credit = self.determine_card_category(card_data)
                card_data["is_credit_card"] = is_credit
                
                print(f"🎯 Final determination: {'Credit' if is_credit else 'Debit'} card")
                
                return card_data
            else:
                return {
                    "success": False,
                    "message": "No card detected. Please place your card on the reader or insert it properly."
                }
                
        except Exception as e:
            return {
                "success": False,
                "message": f"Error reading card: {str(e)}"
            }
    
    def determine_card_category(self, card_data):
        """Determine if card is credit or debit based on available information"""
        try:
            # Check application label first (most reliable for debit detection)
            application_label = card_data.get('application_label', '').lower()
            card_type = card_data.get('card_type', '').lower()
            
            # Strong debit indicators in application label or card type
            strong_debit_indicators = [
                'debit', 'checking', 'savings', 'atm', 'maestro', 
                'electron', 'plus', 'interlink', 'star', 'pulse',
                'cirrus', 'visa debit', 'mastercard debit'
            ]
            
            # Strong credit indicators
            strong_credit_indicators = [
                'credit', 'platinum', 'gold', 'premium', 'rewards', 
                'cashback', 'signature', 'infinite', 'world elite',
                'black card', 'centurion'
            ]
            
            combined_text = f"{card_type} {application_label}".lower()
            
            # Check for strong debit indicators first
            for indicator in strong_debit_indicators:
                if indicator in combined_text:
                    print(f"🔍 Debit card detected via indicator: '{indicator}' in '{combined_text}'")
                    return False
            
            # Check for strong credit indicators
            for indicator in strong_credit_indicators:
                if indicator in combined_text:
                    print(f"🔍 Credit card detected via indicator: '{indicator}' in '{combined_text}'")
                    return True
            
            # Check service code (if available)
            service_code = card_data.get('service_code', '')
            if service_code and len(service_code) >= 3:
                # Third digit of service code indicates card type
                third_digit = service_code[2]
                if third_digit in ['2', '3', '4', '5']:  # Usually debit cards
                    print(f"🔍 Debit card detected via service code: {service_code}")
                    return False
                elif third_digit in ['0', '1', '6', '7']:  # Usually credit cards
                    print(f"🔍 Credit card detected via service code: {service_code}")
                    return True
            
            # Additional check for Visa/Mastercard debit patterns
            if 'visa' in combined_text:
                # Look for specific Visa debit patterns
                visa_debit_patterns = ['visa debit', 'visa electron', 'visa plus']
                for pattern in visa_debit_patterns:
                    if pattern in combined_text:
                        print(f"🔍 Visa debit detected via pattern: '{pattern}'")
                        return False
                
                # If it's just "visa" without debit indicators, likely credit
                if not any(indicator in combined_text for indicator in strong_debit_indicators):
                    print(f"🔍 Assuming Visa credit card (no debit indicators found)")
                    return True
            
            if 'mastercard' in combined_text or 'master card' in combined_text:
                # Look for specific Mastercard debit patterns
                mc_debit_patterns = ['mastercard debit', 'maestro', 'cirrus']
                for pattern in mc_debit_patterns:
                    if pattern in combined_text:
                        print(f"🔍 Mastercard debit detected via pattern: '{pattern}'")
                        return False
            
            # Check PAN (Primary Account Number) ranges for debit cards
            pan = card_data.get('pan', '')
            if pan:
                # Remove masking and get first 6 digits (BIN - Bank Identification Number)
                clean_pan = ''.join(filter(str.isdigit, pan))
                if len(clean_pan) >= 6:
                    bin_number = clean_pan[:6]
                    
                    # Some known debit BIN ranges (this is a simplified check)
                    # In production, you'd use a comprehensive BIN database
                    known_debit_bins = [
                        # Visa Debit common ranges
                        '400115', '404117', '404118', '404119', '411111',
                        '422793', '428542', '431940', '451416', '454742',
                        # Mastercard Debit common ranges  
                        '516193', '517805', '520474', '527347', '530990',
                        '531095', '533155', '535825', '536120', '540696'
                    ]
                    
                    if bin_number in known_debit_bins:
                        print(f"🔍 Debit card detected via BIN: {bin_number}")
                        return False
            
            # If we can't determine definitively, check for any mention of "debit"
            if 'debit' in combined_text:
                print(f"🔍 Debit card detected via 'debit' keyword in: '{combined_text}'")
                return False
            
            # Default to credit if uncertain (but log this for debugging)
            print(f"⚠️ Unable to determine card type definitively. Combined text: '{combined_text}'. Defaulting to credit.")
            print(f"   Card data: {card_data}")
            return True
            
        except Exception as e:
            print(f"❌ Error determining card category: {e}")
            # Default to credit if any error occurs
            return True

# Global card reader service instance
card_service = CardReaderService()

# Card Reader API Endpoints
@app.post("/card/connect")
async def connect_card_reader():
    """Connect to the card reader"""
    try:
        result = card_service.connect_reader()
        return result
    except Exception as e:
        return {
            "success": False,
            "message": f"Connection error: {str(e)}"
        }

@app.post("/card/disconnect")
async def disconnect_card_reader():
    """Disconnect from the card reader"""
    try:
        result = card_service.disconnect_reader()
        return result
    except Exception as e:
        return {
            "success": False,
            "message": f"Disconnection error: {str(e)}"
        }

@app.post("/card/read")
async def read_card():
    """Read card data from NFC or contact card"""
    try:
        result = card_service.read_card()
        return result
    except Exception as e:
        return {
            "success": False,
            "message": f"Card reading error: {str(e)}"
        }

@app.get("/card/status")
async def get_card_reader_status():
    """Get card reader connection status"""
    return {
        "connected": card_service.is_connected,
        "reader_available": True,
        "timestamp": time.time()
    }

@app.post("/card/test")
async def test_card_reader():
    """Test card reader functionality"""
    try:
        # Test connection
        connect_result = card_service.connect_reader()
        if not connect_result["success"]:
            return {
                "success": False,
                "message": "Card reader connection test failed",
                "details": connect_result
            }
        
        # Test basic functionality
        return {
            "success": True,
            "message": "Card reader test successful",
            "connected": card_service.is_connected,
            "ready_for_reading": True
        }
        
    except Exception as e:
        return {
            "success": False,
            "message": f"Card reader test failed: {str(e)}"
        }

# Email sending functionality for payment completion
@app.post("/payment/send-email")
async def send_payment_email(
    email: str = Form(...),
    total_amount: float = Form(...),
    card_type: str = Form(...),
    cardholder_name: str = Form(...),
    is_credit: bool = Form(...)
):
    """Send payment confirmation email"""
    try:
        # Create email content
        subject = "Payment Confirmation - Smart Shopping Cart"
        
        # Create HTML email body
        html_body = f"""
        <!DOCTYPE html>
        <html>
        <head>
            <style>
                body {{ font-family: Arial, sans-serif; line-height: 1.6; color: #333; }}
                .container {{ max-width: 600px; margin: 0 auto; padding: 20px; }}
                .header {{ background-color: #4CAF50; color: white; padding: 20px; text-align: center; }}
                .content {{ padding: 20px; background-color: #f9f9f9; }}
                .details {{ background-color: white; padding: 15px; margin: 10px 0; border-radius: 5px; }}
                .footer {{ text-align: center; padding: 20px; color: #666; }}
                .success {{ color: #4CAF50; font-weight: bold; }}
            </style>
        </head>
        <body>
            <div class="container">
                <div class="header">
                    <h1>Payment Confirmation</h1>
                </div>
                <div class="content">
                    <p>Dear {cardholder_name},</p>
                    
                    <p class="success">✅ Your payment has been processed successfully!</p>
                    
                    <div class="details">
                        <h3>Payment Details:</h3>
                        <p><strong>Amount:</strong> ${total_amount:.2f}</p>
                        <p><strong>Card Type:</strong> {card_type}</p>
                        <p><strong>Payment Method:</strong> {'Credit Card' if is_credit else 'Debit Card'}</p>
                        <p><strong>Transaction Date:</strong> {time.strftime('%Y-%m-%d %H:%M:%S')}</p>
                        <p><strong>Transaction ID:</strong> TXN{int(time.time())}</p>
                    </div>
                    
                    <p>Thank you for shopping with us!</p>
                </div>
                <div class="footer">
                    <p>Best regards,<br>Smart Shopping Cart Team</p>
                    <p><small>This is an automated message. Please do not reply to this email.</small></p>
                </div>
            </div>
        </body>
        </html>
        """
        
        # Send the email
        success = send_email_smtp(
            to_email=email,
            subject=subject,
            html_body=html_body
        )
        
        if success:
            print(f"📧 Email successfully sent to {email}")
            return {
                "success": True,
                "message": "Payment confirmation email sent successfully",
                "email_sent_to": email
            }
        else:
            print(f"❌ Failed to send email to {email}")
            return {
                "success": False,
                "message": "Failed to send email. Please check your email address."
            }
        
    except Exception as e:
        print(f"❌ Email sending error: {str(e)}")
        return {
            "success": False,
            "message": f"Failed to send email: {str(e)}"
        }

def send_email_smtp(to_email: str, subject: str, html_body: str) -> bool:
    """Send email using SMTP"""
    try:
        from email.mime.text import MIMEText
        from email.mime.multipart import MIMEMultipart
        import smtplib
        
        # Create message
        msg = MIMEMultipart('alternative')
        msg['Subject'] = subject
        msg['From'] = f"{EMAIL_CONFIG['sender_name']} <{EMAIL_CONFIG['sender_email']}>"
        msg['To'] = to_email
        
        # Create HTML part
        html_part = MIMEText(html_body, 'html')
        msg.attach(html_part)
        
        # Create SMTP session
        server = smtplib.SMTP(EMAIL_CONFIG['smtp_server'], EMAIL_CONFIG['smtp_port'])
        server.starttls()  # Enable TLS encryption
        server.login(EMAIL_CONFIG['sender_email'], EMAIL_CONFIG['sender_password'])
        
        # Send email
        text = msg.as_string()
        server.sendmail(EMAIL_CONFIG['sender_email'], to_email, text)
        server.quit()
        
        return True
        
    except smtplib.SMTPAuthenticationError:
        print("❌ SMTP Authentication failed. Check email credentials.")
        return False
    except smtplib.SMTPRecipientsRefused:
        print(f"❌ Recipient email address refused: {to_email}")
        return False
    except smtplib.SMTPException as e:
        print(f"❌ SMTP error: {str(e)}")
        return False
    except Exception as e:
        print(f"❌ General email error: {str(e)}")
        return False
def hex_to_float(hex_string):
    """Convert hex response to float weight in kilograms with proper sign handling"""
    try:
        # Remove any spaces and convert hex string to bytes
        hex_bytes = bytes.fromhex(hex_string.replace(' ', ''))
        print(f"Raw response bytes: {[f'0x{b:02x}' for b in hex_bytes]}")
        
        # Check for expected response length (7 bytes)
        if len(hex_bytes) != 7:
            print(f"Unexpected response length: {len(hex_bytes)} bytes")
            return None
        
        # Check the second byte for sign information
        second_byte = hex_bytes[1]
        print(f"Second byte (sign indicator): 0x{second_byte:02x}")
        
        # Determine if weight is negative based on second byte
        is_negative = (second_byte == 0x50)  # 0x50 indicates negative
        
        # Extract bytes 4-6 (indices 3:6) for 24-bit weight data
        weight_bytes = hex_bytes[3:6]
        print(f"Weight bytes (4-6): {weight_bytes.hex()}")
        
        # Convert to integer (big-endian for this format)
        weight_raw = int.from_bytes(weight_bytes, byteorder='big')
        print(f"Weight raw value: {weight_raw}")
        
        # Convert to kilograms (divide by 1000 for 3 decimal places)
        weight_kg = weight_raw / 1000.0
        
        # Apply sign
        if is_negative:
            weight_kg = -weight_kg
            print(f"Weight in kilograms (NEGATIVE): {weight_kg:.4f}")
        else:
            print(f"Weight in kilograms (POSITIVE): {weight_kg:.4f}")
        
        return weight_kg
    
    except Exception as e:
        print(f"Error converting hex to float: {e}")
        return None
        




@app.get("/weight")
async def get_weight():
    """Robust weight reading with better error handling"""
    command_hex = "05a9000000ae"
    command = bytes.fromhex(command_hex)
    
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=2) as ser:
            # Configure serial port for better reliability
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Wait longer for scale to stabilize
            time.sleep(0.2)
            
            # Send command
            bytes_sent = ser.write(command)
            ser.flush()
            
            # Wait for complete response
            time.sleep(0.1)
            
            # Read with timeout
            start_time = time.time()
            response_data = b''
            
            while time.time() - start_time < 1.0:  # 1 second timeout
                if ser.in_waiting > 0:
                    chunk = ser.read(ser.in_waiting)
                    response_data += chunk
                    
                    # Check if we have a complete response (7 bytes expected)
                    if len(response_data) >= 7:
                        break
                
                time.sleep(0.01)  # Small delay
            
            if len(response_data) >= 7:
                # Take only the first 7 bytes
                response_data = response_data[:7]
                hex_response = response_data.hex()
                print(f"Complete response: {hex_response}")
                
                weight = hex_to_float(hex_response)
                if weight is not None:
                    return {
                        "weight": weight,
                        "raw_response": hex_response,
                        "response_length": len(response_data)
                    }
                else:
                    return {
                        "error": "Failed to convert weight",
                        "raw_response": hex_response,
                        "response_length": len(response_data)
                    }
            else:
                return {
                    "error": "Incomplete response",
                    "raw_response": response_data.hex() if response_data else "no_data",
                    "response_length": len(response_data)
                }
                
    except Exception as e:
        return {"error": str(e)}

@app.get("/weightPlu")
async def get_weight_plu():
    """Test the exact command 05a9000000ae with verification and float conversion"""
    
    # Verify the command is correct
    command_hex = "05a9000000ae"
    command = bytes.fromhex(command_hex)
    
    try:
        with serial.Serial('/dev/ttyUSB0', 9600, timeout=3) as ser:
            print("Serial port opened successfully")
            
            # Clear buffers
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            
            # Wait for stabilization
            time.sleep(0.5)
            
            print("Sending command...")
            bytes_sent = ser.write(command)
            ser.flush()
            
            print(f"Bytes sent: {bytes_sent}")
            
            # Try multiple read attempts
            for i in range(2):
                time.sleep(0.5)
                
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting)
                    hex_response = response.hex()
                    weight = hex_to_float(hex_response)
                    if weight is not None:
                        print(f"✓ Response received: {hex_response}")
                        print(f"Weight: {weight:.4f} kg ({weight*1000:.1f} g)")
                        return {"weight": weight}
                    else:
                        print(f"✓ Response received: {hex_response} (failed to convert to float)")
                        return {"weight"}
                
                print(f"Attempt {i+1}: No response")
            
            print("✗ No response after 10 attempts")
            return None
            
    except Exception as e:
        print(f"Error: {e}")
        return None

@app.post("/tare")      
async def tare_scale(port='/dev/ttyUSB0', baudrate=9600, timeout=3):
    """
    Tare the scale (set current weight as zero reference point).
    Returns the weight that was tared.
    """
    try:
        with serial.Serial(port, baudrate, timeout=timeout) as ser:
            print("Serial port opened successfully")
            ser.reset_input_buffer()
            ser.reset_output_buffer()
            time.sleep(0.5)
            
            # Check for initialization
            for _ in range(5):
                if ser.in_waiting > 0:
                    response = ser.read(ser.in_waiting).hex()
                    if response == "0580ca00000d":
                        print("Module is initializing, waiting...")
                        time.sleep(2)
                        continue
                break
            
            # STEP 1: Read current weight before taring
            print("Reading current weight before taring...")
            command_hex = "05a9000000ae"
            weight_command = bytes.fromhex(command_hex)
            
            ser.reset_input_buffer()
            ser.write(weight_command)
            ser.flush()
            time.sleep(0.1)
            
            current_weight = None
            if ser.in_waiting > 0:
                weight_response = ser.read(ser.in_waiting)
                hex_response = weight_response.hex()
                current_weight = hex_to_float(hex_response)
                print(f"Current weight before tare: {current_weight:.4f} kg")
            
            # STEP 2: Perform tare operation
            print("Performing tare operation...")
            tare_command = bytes.fromhex("05 86 00 00 00 8B")
            print(f"Sending tare command: {tare_command.hex()}")
            
            ser.reset_input_buffer()
            ser.write(tare_command)
            ser.flush()
            time.sleep(1.5)
            
            if ser.in_waiting > 0:
                response = ser.read(ser.in_waiting).hex()
                print(f"Tare response: {response}")
                
                # Expected response: 05 80 86 00 00 00 0B
                expected_response = "0580860000000b"
                if response.replace(" ", "").lower() == expected_response:
                    print("✓ Tare successful - Zero reference point updated")
                    return {
                        "status": "success", 
                        "tared_weight": current_weight if current_weight is not None else 0.0,
                        "message": "Tare successful"
                    }
                else:
                    print("✗ Unexpected tare response")
                    return {
                        "status": "error", 
                        "tared_weight": current_weight if current_weight is not None else 0.0,
                        "error": "Unexpected tare response"
                    }
            else:
                print("✗ No response to tare command")
                return {
                    "status": "error", 
                    "tared_weight": current_weight if current_weight is not None else 0.0,
                    "error": "No response to tare command"
                }
               
    except Exception as e:
        print(f"Error during tare operation: {e}")
        return {"status": "error", "error": str(e)}
        

# Add store layout configuration
STORE_LAYOUT_PATH = os.path.expanduser("/home/asmsaf/drovver/data/flutter_assets/theme/store_layout.json")
BEACON_MAC_MAPPING_PATH = "/home/asmsaf/drovver/data/flutter_assets/theme/beacon_mac_mappings.json"  # Load store layout

def load_store_layout():
    global STORE_LAYOUT
    default_layout = {
        "aisles": [
            {"id": 1, "start": {"x": 2, "y": 2}, "end": {"x": 11, "y": 2}, "width": 1},
            {"id": 2, "start": {"x": 2, "y": 5}, "end": {"x": 10, "y": 5}, "width": 1},
            {"id": 3, "start": {"x": 2, "y": 8}, "end": {"x": 10, "y": 8}, "width": 1},
            {"id": 4, "start": {"x": 11, "y": 2}, "end": {"x": 11, "y": 10}, "width": 1},
            {"id": 5, "start": {"x": 14, "y": 2}, "end": {"x": 14, "y": 10}, "width": 1},
            {"id": 6, "start": {"x": 17, "y": 2}, "end": {"x": 17, "y": 10}, "width": 1},
        ],
        "walkways": [
            {"start": {"x": 0, "y": 1}, "end": {"x": 20, "y": 1}},
            {"start": {"x": 0, "y": 6}, "end": {"x": 20, "y": 6}},
            {"start": {"x": 0, "y": 11}, "end": {"x": 20, "y": 11}},
        ]
    }
    try:
        with open(STORE_LAYOUT_PATH, 'r') as f:
            STORE_LAYOUT = json.load(f)
            print(f"✅ Loaded store layout from {STORE_LAYOUT_PATH}")
    except FileNotFoundError:
        print(f"📁 Store layout file not found at {STORE_LAYOUT_PATH}, using default layout")
        STORE_LAYOUT = default_layout
        save_store_layout()
    except Exception as e:
        print(f"❌ Error loading store layout: {e}")
        STORE_LAYOUT = default_layout

def save_store_layout():
    try:
        os.makedirs(os.path.dirname(STORE_LAYOUT_PATH), exist_ok=True)
        with open(STORE_LAYOUT_PATH, 'w') as f:
            json.dump(STORE_LAYOUT, f, indent=2)
        print(f"💾 Saved store layout to {STORE_LAYOUT_PATH}")
    except Exception as e:
        print(f"❌ Error saving store layout: {e}")

# Initialize store layout
load_store_layout()

# Configuration
STORE_WIDTH = 20.0
STORE_HEIGHT = 12.0
HISTORY_SIZE = 10
POSITION_HISTORY_SIZE = 50

# File paths
BEACON_CONFIG_PATH = "/home/asmsaf/drovver/json/beacon_positions.json"
BEACON_CALIBRATION_PATH = "/home/asmsaf/drovver/json/beacon_calibration.json"
POSITION_HISTORY_PATH = "/home/asmsaf/drovver/json/position_history.json"

# Global variables
beacon_positions = {}
beacon_calibration = {}
distance_history = defaultdict(list)
cart_position_history = []
current_cart_position = None
auto_calibration_active = False

# Add these classes and functions before the FastAPI endpoints
# Add these data models after your imports
class NavigationRequest(BaseModel):
    start_x: float
    start_y: float
    end_x: float
    end_y: float

class RouteData(BaseModel):
    id: str
    start: dict
    end: dict
    path: list
    distance: float
    status: str = "active"

# Global variables for navigation
active_routes = {}
route_counter = 0

class NavigationGrid:
    def __init__(self, width_meters=20.0, height_meters=12.0, grid_resolution=0.2):
        self.width_meters = width_meters
        self.height_meters = height_meters
        self.grid_resolution = grid_resolution # meters per grid cell
        
        # Calculate grid dimensions
        self.grid_width = int(width_meters / grid_resolution)
        self.grid_height = int(height_meters / grid_resolution)
        
        # Initialize grid (0 = walkable, 1 = obstacle)
        self.grid = [[0 for _ in range(self.grid_width)] for _ in range(self.grid_height)]
        
        # Add store obstacles (aisles, shelves, etc.)
        self._add_store_obstacles()

    def _add_store_obstacles(self):
        """Add obstacles representing store layout using STORE_LAYOUT"""
        # Add aisles as obstacles
        for aisle in STORE_LAYOUT["aisles"]:
            start_x = int(aisle["start"]["x"] / self.grid_resolution)
            end_x = int(aisle["end"]["x"] / self.grid_resolution)
            start_y = int(aisle["start"]["y"] / self.grid_resolution)
            end_y = int(aisle["end"]["y"] / self.grid_resolution)
            width = int(aisle["width"] / self.grid_resolution) or 1  # Ensure at least 1 cell width

            if start_y == end_y:
                # Horizontal aisle: extend along x-axis, width along y-axis
                for x in range(min(start_x, end_x), max(start_x, end_x) + 1):
                    for y in range(start_y - width//2, start_y + width//2 + 1):
                        if 0 <= x < self.grid_width and 0 <= y < self.grid_height:
                            self.grid[y][x] = 1  # 1 = obstacle
            elif start_x == end_x:
                # Vertical aisle: extend along y-axis, width along x-axis
                for y in range(min(start_y, end_y), max(start_y, end_y) + 1):
                    for x in range(start_x - width//2, start_x + width//2 + 1):
                        if 0 <= x < self.grid_width and 0 <= y < self.grid_height:
                            self.grid[y][x] = 1  # 1 = obstacle
                else:
                    # Warn for invalid (diagonal) aisles
                    print(f"Warning: Aisle {aisle['id']} is neither horizontal nor vertical "
                          f"(start: ({aisle['start']['x']}, {aisle['start']['y']}), "
                          f"end: ({aisle['end']['x']}, {aisle['end']['y']}))")

        # Add perimeter walls
        for x in range(self.grid_width):
            self.grid[0][x] = 1  # Top wall
            self.grid[self.grid_height - 1][x] = 1  # Bottom wall
        for y in range(self.grid_height):
            self.grid[y][0] = 1  # Left wall
            self.grid[y][self.grid_width - 1] = 1  # Right wall

    def meters_to_grid(self, x_meters, y_meters):
        """Convert meter coordinates to grid coordinates"""
        x_grid = int(x_meters / self.grid_resolution)
        y_grid = int(y_meters / self.grid_resolution)
        return max(0, min(x_grid, self.grid_width - 1)), max(0, min(y_grid, self.grid_height - 1))

    def grid_to_meters(self, x_grid, y_grid):
        """Convert grid coordinates to meter coordinates"""
        x_meters = x_grid * self.grid_resolution
        y_meters = y_grid * self.grid_resolution
        return x_meters, y_meters

    def is_walkable(self, x_grid, y_grid):
        """Check if a grid cell is walkable"""
        if 0 <= x_grid < self.grid_width and 0 <= y_grid < self.grid_height:
            return self.grid[y_grid][x_grid] == 0
        return False

class AStarPathfinder:
    def __init__(self, navigation_grid):
        self.grid = navigation_grid
    
    def find_path(self, start_x_meters, start_y_meters, end_x_meters, end_y_meters):
        """Find path using A* algorithm"""
        # Convert to grid coordinates
        start_x, start_y = self.grid.meters_to_grid(start_x_meters, start_y_meters)
        end_x, end_y = self.grid.meters_to_grid(end_x_meters, end_y_meters)
        
        print(f"🗺️ Pathfinding: ({start_x_meters:.1f},{start_y_meters:.1f})m -> ({end_x_meters:.1f},{end_y_meters:.1f})m")
        print(f"🗺️ Grid coords: ({start_x},{start_y}) -> ({end_x},{end_y})")
        
        # Check if start and end are walkable
        if not self.grid.is_walkable(start_x, start_y):
            print(f"❌ Start position not walkable: ({start_x}, {start_y})")
            return None
        
        if not self.grid.is_walkable(end_x, end_y):
            print(f"❌ End position not walkable: ({end_x}, {end_y})")
            return None
        
        # A* algorithm
        open_set = []
        heapq.heappush(open_set, (0, start_x, start_y))
        
        came_from = {}
        g_score = {(start_x, start_y): 0}
        f_score = {(start_x, start_y): self._heuristic(start_x, start_y, end_x, end_y)}
        
        directions = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]
        
        while open_set:
            current_f, current_x, current_y = heapq.heappop(open_set)
            
            if current_x == end_x and current_y == end_y:
                # Reconstruct path
                path = []
                x, y = current_x, current_y
                while (x, y) in came_from:
                    path.append((x, y))
                    x, y = came_from[(x, y)]
                path.append((start_x, start_y))
                path.reverse()
                
                # Convert back to meter coordinates
                meter_path = []
                for x_grid, y_grid in path:
                    x_meters, y_meters = self.grid.grid_to_meters(x_grid, y_grid)
                    meter_path.append({"x": round(x_meters, 2), "y": round(y_meters, 2)})
                
                print(f"✅ Path found with {len(meter_path)} waypoints")
                return meter_path
            
            for dx, dy in directions:
                neighbor_x, neighbor_y = current_x + dx, current_y + dy
                
                if not self.grid.is_walkable(neighbor_x, neighbor_y):
                    continue
                
                # Calculate movement cost (diagonal moves cost more)
                move_cost = 1.414 if dx != 0 and dy != 0 else 1.0
                tentative_g_score = g_score.get((current_x, current_y), float('inf')) + move_cost
                
                if tentative_g_score < g_score.get((neighbor_x, neighbor_y), float('inf')):
                    came_from[(neighbor_x, neighbor_y)] = (current_x, current_y)
                    g_score[(neighbor_x, neighbor_y)] = tentative_g_score
                    f_score[(neighbor_x, neighbor_y)] = tentative_g_score + self._heuristic(neighbor_x, neighbor_y, end_x, end_y)
                    heapq.heappush(open_set, (f_score[(neighbor_x, neighbor_y)], neighbor_x, neighbor_y))
        
        print("❌ No path found")
        return None
    
    def _heuristic(self, x1, y1, x2, y2):
        """Euclidean distance heuristic"""
        return math.sqrt((x2 - x1) ** 2 + (y2 - y1) ** 2)

# Initialize navigation system
navigation_grid = NavigationGrid()
pathfinder = AStarPathfinder(navigation_grid)

# Enhanced Position tracking with better smoothing
class PositionTracker:
    def __init__(self, history_size=10):  # Increased history size for better smoothing
        self.history = deque(maxlen=history_size)
        self.last_position = None
        self.last_update_time = 0
        self.velocity_history = deque(maxlen=5)
        self.suspicious_beacons = set()  # Track beacons causing consistent errors

    def add_position(self, position):
        if not position:
            return self.last_position

        current_time = time.time()
        # Outlier detection
        if len(self.history) >= 3:
            recent_positions = list(self.history)[-5:]  # Use last 5 positions
            avg_x = sum(p['x'] for p in recent_positions) / len(recent_positions)
            avg_y = sum(p['y'] for p in recent_positions) / len(recent_positions)
            distance_from_avg = math.sqrt((position['x'] - avg_x)**2 + (position['y'] - avg_y)**2)
            
            # Stricter threshold for outlier detection
            if distance_from_avg > 3.0:  # Reduced threshold to 3 meters
                print(f"🚫 Rejecting outlier position: {position} (distance: {distance_from_avg:.2f}m from average)")
                return self.last_position or position  # Fallback to last valid position

        # Check for suspicious beacon data
        if self._is_suspicious_position(position):
            print(f"⚠️ Suspicious position detected: {position}")
            return self.last_position or position

        # Add to history
        self.history.append(position)

        # Apply weighted moving average with outlier removal
        if len(self.history) >= 5:
            positions = list(self.history)
            x_values = [p['x'] for p in positions]
            y_values = [p['y'] for p in positions]
            median_x = statistics.median(x_values)
            median_y = statistics.median(y_values)

            filtered_positions = []
            for pos in positions:
                dist_from_median = math.sqrt((pos['x'] - median_x)**2 + (pos['y'] - median_y)**2)
                if dist_from_median <= 2.5:  # Stricter median-based filtering
                    filtered_positions.append(pos)

            if len(filtered_positions) >= 3:
                total_weight = 0
                weighted_x = 0
                weighted_y = 0
                for i, pos in enumerate(filtered_positions):
                    weight = (i + 1) ** 2.0  # Stronger weighting for recent positions
                    weighted_x += pos['x'] * weight
                    weighted_y += pos['y'] * weight
                    total_weight += weight
                smoothed_x = weighted_x / total_weight
                smoothed_y = weighted_y / total_weight
            else:
                smoothed_x = sum(p['x'] for p in filtered_positions) / len(filtered_positions)
                smoothed_y = sum(p['y'] for p in filtered_positions) / len(filtered_positions)

            smoothed_position = {
                'x': round(smoothed_x, 2),
                'y': round(smoothed_y, 2),
                'timestamp': position['timestamp'],
                'confidence': min(1.0, len(filtered_positions) / 5.0)
            }
            self.last_position = smoothed_position
            self.last_update_time = current_time
            return smoothed_position
        else:
            self.last_position = position
            self.last_update_time = current_time
            return position

    def _is_suspicious_position(self, position):
        """Check if a position is suspicious based on velocity and history"""
        if not self.last_position or len(self.history) < 2:
            return False
        # Calculate velocity
        time_diff = position['timestamp'] - self.last_position['timestamp']
        if time_diff <= 0:
            return True
        distance = math.sqrt(
            (position['x'] - self.last_position['x'])**2 +
            (position['y'] - self.last_position['y'])**2
        )
        velocity = distance / time_diff
        if velocity > 2.0:  # Max 2 m/s (walking speed)
            print(f"⚠️ Suspicious velocity: {velocity:.2f} m/s")
            return True
        return False

# Update the position tracker with better parameters
position_tracker = PositionTracker(history_size=8)

def create_navigation_grid(width_meters=20, height_meters=12, resolution=0.2):
    """Create a navigation grid based on store layout"""
    grid_width = int(width_meters / resolution)
    grid_height = int(height_meters / resolution)
    
    # Initialize grid (0 = walkable, 1 = obstacle)
    grid = np.zeros((grid_height, grid_width), dtype=int)
    
    # Mark aisles as obstacles (shelves)
    for aisle in STORE_LAYOUT["aisles"]:
        start_x = int(aisle["start"]["x"] / resolution)
        end_x = int(aisle["end"]["x"] / resolution)
        start_y = int(aisle["start"]["y"] / resolution)
        end_y = int(aisle["end"]["y"] / resolution)
        width = int(aisle["width"] / resolution)
        
        # Mark aisle area as obstacle
        for y in range(start_y, end_y + 1):
            for x in range(start_x - width//2, start_x + width//2 + 1):
                if 0 <= x < grid_width and 0 <= y < grid_height:
                    grid[y, x] = 1
    
    return grid.tolist()

def find_path_astar(start_x, start_y, end_x, end_y, grid):
    """A* pathfinding algorithm"""
    import heapq
    
    rows, cols = len(grid), len(grid[0])
    
    # Directions: 8-way movement
    directions = [(-1,-1), (-1,0), (-1,1), (0,-1), (0,1), (1,-1), (1,0), (1,1)]
    
    def heuristic(a, b):
        return abs(a[0] - b[0]) + abs(a[1] - b[1])
    
    def is_valid(x, y):
        return 0 <= x < cols and 0 <= y < rows and grid[y][x] == 0
    
    start = (int(start_x * 5), int(start_y * 5))  # Convert to grid coordinates
    end = (int(end_x * 5), int(end_y * 5))
    
    if not is_valid(start[0], start[1]) or not is_valid(end[0], end[1]):
        return []
    
    open_set = [(0, start, [])]
    closed_set = set()
    
    while open_set:
        current_cost, current, path = heapq.heappop(open_set)
        
        if current in closed_set:
            continue
            
        closed_set.add(current)
        new_path = path + [current]
        
        if current == end:
            # Convert back to real coordinates
            return [(x/5.0, y/5.0) for x, y in new_path]
        
        for dx, dy in directions:
            next_x, next_y = current[0] + dx, current[1] + dy
            
            if is_valid(next_x, next_y) and (next_x, next_y) not in closed_set:
                cost = len(new_path) + heuristic((next_x, next_y), end)
                heapq.heappush(open_set, (cost, (next_x, next_y), new_path))
    
    return []

@app.post("/calculate-navigation-path")
async def calculate_navigation_path(start_x: float, start_y: float, end_x: float, end_y: float):
    """Calculate navigation path from start to end position"""
    try:
        # Create navigation grid
        grid = create_navigation_grid()
        
        # Find path using A*
        path = find_path_astar(start_x, start_y, end_x, end_y, grid)
        
        if not path:
            return {"error": "No path found"}
        
        # Calculate total distance
        total_distance = 0
        for i in range(1, len(path)):
            dx = path[i][0] - path[i-1][0]
            dy = path[i][1] - path[i-1][1]
            total_distance += (dx*dx + dy*dy)**0.5
        
        return {
            "path": [{"x": x, "y": y} for x, y in path],
            "distance": round(total_distance, 2),
            "waypoints": len(path),
            "grid_info": {
                "width": len(grid[0]),
                "height": len(grid),
                "resolution": 0.2
            }
        }
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/store-layout")
async def get_store_layout():
    """Get store layout information"""
    return {
        "layout": STORE_LAYOUT,
        "dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        },
        "navigation_grid": create_navigation_grid()
    }

beacon_mac_mappings = {}
# Load configuration files
# Update the load_config function
def load_config():
    global beacon_positions, beacon_calibration, beacon_mac_mappings
    
    # Default beacon positions
    default_positions = {
        "D54E": {"x": 20.0, "y": 1.8, "name": "Sleep1"},
        "D5D7": {"x": 1.0, "y": 7.0, "name": "living1"},
        "EFDB": {"x": 8.0, "y": 1.0, "name": "living2"},
        "F168": {"x": 18.0, "y": 5.0, "name": "Sleep2"},
        "F1A5": {"x": 5.0, "y": 11.0, "name": "Kitchen"}
    }
    
    # Default beacon calibration
    default_calibration = {
        "D54E": {"tx_power": -51, "n": 2.0},
        "D5D7": {"tx_power": -37, "n": 2.0},
        "EFDB": {"tx_power": -41, "n": 2.0},
        "F168": {"tx_power": -47, "n": 2.0},
        "F1A5": {"tx_power": -47, "n": 2.0}
    }
    
    # Default MAC mappings
    default_mac_mappings = {
        "48872D7AD54E": "D54E",
        "48872D7CF168": "F168",
        "48872D7BEFDB": "EFDB",
        "48872D7AD5D7": "D5D7",
        "48872D7CF1A5": "F1A5"
    }
    
    # Load beacon positions
    try:
        with open(BEACON_CONFIG_PATH, 'r') as f:
            beacon_positions = json.load(f)
        print(f"✅ Loaded beacon positions: {beacon_positions}")
    except FileNotFoundError:
        beacon_positions = default_positions
        save_beacon_positions()
        print(f"📁 Created default beacon positions file")
    except Exception as e:
        print(f"❌ Error loading beacon positions: {e}")
        beacon_positions = default_positions
    
    # Load beacon calibration
    try:
        with open(BEACON_CALIBRATION_PATH, 'r') as f:
            beacon_calibration = json.load(f)
        print(f"✅ Loaded beacon calibration: {beacon_calibration}")
    except FileNotFoundError:
        beacon_calibration = default_calibration
        save_beacon_calibration()
        print(f"📁 Created default beacon calibration file")
    except Exception as e:
        print(f"❌ Error loading beacon calibration: {e}")
        beacon_calibration = default_calibration
    
    # Load MAC address mappings
    try:
        with open(BEACON_MAC_MAPPING_PATH, 'r') as f:
            beacon_mac_mappings = json.load(f)
        print(f"✅ Loaded beacon MAC mappings: {beacon_mac_mappings}")
    except FileNotFoundError:
        beacon_mac_mappings = default_mac_mappings
        save_beacon_mac_mappings()
        print(f"📁 Created default beacon MAC mappings file")
    except Exception as e:
        print(f"❌ Error loading beacon MAC mappings: {e}")
        beacon_mac_mappings = default_mac_mappings

def save_beacon_mac_mappings():
    try:
        import os
        os.makedirs(os.path.dirname(BEACON_MAC_MAPPING_PATH), exist_ok=True)
        with open(BEACON_MAC_MAPPING_PATH, 'w') as f:
            json.dump(beacon_mac_mappings, f, indent=2)
        print(f"💾 Saved beacon MAC mappings to {BEACON_MAC_MAPPING_PATH}")
    except Exception as e:
        print(f"❌ Error saving beacon MAC mappings: {e}")

def save_beacon_positions():
    try:
        import os
        os.makedirs(os.path.dirname(BEACON_CONFIG_PATH), exist_ok=True)
        with open(BEACON_CONFIG_PATH, 'w') as f:
            json.dump(beacon_positions, f, indent=2)
    except Exception as e:
        print(f"❌ Error saving beacon positions: {e}")

def save_beacon_calibration():
    try:
        import os
        os.makedirs(os.path.dirname(BEACON_CALIBRATION_PATH), exist_ok=True)
        with open(BEACON_CALIBRATION_PATH, 'w') as f:
            json.dump(beacon_calibration, f, indent=2)
    except Exception as e:
        print(f"❌ Error saving beacon calibration: {e}")

def load_history():
    global cart_position_history
    try:
        with open(POSITION_HISTORY_PATH, 'r') as f:
            cart_position_history = json.load(f)
        print(f"✅ Loaded {len(cart_position_history)} position history entries")
    except FileNotFoundError:
        cart_position_history = []
        print("📁 No position history file found, starting fresh")
    except Exception as e:
        print(f"❌ Error loading position history: {e}")
        cart_position_history = []

def save_history():
    try:
        import os
        os.makedirs(os.path.dirname(POSITION_HISTORY_PATH), exist_ok=True)
        # Keep only recent history
        recent_history = cart_position_history[-POSITION_HISTORY_SIZE:]
        with open(POSITION_HISTORY_PATH, 'w') as f:
            json.dump(recent_history, f, indent=2)
    except Exception as e:
        print(f"❌ Error saving position history: {e}")

# RSSI to distance conversion
def rssi_to_distance(beacon_id, rssi):
    """Convert RSSI to distance with proximity detection"""
    calib = beacon_calibration.get(beacon_id, {"tx_power": -50, "n": 2.0})
    tx_power = calib["tx_power"]
    n = calib["n"]

    try:
        ratio = (tx_power - rssi) / (10.0 * n)
        distance = math.pow(10, ratio)
        
        # Apply smoothing from history
        if beacon_id in distance_history:
            distance_history[beacon_id].append(distance)
            if len(distance_history[beacon_id]) > HISTORY_SIZE:
                distance_history[beacon_id] = distance_history[beacon_id][-HISTORY_SIZE:]
            
            # Use median of recent distances for stability
            recent_distances = distance_history[beacon_id][-3:]
            distance = statistics.median(recent_distances)
        else:
            distance_history[beacon_id] = [distance]
        
        return max(0.1, min(18.0, distance))
        
    except (ValueError, OverflowError):
        return 10.0

def estimate_position_single_beacon(beacon_id, distance):
    """Estimate position using single beacon"""
    beacon_pos = beacon_positions.get(beacon_id)
    if not beacon_pos:
        return None
    
    # Improved single beacon estimation
    # Assume cart is in the direction away from store center
    store_center_x, store_center_y = STORE_WIDTH/2, STORE_HEIGHT/2
    beacon_x, beacon_y = beacon_pos['x'], beacon_pos['y']
    
    # Vector from store center to beacon
    dx = beacon_x - store_center_x
    dy = beacon_y - store_center_y
    
    # Normalize the vector
    length = math.sqrt(dx*dx + dy*dy)
    if length > 0:
        dx /= length
        dy /= length
    
    # Estimate position at distance from beacon, away from center
    estimated_x = beacon_x - dx * distance * 0.8
    estimated_y = beacon_y - dy * distance * 0.8
    
    # Keep within bounds
    estimated_x = max(0, min(STORE_WIDTH, estimated_x))
    estimated_y = max(0, min(STORE_HEIGHT, estimated_y))
    
    result = {
        "x": round(estimated_x, 2),
        "y": round(estimated_y, 2),
        "timestamp": time.time()
    }
    
    print(f"🎯 Single beacon positioning: {result} (from {beacon_id} at distance {distance:.2f}m)")
    return result

# Trilateration with smart fallback
def trilaterate(beacon_distances):
    """Calculate position using trilateration with smart fallback"""
    print(f"🔍 Trilateration with {len(beacon_distances)} beacons: {beacon_distances}")
    
    if len(beacon_distances) < 1:
        return None
    
    # If only one beacon, use single beacon estimation
    if len(beacon_distances) == 1:
        beacon_id, distance = list(beacon_distances.items())[0]
        return estimate_position_single_beacon(beacon_id, distance)
    
    # If less than 3 beacons, use closest beacon
    if len(beacon_distances) < 3:
        closest_beacon_id = min(beacon_distances.items(), key=lambda x: x[1])[0]
        distance = beacon_distances[closest_beacon_id]
        print(f"🔄 Using single beacon estimation with closest beacon {closest_beacon_id}")
        return estimate_position_single_beacon(closest_beacon_id, distance)

    # Standard trilateration with 3+ beacons
    beacons = list(beacon_distances.items())
    
    # Sort by distance and use 3 closest beacons
    beacons.sort(key=lambda x: x[1])
    (id1, d1), (id2, d2), (id3, d3) = beacons[:3]
    
    # Get beacon positions
    pos1 = beacon_positions.get(id1)
    pos2 = beacon_positions.get(id2)
    pos3 = beacon_positions.get(id3)
    
    if not all([pos1, pos2, pos3]):
        print(f"❌ Missing beacon positions, using closest beacon")
        return estimate_position_single_beacon(id1, d1)

    x1, y1 = pos1["x"], pos1["y"]
    x2, y2 = pos2["x"], pos2["y"]
    x3, y3 = pos3["x"], pos3["y"]
    
    print(f"📍 Beacon positions: {id1}=({x1},{y1}), {id2}=({x2},{y2}), {id3}=({x3},{y3})")
    print(f"📏 Distances: {id1}={d1:.2f}m, {id2}={d2:.2f}m, {id3}={d3:.2f}m")

    try:
        # Trilateration calculation
        A = 2 * (x2 - x1)
        B = 2 * (y2 - y1)
        C = d1**2 - d2**2 - x1**2 + x2**2 - y1**2 + y2**2
        D = 2 * (x3 - x2)
        E = 2 * (y3 - y2)
        F = d2**2 - d3**2 - x2**2 + x3**2 - y2**2 + y3**2
        
        # Solve the system of equations
        denominator = A * E - B * D
        if abs(denominator) < 1e-10:
            print("❌ Trilateration failed: beacons are collinear, using closest beacon")
            return estimate_position_single_beacon(id1, d1)
        
        x = (C * E - F * B) / denominator
        y = (A * F - D * C) / denominator
        
        # Validate result
        if not (0 <= x <= STORE_WIDTH and 0 <= y <= STORE_HEIGHT):
            print(f"❌ Trilateration result out of bounds: ({x:.2f}, {y:.2f}), using closest beacon")
            return estimate_position_single_beacon(id1, d1)
        
        # Validate against closest beacon distance
        calc_distance = math.sqrt((x - x1)**2 + (y - y1)**2)
        if abs(calc_distance - d1) / d1 > 0.5:  # More than 50% error
            print(f"❌ Trilateration validation failed: calc_dist={calc_distance:.2f}, measured_dist={d1:.2f}")
            return estimate_position_single_beacon(id1, d1)
        
        result = {
            "x": round(x, 2),
            "y": round(y, 2),
            "timestamp": time.time()
        }
        
        print(f"✅ Trilateration successful: {result}")
        return result
        
    except Exception as e:
        print(f"❌ Trilateration error: {e}, using closest beacon")
        return estimate_position_single_beacon(id1, d1)

async def scan_beacons():
    try:
        print("🔍 Starting beacon scan...")
        beacons = []
        beacon_distances = {}
        beacon_mac_mappings = {
            "48872D7AD54E": "D54E",
            "48872D7CF168": "F168",
            "48872D7BEFDB": "EFDB",
            "48872D7AD5D7": "D5D7",
            "48872D7CF1A5": "F1A5"
        }
        known_distances = {
            "F168": 0.5,
            "D54E": 9.0,
            "F1A5": 19.0,
            "D5D7": 18.5,
            "EFDB": 11.0
        }

        # Force simulation
        beacon_data = {}
        print("🎭 Forcing simulation mode...")
        for beacon_id, distance in known_distances.items():
            if beacon_id in beacon_calibration:
                calib = beacon_calibration[beacon_id]
                tx_power = calib["tx_power"]
                n = calib["n"]
                expected_rssi = tx_power - (10 * n * math.log10(distance))
                noise = random.randint(-2, 2)
                beacon_data[beacon_id] = int(expected_rssi + noise)

        print(f"📡 Found {len(beacon_data)} beacons: {list(beacon_data.keys())}")

        # Process beacons
        for beacon_id, rssi in beacon_data.items():
            if beacon_id in beacon_positions:
                distance = rssi_to_distance(beacon_id, rssi)
                beacon_distances[beacon_id] = distance
                beacon_info = {
                    "id": f"CP28-{beacon_id}",
                    "uuid": beacon_id,
                    "location": beacon_positions[beacon_id]["name"],
                    "rssi": rssi,
                    "distance": distance,
                    "position": beacon_positions[beacon_id]
                }
                beacons.append(beacon_info)
                print(f"📍 {beacon_id}: RSSI={rssi}dBm, Distance={distance:.2f}m")

        # Calculate position
        position = trilaterate(beacon_distances)
        if position and position_tracker:
            position = position_tracker.add_position(position)

        global current_cart_position
        if position:
            current_cart_position = position
            cart_position_history.append(position)
            if len(cart_position_history) > POSITION_HISTORY_SIZE:
                cart_position_history.pop(0)

        return beacons, beacon_distances, position

    except Exception as e:
        print(f"❌ Error in scan_beacons: {e}")
        return [], {}, None

@app.on_event("startup")
async def startup_event():
    print("🚀 Starting Smart Shopping Cart Beacon Tracker...")
    load_config()  # This now includes MAC mappings
    load_store_layout()
    load_history()
    
    # Initialize card reader
    print("🔌 Initializing card reader...")
    try:
        card_service.connect_reader()
        print("✅ Card reader initialized successfully!")
    except Exception as e:
        print(f"⚠️ Card reader initialization failed: {e}")
    
    # Test MAC mappings
    print(f"📱 Loaded {len(beacon_mac_mappings)} beacon MAC mappings:")
    for mac, beacon_id in beacon_mac_mappings.items():
        formatted_mac = ':'.join([mac[i:i+2] for i in range(0, len(mac), 2)])
        print(f"   {beacon_id}: {formatted_mac}")
    
    print("✅ Application initialized successfully!")

@app.on_event("shutdown")
async def shutdown_event():
    """Cleanup on shutdown"""
    print("🛑 Shutting down...")
    save_history()
    
    # Disconnect card reader
    try:
        card_service.disconnect_reader()
        print("🔌 Card reader disconnected")
    except Exception as e:
        print(f"⚠️ Error disconnecting card reader: {e}")
    
    print("✅ Cleanup complete!")

@app.get("/")
async def root():
    return {"message": "Smart Shopping Cart Beacon Tracker API", "status": "running"}

@app.get("/beacons")
async def get_beacons():
    """Get current beacon data and cart position"""
    try:
        beacons, beacon_distances, position = await scan_beacons()
        
        return {
            "beacons": beacons,
            "beacon_distances": beacon_distances,
            "cart_position": position,
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            },
            "debug": {
                "beacons_found": len(beacons),
                "distances_calculated": len(beacon_distances),
                "position_available": position is not None,
                "current_position": position
            }
        }
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/cart-position")
async def get_cart_position():
    """Get current cart position"""
    try:
        _, _, position = await scan_beacons()
        
        if position:
            return {
                "position": position,
                "timestamp": position.get("timestamp", time.time())
            }
        else:
            return {"error": "Position not available"}
            
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/cart-position-smooth")
async def get_cart_position_smooth():
    """Get smoothed cart position with confidence score"""
    try:
        # Get multiple recent scans for better accuracy
        positions = []
        for _ in range(3):  # Take 3 quick scans
            _, _, position = await scan_beacons()
            if position:
                positions.append(position)
            await asyncio.sleep(0.5)  # Small delay between scans
        
        if not positions:
            return {"error": "Position not available"}
        
        # Apply server-side smoothing to multiple scans
        if len(positions) == 1:
            final_position = position_tracker.add_position(positions[0])
        else:
            # Average the multiple scans first
            avg_x = sum(p['x'] for p in positions) / len(positions)
            avg_y = sum(p['y'] for p in positions) / len(positions)
            
            averaged_position = {
                'x': avg_x,
                'y': avg_y,
                'timestamp': time.time()
            }
            
            final_position = position_tracker.add_position(averaged_position)
        
        if final_position:
            return {
                "position": final_position,
                "timestamp": final_position.get("timestamp", time.time()),
                "confidence": final_position.get("confidence", 0.8),
                "samples_used": len(positions)
            }
        else:
            return {"error": "Position smoothing failed"}
            
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/health")
async def health_check():
    """Health check endpoint"""
    try:
        # Quick beacon scan to test system
        beacons, beacon_distances, position = await scan_beacons()
        
        return {
            "status": "healthy",
            "timestamp": time.time(),
            "beacons_working": len(beacons) > 0,
            "positioning_working": position is not None,
            "card_reader_connected": card_service.is_connected,
            "services": {
                "bluetooth": "active",
                "beacon_scanning": "active" if len(beacons) > 0 else "inactive",
                "positioning": "active" if position else "inactive",
                "card_reader": "active" if card_service.is_connected else "inactive"
            }
        }
    except Exception as e:
        return {
            "status": "unhealthy",
            "error": str(e),
            "timestamp": time.time()
        }

# Background task to periodically save data
async def periodic_save():
    """Periodically save position history"""
    while True:
        try:
            await asyncio.sleep(60)  # Save every minute
            save_history()
            print("💾 Position history saved")
        except Exception as e:
            print(f"❌ Error in periodic save: {e}")

# Start background tasks
@app.on_event("startup")
async def start_background_tasks():
    """Start background tasks"""
    asyncio.create_task(periodic_save())

# Navigation endpoints (keeping existing ones)
@app.post("/navigation/calculate-path")
async def calculate_path_navigation(
    start_x: float = Form(...),
    start_y: float = Form(...),
    end_x: float = Form(...),
    end_y: float = Form(...)
):
    """Calculate navigation path - matches Flutter API call"""
    try:
        print(f"🗺️ Navigation path request: ({start_x:.1f},{start_y:.1f}) -> ({end_x:.1f},{end_y:.1f})")
        
        # Find path using A*
        path = pathfinder.find_path(start_x, start_y, end_x, end_y)
        
        if path:
            # Calculate total distance
            total_distance = 0.0
            for i in range(1, len(path)):
                dx = path[i]['x'] - path[i-1]['x']
                dy = path[i]['y'] - path[i-1]['y']
                total_distance += math.sqrt(dx*dx + dy*dy)
            
            return {
                "status": "success",
                "path": path,
                "distance": round(total_distance, 2),
                "waypoints": len(path),
                "start": {"x": start_x, "y": start_y},
                "end": {"x": end_x, "y": end_y},
                "message": "Path calculated successfully"
            }
        else:
            return {
                "status": "error",
                "error": "No path found - destination may be blocked",
                "path": None,
                "distance": 0
            }
            
    except Exception as e:
        print(f"❌ Error in navigation path calculation: {e}")
        return {
            "status": "error",
            "error": str(e),
            "path": None,
            "distance": 0
        }

@app.post("/navigation/start")
async def start_navigation(
    start_x: float = Form(...),
    start_y: float = Form(...),
    end_x: float = Form(...),
    end_y: float = Form(...)
):
    """Start navigation session"""
    global route_counter
    
    try:
        print(f"🧭 Starting navigation: ({start_x:.1f},{start_y:.1f}) -> ({end_x:.1f},{end_y:.1f})")
        
        # Calculate path first
        path = pathfinder.find_path(start_x, start_y, end_x, end_y)
        
        if not path:
            return {
                "status": "error",
                "error": "Cannot start navigation - no path found"
            }
        
        # Calculate distance
        total_distance = 0.0
        for i in range(1, len(path)):
            dx = path[i]['x'] - path[i-1]['x']
            dy = path[i]['y'] - path[i-1]['y']
            total_distance += math.sqrt(dx*dx + dy*dy)
        
        # Create route
        route_counter += 1
        route_id = f"route_{route_counter}_{int(time.time())}"
        
        route_data = {
            "id": route_id,
            "start": {"x": start_x, "y": start_y},
            "end": {"x": end_x, "y": end_y},
            "path": path,
            "distance": round(total_distance, 2),
            "status": "active",
            "created_at": time.time(),
            "waypoints": len(path)
        }
        
        # Store active route
        active_routes[route_id] = route_data
        
        return {
            "status": "success",
            "message": "Navigation started successfully",
            "route": route_data
        }
        
    except Exception as e:
        print(f"❌ Error starting navigation: {e}")
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/navigation/status/{route_id}")
async def get_navigation_status(route_id: str):
    """Get navigation status for a specific route"""
    try:
        if route_id not in active_routes:
            return {
                "status": "error",
                "error": "Route not found"
            }
        
        route = active_routes[route_id]
        
        # Get current position
        _, _, current_position = await scan_beacons()
        
        if current_position:
            # Calculate progress
            start_pos = route["start"]
            end_pos = route["end"]
            current_pos = current_position
            
            # Calculate distances
            total_distance = math.sqrt(
                (end_pos["x"] - start_pos["x"])**2 + 
                (end_pos["y"] - start_pos["y"])**2
            )
            
            remaining_distance = math.sqrt(
                (end_pos["x"] - current_pos["x"])**2 + 
                (end_pos["y"] - current_pos["y"])**2
            )
            
            progress = max(0, min(100, (1 - remaining_distance/total_distance) * 100))
            
            # Check if destination reached
            if remaining_distance < 1.0:  # Within 1 meter
                route["status"] = "completed"
            
            return {
                "status": "success",
                "route": route,
                "current_position": current_position,
                "progress": round(progress, 1),
                "remaining_distance": round(remaining_distance, 2),
                "destination_reached": remaining_distance < 1.0
            }
        else:
            return {
                "status": "success",
                "route": route,
                "current_position": None,
                "progress": 0,
                "remaining_distance": route["distance"],
                "destination_reached": False
            }
            
    except Exception as e:
        print(f"❌ Error getting navigation status: {e}")
        return {
            "status": "error",
            "error": str(e)
        }

@app.post("/navigation/stop/{route_id}")
async def stop_navigation(route_id: str):
    """Stop navigation for a specific route"""
    try:
        if route_id in active_routes:
            active_routes[route_id]["status"] = "stopped"
            return {
                "status": "success",
                "message": "Navigation stopped"
            }
        else:
            return {
                "status": "error",
                "error": "Route not found"
            }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/navigation/active-routes")
async def get_active_routes():
    """Get all active navigation routes"""
    try:
        active = {k: v for k, v in active_routes.items() if v["status"] == "active"}
        return {
            "status": "success",
            "routes": active,
            "count": len(active)
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.delete("/navigation/clear-routes")
async def clear_all_routes():
    """Clear all navigation routes"""
    global active_routes
    try:
        active_routes.clear()
        return {
            "status": "success",
            "message": "All routes cleared"
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/navigation/test")
async def test_navigation():
    """Test navigation system"""
    try:
        # Test path calculation
        test_path = pathfinder.find_path(1.0, 1.0, 5.0, 5.0)
        
        return {
            "status": "success",
            "message": "Navigation system is working",
            "test_path_found": test_path is not None,
            "test_path_length": len(test_path) if test_path else 0,
            "grid_info": {
                "width": navigation_grid.grid_width,
                "height": navigation_grid.grid_height,
                "resolution": navigation_grid.grid_resolution
            }
        }
    except Exception as e:
        return {
            "status": "error",
            "error": str(e)
        }

@app.get("/store-layout")
async def get_store_layout():
    """Get store layout information for Flutter map rendering"""
    return {
        "dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        },
        "layout": {
            "aisles": [
                {"start": {"x": 4, "y": 1}, "end": {"x": 4, "y": 11}, "name": "Aisle 1"},
                {"start": {"x": 8, "y": 1}, "end": {"x": 8, "y": 11}, "name": "Aisle 2"},
                {"start": {"x": 12, "y": 1}, "end": {"x": 12, "y": 11}, "name": "Aisle 3"},
                {"start": {"x": 16, "y": 1}, "end": {"x": 16, "y": 11}, "name": "Aisle 4"},
            ],
            "cross_aisles": [
                {"start": {"x": 1, "y": 3}, "end": {"x": 19, "y": 3}, "name": "Cross Aisle 1"},
                {"start": {"x": 1, "y": 9}, "end": {"x": 19, "y": 9}, "name": "Cross Aisle 2"},
            ],
            "entrance": {"x": 10, "y": 0.5},
            "checkout": {"x": 10, "y": 0.5}
        },
        "grid_info": {
            "resolution": navigation_grid.grid_resolution,
            "grid_width": navigation_grid.grid_width,
            "grid_height": navigation_grid.grid_height
        }
    }

@app.get("/navigation-grid")
async def get_navigation_grid():
    """Get navigation grid for debugging"""
    return {
        "grid": navigation_grid.grid,
        "width": navigation_grid.grid_width,
        "height": navigation_grid.grid_height,
        "resolution": navigation_grid.grid_resolution,
        "dimensions": {
            "width_meters": navigation_grid.width_meters,
            "height_meters": navigation_grid.height_meters
        }
    }

# Additional utility endpoints
@app.get("/debug-info")
async def get_debug_info():
    """Get detailed debug information"""
    try:
        beacons, beacon_distances, position = await scan_beacons()
        
        debug_info = {
            "timestamp": time.time(),
            "beacons_detected": len(beacons),
            "beacon_distances": beacon_distances,
            "calculated_position": position,
            "beacon_positions": beacon_positions,
            "beacon_calibration": beacon_calibration,
            "distance_history": {k: v[-5:] for k, v in distance_history.items()},
            "position_tracker_history": list(position_tracker.history),
            "calibration_info": {
                "active": auto_calibration_active,
                "type": "basic"
            },
            "store_dimensions": {
                "width": STORE_WIDTH,
                "height": STORE_HEIGHT
            },
            "card_reader_status": {
                "connected": card_service.is_connected,
                "available": True
            }
        }
        
        return debug_info
        
    except Exception as e:
        return {"error": str(e)}

@app.get("/beacon-positions")
async def get_beacon_positions():
    """Get all beacon positions"""
    return {
        "beacon_positions": beacon_positions,
        "store_dimensions": {
            "width": STORE_WIDTH,
            "height": STORE_HEIGHT
        }
    }

@app.post("/update-beacon-position")
async def update_beacon_position(beacon_id: str, x: float, y: float, name: str = None):
    """Update beacon position"""
    try:
        if beacon_id not in beacon_positions:
            beacon_positions[beacon_id] = {}
        
        beacon_positions[beacon_id]["x"] = x
        beacon_positions[beacon_id]["y"] = y
        if name:
            beacon_positions[beacon_id]["name"] = name
        
        save_beacon_positions()
        
        return {
            "status": "success",
            "message": f"Beacon {beacon_id} position updated",
            "beacon_positions": beacon_positions
        }
    except Exception as e:
        return {"error": str(e)}

@app.get("/position-history")
async def get_position_history():
    """Get position history"""
    return {
        "history": cart_position_history[-20:],  # Last 20 positions
        "total_entries": len(cart_position_history),
        "current_position": current_cart_position
    }

@app.post("/clear-history")
async def clear_position_history():
    """Clear position history"""
    global cart_position_history
    cart_position_history = []
    save_history()
    
    return {
        "status": "success",
        "message": "Position history cleared"
    }

# Main execution
if __name__ == "__main__":
    print("🚀 Starting Smart Shopping Cart System...")
    print(f"📍 Store dimensions: {STORE_WIDTH}m x {STORE_HEIGHT}m")
    print(f"📁 Config files:")
    print(f"   - Beacon positions: {BEACON_CONFIG_PATH}")
    print(f"   - Beacon calibration: {BEACON_CALIBRATION_PATH}")
    print(f"   - Position history: {POSITION_HISTORY_PATH}")
    print(f"   - MAC mappings: {BEACON_MAC_MAPPING_PATH}")
    print("🔌 Card reader integration enabled")
    print("🌐 Starting server on http://localhost:8001")
    
    try:
        uvicorn.run(
            app,
            host="0.0.0.0",
            port=8001,
            log_level="info",
            access_log=True
        )
    except KeyboardInterrupt:
        print("\n🛑 Server stopped by user")
    except Exception as e:
        print(f"❌ Server error: {e}")
    finally:
        print("🔄 Saving final data...")
        save_history()
        try:
            card_service.disconnect_reader()
            print("🔌 Card reader disconnected")
        except:
            pass
        print("✅ Shutdown complete!")
