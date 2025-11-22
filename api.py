# api.py
from flask import Flask, request, jsonify, send_from_directory
import mysql.connector
from mysql.connector import Error
import os
import logging
import zipfile
import io
from datetime import datetime
from collections import defaultdict
import time
import statistics
from typing import Optional, List, Dict
#from werkzeug.utils import secure_filename
import hashlib

# Create application directory
app = Flask(__name__)
app.config['MAX_CONTENT_LENGTH'] = 16 * 1024 * 1024  # 16 MB file size limit

# Setup logging with fallback
try:
    # Make sure the log directory exists
    os.makedirs("/var/log/cart_api", exist_ok=True)

    # Configure logging
    logging.basicConfig(
        level=logging.INFO,
        format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
        handlers=[
            logging.FileHandler("/var/log/cart_api/api.log"),
            logging.StreamHandler()
        ]
    )
except (PermissionError, FileNotFoundError) as e:
    # Fallback to console logging only
    print(f"Warning: Could not set up file logging: {e}. Using console logging only.")
    logging.basicConfig(
        level=logging.INFO,
        format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
        handlers=[
            logging.StreamHandler()
        ]
    )

logger = logging.getLogger("cart_api")

# Database configuration
DB_CONFIG = {
    'host': os.environ.get('DB_HOST', '104.238.213.232'),
    'database': os.environ.get('DB_NAME', 'cart_system'),
    'user': os.environ.get('DB_USER', 'asmsaf'),
    'password': os.environ.get('DB_PASSWORD', 'Asmsaf1657$'),
    'port': int(os.environ.get('DB_PORT', 3306))
}

# Logo directory
LOGO_DIR = "/home/DroApi/logos"
os.makedirs(LOGO_DIR, exist_ok=True)

# Product images directory
PRODUCT_IMAGES_DIR = "/home/DroApi/product_images"
os.makedirs(PRODUCT_IMAGES_DIR, exist_ok=True)


# Product images directory
CATEGORY_IMAGES_DIR = "/home/DroApi/category_images"
os.makedirs(CATEGORY_IMAGES_DIR, exist_ok=True)

LOYALTY_IMAGES_DIR = "/home/DroApi/loyalty_images"
os.makedirs(LOYALTY_IMAGES_DIR, exist_ok=True)

    

def get_db_connection():
    """Create and return a database connection"""
    try:
        connection = mysql.connector.connect(**DB_CONFIG)
        if connection.is_connected():
            logger.info("Connected to MySQL database")
            return connection
    except Error as e:
        logger.error(f"Error connecting to MySQL: {e}")
        return None

def compare_versions(version1, version2):
    """
    Compare two version strings.
    Returns:
        -1 if version1 < version2
        0 if version1 == version2
        1 if version1 > version2
    """
    def parse_version(v):
        # Split the version string into parts and convert to integers
        return [int(x) for x in v.split('.')]

    v1 = parse_version(version1)
    v2 = parse_version(version2)

    if v1 < v2:
        return -1
    elif v1 > v2:
        return 1
    else:
        return 0
