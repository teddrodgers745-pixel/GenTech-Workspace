import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/core/models/message_part.dart';
import 'package:gentech_workspace/models.dart';
import 'package:gentech_workspace/services/chat_service.dart';

void main() {
  group('Text responses', () {
    late HttpServer server;
    late String body;
    int count = 0, status = 200;
    setUp(() async {
      count = 0;
      status = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        await r.drain<void>();
        count++;
        r.response.statusCode = status;
        r.response.headers.contentType =
            ContentType('text', 'event-stream', charset: 'utf-8');
        r.response.write(body);
        await r.response.close();
      });
    });
    tearDown(() async {
      await server.close(force: true);
    });
    Future<List<StreamChunk>> send({bool stream = true}) => ChatService()
        .sendMessage(
            baseUrl: 'http://127.0.0.1:${server.port}/routerai',
            apiKey: '',
            model: 'example',
            messages: [
              {'role': 'user', 'content': 'Test'}
            ],
            stream: stream,
            reasoningEffort: 'high')
        .toList();
    test('No silent parameter removal and no retry on HTTP 400', () async {
      body = '{"error":{"message":"Unknown parameter: reasoning_effort"}}';
      status = 400;
      await expectLater(send(), throwsA(isA<ChatServiceException>()));
      expect(count, 1);
    });
    test('No paid retry on empty response and report filter', () async {
      body = '{"choices":[{"message":{},"finish_reason":"content_filter"}]}';
      expect((await send(stream: false)).single.finishReason, 'content_filter');
      expect(count, 1);
      body = '{"choices":[]}';
      expect((await send(stream: false)).single.finishReason, 'empty');
      expect(count, 2);
    });
    test(
        'SSE length before final usage preserves text, model and token details',
        () async {
      body =
          'data: {"model":"returned","choices":[{"delta":{"content":"Часть"}}]}\n\n'
          'data: {"choices":[{"finish_reason":"length","delta":{}}]}\n\n'
          'data: {"choices":[],"usage":{"prompt_tokens":12,"completion_tokens":9,"completion_tokens_details":{"reasoning_tokens":5},"prompt_tokens_details":{"cached_tokens":3},"server_tool_use":{"web_search_requests":2},"cost_rub":0.0123}}\n\n'
          'data: [DONE]\n\n';
      final chunks = await send();
      final summary = chunks.singleWhere((c) => c.usage != null);
      expect(summary.finishReason, 'length');
      expect(summary.responseModel, 'returned');
      expect(chunks.map((c) => c.content).join(), 'Часть');
      final cost = MessageCost.sumInRub([summary.usage!], 'polza.ai')!;
      final msg = ChatMessage(
          id: 'a',
          role: 'assistant',
          content: 'Часть',
          finishReason: summary.finishReason!,
          responseModel: summary.responseModel!,
          requestedModel: 'requested',
          parts: [TextPart('', cost: cost)]);
      final restored = ChatMessage.fromJson(msg.toJson());
      expect(restored.truncated, isTrue);
      expect(restored.requestedModel, 'requested');
      expect(restored.responseModel, 'returned');
      final c = (restored.parts.single as TextPart).cost!;
      expect(c.reasoningTokens, 5);
      expect(c.cachedTokens, 3);
      expect(c.searches, 2);
      expect(c.totalTokens, 21);
      expect(c.cost, 0.0123);
    });
    test('Unexpected EOF or error event is not a successful finish', () async {
      body = 'data: {"choices":[{"delta":{"content":"Partial"}}]}\n\n';
      final partial = await send();
      expect(partial.map((c) => c.content).join(), 'Partial');
      expect(partial.any((c) => c.finishReason == 'interrupted'), isTrue);
      body = 'data: {"error":{"message":"failed"}}\n\n';
      expect((await send()).single.finishReason, 'error');
      expect(count, 2);
    });
  });
}
