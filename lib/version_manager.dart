import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_shopping_cart/main_app_screen.dart';
import 'api_service.dart';
import 'database_helper.dart';
import 'package:path/path.dart' as path;
import 'dart:convert';


class VersionManager {
  final ApiService apiService;
  final DatabaseHelper dbHelper;
  static const String UPDATE_FLAG_FILE = '.update_ready';
  static const String STAGING_SUFFIX = '.staging';

  VersionManager({
    required this.apiService,
    required this.dbHelper,
  });

  // Check for any pending updates that were previously downloaded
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
      BuildContext context, {
        void Function(double)? onDownloadProgress,
      }) async {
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

      // Show update dialog
      bool userConfirmed = await _showUpdateDialog(context, currentVersion, newVersion);

      if (!userConfirmed) {
        print('User declined the update');
        return false;
      }

      // Download and prepare the update with progress tracking
      bool updatePrepared = await _downloadAndPrepareUpdate(
        cartSerialNumber,
        newVersion,
        onDownloadProgress: onDownloadProgress, // Pass the progress callback
      );

      if (updatePrepared) {
        // Show restart dialog
        await _showRestartDialog(context);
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
  Future<bool> _downloadAndPrepareUpdate(
      String cartSerialNumber,
      String newVersion, {
        void Function(double)? onDownloadProgress,
      }) async {
    try {
      print('Starting download and preparation of update version $newVersion');

      // Define paths
      final appDir = Directory.current.path;
      final stagingPath = '$appDir/drovver$STAGING_SUFFIX';
      final downloadsDir = '$appDir/drovver/downloads';
      final updateFilePath = '$downloadsDir/update-$newVersion.zip';

      // Try to create downloads directory with robust method
      print('Creating downloads directory if needed');
      bool downloadsCreated = await createDirectoryWithFallbacks(downloadsDir);
      if (!downloadsCreated) {
        print('Failed to create downloads directory after multiple attempts');
        return false;
      }

      // Download the update
      print('Downloading update to $updateFilePath');
      bool downloadSuccess = await apiService.downloadUpdate(
        newVersion,
        updateFilePath,
        onProgress: onDownloadProgress,
      );

      if (!downloadSuccess) {
        print('Failed to download the update');
        return false;
      }

      // Verify the download exists
      if (!await File(updateFilePath).exists()) {
        print('Download completed but file does not exist at: $updateFilePath');
        return false;
      }

      print('Update successfully downloaded to: $updateFilePath');

      // Delete existing staging directory if it exists
      try {
        final stagingDir = Directory(stagingPath);
        if (await stagingDir.exists()) {
          print('Removing existing staging directory');
          try {
            await stagingDir.delete(recursive: true);
          } catch (e) {
            print('Failed to delete existing staging directory with Dart API: $e');

            // Try with command line
            final removeResult = await Process.run('sudo', ['rm', '-rf', stagingPath]);
            if (removeResult.exitCode != 0) {
              print('Failed to delete staging directory with sudo: ${removeResult.stderr}');
              // Continue anyway
            }
          }
        }
      } catch (e) {
        print('Error checking existing staging directory: $e');
        // Continue anyway
      }

      // Create staging directory with robust method
      print('Creating staging directory at $stagingPath');
      bool stagingCreated = await createDirectoryWithFallbacks(stagingPath);
      if (!stagingCreated) {
        print('Failed to create staging directory after multiple attempts');
        return false;
      }

      // Verify if staging directory exists
      if (!await Directory(stagingPath).exists()) {
        print('Staging directory creation reported success but directory does not exist at: $stagingPath');
        return false;
      }

      // Extract the zip file with robust method
      print('Extracting update to staging directory');
      bool extractSuccess = await extractZipWithFallbacks(updateFilePath, stagingPath);
      if (!extractSuccess) {
        print('Failed to extract the update after multiple attempts');
        return false;
      }

      // Create flag file with robust method
      print('Creating update flag file');
      final flagFilePath = '$appDir/$UPDATE_FLAG_FILE';
      bool flagFileCreated = await writeFileWithFallbacks(
          flagFilePath,
          DateTime.now().toIso8601String()
      );

      if (!flagFileCreated) {
        print('Failed to create flag file after multiple attempts');
        return false;
      }

      // Double check everything was created correctly
      bool stagingExists = await Directory(stagingPath).exists();
      bool flagExists = await File(flagFilePath).exists();

      if (!stagingExists || !flagExists) {
        print('Final verification failed. Staging exists: $stagingExists, Flag exists: $flagExists');
        return false;
      }

      print('Update successfully prepared in staging directory, will be applied on next startup');
      return true;
    } catch (e) {
      print('Unexpected error in _downloadAndPrepareUpdate: $e');
      return false;
    }
  }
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
          title: Text('Update Available'),
          content: Text(
              'A new version of the application is available.\n\n'
                  'Current version: $currentVersion\n'
                  'New version: $newVersion\n\n'
                  'Do you want to update now?'
          ),
          actions: [
            TextButton(
              child: Text('Later'),
              onPressed: () {
                result = false;
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: Text('Update Now'),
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
  Future<bool> _showRestartDialog(BuildContext context) async {
    bool restartNow = false;
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Update Ready'),
          content: Text(
              'The update has been downloaded and will be installed when '
                  'the application restarts.\n\n'
                  'Do you want to restart now?'
          ),
          actions: [
            TextButton(
              child: Text('Later'),
              onPressed: () {
                restartNow = false;
                Navigator.pushReplacement(
                  context,
                  PageRouteBuilder(
                    pageBuilder: (_, __, ___) => MainAppScreen(
                      apiService: apiService, // Use this.apiService
                      versionManager: this, // Use this.versionManager
                    ),
                  ),
                );
              },
            ),
            TextButton(
              child: Text('Restart Now'),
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
  }
}