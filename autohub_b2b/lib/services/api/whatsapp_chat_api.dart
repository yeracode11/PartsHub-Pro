import 'package:autohub_b2b/services/api/api_client.dart';
import 'package:autohub_b2b/services/api/whatsapp_web_service.dart';

/// Откуда идут чаты: официальный WhatsApp Cloud API (Meta) или номер магазина по QR.
enum WhatsAppChannel {
  meta('/api/whatsapp/meta'),
  web('/api/whatsapp/web');

  const WhatsAppChannel(this.basePath);

  final String basePath;
}

/// Шаблон сообщения в WhatsApp Business аккаунте (модерируется Meta).
class MetaTemplate {
  MetaTemplate({
    required this.name,
    required this.status,
    required this.category,
    required this.language,
    required this.body,
    required this.placeholders,
    this.rejectedReason,
  });

  final String name;

  /// APPROVED, PENDING, REJECTED, PAUSED, DISABLED…
  final String status;
  final String category;
  final String language;
  final String body;
  final int placeholders;
  final String? rejectedReason;

  bool get isApproved => status == 'APPROVED';

  /// Текст с подставленными значениями {{1}}, {{2}}…
  String render(List<String> params) {
    var text = body;
    for (var i = 0; i < params.length; i++) {
      text = text.replaceAll(RegExp('\\{\\{\\s*${i + 1}\\s*\\}\\}'), params[i]);
    }
    return text;
  }

  factory MetaTemplate.fromJson(Map<String, dynamic> json) {
    return MetaTemplate(
      name: (json['name'] as String?) ?? '',
      status: (json['status'] as String?) ?? '',
      category: (json['category'] as String?) ?? '',
      language: (json['language'] as String?) ?? '',
      body: (json['body'] as String?) ?? '',
      placeholders: (json['placeholders'] as num?)?.toInt() ?? 0,
      rejectedReason: json['rejectedReason'] as String?,
    );
  }
}

/// Чаты, отправка и шаблоны. Магазин определяется сервером по JWT.
class WhatsAppChatApi {
  WhatsAppChatApi(this._api, this.channel);

  final ApiClient _api;
  final WhatsAppChannel channel;

  String get _base => channel.basePath;

  Future<List<WhatsAppChatSummary>> chats() async {
    final res = await _api.dio.get('$_base/chats');
    final data = res.data;
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => WhatsAppChatSummary.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<List<WhatsAppChatMessage>> messages(String phone) async {
    final res = await _api.dio.get(
      '$_base/chats/$phone/messages',
      queryParameters: {'limit': 100},
    );
    final data = res.data;
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => WhatsAppChatMessage.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> send(String phone, String text) async {
    await _api.dio.post('$_base/chats/$phone/send', data: {'text': text});
  }

  // ---- только официальный канал (Meta) ----

  Future<bool> isWindowOpen(String phone) async {
    final res = await _api.dio.get('$_base/chats/$phone/window');
    return (res.data as Map)['open'] == true;
  }

  Future<void> sendTemplate(
    String phone,
    MetaTemplate template,
    List<String> params,
  ) async {
    await _api.dio.post(
      '$_base/chats/$phone/send-template',
      data: {
        'name': template.name,
        'language': template.language,
        'params': params,
        'preview': template.render(params),
      },
    );
  }

  Future<List<MetaTemplate>> templates() async {
    final res = await _api.dio.get('$_base/templates');
    final data = res.data;
    if (data is! List) return const [];
    return data
        .whereType<Map>()
        .map((e) => MetaTemplate.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  Future<void> createTemplate({
    required String name,
    required String category,
    required String language,
    required String body,
    required List<String> examples,
  }) async {
    await _api.dio.post(
      '$_base/templates',
      data: {
        'name': name,
        'category': category,
        'language': language,
        'body': body,
        'examples': examples,
      },
    );
  }

  Future<void> deleteTemplate(String name) async {
    await _api.dio.delete('$_base/templates/$name');
  }
}
