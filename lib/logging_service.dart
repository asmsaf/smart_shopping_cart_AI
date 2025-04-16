import 'dart:io';

class LoggingService {
  static final LoggingService _instance = LoggingService._internal();
  factory LoggingService() => _instance;
  LoggingService._internal();

  File? logFile;
  Future<void> log(String message, {LogLevel level = LogLevel.info}) async {
    try {
      final appDir = Directory.current.path;
      //final Directory appDocumentsDir = await getApplicationDocumentsDirectory();
      File logFile = File('$appDir/drovver/app_log.txt');

      // Append the log message with timestamp and level
      await logFile.writeAsString(
          '${DateTime.now()} - ${level.toString()}: $message\n',
          mode: FileMode.append
      );

      // Optional: also print to console
      print(message);
    } catch (e) {
      print('Logging failed: $e');
    }
  }
}

enum LogLevel {
  debug,
  info,
  warning,
  error
}

