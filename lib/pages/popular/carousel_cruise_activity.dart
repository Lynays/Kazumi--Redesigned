import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Continuous linear auto-cruise [ScrollActivity] for horizontal carousel rows.
///
/// Unlike [DrivenScrollActivity], [shouldIgnorePointer] is `false` so pointer
/// hover, taps, and drags hit-test moving posters on the very first event.
/// Per-frame movement calls [ScrollActivityDelegate.setPixels], dispatching
/// only [ScrollUpdateNotification] instead of starting and ending a scroll
/// session every frame.
class CarouselCruiseScrollActivity extends ScrollActivity {
  CarouselCruiseScrollActivity(
    super.delegate, {
    VoidCallback? onDisposed,
  }) : _onDisposed = onDisposed;

  VoidCallback? _onDisposed;
  bool _disposed = false;

  bool get isActive => !_disposed;

  /// Advances the scroll offset to [targetPixels] within this ongoing activity.
  ///
  /// Returns `true` if the move completed without overscroll.
  bool advanceTo(double targetPixels) {
    if (_disposed) return false;
    return delegate.setPixels(targetPixels).abs() < precisionErrorTolerance;
  }

  /// Gracefully ends this cruise activity by settling its delegate back to
  /// idle (or ballistic recovery if currently out of range). When invoked
  /// during [SchedulerPhase.persistentCallbacks], the transition is deferred
  /// to a post-frame callback so scroll notifications never mutate the widget
  /// tree while it is locked.
  void stop() {
    if (_disposed) return;
    if (_isInPersistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed) {
          delegate.goBallistic(0.0);
        }
      });
      return;
    }
    delegate.goBallistic(0.0);
  }

  /// Clears the disposal callback without mutating the [ScrollPosition], used
  /// when the owning controller is about to be disposed.
  void detachForDispose() {
    _onDisposed = null;
  }

  @override
  void applyNewDimensions() {
    if (delegate case final ScrollPosition position when position.outOfRange) {
      // If a tick advanced pixels on the same frame that dimensions shrank or
      // the viewport widened, RangeMaintainingScrollPhysics defers clamping.
      // End cruise cleanly and snap back into the new valid range at frame end
      // so the strip never remains blank past maxScrollExtent.
      delegate.goBallistic(0.0);
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if ((position.context.notificationContext?.mounted ?? false) &&
            position.hasPixels &&
            position.hasContentDimensions &&
            position.outOfRange &&
            position.userScrollDirection == ScrollDirection.idle) {
          position.jumpTo(
            position.pixels.clamp(
              position.minScrollExtent,
              position.maxScrollExtent,
            ),
          );
        }
      });
    }
  }

  @override
  bool get shouldIgnorePointer => false;

  @override
  bool get isScrolling => true;

  // Driven externally by the coordinator ticker rather than a ballistic fling,
  // so report 0.0 (like DragScrollActivity). This lets
  // RangeMaintainingScrollPhysics clamp immediately on dimension shrink and
  // prevents hold() from carrying artificial auto-cruise momentum.
  @override
  double get velocity => 0.0;

  @override
  void dispose() {
    if (!_disposed) {
      _disposed = true;
      final cb = _onDisposed;
      _onDisposed = null;
      cb?.call();
    }
    super.dispose();
  }

  static bool get _isInPersistentCallbacks {
    try {
      return SchedulerBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks;
    } catch (_) {
      return false;
    }
  }
}

/// Begins a [CarouselCruiseScrollActivity] on [controller]'s attached
/// [ScrollPositionWithSingleContext], or returns `null` if unavailable.
CarouselCruiseScrollActivity? startCarouselCruise(
  ScrollController controller, {
  void Function(CarouselCruiseScrollActivity activity)? onDisposed,
}) {
  if (!controller.hasClients) return null;
  final position = controller.position;
  if (position is! ScrollPositionWithSingleContext) return null;
  late final CarouselCruiseScrollActivity activity;
  activity = CarouselCruiseScrollActivity(
    position,
    onDisposed: onDisposed == null ? null : () => onDisposed(activity),
  );
  position.beginActivity(activity);
  return activity;
}
