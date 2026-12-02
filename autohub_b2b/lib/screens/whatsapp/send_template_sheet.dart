import 'package:flutter/material.dart';
import 'package:autohub_b2b/core/theme.dart';
import 'package:autohub_b2b/services/api/api_user_message.dart';
import 'package:autohub_b2b/services/api/whatsapp_chat_api.dart';

/// Выбор одобренного шаблона, заполнение переменных и отправка.
/// Возвращает true, если сообщение ушло.
Future<bool?> showSendTemplateSheet(
  BuildContext context, {
  required WhatsAppChatApi api,
  required String phone,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _SendTemplateSheet(api: api, phone: phone),
  );
}

class _SendTemplateSheet extends StatefulWidget {
  const _SendTemplateSheet({required this.api, required this.phone});

  final WhatsAppChatApi api;
  final String phone;

  @override
  State<_SendTemplateSheet> createState() => _SendTemplateSheetState();
}

class _SendTemplateSheetState extends State<_SendTemplateSheet> {
  List<MetaTemplate>? _templates;
  MetaTemplate? _selected;
  final List<TextEditingController> _params = [];
  String? _error;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _params) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await widget.api.templates();
      if (!mounted) return;
      setState(() => _templates = all.where((t) => t.isApproved).toList());
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _templates = const [];
        _error = userFacingApiMessage(
          e,
          prefix: 'Не удалось загрузить шаблоны',
        );
      });
    }
  }

  void _select(MetaTemplate t) {
    for (final c in _params) {
      c.dispose();
    }
    _params
      ..clear()
      ..addAll(List.generate(t.placeholders, (_) => TextEditingController()));
    setState(() => _selected = t);
  }

  Future<void> _send() async {
    final t = _selected;
    if (t == null || _sending) return;
    final values = _params.map((c) => c.text.trim()).toList();
    if (values.any((v) => v.isEmpty)) {
      setState(() => _error = 'Заполните все переменные');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.api.sendTemplate(widget.phone, t, values);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = userFacingApiMessage(e, prefix: 'Не отправлено'));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = _templates;
    final selected = _selected;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        0,
        16,
        16 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Отправить шаблон',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Шаблоном можно написать покупателю первым или спустя 24 часа. '
              'Meta берёт плату за такие сообщения.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 12),
            if (templates == null)
              const Center(child: CircularProgressIndicator())
            else if (templates.isEmpty)
              Text(
                'Нет одобренных шаблонов. Создайте шаблон в разделе '
                'WhatsApp → Шаблоны и дождитесь одобрения Meta.',
                style: TextStyle(color: AppTheme.textSecondary),
              )
            else
              DropdownButtonFormField<MetaTemplate>(
                initialValue: selected,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Шаблон'),
                items: templates
                    .map(
                      (t) => DropdownMenuItem(
                        value: t,
                        child: Text(
                          '${t.name} · ${t.language}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (t) => t == null ? null : _select(t),
              ),
            if (selected != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.successSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  selected.render(
                    _params
                        .map((c) => c.text.trim())
                        .toList()
                        .asMap()
                        .entries
                        .map(
                          (e) => e.value.isEmpty ? '{{${e.key + 1}}}' : e.value,
                        )
                        .toList(),
                  ),
                ),
              ),
              for (var i = 0; i < _params.length; i++) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _params[i],
                  decoration: InputDecoration(
                    labelText: 'Значение {{${i + 1}}}',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: AppTheme.errorColor)),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: selected == null || _sending ? null : _send,
              icon: const Icon(Icons.send),
              label: const Text('Отправить'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
