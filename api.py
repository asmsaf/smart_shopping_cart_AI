# api.py
from flask import Flask, request, jsonify, send_from_directory
import mysql.connector
from mysql.connector import Error
import os
import logging
import zipfile
import io
from datetime import datetime
from werkzeug.utils import secure_filename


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
            SELECT * FROM tblproduct
            WHERE last_updated > %s
            LIMIT %s OFFSET %s
        ''', (last_updated, per_page, (page - 1) * per_page))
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
    """Fetch all products from the tblproduct table"""
    try:
        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)
        cursor.execute("SELECT * FROM tblproduct")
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

    if not data or 'code_cart' not in data:
        logger.warning("Invalid request: Missing code_cart")
        return jsonify({'verified': False, 'error': 'Missing code_cart'}), 400

    code_cart = data['code_cart']
    logger.info(f"Verifying cart with code: {code_cart}")

    connection = get_db_connection()
    if not connection:
        logger.error("Database connection failed")
        return jsonify({'verified': False, 'error': 'Database connection error'}), 500

    try:
        cursor = connection.cursor(dictionary=True)
        query = "SELECT * FROM tblcart_info WHERE code_cart = %s"
        cursor.execute(query, (code_cart,))
        result = cursor.fetchone()

        if result:
            logger.info(f"Cart {code_cart} verified successfully")
            return jsonify({'verified': True})
        else:
            logger.warning(f"Cart {code_cart} verification failed - not found")
            return jsonify({'verified': False})
    except Error as e:
        logger.error(f"Database error during verification: {e}")
        return jsonify({'verified': False, 'error': str(e)}), 500
    finally:
        if connection and connection.is_connected():
            cursor.close()
            connection.close()
            logger.debug("Database connection closed")


@app.route('/api/sync_cart_info', methods=['POST'])
def sync_cart_info():
    try:
        data = request.get_json()
        if not data:
            logger.warning("Invalid request: No JSON data provided")
            return jsonify({'success': False, 'error': 'No JSON data provided'}), 400

        if 'code_cart' not in data:
            logger.warning("Invalid request: Missing code_cart")
            return jsonify({'success': False, 'error': 'Missing code_cart'}), 400

        code_cart = data['code_cart']
        logger.info(f"Syncing cart info for cart: {code_cart}")
        logger.debug(f"Sync data received: {data}")

        connection = get_db_connection()
        if not connection:
            logger.error("Database connection failed")
            return jsonify({'success': False, 'error': 'Database connection error'}), 500

        cursor = connection.cursor(dictionary=True)

        # Fetch cart info from tblcart_info
        cursor.execute('SELECT * FROM tblcart_info WHERE code_cart = %s', (code_cart,))
        cart_info = cursor.fetchone()

        # Fetch store info from tblstore_carts and tblstore
        cursor.execute('''
            SELECT s.code_store, s.tax, s.code_unit_weight, s.software_version
            FROM tblstore_carts sc
            JOIN tblstore s ON sc.code_store = s.code_store
            WHERE sc.code_cart = %s
        ''', (code_cart,))
        store_info = cursor.fetchone()

        # If store_info exists but cart_info doesn't, insert a new record
        if store_info and not cart_info:
            logger.info(f"Creating new cart_info record for cart {code_cart}")
            # Calculate dates: today and one year from now
            from datetime import datetime, timedelta
            date_start = datetime.now().strftime('%Y-%m-%d %H:%M:%S')
            date_end = (datetime.now() + timedelta(days=365)).strftime('%Y-%m-%d %H:%M:%S')

            # Insert new record
            cursor.execute('''
                INSERT INTO tblcart_info (code_cart, date_start, date_end)
                VALUES (%s, %s, %s)
            ''', (code_cart, date_start, date_end))
            connection.commit()

            # Return the newly created info
            return jsonify({
                'success': True,
                'date_start': date_start,
                'date_end': date_end,
                'code_store': store_info['code_store'],
                'tax': store_info['tax'],
                'software_version': store_info['software_version'],
                'code_unit_weight': store_info['code_unit_weight']
            })
        elif cart_info and store_info:
            logger.info(f"Found cart and store info for cart {code_cart}")
            return jsonify({
                'success': True,
                'date_start': cart_info['date_start'],
                'date_end': cart_info['date_end'],
                'code_store': store_info['code_store'],
                'tax': store_info['tax'],
                'software_version': store_info['software_version'],
                'code_unit_weight': store_info['code_unit_weight']
            })
        else:
            logger.warning(f"No store info found for cart {code_cart}")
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

        # Check for tblcart_info table
        cursor.execute("SHOW TABLES LIKE 'tblcart_info'")
        tblcart_info_exists = cursor.fetchone() is not None

        # Get column info if table exists
        columns = []
        if tblcart_info_exists:
            cursor.execute("DESCRIBE tblcart_info")
            columns = [row['Field'] for row in cursor.fetchall()]

        return jsonify({
            'success': True,
            'schema': {
                'tblcart_info_exists': tblcart_info_exists,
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
    """Get the code_store for a cart from tblstore_cart table"""
    data = request.get_json()

    if not data or 'code_cart' not in data:
        logger.warning("Invalid request: Missing code_cart")
        return jsonify({'success': False, 'error': 'Missing code_cart'}), 400

    code_cart = data['code_cart']
    logger.info(f"Fetching code_store for cart: {code_cart}")

    connection = get_db_connection()
    if not connection:
        logger.error("Database connection failed")
        return jsonify({'success': False, 'error': 'Database connection error'}), 500

    try:
        cursor = connection.cursor(dictionary=True)

        # First check in tblstore_cart table
        query = "SELECT code_store FROM tblstore_carts WHERE code_cart = %s"
        cursor.execute(query, (code_cart,))
        result = cursor.fetchone()

        if result and result['code_store']:
            logger.info(f"Found code_store {result['code_store']} for cart {code_cart}")
            return jsonify({
                'success': True,
                'code_store': result['code_store']
            })

        else:
            logger.warning(f"No code_store found for cart {code_cart}")
            return jsonify({
                'success': False,
                'error': 'No code_store found for this cart'
            }), 404
    except Error as e:
        logger.error(f"Database error getting code_store: {e}")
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
        code_cart = data.get('code_cart')
        current_version = data.get('current_version')

        # Validate inputs
        if not code_cart or not current_version:
            return jsonify({"error": "Missing required parameters"}), 400

        connection = get_db_connection()
        if not connection:
            return jsonify({"error": "Database connection error"}), 500

        try:
            cursor = connection.cursor(dictionary=True)

            # Validate the cart exists
            cursor.execute(
                'SELECT * FROM tblstore_carts WHERE code_cart = %s',
                (code_cart,)
            )
            cart = cursor.fetchone()

            if not cart:
                return jsonify({"error": "Cart not found"}), 404

            code_store = cart['code_store']

            # Get the store's software version
            cursor.execute(
                'SELECT software_version FROM tblstore WHERE code_store = %s',
                (code_store,)
            )
            store = cursor.fetchone()

            if not store:
                return jsonify({"error": "Store not found"}), 404

            latest_version = store['software_version']

            # Compare versions
            if compare_versions(latest_version, current_version) > 0:
                # New version available
                return jsonify({
                    "new_version_available": True,
                    "new_version": latest_version,
                    "code_store": code_store
                })
            else:
                # No new version
                return jsonify({
                    "new_version_available": False
                })
        finally:
            if cursor:
                cursor.close()
            if connection.is_connected():
                connection.close()
                logger.debug("Database connection closed")

    except Exception as e:
        logger.error(f"Error checking for updates: {str(e)}")
        return jsonify({"error": "Internal server error"}), 500


@app.route('/api/updates/<version>.zip', methods=['GET'])
def download_update(version):
    try:
        updates_dir = os.path.join(os.path.dirname(__file__), 'updates')
        file_name = f'{version}.zip'
        file_path = os.path.join(updates_dir, file_name)

        logger.info(f"Requested update file: {file_path}")

        # Check if the file exists
        if not os.path.exists(file_path):
            logger.warning(f"Update file not found: {file_path}")
            return jsonify({"error": "Update file not found"}), 404

        # Send the file
        logger.info(f"Serving update file: {file_path}")
        return send_from_directory(
            updates_dir,
            file_name,
            as_attachment=True,
            mimetype='application/zip'
        )
    except Exception as e:
        logger.error(f"Error serving update file: {str(e)}")
        return jsonify({"error": "Internal server error"}), 500


if __name__ == '__main__':
    logger.info("Starting Cart API server on port 3002")

    # Check database connection and schema
    connection = get_db_connection()
    if connection:
        try:
            cursor = connection.cursor()

            # Check if table exists
            cursor.execute("SHOW TABLES LIKE 'tblcart_info'")
            if cursor.fetchone() is None:
                logger.warning("Table 'tblcart_info' does not exist! Creating it...")

                # Create the table
                cursor.execute("""
                CREATE TABLE IF NOT EXISTS tblcart_info (
                    code INT AUTO_INCREMENT PRIMARY KEY,
                    code_cart VARCHAR(50) NOT NULL,
                    date_start DATETIME,
                    date_end DATETIME,

                    INDEX idx_code_cart (code_cart)
                )
                """)
                connection.commit()
                logger.info("Table 'tblcart_info' created successfully!")
        except Error as e:
            logger.error(f"Error checking/creating database schema: {e}")
        finally:
            cursor.close()
            connection.close()

    # Use host='0.0.0.0' to listen on all interfaces
    app.run(host='0.0.0.0', port=3002, debug=False)