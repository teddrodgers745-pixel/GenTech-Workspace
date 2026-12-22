import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../app_state.dart';
import '../access/workspace_access.dart';
import '../../models.dart';
import '../models/gen_error.dart';
import '../models/gen_error_mapper.dart';
import '../models/message_part.dart';
import '../utils/currency_format.dart';
import 'active_jobs_store.dart';
import 'async_job_executor.dart';
import 'generation_event.dart';
import 'generation_executor.dart';
import 'generation_request.dart';

final mediaJobs = ChatMediaJobs(store);

/// Jobs outlive the chat route. Each stream owns exactly one reply and executor.
class ChatMediaJobs extends ChangeNotifier {
  final ChatStore _store;
  final _running = <Chat, GenerationExecutor>{};
  final _imageStatus = <Chat, String>{};
  bool _restored = false;
  ChatMediaJobs(this._store);

  bool busy(Chat? chat) => _running.containsKey(chat);
  String? imageStatus(Chat? chat) => _imageStatus[chat];
  void cancel(Chat? chat) => _running[chat]?.cancel();

  Future<void> restoreOnce() async {
    if (_restored) return;
    _restored = true;
    final records = await ActiveJobsStore.instance.loadAll();
    for (final record in records) {
      final executor = AsyncJobExecutor();
      Chat? owner;
      ChatMessage? reply;
      for (final chat in _store.chats) {
        for (final m in chat.messages) {
          if (m.parts
              .whereType<PendingPart>()
              .any((p) => p.jobId == record.jobId)) {
            owner = chat;
            reply = m;
            break;
          }
        }
        if (owner != null) break;
      }
      if (owner != null && reply != null && !busy(owner)) {
        unawaited(_consume(owner, reply, executor, executor.resume(record),
            video: true));
      } else {
        // Legacy tasks without a saved chat still populate the gallery.
        unawaited(
            executor.resume(record).drain<void>().catchError((Object _) {}));
      }
    }
  }

  Future<void> start(
      Chat chat, GenerationExecutor executor, GenerationRequest request,
      {required bool video}) async {
    if (busy(chat) || !_store.chats.contains(chat)) return;
    final reply = ChatMessage(id: newId(), role: 'assistant');
    if (video) {
      reply.parts.add(const PendingPart(name: 'Генерация видео'));
    } else {
      _imageStatus[chat] = 'Отправляем запрос на генерацию…';
    }
    chat.messages.add(reply);
    await _consume(chat, reply, executor, executor.run(request),
        video: video, estimatedUsd: request.estimatedUsd);
  }

  Future<void> _consume(Chat chat, ChatMessage reply,
      GenerationExecutor executor, Stream<GenerationEvent> events,
      {required bool video, double? estimatedUsd}) async {
    _running[chat] = executor;
    _store.touch(chat);
    GenError? error;
    bool cancelled = false;
    double? rub = estimatedUsd == null
        ? null
        : estimatedUsd * CurrencyFormat.rubRates['USD']!;
    try {
      await for (final event in events) {
        if (event is GenerationDelta) {
          reply.content += event.content;
          rub = event.costRub ?? rub;
        } else if (event is GenProgress) {
          if (video) {
            final old = reply.parts.whereType<PendingPart>().firstOrNull;
            if (old == null) continue;
            reply.parts[reply.parts.indexOf(old)] = PendingPart(
                name: old.name, jobId: event.jobId, progress: event.percent);
            if (old.jobId != event.jobId && event.jobId.isNotEmpty) {
              // A temporary persistence failure must not stop paid job polling.
              try {
                await _store.save();
              } catch (_) {
                // Retry with the final response.
              }
            }
          } else {
            _imageStatus[chat] = 'Ожидаем изображение от провайдера…';
          }
        } else if (event is GenCompleted) {
          rub = event.costRub ?? rub;
          reply.parts
            ..clear()
            ..add(event.localPath.isNotEmpty
                ? VideoPart.fromPath(event.localPath)
                : VideoPart.fromUrl(event.remoteUrl));
        } else if (event is GenerationFailure) {
          cancelled = event.error.message.contains('отменена');
          if (!cancelled) error = event.error;
        }
        if (chat == _store.current) notifyListeners();
      }
    } catch (e) {
      error = GenErrorMapper.fromException(e);
    } finally {
      _running.remove(chat);
      _imageStatus.remove(chat);
    }
    if (!_store.chats.contains(chat)) return;
    if (cancelled) {
      chat.messages.remove(reply);
    } else {
      if (reply.content.isEmpty && !reply.parts.any((p) => p is VideoPart)) {
        error ??= video
            ? const UnknownGenError(details: 'Видео не получено.')
            : const ImageRequestUncertainError();
      }
      if (error != null) {
        reply.parts.clear();
        reply
          ..errorCode = error.code
          ..errorText = GenErrorMapper.detailsOf(error);
      } else {
        await workspaceAccess.noteSuccess();
      }
      if (error == null && rub != null) {
        reply.parts
            .add(TextPart('', cost: MessageCost(cost: rub, currency: 'RUB')));
        chat.totalCost += rub;
      }
    }
    _store.touch(chat);
    await _store.save();
  }
}
