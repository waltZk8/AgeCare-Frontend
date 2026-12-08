import 'package:dio/dio.dart';
import '../../auth/domain/session_user.dart';
import '../../../core/domain/enums.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';

class ChatMessage {
  final String id, author, text;
  final RoleType role;
  final DateTime createdAt;
  final bool isMine;
  final String? attachmentKind;
  final bool canViewAttachment;
  final bool isAssistant;
  const ChatMessage(
      {required this.id,
      required this.author,
      required this.text,
      required this.role,
      required this.createdAt,
      required this.isMine,
      this.attachmentKind,
      this.canViewAttachment = false,
      this.isAssistant = false});

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    final attachment = json['attachment'] as Map<String, dynamic>?;
    final timestamp = json['created_at'] as String;
    // SQLite de QA devuelve fechas sin zona; PostgreSQL devuelve UTC explícito.
    final normalized = RegExp(r'(Z|[+-]\d\d:\d\d)$').hasMatch(timestamp)
        ? timestamp
        : '${timestamp}Z';
    return ChatMessage(
        id: json['message_id'] as String,
        author: json['author'] as String,
        text: json['text'] as String,
        role: RoleType.fromApi(json['author_role'] as String),
        createdAt: DateTime.parse(normalized).toLocal(),
        isMine: json['is_mine'] == true,
        attachmentKind: attachment?['kind'] as String?,
        canViewAttachment: attachment?['can_view'] == true,
        isAssistant: json['is_assistant'] == true);
  }
  String get authorLabel => isAssistant
      ? '$author · respuesta automática'
      : '$author · ${role.label}';
}

class ChatPage {
  final List<ChatMessage> messages;
  final bool canSend;
  const ChatPage(this.messages, {required this.canSend});
}

class CircleMember {
  final String name;
  final RoleType role;
  final bool isOwner;

  /// Solo llega si quien consulta puede sacar a esta persona.
  final String? memberId;
  CircleMember.fromJson(Map<String, dynamic> json)
      : name = json['full_name'] as String,
        role = RoleType.fromApi(json['role'] as String),
        isOwner = json['is_owner'] == true,
        memberId = json['member_id'] as String?;
}

abstract interface class ChatRepository {
  Future<ChatPage> load(String patientId, int page, CancelToken cancel);
  Future<void> send(
      String patientId, String text, String clientId, CancelToken cancel);
  Future<List<CircleMember>> members(String patientId, CancelToken cancel);
}

class ApiChatRepository implements ChatRepository {
  final ApiClient api;
  ApiChatRepository(this.api);
  @override
  Future<ChatPage> load(String patientId, int page, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.get<Map<String, dynamic>>(
            '/patients/$patientId/messages',
            queryParameters: {'page': page, 'page_size': 30},
            cancelToken: cancel);
        final data = r.data!;
        return ChatPage(
            (data['items'] as List)
                .map((m) => ChatMessage.fromJson(m as Map<String, dynamic>))
                .toList(),
            canSend: data['can_send'] == true);
      });
  @override
  Future<void> send(
          String patientId, String text, String clientId, CancelToken cancel) =>
      guardApiCall(() async {
        await api.dio.post('/patients/$patientId/messages',
            data: {'text': text, 'client_id': clientId}, cancelToken: cancel);
      });
  @override
  Future<List<CircleMember>> members(String patientId, CancelToken cancel) =>
      guardApiCall(() async {
        final r = await api.dio.get<Map<String, dynamic>>(
            '/patients/$patientId/members',
            cancelToken: cancel);
        return (r.data!['items'] as List)
            .map((m) => CircleMember.fromJson(m as Map<String, dynamic>))
            .toList();
      });
}
