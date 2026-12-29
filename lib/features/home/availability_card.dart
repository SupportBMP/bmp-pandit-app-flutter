import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/api/api.dart';
import '../../core/i18n/i18n.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text.dart';
import '../../core/utils/json.dart';
import '../../core/widgets/toast.dart';
import '../../core/widgets/ui.dart';

/// BMP-60: "Are you coming?" for the next booking the Pandit has not
/// confirmed yet. Shown at the top of home until answered; a push with
/// `type: availability_check` bumps [refresh] so an open home reloads it.
class AvailabilityCheck {
  AvailabilityCheck._();
  static final refresh = ValueNotifier<int>(0);
}

const _reasons = <(String, String)>[
  ('UNWELL', 'availability_reason_unwell'),
  ('TRAVEL', 'availability_reason_travel'),
  ('DOUBLE_BOOKED', 'availability_reason_double_booked'),
  ('OTHER', 'availability_reason_other'),
];

class AvailabilityCard extends StatefulWidget {
  const AvailabilityCard({super.key, required this.refreshTick});

  /// Home's pull-to-refresh counter.
  final int refreshTick;

  @override
  State<AvailabilityCard> createState() => _AvailabilityCardState();
}

class _AvailabilityCardState extends State<AvailabilityCard> {
  List<Json> _pending = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    AvailabilityCheck.refresh.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant AvailabilityCard old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  @override
  void dispose() {
    AvailabilityCheck.refresh.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = obj(await Api.getPendingAvailability());
      if (mounted) setState(() => _pending = boolOf(r['success']) ? objList(r['data']) : []);
    } catch (_) {
      // Keep what is shown; the next refresh tries again.
    }
  }

  Future<void> _answer(Json item, String answer, {String? reason, String? note}) async {
    setState(() => _saving = true);
    try {
      await Api.respondAvailability({
        'orderId': str(item['orderId']),
        'answer': answer,
        'reason': ?reason,
        if (note != null && note.isNotEmpty) 'note': note,
      });
      Toast.success(t(answer == 'YES' ? 'availability_thanks' : 'availability_problem_sent'));
      if (mounted) setState(() => _pending.removeWhere((p) => str(p['orderId']) == str(item['orderId'])));
    } on DioException catch (e) {
      final data = e.response?.data;
      Toast.error(data is Map && data['message'] is String ? data['message'] as String : t('availability_error'));
      // 404/409: the booking no longer needs an answer.
      if (e.response?.statusCode == 404 || e.response?.statusCode == 409) await _load();
    } catch (_) {
      Toast.error(t('availability_error'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _problem(Json item) async {
    final picked = await showAppSheet<(String, String)>(
      context,
      title: t('availability_reason_title'),
      builder: (ctx) => _ReasonSheet(onDone: (v) => Navigator.pop(ctx, v)),
    );
    if (picked != null) await _answer(item, 'PROBLEM', reason: picked.$1, note: picked.$2);
  }

  @override
  Widget build(BuildContext context) {
    if (_pending.isEmpty) return const SizedBox.shrink();
    final item = _pending.first;
    final when = [str(item['bookingDate']), str(item['timeSlot'])].where((s) => s.isNotEmpty).join(', ');
    final area = str(item['area']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AppCard(
        color: AppColors.cream,
        borderColor: AppColors.saffronLight,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.calendarCheck, color: AppColors.bluntRed, size: 22),
                const SizedBox(width: 8),
                Expanded(child: Text(t('availability_title'), style: AppText.body(size: 17, weight: FontWeight.w700))),
              ],
            ),
            const SizedBox(height: 10),
            Text(str(item['poojaTitle']), style: AppText.body(size: 16, weight: FontWeight.w600)),
            const SizedBox(height: 4),
            if (when.isNotEmpty) Text(when, style: AppText.body(size: 14, color: AppColors.mutedForeground)),
            if (area.isNotEmpty) Text(area, style: AppText.body(size: 14, color: AppColors.mutedForeground)),
            const SizedBox(height: 14),
            AppButton(
              label: t('availability_yes'),
              icon: LucideIcons.check,
              kind: BtnKind.success,
              loading: _saving,
              onPressed: _saving ? null : () => _answer(item, 'YES'),
            ),
            const SizedBox(height: 8),
            AppButton(
              label: t('availability_problem'),
              kind: BtnKind.outline,
              onPressed: _saving ? null : () => _problem(item),
            ),
            if (_pending.length > 1) ...[
              const SizedBox(height: 8),
              Text(
                t('availability_more').replaceAll('{{count}}', '${_pending.length - 1}'),
                textAlign: TextAlign.center,
                style: AppText.body(size: 12, color: AppColors.mutedForeground),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReasonSheet extends StatefulWidget {
  const _ReasonSheet({required this.onDone});
  final void Function((String, String)) onDone;

  @override
  State<_ReasonSheet> createState() => _ReasonSheetState();
}

class _ReasonSheetState extends State<_ReasonSheet> {
  String? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (value, key) in _reasons)
              SelectChip(label: t(key), selected: _reason == value, onTap: () => setState(() => _reason = value)),
          ],
        ),
        const SizedBox(height: 16),
        AppTextField(controller: _note, hint: t('availability_note_hint'), maxLines: 3),
        const SizedBox(height: 16),
        AppButton(
          label: t('availability_send'),
          kind: BtnKind.danger,
          onPressed: _reason == null ? null : () => widget.onDone((_reason!, _note.text.trim())),
        ),
      ],
    ),
  );
}
