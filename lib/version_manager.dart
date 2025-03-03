import 'dart:io';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'api_service.dart';
import 'database_helper.dart';
import 'dart:convert';
import 'package:archive/archive.dart';

class VersionManager {
  final ApiService apiService;
  final DatabaseHelper dbHelper;

  VersionManager({required this.apiService, required this.dbHelper});

  // Check for updates and download if available
  Future<bool> checkAndHandleUpdates(String cartSerialNumber, BuildContext context) async {
    try {
      // Get current version
      PackageInfo packageInfo = await PackageInfo.fromPlatform();
      String currentVersion = packageInfo.version;

      print('Current app version: $currentVersion');

      // Check for updates with the server
      Map<String, dynamic>? updateInfo = await apiService.checkForUpdates(
          cartSerialNumber,
          currentVersion
      );

      // If no updates or check failed, return false
      if (updateInfo == null) {
        print('No updates available or check failed');
        return false;
      }

      String newVersion = updateInfo['new_version'];
      print('New version available: $newVersion');

      // Get app directory for update
      final Directory appDir = await getApplicationDocumentsDirectory();
      final String updatesDir = '${appDir.path}/updates';
      final String updateZipPath = '$updatesDir/$newVersion.zip';
      final String extractPath = '$updatesDir/$newVersion';

      // Create updates directory if it doesn't exist
      final updatesDirectory = Directory(updatesDir);
      if (!await updatesDirectory.exists()) {
        await updatesDirectory.create(recursive: true);
      }

      // If update already downloaded and extracted, skip to showing dialog
      final bool alreadyDownloaded = await File(updateZipPath).exists();
      final bool alreadyExtracted = await Directory(extractPath).exists();

      bool downloadSuccess = alreadyDownloaded;
      bool extractSuccess = alreadyExtracted;

      // Show a progress dialog for download
      if (!alreadyDownloaded) {
        if (context.mounted) {
          downloadSuccess = await showDialog(
            context: context,
            barrierDismissible: false,
            builder: (BuildContext context) {
              return _buildDownloadProgressDialog(context, newVersion, updateZipPath);
            },
          ) ?? false;
        } else {
          // If context is not available, just download without UI
          downloadSuccess = await apiService.downloadUpdate(
              newVersion,
              updateZipPath,
              onProgress: (progress) {
                print('Download progress: ${(progress * 100).toStringAsFixed(1)}%');
              }
          );
        }
      }

      if (!downloadSuccess) {
        print('Failed to download update');
        return false;
      }

      // Extract the update if not already extracted
      if (!alreadyExtracted) {
        if (context.mounted) {
          // Show extraction progress dialog
          extractSuccess = await showDialog(
            context: context,
            barrierDismissible: false,
            builder: (BuildContext context) {
              return _buildExtractionProgressDialog(context, updateZipPath, extractPath);
            },
          ) ?? false;
        } else {
          extractSuccess = await _extractUpdate(updateZipPath, extractPath);
        }
      }

      if (!extractSuccess) {
        print('Failed to extract update');
        return false;
      }

      // Verify the extracted update package
      final bool isValidUpdate = await _verifyUpdate(extractPath);
      if (!isValidUpdate) {
        print('Update verification failed');
        // Clean up the invalid update
        await Directory(extractPath).delete(recursive: true);
        return false;
      }

      // Write the update info to a file for the system to pick up on next boot
      await _writeUpdateInfo(extractPath, newVersion, currentVersion);

      // Show update dialog
      if (context.mounted) {
        _showUpdateAvailableDialog(context, newVersion);
      }

      return true;
    } catch (e) {
      print('Error in check and handle updates: $e');
      return false;
    }
  }

  // Build a dialog showing download progress
  Widget _buildDownloadProgressDialog(BuildContext context, String version, String destPath) {
    return AlertDialog(
      title: Text('Downloading Update'),
      content: _DownloadProgressContent(
        version: version,
        destPath: destPath,
        apiService: apiService,
      ),
    );
  }

