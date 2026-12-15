import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gentech_workspace/core/models/gen_error.dart';
import 'package:gentech_workspace/core/models/gen_error_mapper.dart';
import 'package:gentech_workspace/core/network/network_diagnostics.dart';

void main() {
  test('DNS failure maps to safe host and survives history reload', () {
    final request = RequestOptions(path: 'https://polza.ai/api/v1/media');
    final error = DioException(
      requestOptions: request,
      type: DioExceptionType.connectionError,
      error: const SocketException("Failed host lookup: 'polza.ai'"),
    );
    final mapped = GenErrorMapper.fromException(error);
    expect(mapped, isA<DnsError>());
    expect(mapped.code, 'dns');
    expect(GenErrorMapper.detailsOf(mapped), 'polza.ai');
    final restored = GenErrorMapper.fromCode(mapped.code,
        details: GenErrorMapper.detailsOf(mapped));
    expect(restored, isA<DnsError>());
    expect(restored.message, contains('polza.ai'));
  });

  test('ordinary connection failure is not DNS', () {
    final mapped = GenErrorMapper.fromException(DioException(
      requestOptions: RequestOptions(path: 'https://polza.ai/api/v1/media'),
      type: DioExceptionType.connectionError,
      error: const SocketException('Connection refused'),
    ));
    expect(mapped, isA<NetworkError>());
    expect(mapped.code, 'network');
  });

  test('uncertain paid request preserves warning and job ID', () {
    final restored = GenErrorMapper.fromCode('image_uncertain', details: 'ID задачи: job-1');
    expect(restored, isA<ImageRequestUncertainError>());
    expect(restored.message, contains('списать средства'));
    expect(restored.message, contains('job-1'));
  });

  test('diagnostics rejects URLs containing credentials or paths', () async {
    expect(NetworkDiagnostics.validHost('polza.ai'), isTrue);
    expect(NetworkDiagnostics.validHost('https://key@polza.ai/api'), isFalse);
    expect(NetworkDiagnostics.safeHost('key@polza.ai'), isEmpty);
    expect(await NetworkDiagnostics.check('https://key@polza.ai/api'),
        contains('Не удалось определить адрес'));
  });
}
