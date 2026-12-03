import 'dart:async';
import 'dart:isolate';

import '../models/fsrs_parameters.dart';
import 'fsrs_optimizer.dart';
import 'fsrs_optimizer_models.dart';

class _OptimizerIsolateConfig {
  const _OptimizerIsolateConfig({
    required this.sendPort,
    required this.histories,
    required this.initialWeights,
    required this.maxIterations,
    required this.learningRate,
  });

  final SendPort sendPort;
  final List<CardReviewHistory> histories;
  final List<double> initialWeights;
  final int maxIterations;
  final double learningRate;
}

class _OptimizerIsolateError {
  const _OptimizerIsolateError(this.message, this.stackTrace);

  final String message;
  final String stackTrace;
}

/// Top-level isolate worker entry point.
void _optimizerWorker(_OptimizerIsolateConfig config) {
  try {
    final optimizer = FsrsOptimizer(
      maxIterations: config.maxIterations,
      learningRate: config.learningRate,
    );

    final result = optimizer.optimize(
      config.histories,
      initialWeights: config.initialWeights,
      onProgress: (progress) {
        config.sendPort.send(progress);
      },
    );

    config.sendPort.send(result);
  } catch (e, st) {
    config.sendPort.send(_OptimizerIsolateError(e.toString(), st.toString()));
  }
}

/// Executes FSRS parameter optimization in a background Dart Isolate
/// to prevent any UI thread jank or frame dropping.
Future<OptimizationResult> optimizeInIsolate(
  List<CardReviewHistory> histories, {
  List<double> initialWeights = FsrsParameters.defaultWeights,
  int maxIterations = 40,
  double learningRate = 0.04,
  void Function(OptimizationProgress)? onProgress,
}) async {
  final receivePort = ReceivePort();
  final errorPort = ReceivePort();
  final exitPort = ReceivePort();
  final completer = Completer<OptimizationResult>();

  Isolate? isolate;
  StreamSubscription<dynamic>? sub;
  StreamSubscription<dynamic>? errSub;
  StreamSubscription<dynamic>? exitSub;

  void cleanup() {
    sub?.cancel();
    errSub?.cancel();
    exitSub?.cancel();
    receivePort.close();
    errorPort.close();
    exitPort.close();
    isolate?.kill(priority: Isolate.immediate);
  }

  try {
    isolate = await Isolate.spawn(
      _optimizerWorker,
      _OptimizerIsolateConfig(
        sendPort: receivePort.sendPort,
        histories: histories,
        initialWeights: initialWeights,
        maxIterations: maxIterations,
        learningRate: learningRate,
      ),
      onError: errorPort.sendPort,
      onExit: exitPort.sendPort,
    );
  } catch (e, st) {
    cleanup();
    Error.throwWithStackTrace(e, st);
  }

  sub = receivePort.listen((message) {
    if (completer.isCompleted) return;
    if (message is OptimizationProgress) {
      onProgress?.call(message);
    } else if (message is OptimizationResult) {
      cleanup();
      completer.complete(message);
    } else if (message is _OptimizerIsolateError) {
      cleanup();
      completer.completeError(
        StateError('FSRS optimizer isolate failed: ${message.message}'),
        StackTrace.fromString(message.stackTrace),
      );
    }
  });

  errSub = errorPort.listen((message) {
    if (completer.isCompleted) return;
    cleanup();
    final errText = message is List && message.isNotEmpty
        ? message[0].toString()
        : message.toString();
    final stackText = message is List && message.length > 1
        ? StackTrace.fromString(message[1].toString())
        : StackTrace.current;
    completer.completeError(
      StateError('FSRS optimizer isolate crashed: $errText'),
      stackText,
    );
  });

  exitSub = exitPort.listen((_) {
    if (!completer.isCompleted) {
      cleanup();
      completer.completeError(
        StateError('FSRS optimizer isolate exited without returning a result'),
      );
    }
  });

  return completer.future;
}
