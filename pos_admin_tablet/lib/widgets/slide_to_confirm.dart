import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/pos_theme.dart';

/// Kontrol **Slide-to-Confirm** (geser ke kanan) profesional bergaya Flat & Crisp
/// sebagai pengganti tombol biasa untuk konfirmasi pembayaran agar lebih modern
/// dan mencegah ketukan tidak sengaja.
class SlideToConfirm extends StatefulWidget {
  const SlideToConfirm({
    super.key,
    required this.label,
    required this.onConfirmed,
    this.confirmedLabel = 'Terkonfirmasi',
    this.enabled = true,
    this.isLoading = false,
    this.height = 52,
    this.accentColor = PosPalette.orange,
    this.resetAfterConfirm = false,
  });

  final String label;
  final String confirmedLabel;
  final VoidCallback onConfirmed;
  final bool enabled;
  final bool isLoading;
  final double height;
  final Color accentColor;
  final bool resetAfterConfirm;

  @override
  State<SlideToConfirm> createState() => _SlideToConfirmState();
}

class _SlideToConfirmState extends State<SlideToConfirm>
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
  void didUpdateWidget(covariant SlideToConfirm oldWidget) {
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
      if (widget.resetAfterConfirm) {
        Future<void>.delayed(const Duration(milliseconds: 450), _resetSlider);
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
            ? PosPalette.green
            : (_isDragging
                ? widget.accentColor
                : (active ? PosPalette.orangeBorder : PosPalette.border));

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
                color: active ? const Color(0xFF121418) : PosPalette.elevated,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: borderColor, width: 1.2),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: <Widget>[
                    // Fill progres geser
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: _confirmed ? totalWidth : fillWidth,
                      child: Container(
                        color: _confirmed
                            ? PosPalette.greenBg
                            : widget.accentColor
                                .withValues(alpha: active ? 0.18 : 0.06),
                      ),
                    ),

                    // Teks instruksi & animasi panah geser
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
                                    size: 16,
                                    color: PosPalette.green,
                                  ),
                                  const SizedBox(width: 7),
                                  Flexible(
                                    child: Text(
                                      widget.confirmedLabel,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: PosPalette.green,
                                        fontSize: 13,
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
                                              ? PosPalette.textPrimary
                                              : PosPalette.textSecondary,
                                          fontSize: 12.5,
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
                                            size: 14,
                                            color: widget.accentColor
                                                .withValues(alpha: 0.35),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 14,
                                            color: widget.accentColor
                                                .withValues(alpha: 0.65),
                                          ),
                                          Icon(
                                            Icons.chevron_right_rounded,
                                            size: 14,
                                            color: widget.accentColor,
                                          ),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                      ),
                    ),

                    // Handle / Thumb yang digeser ke kanan
                    Positioned(
                      left: thumbLeft,
                      top: 4,
                      bottom: 4,
                      width: thumbSize,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        decoration: BoxDecoration(
                          color: _confirmed
                              ? PosPalette.green
                              : (active
                                  ? widget.accentColor
                                  : PosPalette.border),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        alignment: Alignment.center,
                        child: widget.isLoading
                            ? const SizedBox(
                                width: 18,
                                height: 18,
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
                                    : PosPalette.textSecondary,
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
