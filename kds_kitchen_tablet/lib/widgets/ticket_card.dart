import 'package:flutter/material.dart';

import '../models/kds_models.dart';

/// Kartu pesanan KDS berdesain *flat & crisp* (Orange, Black & Grey, tanpa efek glow/shadow).
///
/// Fitur:
/// - Tinggi sama rata (*equal-height card*) dalam grid.
/// - Strip atas minimalis (`#20232A` / `#F9FAFB`) dengan garis aksen tipis `3px` & badge status kalem.
/// - Nomor order + timer real-time (`MM:SS`), info meja & badge stasiun penuh.
/// - Daftar item makanan lega (`padding: 12`) yang dapat diketuk untuk centang selesai per item.
/// - Kotak catatan pelanggan abu-abu gelap dengan garis kiri Oranye (`#F97316`).
/// - Tombol aksi bawah: `MULAI MASAK` (Oranye `#F97316`) / `SELESAI` / `SELESAI (Semua Siap)`.
class TicketCard extends StatelessWidget {
  const TicketCard({
    super.key,
    required this.ticket,
    required this.onAdvanceStatus,
    this.onToggleItemCompleted,
    this.isUpdating = false,
  });

  final KitchenTicket ticket;
  final VoidCallback onAdvanceStatus;
  final ValueChanged<KitchenTicketItem>? onToggleItemCompleted;
  final bool isUpdating;

  static const Color _primaryOrange = Color(0xFFF97316);

