import '../models.dart';
import 'models/message_part.dart';

/// Export visible conversation text only. Never serialize the chat object,
/// tool payloads, local paths, signed media links or provider diagnostics.
String exportChatText(Chat chat) {
  final out = StringBuffer()..writeln(chat.title);
  for (final m in chat.messages) {
    if (m.role != 'user' && m.role != 'assistant') continue;
    final text = m.content.replaceAll(
        RegExp(r'!\[изображение\]\(.+\)$', multiLine: true), '[Изображение]');
    out
      ..writeln()
      ..writeln(m.role == 'user' ? 'Вы' : 'Ассистент');
    if (text.isNotEmpty) out.writeln(text);
    if (m.parts.any((p) => p is VideoPart)) out.writeln('[Видео]');
    if (m.parts.any((p) => p is ImagePart)) out.writeln('[Изображение]');
    if (m.errorCode.isNotEmpty) out.writeln('[Ошибка генерации]');
  }
  return out.toString();
}
