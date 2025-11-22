import smtplib
from email.mime.text import MIMEText

def test_email():
    # Use your actual email and the APP PASSWORD (not your regular password)
    sender_email = "ali.safari.mog@gmail.com"
    app_password = "xkdh xgxx cwuw fgtu"  # Replace with the generated app password
    recipient_email = "ali.safari.mog@gmail.com"  # Test by sending to yourself first
    
    msg = MIMEText("Test email from Smart Shopping Cart system")
    msg['Subject'] = "Test Email - Smart Shopping Cart"
    msg['From'] = sender_email
    msg['To'] = recipient_email
    
    try:
        print("Connecting to Gmail SMTP server...")
        server = smtplib.SMTP('smtp.gmail.com', 587)
        server.starttls()
        print("Starting TLS encryption...")
        
        print("Logging in...")
        server.login(sender_email, app_password)
        print("Login successful!")
        
        print("Sending email...")
        server.send_message(msg)
        server.quit()
        print("✅ Test email sent successfully!")
        
    except smtplib.SMTPAuthenticationError as e:
        print(f"❌ Authentication failed: {e}")
        print("Make sure you're using an App Password, not your regular Gmail password")
    except Exception as e:
        print(f"❌ Error: {e}")

if __name__ == "__main__":
    test_email()