from flask import Flask, jsonify
import random

app = Flask(__name__)

@app.route('/ads', methods=['GET'])
def get_ad():
    # Add a random seed to the URL to ensure a different image each time
    random_seed = random.randint(1, 1000)
    return jsonify({
        "ad_id": str(random_seed),  # Different ad_id each time
        "image_url": f"https://picsum.photos/seed/{random_seed}/1920/1080",
    })

if __name__ == '__main__':
    app.run(debug=True)