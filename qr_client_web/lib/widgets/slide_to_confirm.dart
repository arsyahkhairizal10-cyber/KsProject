import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/qr_theme.dart';

/// Kontrol **Slide-to-Confirm** (geser ke kanan) modern bergaya Flat & Crisp
/// sebagai pengganti tombol standar untuk konfirmasi pembayaran di Web QR Client.
class QrSlideToConfirm extends StatefulWidget {
  const QrSlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.confirmedLabel = 'Terkonfirmasi',
    this.enabled = true,
    this.isLoading = false,
    this.height = 54,
    this.resetAfterConfirm = true,
  });

  final String label;
  final String confirmedLabel;
  final VoidCallback onConfirmed;
  final bool enabled;
  final bool isLoading;
  final double height;
  final bool resetAfterConfirm;

  @override
  State<QrSlideToConfirm> createState() => _QrSlideToConfirmState();
}

class _QrSlideToConfirmState extends State<QrSlideToConfirm>
    with SingleTickerProviderStateMixin {
  double _progress = 0.0;
  bool _confirmed = false;
  bool _isDragging = false;

  late final AnimationController _snapBackCtrl;
  double _snapStart = 0.0;

  @override
  void initState() {
    super.initState();
    _snapBackCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        if (!mounted) return;
        final t = Curves.easeOutCubic.transform(_snapBackCtrl.value);
        setState(() {
          _progress = _snapStart * (1.0 - t);
        });
      });
  }

  @override
  void didUpdateWidget(covariant QrSlideToConfirm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isLoading && !widget.isLoading && _confirmed) {
      if (widget.resetAfterConfirm) {
        _resetSlider();
      }
    }
    if (!widget.enabled && _progress > 0 && !_confirmed) {
      _animateSnapBack();
    }
  }

  @override
  void dispose() {
    _snapBackCtrl.dispose();
    super.dispose();
  }

  void _resetSlider() {
    if (!mounted) return;
    setState(() {
      _confirmed = false;
      _isDragging = false;
      _progress = 0.0;
    });
  }

  void _animateSnapBack() {
    _snapStart = _progress;
    _snapBackCtrl.forward(from: 0.0);
  }

  void _handleDragUpdate(double deltaDx, double maxTravel) {
    if (!widget.enabled || widget.isLoading || _confirmed || maxTravel <= 0) {
      return;
    }
    _snapBackCtrl.stop();
    setState(() {
      _isDragging = true;
      _progress = (_progress + deltaDx / maxTravel).clamp(0.0, 1.0);
    });
  }

  void _handleDragEnd() {
    if (!widget.enabled || widget.isLoading || _confirmed) return;
    setState(() => _isDragging = false);

    if (_progress >= 0.78) {
      setState(() {
        _progress = 1.0;
        _confirmed = true;
      });
      try {
        HapticFeedback.mediumImpact();
      } catch (_) {}
      widget.onConfirmed();
      if (widget.resetAfterConfirm && !widget.isLoading) {
        Future<void>.delayed(const Duration(milliseconds: 550), () {
          if (mounted && !widget.isLoading) {
            _resetSlider();
          }
        });
      }
    } else {
      _animateSnapBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && !widget.isLoading;
    final thumbSize = widget.height - 8;

    return LayoutBuilder(
      builder: (context, constraints) {
        final totalWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 320.0;
        final maxTravel = (totalWidth - thumbSize - 8).clamp(1.0, 2000.0);
        final thumbLeft = 4.0 + (_progress * maxTravel);
        final fillWidth = (thumbLeft + thumbSize + 4.0).clamp(0.0, totalWidth);
        final textOpacity = (1.0 - (_progress * 1.45)).clamp(0.0, 1.0);

        final borderColor = _confirmed
            ? QrAppPalette.statusGreen
            : (_isDragging
                ? QrAppPalette.primaryOrange
                : (active
                    ? QrAppPalette.primaryOrangeBorder
                    : QrAppPalette.darkBorder));

        return MouseRegion(
          cursor: active
              ? (_isDragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.grab)
              : SystemMouseCursors.forbidden,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) {
              if (!active || _confirmed) return;
              _snapBackCtrl.stop();
              setState(() => _isDragging = true);
            },
            onHorizontalDragUpdate: (details) =>
                _handleDragUpdate(details.delta.dx, maxTravel),
            onHorizontalDragEnd: (_) => _handleDragEnd(),
            onHorizontalDragCancel: _handleDragEnd,
            child: Container(
              height: widget.height,
              decoration: BoxDecoration(
                color: active ? QrAppPalette.darkCanvas : QrAppPalette.darkElevated,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor, width: 1.25),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(13),
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: <Widget>[
                    // Fill progres geser ke kanan
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: _confirmed ? totalWidth : fillWidth,
                      child: Container(
                        color: _confirmed
                            ? QrAppPalette.statusGreenBg
                            : QrAppPalette.primaryOrange
                                .withValues(alpha: active ? 0.18 : 0.06),
                      ),
                    ),

                    // Label tengah & panah beranimasi
                    Center(
                      child: Padding(
                        padding: EdgeInsets.only(
                          left: _confirmed ? 16 : thumbSize + 10,
                          right: 14,
                        ),
                        child: _confirmed
                            ? Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  const Icon(
                                    Icons.check_circle_rounded,
                                    size: 17,
                                    color: QrAppPalette.statusGreen,
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      widget.confirmedLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: QrAppPalette.statusGreen,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                ],
                              )
                            : Opacity(
                                opacity: active ? textOpacity : 0.45,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Flexible(
                                      child: Text(
                                        widget.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: active
                                              ? QrAppPalette.darkTextPrimary
                                              : QrAppPalette.darkTextSecondary,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.1,
                                        ),
                                      ),
                                    ),
                                    if (active) ...<Widget>[
                                      const SizedBox(width: 6),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 15,
                                            color: QrAppPalette.primaryOrange
                                                .withValues(alpha: 0.35),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 15,
                                            color: QrAppPalette.primaryOrange
                                                .withValues(alpha: 0.65),
                                          ),
                                          const Icon(
                                            Icons.chevron_right_rounded,
                                            size: 15,
                                            color: QrAppPalette.primaryOrange,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ),

                    // Thumb / Handle geser
                    Positioned(
                      left: thumbLeft,
                      top: 4,
                      bottom: 4,
                      width: thumbSize,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        decoration: BoxDecoration(
                          color: _confirmed
                              ? QrAppPalette.statusGreen
                              : (active
                                  ? QrAppPalette.primaryOrange
                                  : QrAppPalette.darkBorder),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        alignment: Alignment.center,
                        child: widget.isLoading
                            ? const SizedBox(
                                width: 19,
                                height: 19,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    Color(0xFF0B0C0E),
                                  ),
                                ),
                              )
                            : Icon(
                                _confirmed
                                    ? Icons.check_rounded
                                    : Icons.keyboard_double_arrow_right_rounded,
                                size: 22,
                                color: active || _confirmed
                                    ? const Color(0xFF0B0C0E)
                                    : QrAppPalette.darkTextSecondary,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
