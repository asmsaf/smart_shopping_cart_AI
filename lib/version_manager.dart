import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_shopping_cart/main_app_screen.dart';
import 'api_service.dart';
import 'database_helper.dart';
import 'package:path/path.dart' as path;
import 'dart:convert';
import 'localization.dart';
import 'package:smart_shopping_cart/logging_service.dart';
import 'bluetooth_service.dart';
import 'connectivity_service.dart';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:convert/convert.dart';

class VersionManager {
  final ApiService apiService;
  final DatabaseHelper dbHelper;
  static const String UPDATE_FLAG_FILE = '.update_ready';
  static const String STAGING_SUFFIX = '.staging';
  static const int MIN_ZIP_SIZE = 1024; // Minimum 1KB for a valid zip
  static const List<int> ZIP_SIGNATURE = [0x50, 0x4B, 0x03, 0x04]; // PK\x03\x04
  VersionManager({
    required this.apiService,
    required this.dbHelper,
  });
   /// Verify ZIP file integrity
  Future<bool> _verifyZipFile(String zipPath) async {
    try {
      final file = File(zipPath);
      
      // 1. Check if file exists
      if (!await file.exists()) {
        log.log('ZIP file does not exist: $zipPath', level: LogLevel.error);
        return false;
      }

      // 2. Check file size
      final fileSize = await file.length();
      if (fileSize < MIN_ZIP_SIZE) {
        log.log('ZIP file too small: $fileSize bytes', level: LogLevel.error);
        return false;
      }

      // 3. Verify ZIP signature (magic bytes)
      final bytes = await file.openRead(0, 4).first;
      bool hasValidSignature = true;
      for (int i = 0; i < ZIP_SIGNATURE.length; i++) {
        if (bytes[i] != ZIP_SIGNATURE[i]) {
          hasValidSignature = false;
          break;
        }
      }

      if (!hasValidSignature) {
        log.log('Invalid ZIP signature', level: LogLevel.error);
        return false;
      }

      // 4. Test ZIP integrity using unzip -t
      final testResult = await Process.run('unzip', ['-t', zipPath]);
      if (testResult.exitCode != 0) {
        log.log('ZIP integrity test failed: ${testResult.stderr}', level: LogLevel.error);
        return false;
      }

      log.log('ZIP file verification passed: $fileSize bytes', level: LogLevel.info);
      return true;
    } catch (e) {
      log.log('Error verifying ZIP file: $e', level: LogLevel.error);
      return false;
    }
  }

  /// Calculate MD5 checksum of a file
  Future<String?> _calculateMD5(String filePath) async {
    try {
      final file = File(filePath);
      final bytes = await file.readAsBytes();
      final digest = md5.convert(bytes);
      return digest.toString();
    } catch (e) {
      log.log('Error calculating MD5: $e', level: LogLevel.error);
      return null;
    }
  }

