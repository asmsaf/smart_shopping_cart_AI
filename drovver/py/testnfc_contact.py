#!/usr/bin/env python3
"""
Test script to simulate card insertions
"""

import requests
import time

BASE_URL = "http://localhost:8001"

def simulate_credit_card():
    """Simulate credit card"""
    print("💳 Simulating CREDIT card...")
    response = requests.post(f"{BASE_URL}/simulate_card_test", params={
        "card_type": "CREDIT",
        "pan": "4111111111111111",
        "cardholder_name": "JOHN SMITH",
        "expiry_date": "12/25"
    })
    print(f"Response: {response.json()}")

def simulate_debit_card():
    """Simulate debit card"""
    print("💳 Simulating DEBIT card...")
    response = requests.post(f"{BASE_URL}/simulate_card_test", params={
        "card_type": "DEBIT",
        "pan": "5555555555554444",
        "cardholder_name": "JANE DOE",
        "expiry_date": "06/26"
    })
    print(f"Response: {response.json()}")

def test_card_reading():
    """Test reading card data"""
    print("📖 Testing card reading...")
    response = requests.get(f"{BASE_URL}/read_card")
    print(f"Response: {response.json()}")

def test_pin_verification():
    """Test PIN verification"""
    print("🔐 Testing PIN verification...")
    response = requests.post(f"{BASE_URL}/verify_pin", json={
        "pin": "1234",
        "pan": "5555555555554444"
    })
    print(f"Response: {response.json()}")

def check_status():
    """Check card reader status"""
    print("📊 Checking status...")
    response = requests.get(f"{BASE_URL}/card_reader_status")
    print(f"Response: {response.json()}")

if __name__ == "__main__":
    print("🧪 Card Reader Test Script")
    print("=" * 40)
    
    while True:
        print("\nOptions:")
        print("1 - Simulate Credit Card")
        print("2 - Simulate Debit Card")
        print("3 - Test Card Reading")
        print("4 - Test PIN Verification")
        print("5 - Check Status")
        print("q - Quit")
        
        choice = input("\nEnter choice: ").strip().lower()
        
        if choice == "1":
            simulate_credit_card()
        elif choice == "2":
            simulate_debit_card()
        elif choice == "3":
            test_card_reading()
        elif choice == "4":
            test_pin_verification()
        elif choice == "5":
            check_status()
        elif choice == "q":
            print("👋 Goodbye!")
            break
        else:
            print("❌ Invalid choice")