@app.route('/api/logo/<filename>', methods=['GET'])
def serve_logo(filename):
    """Serve the logo file"""
    try:
        # Ensure the filename is safe and matches the expected pattern
        if not filename.startswith('logo') or not filename.endswith('.png'):
            logger.warning(f"Invalid logo filename requested: {filename}")
            return jsonify({'success': False, 'error': 'Invalid logo filename'}), 400

        # Log the full path being accessed
        logo_path = os.path.join(LOGO_DIR, filename)
        logger.info(f"Attempting to serve logo from: {logo_path}")

        # Check if the file exists
        if not os.path.exists(logo_path):
            logger.warning(f"Logo file not found: {logo_path}")
            return jsonify({'success': False, 'error': 'Logo not found'}), 404

        # Serve the logo file
        return send_from_directory(LOGO_DIR, filename)
    except Exception as e:
        logger.error(f"Error serving logo file: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
###################################################################################start product##############################################################3

@app.route('/api/product_images/<barcode>.png', methods=['GET'])
def serve_product_image(barcode):
    """Serve the product image file"""
    try:
        # Ensure the barcode is safe
        if not barcode.isalnum():
            logger.warning(f"Invalid barcode requested: {barcode}")
            return jsonify({'success': False, 'error': 'Invalid barcode'}), 400

        # Log the full path being accessed
        image_path = os.path.join(PRODUCT_IMAGES_DIR, f"{barcode}.png")
        logger.info(f"Attempting to serve product image from: {image_path}")

        # Check if the file exists
        if not os.path.exists(image_path):
            logger.warning(f"Product image not found: {image_path}")
            return jsonify({'success': False, 'error': 'Product image not found'}), 404

        # Serve the product image
        return send_from_directory(PRODUCT_IMAGES_DIR, f"{barcode}.png")
    except Exception as e:
        logger.error(f"Error serving product image: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500

@app.route('/api/category_images/<categorycode>.png', methods=['GET'])
def serve_category_image(categorycode):
    """Serve the category image file"""
    try:
        # Ensure the barcode is safe
        if not categorycode.isalnum():
            logger.warning(f"Invalid category requested: {categorycode}")
            return jsonify({'success': False, 'error': 'Invalid category'}), 400

        # Log the full path being accessed
        image_path = os.path.join(CATEGORY_IMAGES_DIR, f"{categorycode}.png")
        logger.info(f"Attempting to serve category image from: {image_path}")

        # Check if the file exists
        if not os.path.exists(image_path):
            logger.warning(f"Category image not found: {image_path}")
            return jsonify({'success': False, 'error': 'Category image not found'}), 404

        # Serve the Category image
        return send_from_directory(CATEGORY_IMAGES_DIR, f"{categorycode}.png")
    except Exception as e:
        logger.error(f"Error serving category image: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    
@app.route('/api/categories/updated', methods=['GET'])
def get_updated_categories():
    last_updated = request.args.get('last_updated')  # Timestamp from the client

    if not last_updated:
        return jsonify({'error': 'Missing last_updated parameter'}), 400

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)
        cursor.execute('''
            SELECT c.*
            FROM tblProductCategory c
            WHERE CAST(c.last_updated AS DATETIME) > %s
        ''', (last_updated,))
        updated_categories = cursor.fetchall()
        return jsonify({'categories': updated_categories})
    except Error as e:
        return jsonify({'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()

@app.route('/api/products/updated', methods=['GET'])
def get_updated_products():
    last_updated = request.args.get('last_updated')  # Timestamp from the client
    page = request.args.get('page', default=1, type=int)
    per_page = request.args.get('per_page', default=100, type=int)

    if not last_updated:
        return jsonify({'error': 'Missing last_updated parameter'}), 400

    try:
        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)
        cursor.execute('''
            SELECT p.*, 
                   pl.aisle, 
                   pl.shelve, 
                   pl.productX, 
                   pl.productY,
                   pl.adv    
            FROM tblproduct p
            LEFT JOIN tblProductLocation pl ON p.id = pl.productCode
            WHERE CAST(p.last_updated AS DATETIME) > %s
        ''', (last_updated,))
        updated_products = cursor.fetchall()
        return jsonify({'products': updated_products, 'page': page, 'per_page': per_page})
    except Error as e:
        return jsonify({'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            
@app.route('/api/products', methods=['GET'])
def get_products():
    """Fetch all products from tblproduct with location details from tblProductLocation"""
    try:
        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)
        query = """
            SELECT p.*, 
                   pl.aisle, 
                   pl.shelve, 
                   pl.productX, 
                   pl.productY,
                   pl.adv
            FROM tblproduct p
            LEFT JOIN tblProductLocation pl ON p.id = pl.productCode
        """
        cursor.execute(query)
        products = cursor.fetchall()

        logger.info(f"Fetched {len(products)} products from the database")
        return jsonify({'success': True, 'products': products})
    except Error as e:
        logger.error(f"Database error fetching products: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")


@app.route('/api/categories', methods=['GET'])
def get_categories():
    try:
        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)
        query = """
            SELECT C.*        
            FROM tblProductCategory C
        """
        cursor.execute(query)
        categories = cursor.fetchall()

        logger.info(f"Fetched {len(categories)} categories from the database")
        return jsonify({'success': True, 'categories': categories})
    except Error as e:
        logger.error(f"Database error fetching categories: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")



@app.route('/api/sync_products', methods=['POST'])
def sync_products():
    """Sync product data from the client to the server"""
    try:
        data = request.get_json()
        if not data or 'products' not in data:
            logger.warning("Invalid request: Missing products data")
            return jsonify({'success': False, 'error': 'Missing products data'}), 400

        products = data['products']
        logger.info(f"Received {len(products)} products for syncing")

        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor()
        for product in products:
            cursor.execute('''
                INSERT INTO tblproduct (
                    id, name, description, w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10,
                    price, final_price, mean_weight, barcode, offers, plu, tax
                ) VALUES (
                    %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s
                ) ON DUPLICATE KEY UPDATE
                    name = VALUES(name),
                    description = VALUES(description),
                    w0 = VALUES(w0),
                    w1 = VALUES(w1),
                    w2 = VALUES(w2),
                    w3 = VALUES(w3),
                    w4 = VALUES(w4),
                    w5 = VALUES(w5),
                    w6 = VALUES(w6),
                    w7 = VALUES(w7),
                    w8 = VALUES(w8),
                    w9 = VALUES(w9),
                    w10 = VALUES(w10),
                    price = VALUES(price),
                    final_price = VALUES(final_price),
                    mean_weight = VALUES(mean_weight),
                    offers = VALUES(offers),
                    plu = VALUES(plu),
                    tax = VALUES(tax)
            ''', (
                product['id'], product['name'], product['description'],
                product['w0'], product['w1'], product['w2'], product['w3'],
                product['w4'], product['w5'], product['w6'], product['w7'],
                product['w8'], product['w9'], product['w10'], product['price'],
                product['final_price'], product['mean_weight'], product['barcode'],
                product['offers'], product['plu'], product['tax']
            ))

        connection.commit()
        logger.info(f"Synced {len(products)} products successfully")
        return jsonify({'success': True})
    except Error as e:
        logger.error(f"Database error syncing products: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")

@app.route('/api/product_images/zip', methods=['GET'])
def serve_product_images_zip():
    """Serve all product images as a ZIP file"""
    try:
        # Create a BytesIO object to hold the ZIP file in memory
        zip_buffer = io.BytesIO()

        # Create a ZIP file
        with zipfile.ZipFile(zip_buffer, 'w', zipfile.ZIP_DEFLATED) as zip_file:
            # Iterate through all product images in the directory
            for image_name in os.listdir(PRODUCT_IMAGES_DIR):
                image_path = os.path.join(PRODUCT_IMAGES_DIR, image_name)
                if os.path.isfile(image_path) and image_name.endswith('.png'):
                    # Add each image to the ZIP file
                    zip_file.write(image_path, arcname=image_name)

        # Reset the buffer position to the beginning
        zip_buffer.seek(0)

        # Return the ZIP file as a response
        return send_file(
            zip_buffer,
            mimetype='application/zip',
            as_attachment=True,
            download_name='product_images.zip'
        )

    except Exception as e:
        logger.error(f"Error creating or serving ZIP file: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
##############################################################################end product#########################################################################    
@app.route('/api/verify_cart', methods=['POST'])
def verify_cart():
    """Verify if a cart exists in the database"""
    data = request.get_json()

    if not data or 'cartCode' not in data:
        logger.warning("Invalid request: Missing cartCode")
        return jsonify({'verified': False, 'error': 'Missing cartCode'}), 400

    cartCode = data['cartCode']
    logger.info(f"Verifying cart with code: {cartCode}")

    connection = get_db_connection()
    if not connection:
        logger.error("Database connection failed")
        return jsonify({'verified': False, 'error': 'Database connection error'}), 500

    try:
        cursor = connection.cursor(dictionary=True)
        query = "SELECT * FROM tblCart WHERE cartCode = %s"
        cursor.execute(query, (cartCode,))
        result = cursor.fetchone()

        if result:
            logger.info(f"Cart {cartCode} verified successfully")
            return jsonify({'verified': True})
        else:
            logger.warning(f"Cart {cartCode} verification failed - not found")
            return jsonify({'verified': False})
    except Error as e:
        logger.error(f"Database error during verification: {e}")
        return jsonify({'verified': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")


@app.route('/api/sync_Cart', methods=['POST'])
def sync_Cart():
    try:
        data = request.get_json()
        if not data:
            logger.warning("Invalid request: No JSON data provided")
            return jsonify({'success': False, 'error': 'No JSON data provided'}), 400

        if 'cartCode' not in data:
            logger.warning("Invalid request: Missing cartCode")
            return jsonify({'success': False, 'error': 'Missing cartCode'}), 400

        cartCode = data['cartCode']
        logger.info(f"Syncing Cart for cart: {cartCode}")
        logger.debug(f"Sync data received: {data}")

        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)

        # Fetch Cart from tblCart
        cursor.execute('SELECT * FROM tblCart WHERE cartCode = %s', (cartCode,))
        Cart = cursor.fetchone()

        # Fetch store info from tblStoreCart and tblStore
        cursor.execute('''
            SELECT 
                    s.storeCode, 
                    s.tax, 
                    s.weightUnitCode, 
                    s.softwareVersion, 
                    s.languageCode, 
                    s.loyaltyCode, 
                    s.timeDelayAds, 
                    s.cameraSwitchTime, 
                    s.apiUrl, 
                    s.bannerCode, 
                    s.checkLogo,
                    b.holdingCode,
                    s.updateTime   
                FROM tblStoreCart sc
                JOIN tblStore s ON sc.storeCode = s.storeCode
                JOIN tblBanner b ON s.bannerCode = b.bannerCode
                WHERE sc.cartCode = %s
        ''', (cartCode,))
        store_info = cursor.fetchone()

        # If store_info exists but Cart doesn't, insert a new record
        if store_info and not Cart:
            logger.info(f"Creating new Cart record for cart {cartCode}")
            # Calculate dates: today and one year from now
            from datetime import datetime, timedelta
            startDate = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
            endDate = (datetime.now() + timedelta(days=365)).strftime('%Y-%m-%d %H:%M:%S')

            # Insert new record
            cursor.execute('''
                INSERT INTO tblCart (cartCode, startDate, endDate)
                VALUES (%s, %s, %s)
            ''', (cartCode, startDate, endDate))
            connection.commit()

            # Return the newly created info
            return jsonify({
                'success': True,
                'startDate': startDate,
                'endDate': endDate,
                'storeCode': store_info['storeCode'],
                'tax': store_info['tax'],
                'softwareVersion': store_info['softwareVersion'],
                'weightUnitCode': store_info['weightUnitCode'],
                'languageCode':store_info['languageCode'],
                'loyaltyCode':store_info['loyaltyCode'],
                'timeDelayAds':store_info['timeDelayAds'],
                'cameraSwitchTime':store_info['cameraSwitchTime'],
                'apiUrl':store_info['apiUrl'],
                'bannerCode':store_info['bannerCode'],
                'checkLogo':store_info['checkLogo'],
                'holdingCode':store_info['holdingCode'],
                'updateTime':store_info['updateTime'],
            })
        elif Cart and store_info:
            logger.info(f"Found cart and store info for cart {cartCode}")
            return jsonify({
                'success': True,
                'startDate': Cart['startDate'],
                'endDate': Cart['endDate'],
                'storeCode': store_info['storeCode'],
                'tax': store_info['tax'],
                'softwareVersion': store_info['softwareVersion'],
                'weightUnitCode': store_info['weightUnitCode'],
                'languageCode':store_info['languageCode'],
                'loyaltyCode':store_info['loyaltyCode'],
                'timeDelayAds':store_info['timeDelayAds'],
                'cameraSwitchTime':store_info['cameraSwitchTime'],
                'apiUrl':store_info['apiUrl'],
                'bannerCode':store_info['bannerCode'],
                'checkLogo':store_info['checkLogo'],
                'holdingCode':store_info['holdingCode'],
                'updateTime':store_info['updateTime'],
            })
        else:
            logger.warning(f"No store info found for cart {cartCode}")
            return jsonify({
                'success': False,
                'error': 'No store info found for this cart'
            }), 404
    except Exception as e:
        logger.error(f"Unexpected error during sync: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")


@app.route('/api/check_schema', methods=['GET'])
def check_schema():
    """Endpoint to check if the database schema is setup correctly"""
    connection = get_db_connection()
    if not connection:
        return jsonify({'success': False, 'error': 'Database connection failed'}), 500

    try:
        cursor = connection.cursor(dictionary=True)

        # Check for tblCart table
        cursor.execute("SHOW TABLES LIKE 'tblCart'")
        tblCart_exists = cursor.fetchone() is not None

        # Get column info if table exists
        columns = []
        if tblCart_exists:
            cursor.execute("DESCRIBE tblCart")
            columns = [row['Field'] for row in cursor.fetchall()]

        return jsonify({
            'success': True,
            'schema': {
                'tblCart_exists': tblCart_exists,
                'columns': columns
            }
        })
    except Error as e:
        logger.error(f"Database error checking schema: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()


@app.route('/', methods=['GET'])
def health_check():
    """Simple health check endpoint"""
    return jsonify({
        'status': 'online',
        'api_version': '1.0.0',
        'time': datetime.now().isoformat()
    })


@app.route('/api/get_code_store', methods=['POST'])
def get_code_store():
    """Get the storeCode for a cart from tblStoreCart table"""
    data = request.get_json()

    if not data or 'cartCode' not in data:
        logger.warning("Invalid request: Missing cartCode")
        return jsonify({'success': False, 'error': 'Missing cartCode'}), 400

    cartCode = data['cartCode']
    logger.info(f"Fetching storeCode for cart: {cartCode}")

    connection = get_db_connection()
    if not connection:
        logger.error("Database connection failed")
        return jsonify({'success': False, 'error': 'Database connection error'}), 500

    try:
        cursor = connection.cursor(dictionary=True)

        # First check in tblStoreCart table
        query = "SELECT storeCode FROM tblStoreCart WHERE cartCode = %s"
        cursor.execute(query, (cartCode,))
        result = cursor.fetchone()

        if result and result['storeCode']:
            logger.info(f"Found storeCode {result['storeCode']} for cart {cartCode}")
            return jsonify({
                'success': True,
                'storeCode': result['storeCode']
            })

        else:
            logger.warning(f"No storeCode found for cart {cartCode}")
            return jsonify({
                'success': False,
                'error': 'No storeCode found for this cart'
            }), 404
    except Error as e:
        logger.error(f"Database error getting storeCode: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")


@app.route('/api/check_for_updates', methods=['POST'])
def check_for_updates():
    try:
        data = request.get_json()
        
        # Accept both 'code_cart' and 'cartCode' for backwards compatibility
        code_cart = data.get('code_cart') or data.get('cartCode')
        current_version = data.get('current_version')

        # Add better logging
        logger.info(f"Update check request: code_cart={code_cart}, current_version={current_version}")
        logger.info(f"Full request data: {data}")

        if not code_cart or not current_version:
            logger.warning(f"Missing parameters - code_cart: {code_cart}, current_version: {current_version}")
            return jsonify({"error": "Missing required parameters"}), 400

        connection = get_db_connection()
        if not connection:
            return jsonify({"error": "Database connection error"}), 500

        try:
            cursor = connection.cursor(dictionary=True)

            cursor.execute(
                'SELECT * FROM  tblStoreCart  WHERE cartCode = %s',
                (code_cart,)
            )
            cart = cursor.fetchone()

            if not cart:
                logger.warning(f"Cart not found: {code_cart}")
                return jsonify({"error": "Cart not found"}), 404

            code_store = cart['storeCode']

            cursor.execute(
                'SELECT softwareVersion FROM tblStore WHERE storeCode = %s',
                (code_store,)
            )
            store = cursor.fetchone()

            if not store:
                logger.warning(f"Store not found: {code_store}")
                return jsonify({"error": "Store not found"}), 404

            latest_version = store['softwareVersion']

            logger.info(f"Version check - Current: {current_version}, Latest: {latest_version}")

            # Simple version comparison
            if latest_version != current_version:
                logger.info(f"Update available for cart {code_cart}: {current_version} -> {latest_version}")
                return jsonify({
                    "new_version_available": True,
                    "new_version": latest_version,
                    "code_store": code_store
                })
            else:
                logger.info(f"Cart {code_cart} is up to date: {current_version}")
                return jsonify({
                    "new_version_available": False
                })
        finally:
            if cursor:
                cursor.close()
            if connection.is_connected():
                connection.close()

    except Exception as e:
        logger.error(f"Error checking for updates: {str(e)}", exc_info=True)
        return jsonify({"error": "Internal server error"}), 500
    


@app.route('/api/updates/<version>.zip', methods=['GET'])
def download_update(version):
    """Download update file with checksum verification"""
    try:
        updates_dir = os.path.join(os.path.dirname(__file__), 'updates')
        file_name = f'{version}.zip'
        file_path = os.path.join(updates_dir, file_name)

        logger.info(f"Requested update file: {file_path}")

        if not os.path.exists(file_path):
            logger.warning(f"Update file not found: {file_path}")
            return jsonify({"error": "Update file not found"}), 404

        # Calculate MD5 checksum
        import hashlib
        md5_hash = hashlib.md5()
        with open(file_path, 'rb') as f:
            for chunk in iter(lambda: f.read(4096), b""):
                md5_hash.update(chunk)
        checksum = md5_hash.hexdigest()

        file_size = os.path.getsize(file_path)
        logger.info(f"Serving update: {file_path} (Size: {file_size}, MD5: {checksum})")

        response = send_from_directory(
            updates_dir,
            file_name,
            as_attachment=True,
            mimetype='application/zip'
        )
        
        response.headers['X-File-MD5'] = checksum
        response.headers['X-File-Size'] = str(file_size)
        
        return response
        
    except Exception as e:
        logger.error(f"Error serving update file: {str(e)}")
        return jsonify({"error": "Internal server error"}), 500
    
    
#################################language########################################
@app.route('/api/languages', methods=['GET'])
def get_languages():
    """Fetch all languages from the tblLanguage table"""
    try:
        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)
        cursor.execute("SELECT * FROM tblLanguage")
        languages = cursor.fetchall()

        logger.info(f"Fetched {len(languages)} languages from the database")
        return jsonify(languages)
    except Error as e:
        logger.error(f"Database error fetching languages: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")
#################################################################Layolty######################################
@app.route('/api/loyalty', methods=['GET'])
def get_loyalty_data():
    """Fetch all loyalty data from the tblLoyalty table"""
    try:
        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)
        cursor.execute("SELECT * FROM tblLoyalty")
        loyalty_data = cursor.fetchall()

        logger.info(f"Fetched {len(loyalty_data)} loyalty records from the database")
        return jsonify(loyalty_data)
    except Error as e:
        logger.error(f"Database error fetching loyalty data: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")

@app.route('/api/get_customer', methods=['POST'])
def get_customer():
    """Fetch customer data from database by cell number or loyalty code"""
    try:
        data = request.get_json()
        cell_no = data.get('cellNo')
        loyalty_code = data.get('loyaltyCode')

        if not cell_no and not loyalty_code:
            return jsonify({'success': False, 'error': 'Missing cell number or loyalty code'}), 400

        connection = get_db_connection()
        cursor = connection.cursor(dictionary=True)

        if cell_no:
            cursor.execute('''
                SELECT * FROM tblLoyalty 
                WHERE cellNo = %s
                LIMIT 1
            ''', (cell_no,))
        else:
            cursor.execute('''
                SELECT * FROM tblLoyalty 
                WHERE loyaltyCode = %s
                LIMIT 1
            ''', (loyalty_code,))

        customer = cursor.fetchone()

        if customer:
            return jsonify(customer)
        else:
            return jsonify({'success': False, 'error': 'Customer not found'}), 404

    except Error as e:
        logger.error(f"Error fetching customer: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()

############################################################end loyalty############################################
############################################################checkLogo update###########################################
@app.route('/api/update_check_logo', methods=['POST'])
def update_check_logo():
    """Update the checkLogo field for a specific cart in tblStore"""
    try:
        data = request.get_json()
        if not data or 'cartCode' not in data:
            logger.warning("Invalid request: Missing cartCode")
            return jsonify({'success': False, 'error': 'Missing cartCode'}), 400

        cartCode = data['cartCode']
        logger.info(f"Updating checkLogo for cart: {cartCode}")

        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor()

        # Update checkLogo to 1 in tblStore based on the cartCode
        cursor.execute('''
            UPDATE tblStore s
            JOIN tblStoreCart sc ON s.storeCode = sc.storeCode
            SET s.checkLogo = 1
            WHERE sc.cartCode = %s
        ''', (cartCode,))

        connection.commit()

        # Check if any rows were affected
        if cursor.rowcount > 0:
            logger.info(f"Successfully updated checkLogo to 1 for cart {cartCode}")
            return jsonify({'success': True})
        else:
            logger.warning(f"No store found for cart {cartCode} to update checkLogo")
            return jsonify({'success': False, 'error': 'No store found for this cart'}), 404

    except Error as e:
        logger.error(f"Database error updating checkLogo: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")
############################################################end checkLogo update #######################################
########################################################################
# In-memory store for cart positions
cart_positions = defaultdict(dict)

@app.route('/api/cart/update', methods=['POST'])
def update_cart():
    data = request.json
    cart_id = data.get('cart_id')
    x = data.get('x')
    y = data.get('y')
    
    if cart_id and x is not None and y is not None:
        cart_positions[cart_id] = {
            'x': x,
            'y': y,
            'timestamp': time.time(),
            'cart_id': cart_id
        }
        return jsonify({'status': 'success'})
    return jsonify({'status': 'error'}), 400

@app.route('/api/carts', methods=['GET'])
def get_carts():
    # Remove stale carts (not updated in last 30 seconds)
    current_time = time.time()
    stale_carts = [cid for cid, cart in cart_positions.items() 
                  if current_time - cart['timestamp'] > 30]
    for cid in stale_carts:
        del cart_positions[cid]
    
    return jsonify(list(cart_positions.values()))
########################################################################
######################################mean_weight#######################
@app.route('/api/weight_measurements', methods=['POST'])
def handle_weight_measurement():
    data = request.json
    cart_serial = data['cartSerialNumber']
    barcode = data['barcode']
    weight = data['weight']
    
    conn = get_db_connection()
    cursor = conn.cursor()
    
    try:
        # Check if product exists
        cursor.execute("SELECT * FROM tblproduct WHERE barcode = ?", (barcode,))
        product = cursor.fetchone()
        
        if not product:
            return jsonify({"error": "Product not found"}), 404
            
        # Find the first empty weight field (w1-w10)
        weight_field = None
        for i in range(1, 11):
            field_name = f"w{i}"
            if product[field_name] is None:
                weight_field = field_name
                break
                
        if not weight_field:
            return jsonify({"error": "All weight fields (w1-w10) are already filled"}), 400
            
        # Update the found weight field
        cursor.execute(f"""
            UPDATE tblproduct 
            SET {weight_field} = ?
            WHERE barcode = ?
        """, (weight, barcode))
        
        # Count how many non-null weight measurements we have now
        cursor.execute("""
            SELECT w1, w2, w3, w4, w5, w6, w7, w8, w9, w10 
            FROM tblproduct 
            WHERE barcode = ?
        """, (barcode,))
        weights = cursor.fetchone()
        valid_weights = [w for w in weights if w is not None]
        
        # If we have at least 3 measurements, calculate mean
        if len(valid_weights) >= 3:
            mean_weight = sum(valid_weights) / len(valid_weights)
            
            # Update mean_weight field
            cursor.execute("""
                UPDATE tblproduct 
                SET mean_weight = ?
                WHERE barcode = ?
            """, (mean_weight, barcode))
        
        conn.commit()
        return jsonify({
            "success": True,
            "message": f"Weight stored in {weight_field}",
            "current_measurements": len(valid_weights)
        })
        
    except Exception as e:
        conn.rollback()
        return jsonify({"error": str(e)}), 500
##############################################Manager########################
@app.route('/api/managers', methods=['GET'])
def get_managers():
    store_code = request.args.get('storeCode')
    logger.debug(f"Received request for managers with storeCode={store_code}")
    
    try:
        connection = get_db_connection()
        if not connection or not connection.is_connected():
            logger.error("Failed to connect to MySQL database")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500
        
        cursor = connection.cursor(dictionary=True)  # Use dictionary=True for MySQL
        
        query = "SELECT code, barcode, storeCode FROM tblManager"
        params = []
        if store_code:
            query += " WHERE storeCode = %s"
            params.append(store_code)
        
        logger.debug(f"Executing query: {query} with params: {params}")
        cursor.execute(query, params)
        managers = cursor.fetchall()
        
        managers_list = [
            {
                'code': manager['code'],
                'barcode': manager['barcode'],
                'storeCode': manager['storeCode']  # Match case expected by Flutter
            } for manager in managers
        ]
        
        cursor.close()
        connection.close()
        
        logger.info(f"Fetched {len(managers_list)} managers for storeCode={store_code or 'all'}")
        return jsonify(managers_list), 200
    
    except mysql.connector.Error as db_error:
        logger.error(f"Database error: {db_error}\n{traceback.format_exc()}")
        return jsonify({'success': False, 'error': f'Database error: {db_error}'}), 500
    except Exception as e:
        logger.error(f"Unexpected error: {str(e)}\n{traceback.format_exc()}")
        return jsonify({'success': False, 'error': f'Unexpected error: {str(e)}'}), 500
########################################################MyShoppingList########
# Python Flask server endpoint
@app.route('/api/get_shopping_list', methods=['POST'])
def get_shopping_list():
    try:
        data = request.get_json()
        logger.debug(f"Received shopping list request with data: {data}")
        
        loyalty_code = data.get('loyaltyCode')
        logger.debug(f"Loyalty code: {loyalty_code}")
        
        if not loyalty_code:
            logger.error("No loyalty code provided")
            return jsonify({'success': False, 'error': 'Loyalty code is required'}), 400
        
        # Use the same connection pattern as your working function
        connection = get_db_connection()
        if not connection or not connection.is_connected():
            logger.error("Failed to connect to MySQL database")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500
        
        cursor = connection.cursor(dictionary=True)  # Use dictionary=True for MySQL
        
        query = """
            SELECT code, id_product, loyaltyCode 
            FROM tblMyShoppingList 
            WHERE loyaltyCode = %s
            ORDER BY code
        """
        
        logger.debug(f"Executing query: {query} with loyalty_code: {loyalty_code}")
        cursor.execute(query, (loyalty_code,))
        shopping_list = cursor.fetchall()
        
        logger.debug(f"Query results: {shopping_list}")
        
        # Convert to list of dictionaries (already dictionaries with dictionary=True)
        shopping_list_data = [
            {
                'code': item['code'],
                'id_product': item['id_product'],
                'loyaltyCode': item['loyaltyCode']
            } for item in shopping_list
        ]
        
        cursor.close()
        connection.close()
        
        logger.info(f"Fetched {len(shopping_list_data)} shopping list items for loyaltyCode={loyalty_code}")
        return jsonify({
            'success': True,
            'shoppingList': shopping_list_data
        }), 200
        
    except mysql.connector.Error as db_error:
        logger.error(f"Database error in get_shopping_list: {db_error}\n{traceback.format_exc()}")
        return jsonify({'success': False, 'error': f'Database error: {db_error}'}), 500
    except Exception as error:
        logger.error(f"Unexpected error in get_shopping_list: {str(error)}\n{traceback.format_exc()}")
        return jsonify({'success': False, 'error': f'Unexpected error: {str(error)}'}), 500
########################################################loyalty_images#################################################################

@app.route('/api/loyalty_images/<loyaltycode>.png', methods=['GET'])
def serve_loyalty_image(loyaltycode):
    """Serve the loyalty image file"""
    try:
        # Ensure the loyalty code is safe
        if not loyaltycode.replace('-', '').replace('_', '').isalnum():
            logger.warning(f"Invalid loyalty code requested: {loyaltycode}")
            return jsonify({'success': False, 'error': 'Invalid loyalty code'}), 400

        # Log the full path being accessed
        image_path = os.path.join(LOYALTY_IMAGES_DIR, f"{loyaltycode}.png")
        logger.info(f"Attempting to serve loyalty image from: {image_path}")

        # Check if the file exists
        if not os.path.exists(image_path):
            logger.warning(f"Loyalty image not found: {image_path}")
            return jsonify({'success': False, 'error': 'Loyalty image not found'}), 404

        # Serve the loyalty image
        return send_from_directory(LOYALTY_IMAGES_DIR, f"{loyaltycode}.png")
    except Exception as e:
        logger.error(f"Error serving loyalty image: {e}")
        return jsonify({'success': False, 'error': str(e)}), 500
##################################################################################################################################
# # Add this class after your Flask app initialization
class ProductWeightManager:
    """Manages product weight learning and validation"""
    
    def __init__(self):
        self.db_config = DB_CONFIG
    
    def get_product_weight_data(self, product_id: int) -> Optional[Dict]:
        """Get weight data for a product"""
        connection = get_db_connection()
        if not connection:
            return None
        
        try:
            cursor = connection.cursor(dictionary=True)
            cursor.execute("""
                SELECT w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, mean_weight
                FROM tblproduct 
                WHERE id = %s
            """, (product_id,))
            
            result = cursor.fetchone()
            
            if result:
                weights = [result[f'w{i}'] for i in range(11)]
                valid_weights = [w for w in weights if w is not None and w > 0]
                
                return {
                    'weights': weights,
                    'mean_weight': result['mean_weight'],
                    'count': len(valid_weights),
                    'valid_weights': valid_weights
                }
            return None
            
        except Error as e:
            logger.error(f"Error getting product weight data: {e}")
            return None
        finally:
            if connection and connection.is_connected():
                cursor.close()
                connection.close()
    
    def record_weight(self, product_id: int, barcode: str, weight: float) -> Dict:
        """Record a new weight measurement with consistency validation and circular buffer"""
        connection = get_db_connection()
        if not connection:
            return {'success': False, 'error': 'Database connection error'}
        
        try:
            cursor = connection.cursor(dictionary=True)
            
            # Get current weight data INCLUDING total_weight_recordings
            cursor.execute("""
                SELECT w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10, 
                    mean_weight, 
                    COALESCE(total_weight_recordings, 0) as total_weight_recordings
                FROM tblproduct 
                WHERE id = %s
            """, (product_id,))
            
            result = cursor.fetchone()
            
            if not result:
                return {'success': False, 'error': 'Product not found'}
            
            # Extract weights into a list
            weights = [result[f'w{i}'] for i in range(11)]
            valid_weights = [w for w in weights if w is not None and w > 0]
            
            # Get TOTAL recordings count (not just filled slots)
            total_recordings = result['total_weight_recordings'] or 0
            
            # CONSISTENCY CHECK: If we have at least one weight, validate consistency
            if len(valid_weights) > 0:
                existing_average = statistics.mean(valid_weights)
                weight_difference = abs(weight - existing_average)
                
                MAX_WEIGHT_DIFFERENCE = 0.010
                
                if weight_difference > MAX_WEIGHT_DIFFERENCE:
                    logger.warning(
                        f"❌ Weight consistency check failed for product {product_id}: "
                        f"New weight {weight:.4f}kg differs from average {existing_average:.4f}kg "
                        f"by {weight_difference:.4f}kg (max allowed: {MAX_WEIGHT_DIFFERENCE:.4f}kg)"
                    )
                    
                    return {
                        'success': False,
                        'error': 'incorrect_product',
                        'message': 'Weight inconsistency detected - possible incorrect product',
                        'new_weight': weight,
                        'expected_weight': existing_average,
                        'difference': weight_difference,
                        'max_allowed_difference': MAX_WEIGHT_DIFFERENCE,
                        'existing_weights': valid_weights,
                        'total_recordings': total_recordings,
                        'count': len(valid_weights)  # ✅ Add for backwards compatibility
                    }
            
            # ✅ CIRCULAR BUFFER: Use total_recordings for slot calculation
            slot_index = total_recordings % 11  # 0-10 slots, wraps after 11th recording
            new_total_recordings = total_recordings + 1
            
            logger.info(
                f"Recording weight #{new_total_recordings} in slot w{slot_index} "
                f"for product {product_id}"
            )
            
            # Update the specific weight slot AND increment total_recordings
            weight_column = f'w{slot_index}'
            
            cursor.execute(f"""
                UPDATE tblproduct 
                SET {weight_column} = %s,
                    total_weight_recordings = %s,
                    last_updated = NOW()
                WHERE id = %s
            """, (weight, new_total_recordings, product_id))
            
            # Get updated weights to verify
            cursor.execute("""
                SELECT w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10
                FROM tblproduct 
                WHERE id = %s
            """, (product_id,))
            
            updated_weights_row = cursor.fetchone()
            updated_weights = [updated_weights_row[f'w{i}'] for i in range(11)]
            valid_weights = [w for w in updated_weights if w is not None and w > 0]
            
            # Calculate and update mean_weight if we have at least 3 samples
            mean_weight = None
            mean_weight_updated = False
            
            if len(valid_weights) >= 3:
                mean_weight = statistics.mean(valid_weights)
                
                cursor.execute("""
                    UPDATE tblproduct 
                    SET mean_weight = %s,
                        last_updated = NOW()
                    WHERE id = %s
                """, (mean_weight, product_id))
                
                mean_weight_updated = True
                
                logger.info(
                    f"✅ Recording #{new_total_recordings} in w{slot_index}: {weight:.4f}kg, "
                    f"mean updated to {mean_weight:.4f}kg "
                    f"(from {len(valid_weights)} samples)"
                )
            else:
                logger.info(
                    f"✅ Recording #{new_total_recordings} in w{slot_index}: {weight:.4f}kg "
                    f"({len(valid_weights)}/3 samples needed for mean)"
                )
            
            connection.commit()
            
            return {
                'success': True,
                'slot_index': slot_index,
                'recorded_weight': weight,
                'weights': updated_weights,
                'valid_weights': valid_weights,
                'count': len(valid_weights),  # ✅ Add for backwards compatibility
                'mean_weight': mean_weight,
                'mean_weight_updated': mean_weight_updated,
                'total_recordings': new_total_recordings,  # Total count including circular buffer
                'consistency_check_passed': True
            }
            
        except Error as e:
            logger.error(f"Database error recording weight: {e}")
            connection.rollback()
            return {'success': False, 'error': str(e)}
        except Exception as e:
            logger.error(f"Unexpected error recording weight: {e}")
            if connection:
                connection.rollback()
            return {'success': False, 'error': str(e)}
        finally:
            if connection and connection.is_connected():
                cursor.close()
                connection.close()
    
    def calculate_and_update_mean_weight(self, product_id: int) -> Optional[float]:
        """Calculate and update mean_weight from valid measurements"""
        weight_data = self.get_product_weight_data(product_id)
        
        if not weight_data or len(weight_data['valid_weights']) < 3:
            return None
        
        mean_weight = statistics.mean(weight_data['valid_weights'])
        
        connection = get_db_connection()
        if not connection:
            return None
        
        try:
            cursor = connection.cursor()
            # ✅ UPDATE: Also update last_updated timestamp
            cursor.execute("""
                UPDATE tblproduct 
                SET mean_weight = %s,
                    last_updated = NOW()
                WHERE id = %s
            """, (mean_weight, product_id))
            
            connection.commit()
            logger.info(f"Updated mean_weight to {mean_weight:.4f} for product {product_id}")
            return mean_weight
            
        except Error as e:
            logger.error(f"Error updating mean_weight: {e}")
            connection.rollback()
            return None
        finally:
            if connection and connection.is_connected():
                cursor.close()
                connection.close()

# Initialize the weight manager
weight_manager = ProductWeightManager()

# API Endpoint

@app.route('/api/product/record-weight', methods=['POST'])
def record_product_weight():
    """Record a weight measurement for a product with consistency validation"""
    try:
        data = request.form if request.form else request.get_json()
        
        product_id = data.get('product_id')
        barcode = data.get('barcode')
        weight = data.get('weight')
        
        logger.info(f"📊 Recording weight for product {product_id} (barcode: {barcode}): {weight}kg")
        
        if not all([product_id, barcode, weight]):
            return jsonify({
                'status': 'error',
                'error': 'Missing required parameters'
            }), 400
        
        # Convert to appropriate types
        product_id = int(product_id)
        weight = float(weight)
        
        # Validate weight is positive
        if weight <= 0:
            return jsonify({
                'status': 'error',
                'error': 'Weight must be greater than 0'
            }), 400
        
        # Record the weight (with consistency check)
        result = weight_manager.record_weight(product_id, barcode, weight)
        
        if not result['success']:
            # Check if it's a consistency error (incorrect product)
            if result.get('error') == 'incorrect_product':
                logger.warning(
                    f"⚠️ Incorrect product detected: {result['message']} "
                    f"(difference: {result['difference']:.4f}kg)"
                )
                
                return jsonify({
                    'status': 'error',
                    'error': 'incorrect_product',
                    'message': result['message'],
                    'details': {
                        'new_weight': result['new_weight'],
                        'expected_weight': result['expected_weight'],
                        'difference': result['difference'],
                        'max_allowed_difference': result['max_allowed_difference'],
                        'existing_weights': result['existing_weights'],
                        'total_recordings': result['total_recordings']  # ✅ FIXED: Use total_recordings
                    }
                }), 400
            
            # Other errors
            return jsonify({
                'status': 'error',
                'error': result.get('error', 'Unknown error')
            }), 500
        
        # ✅ FIXED: Use total_recordings instead of count
        total_recordings = result.get('total_recordings', len(result.get('valid_weights', [])))
        
        # Determine learning stage
        learning_stage = (
            'needs_learning' if total_recordings == 0 else
            'in_learning' if total_recordings < 3 else
            'validating' if total_recordings < 11 else
            'learned'
        )
        
        response_data = {
            'status': 'success',
            'success': True,  # ✅ Add this for client compatibility
            'message': f"Weight recorded in slot w{result['slot_index']}",
            'slot_index': result['slot_index'],
            'recorded_weight': weight,
            'total_recordings': total_recordings,  # ✅ FIXED: Use total_recordings
            'mean_weight': result['mean_weight'],
            'mean_weight_updated': result.get('mean_weight_updated', False),
            'all_weights': result['weights'],
            'valid_weights': result['valid_weights'],
            'learning_stage': learning_stage,
            'consistency_check_passed': result.get('consistency_check_passed', True)
        }
        
        # Log the success
        if result.get('mean_weight_updated'):
            logger.info(
                f"✅ Mean weight updated to {result['mean_weight']:.4f}kg "
                f"for product {product_id} ({total_recordings} recordings)"
            )
        else:
            logger.info(f"📝 Weight recorded ({total_recordings} total recordings)")
        
        return jsonify(response_data)
        
    except ValueError as e:
        logger.error(f"Invalid data type: {e}")
        return jsonify({
            'status': 'error',
            'error': 'Invalid data type'
        }), 400
    except Exception as e:
        logger.error(f"Error recording weight: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500
    

@app.route('/api/product/weight-data/<int:product_id>', methods=['GET'])
def get_product_weight_data_api(product_id):
    """Get weight data for a specific product"""
    try:
        weight_data = weight_manager.get_product_weight_data(product_id)
        
        if not weight_data:
            return jsonify({
                'status': 'error',
                'error': 'Product not found'
            }), 404
        
        return jsonify({
            'status': 'success',
            'product_id': product_id,
            'mean_weight': weight_data['mean_weight'],
            'recordings_count': weight_data['count'],
            'all_weights': weight_data['weights'],
            'valid_weights': weight_data['valid_weights'],
            'has_sufficient_data': len(weight_data['valid_weights']) >= 3,
            'learning_stage': (
                'needs_learning' if weight_data['count'] == 0 else
                'in_learning' if weight_data['count'] < 3 else
                'validating' if weight_data['count'] < 10 else
                'learned'
            )
        })
        
    except Exception as e:
        logger.error(f"Error getting weight data: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/weight-statistics', methods=['GET'])
def get_weight_statistics():
    """Get statistics about weight recordings across all products"""
    try:
        connection = get_db_connection()
        if not connection:
            return jsonify({
                'status': 'error',
                'error': 'Database connection error'
            }), 500
        
        cursor = connection.cursor(dictionary=True)
        
        # Get overall statistics
        cursor.execute("""
            SELECT 
                COUNT(*) as total_products,
                COUNT(CASE WHEN mean_weight IS NOT NULL AND mean_weight > 0 THEN 1 END) as products_with_mean_weight,
                COUNT(CASE WHEN (w0 > 0 OR w1 > 0 OR w2 > 0) THEN 1 END) as products_with_recordings
            FROM tblproduct
        """)
        
        stats = cursor.fetchone()
        
        # Get products needing more data (less than 3 recordings)
        cursor.execute("""
            SELECT id, barcode, name, mean_weight,
                   (CASE WHEN w0 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w1 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w2 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w3 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w4 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w5 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w6 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w7 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w8 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w9 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w10 > 0 THEN 1 ELSE 0 END) as recording_count
            FROM tblproduct
            HAVING recording_count < 3
            ORDER BY recording_count DESC, name
            LIMIT 20
        """)
        
        products_needing_data = cursor.fetchall()
        
        cursor.close()
        connection.close()
        
        return jsonify({
            'status': 'success',
            'statistics': {
                'total_products': stats['total_products'],
                'products_with_mean_weight': stats['products_with_mean_weight'],
                'products_with_recordings': stats['products_with_recordings'],
                'products_needing_data': len(products_needing_data),
                'learning_progress': round(
                    (stats['products_with_mean_weight'] / stats['total_products'] * 100) 
                    if stats['total_products'] > 0 else 0, 2
                )
            },
            'products_needing_data': [
                {
                    'id': p['id'],
                    'barcode': p['barcode'],
                    'name': p['name'],
                    'mean_weight': p['mean_weight'],
                    'recordings': p['recording_count']
                } for p in products_needing_data
            ]
        })
        
    except Exception as e:
        logger.error(f"Error getting weight statistics: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/learning-dashboard', methods=['GET'])
def get_learning_dashboard():
    """Get comprehensive learning dashboard"""
    try:
        connection = get_db_connection()
        if not connection:
            return jsonify({
                'status': 'error',
                'error': 'Database connection error'
            }), 500
        
        cursor = connection.cursor(dictionary=True)
        
        # Products needing learning (0 recordings)
        cursor.execute("""
            SELECT id, barcode, name, mean_weight
            FROM tblproduct
            WHERE (mean_weight IS NULL OR mean_weight = 0)
              AND (w0 IS NULL OR w0 = 0)
              AND (w1 IS NULL OR w1 = 0)
              AND (w2 IS NULL OR w2 = 0)
            ORDER BY name
            LIMIT 50
        """)
        needs_learning = cursor.fetchall()
        
        # Products in learning (1-2 recordings)
        cursor.execute("""
            SELECT id, barcode, name, mean_weight,
                   (CASE WHEN w0 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w1 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w2 > 0 THEN 1 ELSE 0 END) as recording_count
            FROM tblproduct
            WHERE (mean_weight IS NULL OR mean_weight = 0)
              AND ((w0 > 0) OR (w1 > 0) OR (w2 > 0))
            HAVING recording_count < 3
            ORDER BY recording_count DESC, name
            LIMIT 50
        """)
        in_learning = cursor.fetchall()
        
        # Products with sufficient data (3+ recordings)
        cursor.execute("""
            SELECT id, barcode, name, mean_weight,
                   (CASE WHEN w0 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w1 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w2 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w3 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w4 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w5 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w6 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w7 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w8 > 0 THEN 1 ELSE 0 END +    
                    CASE WHEN w9 > 0 THEN 1 ELSE 0 END +
                    CASE WHEN w10 > 0 THEN 1 ELSE 0 END) as recording_count
            FROM tblproduct
            WHERE mean_weight > 0
            ORDER BY recording_count DESC, name
            LIMIT 50
        """)
        learned = cursor.fetchall()
        
        # Get overall statistics
        cursor.execute("""
            SELECT 
                COUNT(*) as total,
                COUNT(CASE WHEN mean_weight > 0 THEN 1 END) as with_mean_weight,
                COUNT(CASE WHEN (w0 > 0 OR w1 > 0 OR w2 > 0) AND (mean_weight IS NULL OR mean_weight = 0) THEN 1 END) as in_learning,
                COUNT(CASE WHEN (mean_weight IS NULL OR mean_weight = 0) AND (w0 IS NULL OR w0 = 0) THEN 1 END) as needs_learning
            FROM tblproduct
        """)
        stats = cursor.fetchone()
        
        cursor.close()
        connection.close()
        
        return jsonify({
            'status': 'success',
            'statistics': {
                'total_products': stats['total'],
                'learned': stats['with_mean_weight'],
                'in_learning': stats['in_learning'],
                'needs_learning': stats['needs_learning'],
                'learning_progress': round((stats['with_mean_weight'] / stats['total'] * 100), 2) if stats['total'] > 0 else 0
            },
            'products': {
                'needs_learning': [
                    {'id': p['id'], 'barcode': p['barcode'], 'name': p['name'], 'mean_weight': p['mean_weight']}
                    for p in needs_learning
                ],
                'in_learning': [
                    {'id': p['id'], 'barcode': p['barcode'], 'name': p['name'], 'mean_weight': p['mean_weight'], 'recordings': p['recording_count']}
                    for p in in_learning
                ],
                'learned': [
                    {'id': p['id'], 'barcode': p['barcode'], 'name': p['name'], 'mean_weight': p['mean_weight'], 'recordings': p['recording_count']}
                    for p in learned
                ]
            }
        })
        
    except Exception as e:
        logger.error(f"Error getting learning dashboard: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/weight-history/<int:product_id>', methods=['GET'])
def get_product_weight_history(product_id):
    """Get detailed weight history for a specific product"""
    try:
        connection = get_db_connection()
        if not connection:
            return jsonify({
                'status': 'error',
                'error': 'Database connection error'
            }), 500
        
        cursor = connection.cursor(dictionary=True)
        
        cursor.execute("""
            SELECT id, barcode, name, mean_weight,
                   w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10
            FROM tblproduct
            WHERE id = %s
        """, (product_id,))
        
        result = cursor.fetchone()
        
        cursor.close()
        connection.close()
        
        if not result:
            return jsonify({
                'status': 'error',
                'error': 'Product not found'
            }), 404
        
        weights = [result[f'w{i}'] for i in range(11)]
        valid_weights = [w for w in weights if w is not None and w > 0]
        
        # Calculate statistics
        weight_stats = None
        if len(valid_weights) > 0:
            weight_stats = {
                'mean': statistics.mean(valid_weights),
                'median': statistics.median(valid_weights),
                'min': min(valid_weights),
                'max': max(valid_weights),
                'std_dev': statistics.stdev(valid_weights) if len(valid_weights) > 1 else 0,
                'variance': max(valid_weights) - min(valid_weights)
            }
        
        return jsonify({
            'status': 'success',
            'product': {
                'id': result['id'],
                'barcode': result['barcode'],
                'name': result['name'],
                'mean_weight': result['mean_weight']
            },
            'weights': {
                'w0': weights[0], 'w1': weights[1], 'w2': weights[2],
                'w3': weights[3], 'w4': weights[4], 'w5': weights[5],
                'w6': weights[6], 'w7': weights[7], 'w8': weights[8],
                'w9': weights[9], 'w10': weights[10]
            },
            'statistics': weight_stats,
            'recording_count': len(valid_weights),
            'learning_stage': (
                'needs_learning' if len(valid_weights) == 0 else
                'in_learning' if len(valid_weights) < 3 else
                'validating' if len(valid_weights) < 10 else
                'learned'
            )
        })
        
    except Exception as e:
        logger.error(f"Error getting weight history: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/reset-weight/<int:product_id>', methods=['DELETE'])
def reset_product_weight(product_id):
    """Reset weight data for a product (for re-learning)"""
    try:
        connection = get_db_connection()
        if not connection:
            return jsonify({
                'status': 'error',
                'error': 'Database connection error'
            }), 500
        
        cursor = connection.cursor()
        
        cursor.execute("""
            UPDATE tblproduct
            SET w0 = NULL, w1 = NULL, w2 = NULL, w3 = NULL, w4 = NULL,
                w5 = NULL, w6 = NULL, w7 = NULL, w8 = NULL, w9 = NULL,
                w10 = NULL, mean_weight = NULL
            WHERE id = %s
        """, (product_id,))
        
        connection.commit()
        
        cursor.close()
        connection.close()
        
        logger.info(f"Reset weight data for product {product_id}")
        
        return jsonify({
            'status': 'success',
            'message': f'Weight data reset for product {product_id}'
        })
        
    except Exception as e:
        logger.error(f"Error resetting weight: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/manual-weight-update', methods=['POST'])
def manual_weight_update():
    """Manually set mean_weight for a product"""
    try:
        data = request.form if request.form else request.get_json()
        
        product_id = int(data.get('product_id'))
        mean_weight = float(data.get('mean_weight'))
        
        connection = get_db_connection()
        if not connection:
            return jsonify({
                'status': 'error',
                'error': 'Database connection error'
            }), 500
        
        cursor = connection.cursor()
        
        cursor.execute("""
            UPDATE tblproduct
            SET mean_weight = %s
            WHERE id = %s
        """, (mean_weight, product_id))
        
        connection.commit()
        
        cursor.close()
        connection.close()
        
        logger.info(f"Manually updated mean_weight to {mean_weight}kg for product {product_id}")
        
        return jsonify({
            'status': 'success',
            'message': f'Mean weight updated to {mean_weight}kg for product {product_id}'
        })
        
    except Exception as e:
        logger.error(f"Error in manual weight update: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/export-weights', methods=['GET'])
def export_weight_data():
    """Export all weight data as CSV"""
    try:
        connection = get_db_connection()
        if not connection:
            return jsonify({
                'status': 'error',
                'error': 'Database connection error'
            }), 500
        
        cursor = connection.cursor(dictionary=True)
        
        cursor.execute("""
            SELECT id, barcode, name, mean_weight,
                   w0, w1, w2, w3, w4, w5, w6, w7, w8, w9, w10
            FROM tblproduct
            ORDER BY name
        """)
        
        products = cursor.fetchall()
        
        cursor.close()
        connection.close()
        
        # Create CSV content
        csv_lines = ["ID,Barcode,Name,Mean Weight,w0,w1,w2,w3,w4,w5,w6,w7,w8,w9,w10"]
        
        for p in products:
            weights_str = ",".join(str(p[f'w{i}'] or 0) for i in range(11))
            line = f"{p['id']},{p['barcode']},{p['name']},{p['mean_weight'] or 0},{weights_str}"
            csv_lines.append(line)
        
        csv_content = "\n".join(csv_lines)
        
        return jsonify({
            'status': 'success',
            'csv_data': csv_content,
            'product_count': len(products)
        })
        
    except Exception as e:
        logger.error(f"Error exporting weight data: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

@app.route('/api/product/calculate-all-means', methods=['POST'])
def calculate_all_means():
    """Trigger calculation of mean_weight for all products"""
    try:
        weight_manager.calculate_all_mean_weights()
        
        return jsonify({
            'status': 'success',
            'message': 'Mean weight calculation completed for all products'
        })
        
    except Exception as e:
        logger.error(f"Error calculating all means: {e}")
        return jsonify({
            'status': 'error',
            'error': str(e)
        }), 500

# Background task to periodically calculate mean weights
###import threading
#import time as time_module

#def background_mean_weight_calculator():
#    """Background thread to calculate mean weights every 5 seconds"""
#    logger.info("Starting background mean weight calculator...")
    
#    while True:
#        try:
#            time_module.sleep(600)  # Run every 5 seconds
#            weight_manager.calculate_all_mean_weights()
#        except Exception as e:
#            logger.error(f"Error in background calculator: {e}")

# Start background thread
#def start_background_tasks():
#    """Start all background tasks"""
#    calculator_thread = threading.Thread(
#        target=background_mean_weight_calculator,
#        daemon=True
#    )
#    calculator_thread.start()
#    logger.info("Background tasks started")   ###
########################################################################################################################################
if __name__ == '__main__':
    logger.info("Starting Cart API server on port 3002")

    # Check database connection and schema
    connection = get_db_connection()
    if connection:
        try:
            cursor = connection.cursor()

            # Check if table exists
            cursor.execute("SHOW TABLES LIKE 'tblCart'")
            if cursor.fetchone() is None:
                logger.warning("Table 'tblCart' does not exist! Creating it...")

                # Create the table
                cursor.execute("""
                CREATE TABLE IF NOT EXISTS tblCart (
                    code INT AUTO_INCREMENT PRIMARY KEY,
                    cartCode VARCHAR(50) NOT NULL,
                    startDate DATETIME,
                    endDate DATETIME,
                    INDEX idx_cartCode (cartCode)
                )
                """)
                connection.commit()
                logger.info("Table 'tblCart' created successfully!")
            
            # Verify weight columns exist in tblproduct
            cursor.execute("DESCRIBE tblproduct")
            columns = [row[0] for row in cursor.fetchall()]
            
            weight_columns = [f'w{i}' for i in range(11)] + ['mean_weight']
            missing_columns = [col for col in weight_columns if col not in columns]
            
            if missing_columns:
                logger.warning(f"Missing weight columns in tblproduct: {missing_columns}")
                logger.info("Adding missing weight columns...")
                
                for col in missing_columns:
                    try:
                        cursor.execute(f"""
                            ALTER TABLE tblproduct 
                            ADD COLUMN {col} DECIMAL(10,4) DEFAULT NULL
                        """)
                        logger.info(f"Added column: {col}")
                    except Error as e:
                        logger.error(f"Error adding column {col}: {e}")
                
                connection.commit()
                logger.info("Weight columns added successfully!")
            else:
                logger.info("All weight columns exist in tblproduct")
                
        except Error as e:
            logger.error(f"Error checking/creating database schema: {e}")
        finally:
            cursor.close()
            connection.close()
    
    # Start background tasks
    #start_background_tasks()
    
    # Use host='0.0.0.0' to listen on all interfaces
    logger.info("Starting Flask server on 0.0.0.0:3002")
    app.run(host='0.0.0.0', port=3002, debug=False, threaded=True)