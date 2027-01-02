import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const androidViewportChannel = MethodChannel('com.matijaburic.gymlog/viewport');

/// Android can occasionally retain a positive Flutter keyboard inset after
/// the native IME is closed. Keep all normal metrics unless the platform
/// independently confirms that the IME is hidden. In particular, do not
/// disable Scaffold's real keyboard avoidance or infer visibility from focus.
class AndroidImeViewportGuard extends StatefulWidget {
  const AndroidImeViewportGuard({super.key, required this.child});

  final Widget child;

  @override
  State<AndroidImeViewportGuard> createState() =>
      _AndroidImeViewportGuardState();
}

class _AndroidImeViewportGuardState extends State<AndroidImeViewportGuard>
    with WidgetsBindingObserver {
  bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  double _bottomInset = 0;
  bool get _hasInset => _bottomInset > 0;
  bool _foreground = true;
  bool _inFlight = false;
  bool _supported = true;
  int _generation = 0;
  bool? _nativeVisible;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (_android) {
      WidgetsBinding.instance.addObserver(this);
      final state = WidgetsBinding.instance.lifecycleState;
      _foreground = state == null || state == AppLifecycleState.resumed;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_android) return;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    if (bottom != _bottomInset) {
      // A new keyboard geometry retires any in-flight observation, even if
      // both old and new insets are positive. Default to normal resize.
      _bottomInset = bottom;
      _generation++;
      _nativeVisible = null;
      _updateProbe();
    }
  }

  @override
  void didChangeMetrics() {
    if (_android && _hasInset && _foreground) unawaited(_probe());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _generation++;
    if (_nativeVisible != null) setState(() => _nativeVisible = null);
    _updateProbe();
  }

  void _updateProbe() {
    _timer?.cancel();
    _timer = null;
    if (!_android || !_foreground || !_hasInset || !_supported) return;
    // While Flutter reports an inset, confirm visibility periodically. A
    // Samsung/Android keyboard transition may have no further Dart metrics
    // notification; polling only this local boolean lets the frame recover.
    // No calls when the inset is clear, backgrounded or the widget disposed.
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) {
      unawaited(_probe());
    });
    unawaited(_probe());
  }

  Future<void> _probe() async {
    if (!mounted || !_foreground || !_hasInset || _inFlight || !_supported) {
      return;
    }
    final generation = _generation;
    _inFlight = true;
    bool? visible;
    try {
      visible = await androidViewportChannel
          .invokeMethod<bool>('imeVisible')
          .timeout(const Duration(seconds: 1));
    } on MissingPluginException {
      // Older Android does not expose a reliable independent signal.
      // Do not repeatedly query an absent/unsupported channel.
      _supported = false;
      _timer?.cancel();
      _timer = null;
      visible = null;
    } catch (_) {
      // Timeout or platform error:
      // leave Flutter's current insets intact, never assume a hidden IME.
      visible = null;
    } finally {
      _inFlight = false;
    }
    if (!mounted || generation != _generation || !_foreground || !_hasInset) {
      return;
    }
    if (_nativeVisible != visible) setState(() => _nativeVisible = visible);
  }

  @override
  Widget build(BuildContext context) {
    if (!_android) return widget.child;
    final media = MediaQuery.of(context);
    final stale =
        _foreground && _nativeVisible == false && media.viewInsets.bottom > 0;
    // Keep the wrapper mounted for the entire Android lifecycle so changing
    // metrics cannot dispose or recreate the navigation/editor subtree.
    return MediaQuery(
      data: stale
          ? media.copyWith(
              viewInsets: media.viewInsets.copyWith(bottom: 0),
              padding: media.padding.copyWith(bottom: media.viewPadding.bottom),
            )
          : media,
      child: widget.child,
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
