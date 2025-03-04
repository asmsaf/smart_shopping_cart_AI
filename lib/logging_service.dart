import 'dart:io';
import 'package:path/path.dart' as path;

class LoggingService {
  static final LoggingService _instance = LoggingService._internal();
  factory LoggingService() => _instance;
  LoggingService._internal();

  File? _logFile;

  void initialize(String appDirectoryPath) {
    final logFilePath = path.join(appDirectoryPath, 'app_log.txt');
    _logFile = File(logFilePath);
  }

  void log(String message, {LogLevel level = LogLevel.info}) {
    final timestamp = DateTime.now().toIso8601String();
    final logMessage = '[$timestamp] [${level.name.toUpperCase()}] $message';

    // Write to file
    if (_logFile != null) {
      try {
        _logFile!.writeAsStringSync('$logMessage\n', mode: FileMode.append);
      } catch (e) {
        // Fallback if file writing fails
        stderr.writeln('Logging error: $e');
      }
    }

    // Optional: Add system logging for critical errors
    if (level == LogLevel.error) {
      Process.runSync('logger', ['-t', 'MyApp', logMessage]);
    }
  }
}

enum LogLevel {
  debug,
  info,
  warning,
  error
}