  _TicketVisualStyle _resolveStyle(bool isDark) {
    if (ticket.isOverdue) {
      return _TicketVisualStyle(
        topAccentColor: const Color(0xFF991B1B),
        badgeBg: isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFEE2E2),
        badgeText: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
        badgeLabel: 'OVERDUE • TERLAMBAT',
        timerColor: isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B),
      );
    }
    if (ticket.isCooking) {
      return _TicketVisualStyle(
        topAccentColor: _primaryOrange,
        badgeBg: _primaryOrange,
        badgeText: Colors.white,
        badgeLabel: 'SEDANG DIMASAK',
        timerColor: isDark ? const Color(0xFFFDBA74) : const Color(0xFFEA580C),
      );
    }
    return _TicketVisualStyle(
      topAccentColor:
          isDark ? const Color(0xFF52525B) : const Color(0xFF9CA3AF),
      badgeBg: isDark ? const Color(0xFF272A32) : const Color(0xFFFFF7ED),
      badgeText: isDark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
      badgeLabel: 'MENUNGGU',
      timerColor: isDark ? const Color(0xFFD1D5DB) : const Color(0xFF4B5563),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final cardBg = colorScheme.surface; // #181A1F dark / #FFFFFF light
    final stripBg =
        colorScheme.surfaceContainerHighest; // #20232A dark / #F9FAFB light
    final borderColor = colorScheme.outline; // #2A2D35 dark / #E5E7EB light
    final textPrimary = colorScheme.onSurface; // #F9FAFB dark / #111827 light
    final textSecondary =
        colorScheme.onSurfaceVariant; // #9CA3AF dark / #6B7280 light
    final footerBg = isDark ? const Color(0xFF14161A) : const Color(0xFFF9FAFB);
    final noteBg = isDark ? const Color(0xFF20232A) : const Color(0xFFF3F4F6);

    final style = _resolveStyle(isDark);
    final isCooking = ticket.isCooking;
    final allReady = ticket.allItemsCompleted;

    // Tombol aksi bawah: Oranye #F97316 untuk MULAI MASAK,
    // Abu-abu gelap / Hijau kalem (tidak menyilaukan) untuk SELESAI.
    final Color buttonBg;
    final Color buttonFg;
    final BorderSide buttonBorder;
    if (allReady) {
      buttonBg = const Color(0xFF166534);
      buttonFg = const Color(0xFFF0FDF4);
      buttonBorder = BorderSide.none;
    } else if (isCooking) {
      buttonBg = isDark ? const Color(0xFF272A32) : const Color(0xFF1F2937);
      buttonFg = const Color(0xFFF9FAFB);
      buttonBorder = isDark
          ? const BorderSide(color: Color(0xFF3F4450))
          : BorderSide.none;
    } else {
      buttonBg = _primaryOrange;
      buttonFg = Colors.white;
      buttonBorder = BorderSide.none;
    }

    final IconData buttonIcon = allReady
        ? Icons.done_all_rounded
        : (isCooking
            ? Icons.check_circle_outline_rounded
            : Icons.play_arrow_rounded);
    final String buttonLabel = allReady
        ? 'SELESAI (Semua Siap)'
        : (isCooking ? 'SELESAI' : 'MULAI MASAK');

    return Container(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: ticket.isOverdue
              ? (isDark ? const Color(0xFF7F1D1D) : const Color(0xFFFCA5A5))
              : borderColor,
          width: 1.0,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // 1. Garis aksen tipis 3px di tepi atas kartu
            Container(
              height: 3,
              color: style.topAccentColor,
            ),

            // 2. Strip atas minimalis (badge status kalem + timer real-time)
            Container(
              color: stripBg,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Row(
                children: <Widget>[
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: style.badgeBg,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        style.badgeLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: style.badgeText,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        Icons.schedule_rounded,
                        size: 13,
                        color: style.timerColor,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        ticket.formattedElapsed,
                        style: TextStyle(
                          color: style.timerColor,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            Divider(height: 1, thickness: 1, color: borderColor),

            // 3. Hierarki info order: nomor order, progres, meja & stasiun
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          ticket.orderCode,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${ticket.completedItemsCount}/${ticket.items.length} siap',
                        style: TextStyle(
                          color: allReady
                              ? const Color(0xFF22C55E)
                              : textSecondary,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    ticket.targetTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3.5,
                    ),
                    decoration: BoxDecoration(
                      color: stripBg,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: borderColor),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.restaurant_rounded,
                          size: 12,
                          color: _primaryOrange,
                        ),
                        const SizedBox(width: 5),
                        Flexible(
                          child: Text(
                            ticket.fullStationBadge,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            Divider(height: 1, thickness: 1, color: borderColor),

            // 4. Daftar item makanan (padding lega 12, tappable check-off)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: List<Widget>.generate(
                    ticket.items.length,
                    (int index) {
                      final item = ticket.items[index];
                      return Padding(
                        padding: EdgeInsets.only(
                          bottom: index == ticket.items.length - 1 ? 0 : 8,
                        ),
                        child: _TicketItemRow(
                          item: item,
                          isDark: isDark,
                          textPrimary: textPrimary,
                          textSecondary: textSecondary,
                          noteBg: noteBg,
                          borderColor: borderColor,
                          onTap: onToggleItemCompleted == null
                              ? null
                              : () => onToggleItemCompleted!(item),
                        ),
                      );
                    },
                  ), 
                ),
              ),
            ),

            // 5. Tombol aksi utama berukuran besar di bagian paling bawah (nyaman ditekan koki)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
              decoration: BoxDecoration(
                color: footerBg,
                border: Border(
                  top: BorderSide(color: borderColor),
                ),
              ),
              child: SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: isUpdating ? null : onAdvanceStatus,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: buttonBg,
                    foregroundColor: buttonFg,
                    disabledBackgroundColor: const Color(0xFF3F4450),
                    disabledForegroundColor: const Color(0xFF9CA3AF),
                    elevation: 0,
                    shadowColor: Colors.transparent,
                    minimumSize: const Size(double.infinity, 54),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                      side: buttonBorder,
                    ),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.5,
                    ),
                  ),
                  child: isUpdating
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Icon(
                              buttonIcon,
                              size: 22,
                              color: isCooking && !allReady
                                  ? const Color(0xFF22C55E)
                                  : buttonFg,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                buttonLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TicketItemRow extends StatelessWidget {
  const _TicketItemRow({
    required this.item,
    required this.isDark,
    required this.textPrimary,
    required this.textSecondary,
    required this.noteBg,
    required this.borderColor,
    this.onTap,
  });

  final KitchenTicketItem item;
  final bool isDark;
  final Color textPrimary;
  final Color textSecondary;
  final Color noteBg;
  final Color borderColor;
  final VoidCallback? onTap;

  static const Color _primaryOrange = Color(0xFFF97316);

  @override
  Widget build(BuildContext context) {
    final completed = item.isCompleted;
    const checkGreen = Color(0xFF22C55E);

    return Material(
      color: completed
          ? (isDark ? const Color(0xFF161D19) : const Color(0xFFF0FDF4))
          : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        key: ValueKey<String>('ticket_item_${item.id}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      completed
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 16,
                      color: completed
                          ? checkGreen
                          : textSecondary.withAlpha(150),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Opacity(
                    opacity: completed ? 0.55 : 1.0,
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 26),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF20232A)
                            : const Color(0xFFF3F4F6),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: borderColor),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${item.quantity}x',
                        style: TextStyle(
                          color: textPrimary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w800,
                          decoration:
                              completed ? TextDecoration.lineThrough : null,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Opacity(
                      opacity: completed ? 0.55 : 1.0,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 1),
                        child: Text(
                          item.name,
                          style: TextStyle(
                            color: textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            height: 1.25,
                            decoration:
                                completed ? TextDecoration.lineThrough : null,
                            decorationThickness: 1.6,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (item.hasNote) ...<Widget>[
                const SizedBox(height: 5),
                Opacity(
                  opacity: completed ? 0.5 : 1.0,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(9, 6, 8, 6),
                    decoration: BoxDecoration(
                      color: noteBg,
                      borderRadius: const BorderRadius.only(
                        topRight: Radius.circular(6),
                        bottomRight: Radius.circular(6),
                        topLeft: Radius.circular(2),
                        bottomLeft: Radius.circular(2),
                      ),
                      border: const Border(
                        left: BorderSide(color: _primaryOrange, width: 3),
                      ),
                    ),
                    child: Text(
                      item.note!.trim(),
                      style: TextStyle(
                        color: isDark
                            ? const Color(0xFFD1D5DB)
                            : const Color(0xFF374151),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        height: 1.28,
                        decoration:
                            completed ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _TicketVisualStyle {
  const _TicketVisualStyle({
    required this.topAccentColor,
    required this.badgeBg,
    required this.badgeText,
    required this.badgeLabel,
    required this.timerColor,
  });

  final Color topAccentColor;
  final Color badgeBg;
  final Color badgeText;
  final String badgeLabel;
  final Color timerColor;
}