  // Build a dialog showing extraction progress
  Widget _buildExtractionProgressDialog(BuildContext context, String zipPath, String extractPath) {
    return StatefulBuilder(
        builder: (context, setState) {
          // Flag to track if widget is mounted
          bool isDialogActive = true;

          // Start the extraction process
          _extractUpdate(zipPath, extractPath, onProgress: (progress) {
            if (isDialogActive && context.mounted) {
              setState(() {});
            }
          }).then((success) {
            if (isDialogActive && context.mounted) {
              isDialogActive = false;
              Navigator.of(context).pop(success);
            }
          }).catchError((error) {
            print('Extraction error: $error');
            if (isDialogActive && context.mounted) {
              isDialogActive = false;
              Navigator.of(context).pop(false);
            }
          });

          return AlertDialog(
            title: Text('Extracting Update'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Extracting files...'),
                const SizedBox(height: 16),
                const LinearProgressIndicator(),
              ],
            ),
          );
        }
    );
  }
  // Extract the downloaded update zip
  Future<bool> _extractUpdate(String zipPath, String extractPath, {Function(double)? onProgress}) async {
    try {
      // Read the zip file
      final bytes = await File(zipPath).readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);
      final totalFiles = archive.length;
      int processedFiles = 0;

      // Create the extraction directory
      final directory = Directory(extractPath);
      if (await directory.exists()) {
        await directory.delete(recursive: true);
      }
      await directory.create(recursive: true);

      // Extract each file
      for (final file in archive) {
        final filename = file.name;
        if (file.isFile) {
          final data = file.content as List<int>;
          File('$extractPath/$filename')
            ..createSync(recursive: true)
            ..writeAsBytesSync(data);
        } else {
          Directory('$extractPath/$filename').createSync(recursive: true);
        }

        processedFiles++;
        if (onProgress != null) {
          onProgress(processedFiles / totalFiles);
        }
      }

      print('Update extracted successfully to $extractPath');
      return true;
    } catch (e) {
      print('Error extracting update: $e');
      return false;
    }
  }

  // Verify the update contents
  Future<bool> _verifyUpdate(String updatePath) async {
    try {
      final bool hasManifest = await File('$updatePath/update_manifest.json').exists();
      if (!hasManifest) {
        print('Update verification failed: Missing manifest file');
        return false;
      }

      final manifestFile = File('$updatePath/update_manifest.json');
      final String manifestJson = await manifestFile.readAsString();
      final Map manifest = jsonDecode(manifestJson);

      if (!manifest.containsKey('version') ||
          !manifest.containsKey('files') ||
          !manifest.containsKey('checksum')) {
        print('Update verification failed: Invalid manifest format');
        return false;
      }

      // Add additional checks here (e.g., checksum validation)
      return true;
    } catch (e) {
      print('Error verifying update: $e');
      return false;
    }
  }

  // Write update info to a file that will be checked on startup
  Future<void> _writeUpdateInfo(String updatePath, String newVersion, String currentVersion) async {
    try {
      final Map<String, dynamic> updateInfo = {
        'new_version': newVersion,
        'old_version': currentVersion,
        'update_path': updatePath,
        'update_time': DateTime.now().toIso8601String(),
        'status': 'pending',  // Add a status field for tracking update state
      };

      final Directory appDir = await getApplicationDocumentsDirectory();
      final File updateInfoFile = File('${appDir.path}/update_info.json');

      await updateInfoFile.writeAsString(jsonEncode(updateInfo));
      print('Update info written to ${updateInfoFile.path}');
    } catch (e) {
      print('Error writing update info: $e');
    }
  }

  // Show dialog to user
  void _showUpdateAvailableDialog(BuildContext context, String newVersion) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Update Available'),
          content: Text('A new version ($newVersion) has been downloaded. The system needs to restart to apply the update.'),
          actions: <Widget>[
            TextButton(
              child: Text('Restart Now'),
              onPressed: () {
                _restartSystem();
                Navigator.of(context).pop();
              },
            ),
            TextButton(
              child: Text('Later'),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
          ],
        );
      },
    );
  }

  // Restart the system with improved error handling
  Future<void> _restartSystem() async {
    try {
      // Try to use sudo to reboot the system
      try {
        Process process = await Process.start(
          'sudo',
          ['-S', 'reboot'],
          environment: Platform.environment,
        );
        process.stdin.writeln('Asmsaf1657\$'); // Using your existing password from the code
        await process.exitCode;
      } catch (e) {
        print('Error using sudo reboot: $e');

        // Fall back to regular reboot if sudo fails
        try {
          await Process.run('reboot', []);
        } catch (e2) {
          print('Error using regular reboot: $e2');

          // Final fallback - just exit the app and let it restart
          exit(0);
        }
      }
    } catch (e) {
      print('Error restarting system: $e');
    }
  }

  // Check for pending updates on startup with improved handling
  Future<bool> checkPendingUpdates() async {
    try {
      final Directory appDir = await getApplicationDocumentsDirectory();
      final File updateInfoFile = File('${appDir.path}/update_info.json');

      if (!await updateInfoFile.exists()) {
        return false;
      }

      final String updateInfoStr = await updateInfoFile.readAsString();
      final Map<String, dynamic> updateInfo = jsonDecode(updateInfoStr);

      final String updatePath = updateInfo['update_path'];
      final String newVersion = updateInfo['new_version'];

      if (await Directory(updatePath).exists()) {
        // Verify update contents again before applying
        if (!await _verifyUpdate(updatePath)) {
          print('Update verification failed during pending update check');
          // Delete invalid update info
          await updateInfoFile.delete();
          return false;
        }

        // Update the status to 'applying'
        updateInfo['status'] = 'applying';
        await updateInfoFile.writeAsString(jsonEncode(updateInfo));

        // Apply the update
        final bool updateApplied = await _applyUpdate(updatePath);

        if (updateApplied) {
          // Update the status to 'applied' before deleting
          updateInfo['status'] = 'applied';
          updateInfo['applied_time'] = DateTime.now().toIso8601String();
          await updateInfoFile.writeAsString(jsonEncode(updateInfo));

          // After successful update, we can delete the update info file
          await updateInfoFile.delete();
          return true;
        } else {
          // Update failed, reset status back to pending
          updateInfo['status'] = 'pending';
          await updateInfoFile.writeAsString(jsonEncode(updateInfo));
          return false;
        }
      }

      return false;
    } catch (e) {
      print('Error checking pending updates: $e');
      return false;
    }
  }

  // Apply the update with better error handling and backup capability
  Future<bool> _applyUpdate(String updatePath) async {
    try {
      // Get the app installation directory
      final String appInstallDir = Platform.resolvedExecutable.substring(
          0, Platform.resolvedExecutable.lastIndexOf('/'));

      // Create backup of current app before applying update
      final Directory backupDir = Directory('${updatePath}_backup');
      if (await backupDir.exists()) {
        await backupDir.delete(recursive: true);
      }
      await backupDir.create(recursive: true);

      // Identify key files to back up
      final List<String> keyFiles = [
        'main.dart.js',
        'flutter_assets',
        'app.so',
        'libapp.so',
        'lib.so',
      ];

      // Back up key files
      for (final String file in keyFiles) {
        final String sourcePath = '$appInstallDir/$file';
        final String destPath = '${backupDir.path}/$file';

        if (await FileSystemEntity.isDirectory(sourcePath)) {
          // If it's a directory, recursively copy
          await _copyDirectory(Directory(sourcePath), Directory(destPath));
        } else if (await File(sourcePath).exists()) {
          // If it's a file, copy it
          await File(sourcePath).copy(destPath);
        }
      }

      // Now apply the update
      bool updateSuccess = true;
      try {
        // Copy all files from the update directory to the app directory
        final Directory updateDir = Directory(updatePath);
        await for (final FileSystemEntity entity in updateDir.list(recursive: true)) {
          if (entity is File) {
            final String relativePath = entity.path.substring(updatePath.length);
            final String destPath = '$appInstallDir$relativePath';

            // Create the parent directory if it doesn't exist
            final Directory parentDir = Directory(destPath.substring(0, destPath.lastIndexOf('/')));
            if (!await parentDir.exists()) {
              await parentDir.create(recursive: true);
            }

            // Copy the file
            await entity.copy(destPath);
          }
        }
      } catch (e) {
        print('Error during update application: $e');
        updateSuccess = false;

        // Attempt to restore from backup
        try {
          print('Attempting to restore from backup');
          await _restoreFromBackup(backupDir.path, appInstallDir);
        } catch (restoreError) {
          print('Error during backup restoration: $restoreError');
          // At this point, the app might be in a broken state
        }
      }

      // If update succeeded, clean up backup
      if (updateSuccess) {
        try {
          await backupDir.delete(recursive: true);
        } catch (e) {
          print('Warning: Could not delete backup directory: $e');
          // This is not critical so we continue
        }
      }

      print('Update application ${updateSuccess ? 'succeeded' : 'failed'}');
      return updateSuccess;
    } catch (e) {
      print('Error applying update: $e');
      return false;
    }
  }

  // Helper to copy a directory recursively
  Future<void> _copyDirectory(Directory source, Directory destination) async {
    if (!await destination.exists()) {
      await destination.create(recursive: true);
    }

    await for (var entity in source.list(recursive: false)) {
      if (entity is Directory) {
        final newDirectory = Directory('${destination.path}/${entity.path.split('/').last}');
        await _copyDirectory(entity, newDirectory);
      } else if (entity is File) {
        await entity.copy('${destination.path}/${entity.path.split('/').last}');
      }
    }
  }

  // Restore from backup
  Future<void> _restoreFromBackup(String backupPath, String appInstallDir) async {
    final Directory backupDir = Directory(backupPath);

    await for (var entity in backupDir.list(recursive: true)) {
      if (entity is File) {
        final String relativePath = entity.path.substring(backupPath.length);
        final String destPath = '$appInstallDir$relativePath';

        // Create parent directory if needed
        final Directory parentDir = Directory(destPath.substring(0, destPath.lastIndexOf('/')));
        if (!await parentDir.exists()) {
          await parentDir.create(recursive: true);
        }

        // Copy backup file to restore
        await entity.copy(destPath);
      }
    }
  }
}
// Create a separate StatefulWidget for the download progress
class _DownloadProgressContent extends StatefulWidget {
  final String version;
  final String destPath;
  final ApiService apiService;