  /// Verify extracted directory contents
 /// Verify extracted directory contents
/// Verify extracted directory contents
Future<bool> _verifyExtractedContents(String stagingPath) async {
  // Just use the comprehensive staging validation
  return await _isStagingValid(stagingPath);
}
  /// Enhanced download with verification
 /// Check if staging directory has valid extracted content
Future<bool> _isStagingValid(String stagingPath) async {
  try {
    final dir = Directory(stagingPath);
    
    // Check if directory exists
    if (!await dir.exists()) {
      log.log('Staging directory does not exist', level: LogLevel.info);
      return false;
    }

    // Check for required files/folders
    final requiredItems = {
      'smart_shopping_cart': 'file',  // Main executable
      'lib': 'directory',              // Library directory
      'data': 'directory',             // Data directory
    };

    bool allItemsExist = true;
    
    for (var entry in requiredItems.entries) {
      final itemName = entry.key;
      final itemType = entry.value;
      final itemPath = '$stagingPath/$itemName';
      
      if (itemType == 'file') {
        final file = File(itemPath);
        if (!await file.exists()) {
          log.log('Required file missing in staging: $itemName', level: LogLevel.warning);
          allItemsExist = false;
          break;
        } else {
          // Check if file is executable (for smart_shopping_cart)
          if (itemName == 'smart_shopping_cart') {
            final stat = await file.stat();
            // On Linux, check if executable bit is set (simplified check)
            log.log('Found executable: $itemName (size: ${stat.size} bytes)', level: LogLevel.info);
          }
        }
      } else if (itemType == 'directory') {
        final directory = Directory(itemPath);
        if (!await directory.exists()) {
          log.log('Required directory missing in staging: $itemName', level: LogLevel.warning);
          allItemsExist = false;
          break;
        } else {
          log.log('Found directory: $itemName', level: LogLevel.info);
        }
      }
    }

    if (allItemsExist) {
      log.log('Staging directory has valid content', level: LogLevel.info);
      return true;
    } else {
      log.log('Staging directory is incomplete or invalid', level: LogLevel.warning);
      return false;
    }
    
  } catch (e) {
    log.log('Error checking staging validity: $e', level: LogLevel.error);
    return false;
  }
}

Future<bool> downloadAndPrepareUpdate(
  String cartSerialNumber,
  String newVersion,
) async {
  try {
    log.log('Starting download and preparation of update version $newVersion', level: LogLevel.info);

    // Define paths
    final appDir = Directory.current.path;
    final stagingPath = '$appDir/drovver$STAGING_SUFFIX';
    final downloadsDir = '$appDir/drovver/downloads';
    final updateFilePath = '$downloadsDir/update-$newVersion.zip';

    // Check if valid staging already exists
    if (await _isStagingValid(stagingPath)) {
      log.log('Valid staging directory already exists at $stagingPath, skipping download', level: LogLevel.info);
      
      // Still create/update the flag file
      final flagFilePath = '$appDir/$UPDATE_FLAG_FILE';
      await writeFileWithFallbacks(
        flagFilePath,
        jsonEncode({
          'timestamp': DateTime.now().toIso8601String(),
          'version': newVersion,
          'from_cache': true,
        }),
      );
      
      return true;
    }

    // Staging doesn't exist or is invalid - clean it up and download fresh
    log.log('Staging directory is invalid or missing, proceeding with fresh download', level: LogLevel.info);
    
    final stagingDir = Directory(stagingPath);
    if (await stagingDir.exists()) {
      log.log('Removing invalid staging directory: $stagingPath', level: LogLevel.info);
      try {
        await stagingDir.delete(recursive: true);
        log.log('Invalid staging directory removed successfully', level: LogLevel.info);
      } catch (e) {
        log.log('Error removing invalid staging directory: $e', level: LogLevel.warning);
        // Try with sudo
        try {
          final result = await Process.run('sudo', ['rm', '-rf', stagingPath]);
          if (result.exitCode == 0) {
            log.log('Invalid staging directory removed with sudo', level: LogLevel.info);
          } else {
            log.log('Failed to remove staging directory even with sudo: ${result.stderr}', level: LogLevel.error);
            return false;
          }
        } catch (sudoError) {
          log.log('Error using sudo to remove staging directory: $sudoError', level: LogLevel.error);
          return false;
        }
      }
    }

    // Create downloads directory if needed
    bool downloadsCreated = await createDirectoryWithFallbacks(downloadsDir);
    if (!downloadsCreated) {
      log.log('Failed to create downloads directory', level: LogLevel.error);
      return false;
    }

    // Delete old zip file if exists
    final oldZipFile = File(updateFilePath);
    if (await oldZipFile.exists()) {
      log.log('Deleting old ZIP file: $updateFilePath', level: LogLevel.info);
      try {
        await oldZipFile.delete();
      } catch (e) {
        log.log('Error deleting old ZIP: $e', level: LogLevel.warning);
      }
    }

    // Download the update with retry mechanism
    bool downloadSuccess = false;
    int maxRetries = 3;
    
    for (int attempt = 1; attempt <= maxRetries; attempt++) {
      log.log('Download attempt $attempt of $maxRetries', level: LogLevel.info);
      
      downloadSuccess = await apiService.downloadUpdate(newVersion, updateFilePath);
      
      if (!downloadSuccess) {
        log.log('Failed to download update', level: LogLevel.error);
        return false;
      }

      // File should exist and be valid now
      if (!await File(updateFilePath).exists()) {
        log.log('Download reported success but file does not exist!', level: LogLevel.error);
        return false;
      }
      if (downloadSuccess && await File(updateFilePath).exists()) {
        // Verify the downloaded ZIP
        bool zipValid = await _verifyZipFile(updateFilePath);
        
        if (zipValid) {
          log.log('ZIP verification passed on attempt $attempt', level: LogLevel.info);
          break;
        } else {
          log.log('ZIP verification failed on attempt $attempt', level: LogLevel.warning);
          downloadSuccess = false;
          
          // Delete corrupted file
          if (await File(updateFilePath).exists()) {
            await File(updateFilePath).delete();
          }
          
          if (attempt < maxRetries) {
            await Future.delayed(Duration(seconds: 2)); // Wait before retry
          }
        }
      } else {
        log.log('Download failed on attempt $attempt', level: LogLevel.warning);
        if (attempt < maxRetries) {
          await Future.delayed(Duration(seconds: 2));
        }
      }
    }

    if (!downloadSuccess) {
      log.log('Failed to download valid update after $maxRetries attempts', level: LogLevel.error);
      return false;
    }

    log.log('Update successfully downloaded to: $updateFilePath', level: LogLevel.info);

    // Optional: Calculate and log checksum
    final checksum = await _calculateMD5(updateFilePath);
    if (checksum != null) {
      log.log('Downloaded file MD5: $checksum', level: LogLevel.info);
    }

    // Create fresh staging directory
    bool stagingCreated = await createDirectoryWithFallbacks(stagingPath);
    if (!stagingCreated) {
      log.log('Failed to create staging directory', level: LogLevel.error);
      return false;
    }

    // Extract the zip file
    bool extractSuccess = await extractZipWithFallbacks(updateFilePath, stagingPath);
    if (!extractSuccess) {
      log.log('Failed to extract the update', level: LogLevel.error);
      return false;
    }

    // Verify extracted contents (using the comprehensive check)
    bool contentsValid = await _isStagingValid(stagingPath);
    if (!contentsValid) {
      log.log('Extracted contents verification failed - required files missing', level: LogLevel.error);
      // Cleanup failed extraction
      if (await Directory(stagingPath).exists()) {
        try {
          await Directory(stagingPath).delete(recursive: true);
        } catch (e) {
          await Process.run('sudo', ['rm', '-rf', stagingPath]);
        }
      }
      return false;
    }

    // Create flag file
    final flagFilePath = '$appDir/$UPDATE_FLAG_FILE';
    bool flagFileCreated = await writeFileWithFallbacks(
      flagFilePath,
      jsonEncode({
        'timestamp': DateTime.now().toIso8601String(),
        'version': newVersion,
        'checksum': checksum,
        'from_cache': false,
      }),
    );

    if (!flagFileCreated) {
      log.log('Failed to create flag file', level: LogLevel.error);
      return false;
    }

    log.log('Update successfully prepared and verified in staging directory', level: LogLevel.info);
    return true;
  } catch (e) {
    log.log('Unexpected error in downloadAndPrepareUpdate: $e', level: LogLevel.error);
    return false;
  }
}  // Check for any pending updates that were previously downloaded
  Future<bool> checkPendingUpdates() async {
    try {
      final appDir = Directory(Directory.current.path);
      final flagFile = File('${appDir.path}/$UPDATE_FLAG_FILE');
      final stagingDir = Directory('${appDir.path}/$STAGING_SUFFIX');

      /*if (await flagFile.exists() && await stagingDir.exists()) {
        print('Found pending update in staging directory');

        // Apply the update
        //final result = await _applyStagedUpdate(appDir.path, stagingDir.path);
        return result;
      }*/

      return false;
    } catch (e) {
      print('Error checking for pending updates: $e');
      return false;
    }
  }
  Future<void> runSystemDiagnostics() async {
    try {
      print('====== SYSTEM DIAGNOSTICS ======');

      // Current directory and permissions
      final currentDir = Directory.current.path;
      print('Current working directory: $currentDir');

      final pwdResult = await Process.run('pwd', []);
      print('Command line pwd: ${pwdResult.stdout}');

      final lsResult = await Process.run('ls', ['-la', currentDir]);
      print('Directory contents and permissions:');
      print(lsResult.stdout);

      // User and group info
      final whoamiResult = await Process.run('whoami', []);
      print('Current user: ${whoamiResult.stdout}');

      final groupsResult = await Process.run('groups', []);
      print('User groups: ${groupsResult.stdout}');

      // Disk space
      final dfResult = await Process.run('df', ['-h', currentDir]);
      print('Disk space:');
      print(dfResult.stdout);

      // Check if unzip is available
      final unzipResult = await Process.run('which', ['unzip']);
      print('Unzip available at: ${unzipResult.stdout}');

      // Check if sudo is available and working
      try {
        final sudoTestResult = await Process.run('sudo', ['-n', 'echo', 'sudo works']);
        print('Sudo test result: ${sudoTestResult.stdout}');
        if (sudoTestResult.exitCode != 0) {
          print('Sudo test error: ${sudoTestResult.stderr}');
        }
      } catch (e) {
        print('Error testing sudo: $e');
      }

      // Check target staging directory
      final stagingPath = '$currentDir$STAGING_SUFFIX';
      print('Staging path that will be used: $stagingPath');

      try {
        final stagingExists = await Directory(stagingPath).exists();
        print('Staging directory exists: $stagingExists');

        if (stagingExists) {
          final stagingLsResult = await Process.run('ls', ['-la', stagingPath]);
          print('Staging directory contents:');
          print(stagingLsResult.stdout);
        }
      } catch (e) {
        print('Error checking staging directory: $e');
      }

      print('====== END DIAGNOSTICS ======');
    } catch (e) {
      print('Error running diagnostics: $e');
    }
  }
  // Check for updates and handle them accordingly
  Future<bool> checkAndHandleUpdates(
  String cartSerialNumber,
  BuildContext context,
  ) async {
    await runSystemDiagnostics();
    try {
      String currentVersion = await dbHelper.getSoftwareVersion();
      Map? updateInfo = await apiService.checkForUpdates(cartSerialNumber, currentVersion);

      if (updateInfo == null || !updateInfo.containsKey('new_version')) {
        print('No update available or invalid update information');
        return false;
      }

      String newVersion = updateInfo['new_version'];

      if (currentVersion == newVersion) {
        print('Already on the latest version: $currentVersion');
        return false;
      }

      print('Update available: $currentVersion -> $newVersion');

      // Since we're doing this in the background now, no need for dialog
      bool updatePrepared = await downloadAndPrepareUpdate(
        cartSerialNumber,
        newVersion,
      );

      if (updatePrepared) {
        log.log('Update prepared successfully, will apply on restart', level: LogLevel.info);
        return true;
      }

      return false;
    } catch (e) {
      print('Error checking for updates: $e');
      return false;
    }
  }
  // Apply staged update during startup
  Future<bool> _applyStagedUpdate(String appPath, String stagingPath) async {
    try {
      print('Applying update from $stagingPath to $appPath');

      final result = await copyDirectoryContents(stagingPath, appPath);

      if (result) {
        print('Update successfully applied');

        // Clean up
        final stagingDir = Directory(stagingPath);
        final flagFile = File('$appPath/$UPDATE_FLAG_FILE');

        if (await stagingDir.exists()) {
          await stagingDir.delete(recursive: true);
        }

        if (await flagFile.exists()) {
          await flagFile.delete();
        }

        return true;
      }

      print('Failed to apply update');
      return false;
    } catch (e) {
      print('Error applying staged update: $e');
      return false;
    }
  }

