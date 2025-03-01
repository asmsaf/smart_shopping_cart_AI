/*import 'package:flutter/material.dart';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'api_service.dart'; // Assuming you have an ApiService for uploading the logo

class LogoUploadPage extends StatefulWidget {
  final String codeCart;
  final int codeStore;

  const LogoUploadPage({
    super.key,
    required this.codeCart,
    required this.codeStore,
  });

  @override
  _LogoUploadPageState createState() => _LogoUploadPageState();
}

class _LogoUploadPageState extends State<LogoUploadPage> {
  File? _logoFile;
  final ImagePicker _picker = ImagePicker();
  double _uploadProgress = 0.0;
  bool _isUploading = false;
  final ApiService _apiService = ApiService(baseUrl: 'http://104.238.213.232:3002');

  Future<void> _pickLogo() async {
    try {
      final pickedFile = await _picker.pickImage(source: ImageSource.gallery);

      if (pickedFile != null) {
        setState(() {
          _logoFile = File(pickedFile.path);
        });
      }
    } catch (e) {
      print('Error picking logo: $e');
    }
  }
  Future<void> _createLogosDirectory() async {
    final directory = Directory('logos');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
      print('Created /logos directory');
    }
  }

  Future<void> _copyLogoFile(String newLogoName) async {
    try {
      // Create the /logos directory if it doesn't exist
      await _createLogosDirectory();

      // Define the new file path
      final newFilePath = 'logos/$newLogoName';

      // Copy the file to the new location
      await _logoFile!.copy(newFilePath);

      print('Logo file copied to: $newFilePath');
    } catch (e) {
      print('Error copying logo file: $e');
    }
  }
  Future<void> _uploadLogo() async {
    if (_logoFile == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a logo file first.')),
      );
      return;
    }

    try {
      // Define the new logo name
      final newLogoName = 'logo${widget.codeStore}.png';

      // Copy the file first to ensure it's accessible
      await _copyLogoFile(newLogoName);
      final String filePath = 'logos/$newLogoName';

      // Verify the file exists
      File file = File(filePath);
      if (!await file.exists()) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: File not found at path: $filePath')),
        );
        return;
      }

      // Start uploading
      setState(() {
        _isUploading = true;
        _uploadProgress = 0.0;
      });

      // Upload the logo file to the server with progress tracking
      bool uploadSuccess = await _apiService.uploadLogo(
        filePath,
        onProgress: (progress) {
          setState(() {
            _uploadProgress = progress;
            print('Progress update: ${(_uploadProgress * 100).toStringAsFixed(1)}%');
          });
        },
      );

      setState(() {
        _isUploading = false;
      });

      if (uploadSuccess) {
        // Update the logo filename in the tblcart_info table
        bool updateSuccess = await _apiService.updateLogoFilename(widget.codeCart, newLogoName);
        if (updateSuccess) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Logo uploaded and updated successfully!')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Failed to update logo filename.')),
          );
        }
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Failed to upload logo.')),
        );
      }
    } catch (e) {
      setState(() {
        _isUploading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error uploading logo: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.white54,
        title: const Text('Logo Upload'),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Background image
          Container(
            decoration: const BoxDecoration(
              image: DecorationImage(
                image: AssetImage('images/SplashBackground.png'),
                fit: BoxFit.cover,
              ),
            ),
          ),
          // Semi-transparent overlay
          Container(
            color: Colors.black.withOpacity(0.2),
          ),
          // Content
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Image box to display the selected logo
                Container(
                  width: 200,
                  height: 200,
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white, width: 2),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: _logoFile != null
                      ? Image.file(_logoFile!, fit: BoxFit.cover)
                      : const Icon(Icons.image, size: 50, color: Colors.white),
                ),
                const SizedBox(height: 20),

                if (_isUploading)
                  Column(
                    children: [
                      CircularProgressIndicator(
                        value: _uploadProgress,
                        backgroundColor: Colors.grey[300],
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Uploading: ${(_uploadProgress * 100).toStringAsFixed(1)}%',
                        style: const TextStyle(
                          fontSize: 16,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 20),
                // Buttons in a Row (similar to SettingsPage)
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      width: 200, // Fixed width for buttons
                      child: SimpleButton(
                        icon: Icons.image,
                        text: 'Pick Logo',
                        onPressed: _pickLogo,
                      ),
                    ),
                    const SizedBox(width: 20),
                    SizedBox(
                      width: 200, // Fixed width for buttons
                      child: SimpleButton(
                        icon: Icons.upload,
                        text: 'Upload Logo',
                        onPressed: _uploadLogo,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// Reuse the SimpleButton widget from main_app_screen.dart
class SimpleButton extends StatelessWidget {
  final IconData? icon;
  final String text;
  final VoidCallback onPressed;

  const SimpleButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12), // Match the button's border radius
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.5), // Shadow color
            blurRadius: 10, // Shadow blur
            offset: const Offset(4, 4), // Shadow position
          ),
        ],
        gradient: LinearGradient(
          colors: [
            Colors.blue.shade800, // Start color of the gradient
            Colors.blue.shade700, // End color of the gradient
          ],
          begin: Alignment.topLeft, // Gradient start point
          end: Alignment.bottomRight, // Gradient end point
        ),
      ),
      child: ElevatedButton(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.transparent, // Make button background transparent
          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 25),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12), // Rounded corners
          ),
          minimumSize: const Size.fromHeight(40), // Ensures consistent height
          elevation: 0, // Disable default button elevation
          shadowColor: Colors.transparent, // Disable default shadow
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center, // Center the content horizontally
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, color: Colors.white, size: 24), // Button icon
              const SizedBox(width: 10), // Spacing between icon and text
            ],
            Flexible(
              child: Text(
                text,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
                textAlign: TextAlign.center, // Center text
                overflow: TextOverflow.ellipsis, // Handle overflow with ellipsis
              ),
            ),
          ],
        ),
      ),
    );
  }
}*/