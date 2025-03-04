import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_shopping_cart/main.dart';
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
      final stagingDir = Directory('${appDir.path}$STAGING_SUFFIX');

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

  // Check for updates and handle them accordingly
  Future<bool> checkAndHandleUpdates(
      String cartSerialNumber,
      BuildContext context, {
        void Function(double)? onDownloadProgress,
      }) async {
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
      print('Downloading update version $newVersion');

      final appDir = Directory(Directory.current.path);
      final stagingDir = Directory('${appDir.path}$STAGING_SUFFIX');
      final updateFilePath = '${appDir.path}/downloads/update-$newVersion.zip';

      // Download the update file with progress tracking
      bool downloadSuccess = await apiService.downloadUpdate(
        newVersion,
        updateFilePath,
        onProgress: onDownloadProgress, // Pass the progress callback
      );

      if (!downloadSuccess) {
        print('Failed to download update');
        return false;
      }

      print('Update downloaded to: $updateFilePath');

      // Prepare the update in staging directory
      if (await stagingDir.exists()) {
        await stagingDir.delete(recursive: true);
      }

      await stagingDir.create();

      // Extract the zip file to the staging directory
      bool extracted = await _extractUpdateArchive(updateFilePath, stagingDir.path);

      if (!extracted) {
        print('Failed to extract update archive to staging directory');
        return false;
      }

      // Create flag file
      final flagFile = File('${appDir.path}/$UPDATE_FLAG_FILE');
      await flagFile.writeAsString(DateTime.now().toIso8601String());

      print('Update prepared in staging directory, will be applied on next startup');
      return true;
    } catch (e) {
      print('Error downloading and preparing update: $e');
      return false;
    }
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
      if (!await destDir.exists()) {
        await destDir.create(recursive: true);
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
            // For directories, use cp -R
            result = await Process.run('sh', [
              '-c',
              'cp -R "${entity.path}" "$destPath"'
            ]);
          } else {
            // For files, use cp
            result = await Process.run('sh', [
              '-c',
              'cp "${entity.path}" "$destPath"'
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
                    pageBuilder: (_, __, ___) => MainAppScreen(),
                    transitionDuration: Duration.zero,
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