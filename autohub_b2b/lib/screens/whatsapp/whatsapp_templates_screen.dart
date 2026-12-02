import 'package:flutter/material.dart';
import 'package:autohub_b2b/core/theme.dart';
import 'package:autohub_b2b/services/api/api_client.dart';
import 'package:autohub_b2b/services/api/api_user_message.dart';
import 'package:autohub_b2b/services/api/whatsapp_chat_api.dart';

/// Шаблоны сообщений WhatsApp в аккаунте магазина (Meta). Создание и статусы модерации.
class WhatsAppTemplatesScreen extends StatefulWidget {
  const WhatsAppTemplatesScreen({super.key, required this.isOwner});

  final bool isOwner;

  @override
  State<WhatsAppTemplatesScreen> createState() =>
      _WhatsAppTemplatesScreenState();
}

class _WhatsAppTemplatesScreenState extends State<WhatsAppTemplatesScreen> {
  final _api = WhatsAppChatApi(ApiClient(), WhatsAppChannel.meta);
  List<MetaTemplate>? _templates;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await _api.templates();
      if (!mounted) return;
      setState(() {
        _templates = list;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _templates ??= const [];
        _error = userFacingApiMessage(
          e,
          prefix: 'Не удалось загрузить шаблоны',
        );
      });
    }
  }

  Future<void> _create() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => _CreateTemplateScreen(api: _api)),
    );
    if (created == true) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Шаблон отправлен на проверку в Meta'),
          backgroundColor: AppTheme.successColor,
        ),
      );
    }
  }

  Future<void> _delete(MetaTemplate t) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Удалить шаблон «${t.name}»?'),
        content: const Text(
          'Шаблон удалится из аккаунта WhatsApp во всех языках.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppTheme.errorColor),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _api.deleteTemplate(t.name);
      await _load();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(userFacingApiMessage(e, prefix: 'Не удалось удалить')),
          backgroundColor: AppTheme.errorColor,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = _templates;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Шаблоны WhatsApp'),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        icon: const Icon(Icons.add),
        label: const Text('Создать шаблон'),
      ),
      body: templates == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                children: [
                  Text(
                    'Шаблоном можно написать покупателю первым или спустя 24 часа '
                    'после его сообщения. Каждый шаблон проверяет Meta: обычно от '
                    'нескольких минут до суток.',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      height: 1.4,
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      style: const TextStyle(color: AppTheme.errorColor),
                    ),
                  ],
                  const SizedBox(height: 12),
                  if (templates.isEmpty && _error == null)
                    Padding(
                      padding: const EdgeInsets.only(top: 32),
                      child: Text(
                        'Шаблонов пока нет.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppTheme.textSecondary),
                      ),
                    ),
                  for (final t in templates)
                    Card(
                      child: ListTile(
                        title: Text(t.name),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              t.body,
                              maxLines: 4,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                _StatusChip(status: t.status),
                                _chip(_categoryLabel(t.category)),
                                _chip(t.language),
                              ],
                            ),
                            if ((t.rejectedReason ?? '').isNotEmpty &&
                                t.rejectedReason != 'NONE') ...[
                              const SizedBox(height: 6),
                              Text(
                                'Причина отказа: ${t.rejectedReason}',
                                style: const TextStyle(
                                  color: AppTheme.errorColor,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ],
                        ),
                        isThreeLine: true,
                        trailing: widget.isOwner
                            ? IconButton(
                                tooltip: 'Удалить',
                                icon: const Icon(Icons.delete_outline),
                                onPressed: () => _delete(t),
                              )
                            : null,
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  static String _categoryLabel(String c) => switch (c) {
    'UTILITY' => 'Служебный',
    'MARKETING' => 'Маркетинг',
    'AUTHENTICATION' => 'Аутентификация',
    _ => c,
  };

  Widget _chip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      border: Border.all(color: AppTheme.borderColor),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(label, style: const TextStyle(fontSize: 12)),
  );
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final (label, color, icon) = switch (status) {
      'APPROVED' => ('Одобрен', AppTheme.successColor, Icons.check_circle),
      'PENDING' => ('На проверке', AppTheme.warningColor, Icons.schedule),
      'REJECTED' => ('Отклонён', AppTheme.errorColor, Icons.cancel),
      _ => (status, AppTheme.textSecondary, Icons.info_outline),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Форма нового шаблона: имя, категория, язык, текст с {{1}} и примеры значений.
class _CreateTemplateScreen extends StatefulWidget {
  const _CreateTemplateScreen({required this.api});

  final WhatsAppChatApi api;

  @override
  State<_CreateTemplateScreen> createState() => _CreateTemplateScreenState();
}

class _CreateTemplateScreenState extends State<_CreateTemplateScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _body = TextEditingController(
    text: 'Здравствуйте! Ваш заказ {{1}} готов. Забрать можно до {{2}}.',
  );
  final List<TextEditingController> _examples = [];
  String _category = 'UTILITY';
  String _language = 'ru';
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _syncExamples();
    _body.addListener(_syncExamples);
  }

  @override
  void dispose() {
    _name.dispose();
    _body.dispose();
    for (final c in _examples) {
      c.dispose();
    }
    super.dispose();
  }

  int get _placeholderCount {
    final nums = RegExp(
      r'\{\{\s*(\d+)\s*\}\}',
    ).allMatches(_body.text).map((m) => int.parse(m.group(1)!)).toSet();
    return nums.length;
  }

  void _syncExamples() {
    final n = _placeholderCount;
    if (n == _examples.length) return;
    setState(() {
      while (_examples.length < n) {
        _examples.add(TextEditingController());
      }
      while (_examples.length > n) {
        _examples.removeLast().dispose();
      }
    });
  }

  void _addVariable() {
    final next = _placeholderCount + 1;
    final sel = _body.selection;
    final insert = '{{$next}}';
    final text = _body.text;
    final pos = sel.isValid ? sel.start : text.length;
    _body.value = TextEditingValue(
      text: text.replaceRange(pos, sel.isValid ? sel.end : pos, insert),
      selection: TextSelection.collapsed(offset: pos + insert.length),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.createTemplate(
        name: _name.text.trim(),
        category: _category,
        language: _language,
        body: _body.text.trim(),
        examples: _examples.map((c) => c.text.trim()).toList(),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(
        () =>
            _error = userFacingApiMessage(e, prefix: 'Meta не приняла шаблон'),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новый шаблон')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Название',
                hintText: 'order_ready',
                helperText: 'Латиница в нижнем регистре, цифры и _',
              ),
              validator: (v) =>
                  RegExp(r'^[a-z0-9_]{1,512}$').hasMatch(v?.trim() ?? '')
                  ? null
                  : 'Только a–z, 0–9 и _',
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _category,
              decoration: const InputDecoration(labelText: 'Категория'),
              items: const [
                DropdownMenuItem(
                  value: 'UTILITY',
                  child: Text('Служебный (заказ, запись, напоминание)'),
                ),
                DropdownMenuItem(
                  value: 'MARKETING',
                  child: Text('Маркетинг (акции, новости)'),
                ),
              ],
              onChanged: (v) => setState(() => _category = v ?? 'UTILITY'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _language,
              decoration: const InputDecoration(labelText: 'Язык'),
              items: const [
                DropdownMenuItem(value: 'ru', child: Text('Русский')),
                DropdownMenuItem(value: 'kk', child: Text('Қазақша')),
                DropdownMenuItem(value: 'en_US', child: Text('English (US)')),
              ],
              onChanged: (v) => setState(() => _language = v ?? 'ru'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _body,
              minLines: 3,
              maxLines: 8,
              maxLength: 1024,
              decoration: const InputDecoration(
                labelText: 'Текст сообщения',
                helperText: 'Переменные: {{1}}, {{2}}… по порядку',
                alignLabelWithHint: true,
              ),
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'Введите текст' : null,
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: _addVariable,
                icon: const Icon(Icons.add),
                label: const Text('Добавить переменную'),
              ),
            ),
            for (var i = 0; i < _examples.length; i++) ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _examples[i],
                decoration: InputDecoration(
                  labelText: 'Пример для {{${i + 1}}}',
                  helperText: i == 0
                      ? 'Meta требует примеры для проверки'
                      : null,
                ),
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Нужен пример' : null,
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: AppTheme.errorColor)),
            ],
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send),
              label: const Text('Отправить на проверку в Meta'),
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