  const _DownloadProgressContent({
    required this.version,
    required this.destPath,
    required this.apiService,
  });

  @override
  _DownloadProgressContentState createState() => _DownloadProgressContentState();
}

class _DownloadProgressContentState extends State<_DownloadProgressContent> {
  double progress = 0.0;
  bool isDownloading = true;
  String statusMessage = '';

  @override
  void initState() {
    super.initState();
    // Start download once in initState
    _startDownload();
  }

  Future<void> _startDownload() async {
    try {
      final success = await widget.apiService.downloadUpdate(
          widget.version,
          widget.destPath,
          onProgress: (p) {
            if (mounted) {
              setState(() {
                progress = p;
              });
            }
          }
      );

      if (mounted) {
        if (success) {
          setState(() {
            statusMessage = 'Download complete!';
            isDownloading = false;
          });
          // Wait a moment so user can see completion message
          await Future.delayed(Duration(seconds: 1));
          if (mounted) {
            Navigator.of(context).pop(success);
          }
        } else {
          setState(() {
            statusMessage = 'Download failed';
            isDownloading = false;
          });
        }
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          statusMessage = 'Error: $error';
          isDownloading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Downloading version ${widget.version}...'),
        const SizedBox(height: 16),
        LinearProgressIndicator(value: progress),
        const SizedBox(height: 8),
        Text('${(progress * 100).toStringAsFixed(1)}%'),
        if (statusMessage.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8.0),
            child: Text(statusMessage),
          ),
        if (!isDownloading)
          TextButton(
            onPressed: () {
              Navigator.of(context).pop(false);
            },
            child: Text('Close'),
          ),
      ],
    );
  }
}