import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/l10n/keep_words.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/platform_utils.dart';
import 'feedback_service.dart';

/// 쓰면서 느낀 점을 개발자에게 보내는 화면.
class FeedbackPage extends StatefulWidget {
  final FeedbackService? service;
  final Future<bool> Function(Uri url)? openUrl;

  const FeedbackPage({super.key, this.service, this.openUrl});

  @override
  State<FeedbackPage> createState() => _FeedbackPageState();
}

class _FeedbackPageState extends State<FeedbackPage> {
  static const _kinds = [
    (FeedbackKind.trouble, Icons.sentiment_dissatisfied_outlined),
    (FeedbackKind.bug, Icons.build_outlined),
    (FeedbackKind.idea, Icons.lightbulb_outline_rounded),
    (FeedbackKind.praise, Icons.favorite_border_rounded),
  ];

  late final _service = widget.service ?? FeedbackService();
  final _message = TextEditingController();
  final _contact = TextEditingController();
  FeedbackKind _kind = FeedbackKind.trouble;
  bool _includesDevice = true;
  bool _sending = false;

  @override
  void dispose() {
    _message.dispose();
    _contact.dispose();
    super.dispose();
  }

  String _label(FeedbackKind kind) => S.get('feedback.kind_${kind.name}');

  Future<void> _send() async {
    hapticLight();
    final draft = FeedbackDraft(
      kind: _kind,
      message: _message.text.trim(),
      contact: _contact.text.trim(),
      device: _includesDevice ? FeedbackService.deviceSummary() : null,
    );
    setState(() => _sending = true);
    final bool done;
    if (_service.sendsInApp) {
      done = await _service.send(draft);
    } else {
      final url = _service.issueUrl(draft, _label(_kind));
      done = await (widget.openUrl ?? _openOutside)(url);
    }
    if (!mounted) return;
    setState(() => _sending = false);
    // GitHub으로 옮겨 갔을 때는 아직 올린 것이 아니라서 받았다고 말하지 않는다.
    if (done && !_service.sendsInApp) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(S.get(done ? 'feedback.sent' : 'feedback.failed')),
      behavior: SnackBarBehavior.floating,
    ));
    if (done) context.pop();
  }

  static Future<bool> _openOutside(Uri url) async {
    try {
      return await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final inApp = _service.sendsInApp;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(backIcon(), semanticLabel: S.get('editor.go_back')),
          onPressed: context.pop,
        ),
        title: Text(S.get('settings.feedback')),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Text(S.get('feedback.question'), style: _heading),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (kind, icon) in _kinds) _kindButton(kind, icon),
              ],
            ),
            const SizedBox(height: 24),
            Text(S.get('feedback.message'), style: _heading),
            const SizedBox(height: 10),
            TextField(
              key: const ValueKey('feedback-message'),
              controller: _message,
              minLines: 5,
              maxLines: 10,
              maxLength: FeedbackService.maxLength,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: S.get('feedback.message_hint'),
                hintMaxLines: 3,
              ),
            ),
            if (inApp) ...[
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('feedback-contact'),
                controller: _contact,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration:
                    InputDecoration(labelText: S.get('feedback.contact')),
              ),
            ],
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(S.get('feedback.device')),
              subtitle: Text(FeedbackService.deviceSummary(),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              activeTrackColor: AppColors.oceanFoam,
              value: _includesDevice,
              onChanged: (value) => setState(() => _includesDevice = value),
            ),
            const SizedBox(height: 12),
            ListenableBuilder(
              listenable: _message,
              builder: (_, __) => FilledButton(
                key: const ValueKey('feedback-send'),
                onPressed:
                    _sending || _message.text.trim().isEmpty ? null : _send,
                child: Text(S.get(_sending
                    ? 'feedback.sending'
                    : inApp
                        ? 'feedback.send'
                        : 'feedback.open_github')),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              keepWords(S.get(
                  inApp ? 'feedback.private_note' : 'feedback.github_note')),
              style: const TextStyle(
                fontSize: 15,
                height: 1.4,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  static const _heading = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w800,
    color: AppColors.textPrimary,
  );

  Widget _kindButton(FeedbackKind kind, IconData icon) {
    final selected = kind == _kind;
    return ChoiceChip(
      key: ValueKey('feedback-${kind.name}'),
      avatar: Icon(icon,
          size: 20,
          color: selected ? AppColors.cloudWhite : AppColors.textPrimary),
      label: Text(_label(kind)),
      showCheckmark: false,
      selected: selected,
      selectedColor: AppColors.oceanFoam,
      backgroundColor: AppColors.mintSoft,
      side: BorderSide.none,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      labelStyle: TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        color: selected ? AppColors.cloudWhite : AppColors.textPrimary,
      ),
      onSelected: (_) {
        hapticLight();
        setState(() => _kind = kind);
      },
    );
  }
}
