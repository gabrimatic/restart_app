// The example still runs on Flutter 3.44, which has no material_ui package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:restart_app/restart_app.dart';
import 'package:restart_app_example/restart_checks.dart';

void main() {
  usePathUrlStrategy();
  runApp(const RestartAppExample());
}

class RestartAppExample extends StatelessWidget {
  const RestartAppExample({super.key, this.runChecksOnStart = true});

  final bool runChecksOnStart;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Restart App Example',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.indigo,
          brightness: Brightness.dark,
        ),
      ),
      home: HomePage(runChecksOnStart: runChecksOnStart),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, this.runChecksOnStart = true});

  final bool runChecksOnStart;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// Only in memory, so a restart sets it back to 0.
  var _taps = 0;

  /// Read from shared_preferences, so it survives a restart.
  int? _launches;

  var _lastResult = 'No restart requested yet.';
  var _busy = false;

  Future<void> _restartApp() async {
    await _runRestart(
      pendingMessage: 'Restart requested with Restart.restartApp()',
      restart: Restart.restartApp,
    );
  }

  Future<void> _processRestart() async {
    await _runRestart(
      pendingMessage: 'Process restart requested.',
      restart: () => Restart.restartApp(mode: RestartMode.process),
    );
  }

  Future<void> _engineRestart() async {
    await _runRestart(
      pendingMessage: 'Flutter engine restart requested.',
      restart: () => Restart.restartApp(mode: RestartMode.flutterEngine),
    );
  }

  Future<void> _forceKillRestart() async {
    await _runRestart(
      pendingMessage: 'Force-kill restart requested.',
      restart: () => Restart.restartApp(forceKill: true),
    );
  }

  Future<void> _webOriginRestart() async {
    await _runRestart(
      pendingMessage: 'Restart with explicit web URL requested.',
      restart: () => Restart.restartApp(webOrigin: Uri.base.toString()),
    );
  }

  Future<void> _notificationFallback() async {
    await _runRestart(
      pendingMessage: 'iOS notification fallback requested.',
      restart: () {
        return Restart.restartApp(
          mode: RestartMode.notificationFallback,
          notificationTitle: 'Restart App Example',
          notificationBody: 'Tap to reopen the example app.',
        );
      },
    );
  }

  Future<void> _runRestart({
    required String pendingMessage,
    required Future<RestartResult> Function() restart,
  }) async {
    setState(() {
      _busy = true;
      _lastResult = pendingMessage;
    });

    try {
      await markRestartCheckDirtyState();
      final result = await restart();
      if (!result.success) {
        resetRestartCheckDirtyState();
      }
      if (mounted) {
        setState(() {
          _lastResult = result.success
              ? 'Restart accepted with mode ${result.mode.name}.'
              : '${result.code}: ${result.message}';
        });
      }
    } catch (error) {
      resetRestartCheckDirtyState();
      if (mounted) {
        setState(() => _lastResult = 'Restart failed: $error');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _showCapability() async {
    final capability = await Restart.restartCapability();
    if (!mounted) {
      return;
    }

    setState(() {
      _lastResult = [
        'default=${capability.platformDefaultMode.name}',
        'process=${capability.fullProcessRestart}',
        'engine=${capability.flutterEngineRestart}',
      ].join(', ');
    });
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Restart App Example')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Center(
          child: ConstrainedBox(
            // Keeps the lines short in a wide window.
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _StateCard(
                  taps: _taps,
                  launches: _launches,
                  onTap: () => setState(() => _taps++),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: _busy ? null : _restartApp,
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Restart app'),
                ),
                const SizedBox(height: 12),
                Text(
                  _lastResult,
                  style: textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                Text('Other modes', style: textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy ? null : _processRestart,
                      child: const Text('Process restart'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _engineRestart,
                      child: const Text('Engine restart (iOS)'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _forceKillRestart,
                      child: const Text('Force-kill restart (Android)'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _notificationFallback,
                      child: const Text('iOS notification fallback'),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : _webOriginRestart,
                      child: const Text('Restart with explicit web URL'),
                    ),
                    TextButton(
                      onPressed: _busy ? null : _showCapability,
                      child: const Text('Show capability'),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                RestartChecksPanel(
                  runChecksOnStart: widget.runChecksOnStart,
                  onLaunchCount: (count) => setState(() => _launches = count),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shows what a restart does: the number in memory goes, the saved one stays.
class _StateCard extends StatelessWidget {
  const _StateCard({
    required this.taps,
    required this.launches,
    required this.onTap,
  });

  final int taps;
  final int? launches;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _Counter(
            icon: Icons.memory,
            label: 'In memory',
            value: '$taps',
            hint: 'Tap to count',
            onTap: onTap,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _Counter(
            icon: Icons.save_outlined,
            label: 'Saved',
            value: launches == null ? '-' : '$launches',
            hint: launches == 1 ? 'App start' : 'App starts',
          ),
        ),
      ],
    );
  }
}

class _Counter extends StatelessWidget {
  const _Counter({
    required this.icon,
    required this.label,
    required this.value,
    required this.hint,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final String hint;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData(:colorScheme, :textTheme) = Theme.of(context);
    final canTap = onTap != null;
    final foreground = canTap
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurface;

    return Card.filled(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      color: canTap ? colorScheme.primaryContainer : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                spacing: 8,
                children: [
                  Icon(icon, size: 20, color: foreground),
                  Text(
                    label,
                    style: textTheme.titleSmall?.copyWith(color: foreground),
                  ),
                ],
              ),
              Text(
                value,
                style: textTheme.displayLarge?.copyWith(color: foreground),
              ),
              Text(
                hint,
                style: textTheme.bodyMedium?.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
