#!/usr/bin/env python3
"""
Unified Card Reader API - Supports both CCID and NFC cards
"""

from flask import Flask, jsonify, request
from flask_cors import CORS
import threading
import time
from unified_card_reader import UnifiedCardReader, CardEvent

app = Flask(__name__)
CORS(app)

# Global reader instance
card_reader = UnifiedCardReader()

def event_handler(event: CardEvent):
    """Handle card events"""
    print(f"📡 Event: {event.reader_type.upper()} - {event.event_type}")

# Initialize reader
card_reader.add_event_callback(event_handler)

@app.route('/api/health', methods=['GET'])
def health_check():
    """Health check endpoint"""
    return jsonify({
        'success': True,
        'service': 'Unified Card Reader API',
        'timestamp': time.time(),
        'readers': {
            'ccid_available': card_reader.get_reader_info()['readers']['ccid']['available'],
            'nfc_available': card_reader.get_reader_info()['readers']['nfc']['available']
        }
    })

@app.route('/api/reader/info', methods=['GET'])
def get_reader_info():
    """Get comprehensive reader information"""
    try:
        info = card_reader.get_reader_info()
        return jsonify({
            'success': True,
            'readers': info['readers'],
            'events_count': info['events_count'],
            'monitoring': info['monitoring']
        })
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/reader/start', methods=['POST'])
def start_monitoring():
    """Start card monitoring"""
    try:
        success = card_reader.start_monitoring()
        return jsonify({
            'success': success,
            'message': 'Monitoring started' if success else 'Failed to start monitoring'
        })
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/reader/stop', methods=['POST'])
def stop_monitoring():
    """Stop card monitoring"""
    try:
        card_reader.stop_monitoring()
        return jsonify({
            'success': True,
            'message': 'Monitoring stopped'
        })
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/card/send_apdu', methods=['POST'])
def send_apdu():
    """Send APDU command to card"""
    try:
        data = request.get_json()
        if not data or 'apdu' not in data:
            return jsonify({
                'success': False,
                'error': 'APDU command required'
            }), 400
        
        apdu = data['apdu']
        reader_type = data.get('reader_type', 'auto')
        
        if not isinstance(apdu, list):
            return jsonify({
                'success': False,
                'error': 'APDU must be a list of integers'
            }), 400
        
        result = card_reader.send_apdu(apdu, reader_type)
        
        return jsonify({
            'success': result['success'],
            'result': result
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/card/test_emv', methods=['POST'])
def test_emv():
    """Test EMV commands on card"""
    try:
        data = request.get_json() or {}
        reader_type = data.get('reader_type', 'auto')
        
        result = card_reader.test_emv(reader_type)
        
        return jsonify({
            'success': result['success'],
            'result': result
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/events', methods=['GET'])
def get_events():
    """Get card events"""
    try:
        limit = int(request.args.get('limit', 10))
        since = request.args.get('since')
        
        since_timestamp = float(since) if since else None
        
        events = card_reader.get_events(limit, since_timestamp)
        
        return jsonify({
            'success': True,
            'events': events,
            'count': len(events)
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/events/clear', methods=['POST'])
def clear_events():
    """Clear all events"""
    try:
        card_reader.clear_events()
        return jsonify({
            'success': True,
            'message': 'Events cleared'
        })
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500

@app.route('/api/card/info', methods=['GET'])
def get_card_info():
    """Get current card information"""
    try:
        info = card_reader.get_reader_info()
        
        card_info = {
            'ccid_card_present': info['readers']['ccid']['card_present'],
            'nfc_card_present': info['readers']['nfc']['card_present'],
            'nfc_last_uid': info['readers']['nfc']['last_uid']
        }
        
        return jsonify({
            'success': True,
            'card_info': card_info
        })
        
    except Exception as e:
        return jsonify({
            'success': False,
            'error': str(e)
        }), 500


if __name__ == '__main__':
    print("🚀 Starting Unified Card Reader API")
    print("=" * 40)
    print("📡 Supports both CCID and NFC cards")
    print("🌐 API will be available at: http://localhost:5000")
    
    # Auto-start monitoring
    print("\n🎯 Starting card monitoring...")
    if card_reader.start_monitoring():
        print("✅ Card monitoring started successfully")
    else:
        print("⚠️  Card monitoring failed to start")
    
    print("\n💡 API Endpoints:")
    print("   GET  /api/health - Health check")
    print("   GET  /api/reader/info - Reader information")
    print("   POST /api/reader/start - Start monitoring")
    print("   POST /api/reader/stop - Stop monitoring")
    print("   POST /api/card/send_apdu - Send APDU command")
    print("   POST /api/card/test_emv - Test EMV commands")
    print("   GET  /api/events - Get card events")
    print("   POST /api/events/clear - Clear events")
    print("   GET  /api/card/info - Current card info")
    
    try:
        app.run(host='0.0.0.0', port=5000, debug=False)
    except KeyboardInterrupt:
        print("\n🛑 Shutting down...")
        card_reader.stop_monitoring()
