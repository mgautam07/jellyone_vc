import 'package:logger/logger.dart';
import 'package:path/path.dart';

Future<Logger> customLogger(String supportDir) async {
  final logPath = join(supportDir, 'logs');
  var logger = Logger(
      // The default DevelopmentFilter only logs when asserts are enabled,
      // so release builds wrote nothing to the log file.
      filter: ProductionFilter(),
      level: Level.info,
      printer: _ScanLogPrinter(),
      output: MultiOutput([
        ConsoleOutput(),
        AdvancedFileOutput(path: logPath, maxRotatedFilesCount: 5),
      ]));

  await logger.init;
  return logger;
}

/// One line per event with a timestamp and no ANSI colour codes, plus the
/// top of the stack trace when one is given (SimplePrinter drops it).
class _ScanLogPrinter extends LogPrinter {
  static const _maxFrames = 8;
  final _simple = SimplePrinter(printTime: true, colors: false);

  @override
  List<String> log(LogEvent event) => [
        ..._simple.log(event),
        if (event.stackTrace != null)
          ...event.stackTrace
              .toString()
              .trimRight()
              .split('\n')
              .take(_maxFrames)
              .map((frame) => '    $frame'),
      ];
}