  // Download and prepare update in staging directory
  // Change from private to public

  Future<bool> createDirectoryWithFallbacks(String dirPath) async {
    print('Attempting to create directory: $dirPath');

    // Method 1: Try native Dart Directory API
    try {
      final dir = Directory(dirPath);
      if (await dir.exists()) {
        print('Directory already exists: $dirPath');
        return true;
      }

      await dir.create(recursive: true);
      print('Directory created successfully using Dart API: $dirPath');
      return true;
    } catch (e) {
      print('Failed to create directory using Dart API: $e');
      // Continue to fallback methods
    }

    // Method 2: Try using mkdir command
    try {
      final result = await Process.run('mkdir', ['-p', dirPath]);
      if (result.exitCode == 0) {
        print('Directory created successfully using mkdir: $dirPath');
        return true;
      } else {
        print('Failed to create directory using mkdir: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing mkdir command: $e');
    }

    // Method 3: Try using sudo mkdir
    try {
      final result = await Process.run('sudo', ['mkdir', '-p', dirPath]);
      if (result.exitCode == 0) {
        print('Directory created successfully using sudo mkdir: $dirPath');

        // Set permissions to make it writable
        await Process.run('sudo', ['chmod', '777', dirPath]);
        return true;
      } else {
        print('Failed to create directory using sudo mkdir: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing sudo mkdir command: $e');
    }

    // Method 4: Try using sh -c
    try {
      final result = await Process.run('sh', ['-c', 'mkdir -p "$dirPath"']);
      if (result.exitCode == 0) {
        print('Directory created successfully using sh -c mkdir: $dirPath');
        return true;
      } else {
        print('Failed to create directory using sh -c mkdir: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing sh -c mkdir command: $e');
    }

    // Method 5: Final fallback - sudo sh -c
    try {
      final result = await Process.run('sudo', ['sh', '-c', 'mkdir -p "$dirPath" && chmod 777 "$dirPath"']);
      if (result.exitCode == 0) {
        print('Directory created successfully using sudo sh -c mkdir: $dirPath');
        return true;
      } else {
        print('Failed to create directory using sudo sh -c mkdir: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing sudo sh -c mkdir command: $e');
    }

    print('All attempts to create directory failed: $dirPath');
    return false;
  }

// Function to extract zip file with multiple fallback methods
  Future<bool> extractZipWithFallbacks(String zipPath, String destinationPath) async {
    print('Attempting to extract zip file: $zipPath to $destinationPath');

    bool extractionSuccess = false;

    // Method 1: Try using unzip command
    try {
      final result = await Process.run('unzip', [
        '-o', // overwrite existing files
        zipPath,
        '-d', // destination directory
        destinationPath
      ]);

      if (result.exitCode == 0) {
        print('Zip file extracted successfully using unzip command');
        extractionSuccess = true;
      } else {
        print('Failed to extract zip file using unzip command: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing unzip command: $e');
    }

    // Method 2: Try using sudo unzip
    if (!extractionSuccess) {
      try {
        final result = await Process.run('sudo', [
          'unzip',
          '-o', // overwrite existing files
          zipPath,
          '-d', // destination directory
          destinationPath
        ]);

        if (result.exitCode == 0) {
          print('Zip file extracted successfully using sudo unzip command');
          extractionSuccess = true;
        } else {
          print('Failed to extract zip file using sudo unzip command: ${result.stderr}');
        }
      } catch (e) {
        print('Error executing sudo unzip command: $e');
      }
    }

    // Method 3: Try using sh -c
    if (!extractionSuccess) {
      try {
        final result = await Process.run('sh', [
          '-c',
          'unzip -o "$zipPath" -d "$destinationPath"'
        ]);

        if (result.exitCode == 0) {
          print('Zip file extracted successfully using sh -c unzip command');
          extractionSuccess = true;
        } else {
          print('Failed to extract zip file using sh -c unzip command: ${result.stderr}');
        }
      } catch (e) {
        print('Error executing sh -c unzip command: $e');
      }
    }

    // Method 4: Final fallback - sudo sh -c
    if (!extractionSuccess) {
      try {
        final result = await Process.run('sudo', [
          'sh',
          '-c',
          'unzip -o "$zipPath" -d "$destinationPath"'
        ]);

        if (result.exitCode == 0) {
          print('Zip file extracted successfully using sudo sh -c unzip command');
          extractionSuccess = true;
        } else {
          print('Failed to extract zip file using sudo sh -c unzip command: ${result.stderr}');
        }
      } catch (e) {
        print('Error executing sudo sh -c unzip command: $e');
      }
    }

    if (!extractionSuccess) {
      print('All attempts to extract zip file failed');
      return false;
    }

    // Explicitly set executable permissions on all files after extraction
    print('Setting executable permissions on extracted files');

    try {
      // First, set directory permissions to ensure we can access all files
      final dirPermResult = await Process.run('sudo', [
        'chmod',
        '-R',
        '755',  // rwxr-xr-x for directories
        destinationPath
      ]);

      if (dirPermResult.exitCode != 0) {
        print('Warning: Failed to set directory permissions: ${dirPermResult.stderr}');
      }

      // Find and set executable permissions specifically on binary files and scripts
      final findExecResult = await Process.run('sudo', [
        'sh',
        '-c',
        'find "$destinationPath" -type f -exec chmod +x {} \\;'
      ]);

      if (findExecResult.exitCode != 0) {
        print('Warning: Failed to set executable permissions: ${findExecResult.stderr}');
        // Try alternative approach
        final chmodResult = await Process.run('sudo', [
          'chmod',
          '-R',
          '+x',
          destinationPath
        ]);

        if (chmodResult.exitCode != 0) {
          print('Failed to set executable permissions with alternative method: ${chmodResult.stderr}');
          // Continue anyway as the extraction was successful
        } else {
          print('Successfully set executable permissions with alternative method');
        }
      } else {
        print('Successfully set executable permissions on files');
      }

      return true;
    } catch (e) {
      print('Error setting executable permissions: $e');
      // Return true anyway since extraction was successful
      // The app might still work depending on the permission issue
      return true;
    }
  }

// Write file with fallbacks
  Future<bool> writeFileWithFallbacks(String filePath, String content) async {
    print('Attempting to write file: $filePath');

    // Method 1: Try native Dart File API
    try {
      final file = File(filePath);
      await file.writeAsString(content);
      print('File written successfully using Dart API: $filePath');
      return true;
    } catch (e) {
      print('Failed to write file using Dart API: $e');
      // Continue to fallback methods
    }

    // Method 2: Try using echo command
    try {
      final result = await Process.run('sh', [
        '-c',
        'echo "$content" > "$filePath"'
      ]);

      if (result.exitCode == 0) {
        print('File written successfully using echo command: $filePath');
        return true;
      } else {
        print('Failed to write file using echo command: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing echo command: $e');
    }

    // Method 3: Try using sudo echo
    try {
      final result = await Process.run('sudo', [
        'sh',
        '-c',
        'echo "$content" > "$filePath" && chmod 644 "$filePath"'
      ]);

      if (result.exitCode == 0) {
        print('File written successfully using sudo echo command: $filePath');
        return true;
      } else {
        print('Failed to write file using sudo echo command: ${result.stderr}');
      }
    } catch (e) {
      print('Error executing sudo echo command: $e');
    }

    print('All attempts to write file failed: $filePath');
    return false;
  }

  // Extract update archive - add this method
  Future<bool> _extractUpdateArchive(String archivePath, String destinationPath) async {
    try {
      // Using Process.run to leverage system's unzip utility
      final result = await Process.run('unzip', [
        '-o', // overwrite existing files
        archivePath,
        '-d', // destination directory
        destinationPath
      ]);

      if (result.exitCode != 0) {
        print('Error extracting archive: ${result.stderr}');
        return false;
      }

      print('Successfully extracted update archive to $destinationPath');
      return true;
    } catch (e) {
      print('Error extracting update archive: $e');
      return false;
    }
  }

  // Copy directory contents while handling in-use files
  Future<bool> copyDirectoryContents(String sourcePath, String destinationPath) async {
    try {
      // Make sure source directory exists
      final sourceDir = Directory(sourcePath);
      if (!await sourceDir.exists()) {
        print('Source directory does not exist: $sourcePath');
        return false;
      }

      // List all items in source directory
      final List<FileSystemEntity> entities = await sourceDir.list().toList();
      if (entities.isEmpty) {
        print('Source directory is empty: $sourcePath');
        return false;
      }

      print('Found ${entities.length} items in source directory');

      // Make sure destination directory exists
      final destDir = Directory(destinationPath);
      try {
        if (!await destDir.exists()) {
          await destDir.create(recursive: true);
        }
      } catch (e) {
        print('Error creating destination directory: $e');
        // Try using elevated permissions to create the directory
        try {
          final result = await Process.run('sudo', [
            'mkdir',
            '-p',
            destinationPath
          ]);

          if (result.exitCode != 0) {
            print('Failed to create directory with elevated permissions: ${result.stderr}');
            return false;
          }

          // Also set permissions to make it writable
          await Process.run('sudo', [
            'chmod',
            '755',
            destinationPath
          ]);
        } catch (sudoError) {
          print('Failed to create directory even with elevated permissions: $sudoError');
          return false;
        }
      }

      // Use shell command with proper error handling
      bool allCopied = true;

      for (final entity in entities) {
        final String basename = path.basename(entity.path);
        final String destPath = path.join(destinationPath, basename);

        try {
          print('Copying ${entity.path} to $destPath');

          // Different handling for files vs directories
          ProcessResult result;
          if (await FileSystemEntity.isDirectory(entity.path)) {
            // For directories, use sudo cp -R for elevated privileges
            result = await Process.run('sudo', [
              'cp',
              '-R',
              entity.path,
              destPath
            ]);
          } else {
            // For files, use sudo cp for elevated privileges
            result = await Process.run('sudo', [
              'cp',
              entity.path,
              destPath
            ]);
          }

          if (result.exitCode != 0) {
            print('Error copying ${entity.path}: ${result.stderr}');
            allCopied = false;
          }
        } catch (e) {
          print('Exception while copying ${entity.path}: $e');
          allCopied = false;
        }
      }

      // Set appropriate permissions for the copied files
      try {
        await Process.run('sudo', [
          'chmod',
          '-R',
          '755',
          destinationPath
        ]);
      } catch (e) {
        print('Error setting permissions: $e');
        // Continue anyway, as the files might have been copied successfully
      }

      if (allCopied) {
        print('Successfully copied all contents from $sourcePath to $destinationPath');
        return true;
      } else {
        print('Some items failed to copy from $sourcePath to $destinationPath');
        return false;
      }
    } catch (e) {
      print('Error in copyDirectoryContents: $e');
      return false;
    }
  }
  Future<void> rebootSystem() async {
    try {
      // Start the process
      Process process = await Process.start(
        'sudo',
        ['-S', '/sbin/reboot'], // -S option to read password from stdin
        environment: Platform.environment,
      );

      // Provide the password to the process's stdin
      process.stdin.writeln('Asmsaf1657\$'); // Replace with the actual password
      await process.stdin.flush(); // Ensure the password is sent

      // Wait for the process to complete
      final exitCode = await process.exitCode;
      final stdout = await process.stdout.transform(utf8.decoder).join();
      final stderr = await process.stderr.transform(utf8.decoder).join();

      // Log the results
      print('Exit Code: $exitCode');
      print('Stdout: $stdout');
      print('Stderr: $stderr');

      if (exitCode != 0) {
        print('Reboot failed with exit code $exitCode');
      }
    } catch (e) {
      print('Error during reboot: $e');
    }
  }
  Future<bool> prepareForLauncherBasedUpdates() async {
    // This method modifies your existing update setup to work with the launcher
    // Add this to checkAndHandleUpdates or somewhere appropriate

    try {
      final appDir = Directory(Directory.current.path);

      // Create a shell script or batch file that will be used to launch your app
      final launcherScript = await _createLauncherScript(appDir.path);

      // Make it executable
      await Process.run('chmod', ['+x', launcherScript]);

      print('Created launcher script at: $launcherScript');
      return true;
    } catch (e) {
      print('Error preparing for launcher-based updates: $e');
      return false;
    }
  }

  Future<String> _createLauncherScript(String appDirPath) async {
    final isWindows = Platform.isWindows;
    final scriptPath = path.join(
        appDirPath,
        isWindows ? 'launch_app.bat' : 'launch_app.sh'
    );

    final mainAppPath = path.join(appDirPath, 'main_app');
    final launcherPath = path.join(appDirPath, 'main_launcher');

    final File script = File(scriptPath);

    if (isWindows) {
      // Windows batch file
      await script.writeAsString('''
          @echo off
          REM Launch the application via the updater launcher
          cd "$appDirPath"
          start "" "$launcherPath.exe" %*
          exit
          ''');
              } else {
                // Unix shell script
                await script.writeAsString('''
          #!/bin/bash
          # Launch the application via the updater launcher
          cd "$appDirPath"
          "$launcherPath" "\$@" &
          exit 0
          ''');
    }

    return scriptPath;
  }

  // Show update dialog to user
  Future<bool> _showUpdateDialog(BuildContext context, String currentVersion, String newVersion) async {
    bool result = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(AppLocalizations.of(context)?.translate('update_available') ?? 'Update Available'),
          content: Text((AppLocalizations.of(context)?.translate('a_new_version_of_the_application') ?? 'A new version of the application is available.\n\n'
                  'Current version: {currentVersion}\n'
                  'New version: {newVersion}\n\n'
                  'Do you want to update now?').replaceAll('{currentVersion}', currentVersion).replaceAll('{newVersion}', newVersion)
              
          ),
          actions: [
            TextButton(
              child: Text(AppLocalizations.of(context)?.translate('later') ?? 'Later'),
              onPressed: () {
                result = false;
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: Text(AppLocalizations.of(context)?.translate('update_now') ?? 'Update Now'),
              onPressed: () {
                result = true;
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );

    return result;
  }

  // Show restart dialog to user
  /*Future<bool> _showRestartDialog(BuildContext context) async {
    bool restartNow = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text(AppLocalizations.of(context)?.translate('update_ready') ?? 'Update Ready'),
          content: Text(AppLocalizations.of(context)?.translate('the_update_has_been_downloaded') ?? 'The update has been downloaded and will be installed when '
                  'the application restarts.\n\n'
                  'Do you want to restart now?'
          ),
          actions: [
            TextButton(
              child: Text(AppLocalizations.of(context)?.translate('later') ?? 'Later'),
              onPressed: () {
                restartNow = false;
                Navigator.pushReplacement(
                  context,
                  PageRouteBuilder(
                    pageBuilder: (_, __, ___) => MainAppScreen(
                      apiService: apiService, // Use this.apiService
                      versionManager: this,
                      connectivityService: ConnectivityService(), // Use this.versionManager
                  
                    ),
                  ),
                );
              },
            ),
            TextButton(
              child: Text(AppLocalizations.of(context)?.translate('restart_now') ?? 'Restart Now'),
              onPressed: () {
                restartNow = true;
                // Or if you still need to reboot:
                 rebootSystem();
              },
            ),
          ],
        );
      },
    );
    return restartNow;
  }*/
}