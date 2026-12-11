import 'dart:convert';

import 'package:dio/dio.dart';

import '../../model_service/models/ai_endpoint_type.dart';
import '../../model_service/models/ai_provider_config.dart';

class LocalModelException implements Exception {
  const LocalModelException(
    this.message, {
    this.statusCode,
    this.retryable = false,
  });
  final String message;
  final int? statusCode;
  final bool retryable;
  @override
  String toString() => message;
}

/// No Bus interceptor, request logging, cookies or redirect credential forwarding.
class LocalModelClient {
  LocalModelClient({Dio? dio})
      : _dio = dio ??
            Dio(BaseOptions(connectTimeout: const Duration(seconds: 30)));
  final Dio _dio;

  Future<String> complete({
    required AiProviderConfig provider,
    required AiEndpointType protocol,
    required String model,
    required String apiKey,
    required String system,
    required List<Map<String, String>> messages,
    required CancelToken cancelToken,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const LocalModelException('请先在模型服务中填写 API Key');
    }
    final uri = Uri.tryParse(provider.baseUrl);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                ['localhost', '127.0.0.1', '::1'].contains(uri.host)))) {
      throw const LocalModelException('模型地址须使用 HTTPS；本机模型可使用 HTTP');
    }
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final headers = <String, dynamic>{...provider.customHeaders};
    late String url;
    late Map<String, dynamic> body;
    switch (protocol) {
      case AiEndpointType.openaiCompatible:
        final apiBase = Uri.parse(base).path.isEmpty ? '$base/v1' : base;
        url = '$apiBase/chat/completions';
        headers['Authorization'] = 'Bearer $apiKey';
        body = {
          'model': model,
          'messages': [
            {'role': 'system', 'content': system},
            ...messages
          ],
          'stream': false
        };
      case AiEndpointType.anthropicMessages:
        url = '${base.endsWith('/v1') ? base : '$base/v1'}/messages';
        headers['x-api-key'] = apiKey;
        headers['anthropic-version'] = '2023-06-01';
        body = {
          'model': model,
          'system': system,
          'max_tokens': 4096,
          'messages': messages
        };
      case AiEndpointType.googleGenerativeAi:
        url =
            '${base.endsWith('/v1beta') ? base : '$base/v1beta'}/models/${Uri.encodeComponent(model)}:generateContent';
        headers['x-goog-api-key'] = apiKey;
        body = {
          'systemInstruction': {
            'parts': [
              {'text': system}
            ]
          },
          'contents': [
            for (final m in messages)
              {
                'role': m['role'] == 'assistant' ? 'model' : 'user',
                'parts': [
                  {'text': m['content']}
                ],
              }
          ],
        };
      case AiEndpointType.custom:
        throw const LocalModelException('该服务商协议暂不支持本地聊天，请选择兼容服务商');
    }
    try {
      final response = await _dio.post<dynamic>(url,
          data: body,
          cancelToken: cancelToken,
          options: Options(
              headers: headers,
              followRedirects: false,
              sendTimeout: const Duration(seconds: 30),
              receiveTimeout: const Duration(minutes: 5),
              validateStatus: (status) =>
                  status != null && status >= 200 && status < 300));
      final data = response.data as Map<String, dynamic>;
      final String content;
      switch (protocol) {
        case AiEndpointType.openaiCompatible:
          content = data['choices'][0]['message']['content'] as String? ?? '';
        case AiEndpointType.anthropicMessages:
          content = (data['content'] as List)
              .where((p) => p['type'] == 'text')
              .map((p) => p['text'])
              .join('\n');
        case AiEndpointType.googleGenerativeAi:
          content = (data['candidates'][0]['content']['parts'] as List)
              .map((p) => p['text'] ?? '')
              .join('\n');
        case AiEndpointType.custom:
          content = '';
      }
      if (content.trim().isEmpty) {
        throw const LocalModelException(
          '模型未返回文本，请检查模型能力或重试',
          retryable: true,
        );
      }
      return content;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        throw const LocalModelException('已停止生成', retryable: false);
      }
      final status = e.response?.statusCode;
      final retryable =
          status == null || status == 408 || status == 429 || status >= 500;
      throw LocalModelException(
        status == null
            ? '模型连接失败或超时，请检查网络与模型地址'
            : '模型请求失败（HTTP $status），请检查密钥、模型和额度',
        statusCode: status,
        retryable: retryable,
      );
    } on LocalModelException {
      rethrow;
    } catch (_) {
      throw const LocalModelException('模型响应格式不兼容，请检查所选服务商和模型');
    }
  }

  Stream<String> completeStream({
    required AiProviderConfig provider,
    required AiEndpointType protocol,
    required String model,
    required String apiKey,
    required String system,
    required List<Map<String, String>> messages,
    required CancelToken cancelToken,
  }) async* {
    if (apiKey.trim().isEmpty) {
      throw const LocalModelException('请先在模型服务中填写 API Key');
    }
    final uri = Uri.tryParse(provider.baseUrl);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        (uri.scheme != 'https' &&
            !(uri.scheme == 'http' &&
                ['localhost', '127.0.0.1', '::1'].contains(uri.host)))) {
      throw const LocalModelException('模型地址须使用 HTTPS；本机模型可使用 HTTP');
    }
    final base = provider.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final headers = <String, dynamic>{
      ...provider.customHeaders,
      'Accept': 'text/event-stream',
    };
    late String url;
    late Map<String, dynamic> body;
    switch (protocol) {
      case AiEndpointType.openaiCompatible:
        final apiBase = Uri.parse(base).path.isEmpty ? '$base/v1' : base;
        url = '$apiBase/chat/completions';
        headers['Authorization'] = 'Bearer $apiKey';
        body = {
          'model': model,
          'messages': [
            {'role': 'system', 'content': system},
            ...messages
          ],
          'stream': true,
        };
      case AiEndpointType.anthropicMessages:
        url = '${base.endsWith('/v1') ? base : '$base/v1'}/messages';
        headers['x-api-key'] = apiKey;
        headers['anthropic-version'] = '2023-06-01';
        body = {
          'model': model,
          'system': system,
          'max_tokens': 4096,
          'messages': messages,
          'stream': true,
        };
      case AiEndpointType.googleGenerativeAi:
        url =
            '${base.endsWith('/v1beta') ? base : '$base/v1beta'}/models/${Uri.encodeComponent(model)}:streamGenerateContent?alt=sse';
        headers['x-goog-api-key'] = apiKey;
        body = {
          'systemInstruction': {
            'parts': [
              {'text': system}
            ]
          },
          'contents': [
            for (final m in messages)
              {
                'role': m['role'] == 'assistant' ? 'model' : 'user',
                'parts': [
                  {'text': m['content']}
                ],
              }
          ],
        };
      case AiEndpointType.custom:
        throw const LocalModelException('该服务商协议暂不支持本地聊天，请选择兼容服务商');
    }

    var emittedAny = false;
    try {
      final response = await _dio.post<ResponseBody>(
        url,
        data: body,
        cancelToken: cancelToken,
        options: Options(
          headers: headers,
          responseType: ResponseType.stream,
          followRedirects: false,
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(minutes: 5),
          validateStatus: (status) =>
              status != null && status >= 200 && status < 300,
        ),
      );
      final bodyStream = response.data?.stream;
      if (bodyStream == null) {
        throw const LocalModelException('模型未返回流式响应，请重试', retryable: true);
      }
      final lines = bodyStream
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await for (final rawLine in lines) {
        if (cancelToken.isCancelled) {
          throw const LocalModelException('已停止生成', retryable: false);
        }
        final line = rawLine.trim();
        if (line.isEmpty || line.startsWith(':') || !line.startsWith('data:')) {
          continue;
        }
        final payload = line.substring(5).trim();
        if (payload.isEmpty || payload == '[DONE]') continue;
        final Object? decoded;
        try {
          decoded = jsonDecode(payload);
        } catch (_) {
          continue;
        }
        if (decoded is! Map<String, dynamic>) continue;
        final delta = _extractStreamDelta(protocol, decoded);
        if (delta.isNotEmpty) {
          emittedAny = true;
          yield delta;
        }
      }
      if (!emittedAny) {
        throw const LocalModelException(
          '模型未返回文本，请检查模型能力或重试',
          retryable: true,
        );
      }
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        throw const LocalModelException('已停止生成', retryable: false);
      }
      final status = e.response?.statusCode;
      final retryable =
          status == null || status == 408 || status == 429 || status >= 500;
      throw LocalModelException(
        status == null
            ? '模型连接失败或超时，请检查网络与模型地址'
            : '模型请求失败（HTTP $status），请检查密钥、模型和额度',
        statusCode: status,
        retryable: retryable,
      );
    } on LocalModelException {
      rethrow;
    } catch (_) {
      throw const LocalModelException('模型响应格式不兼容，请检查所选服务商和模型');
    }
  }

  static String _extractStreamDelta(
    AiEndpointType protocol,
    Map<String, dynamic> data,
  ) {
    switch (protocol) {
      case AiEndpointType.openaiCompatible:
        final choices = data['choices'];
        if (choices is! List || choices.isEmpty) return '';
        final first = choices.first;
        if (first is! Map) return '';
        final delta = first['delta'];
        if (delta is Map && delta['content'] is String) {
          return delta['content'] as String;
        }
        final message = first['message'];
        if (message is Map && message['content'] is String) {
          return message['content'] as String;
        }
        return '';
      case AiEndpointType.anthropicMessages:
        if (data['type'] == 'content_block_delta') {
          final delta = data['delta'];
          if (delta is Map &&
              delta['type'] == 'text_delta' &&
              delta['text'] is String) {
            return delta['text'] as String;
          }
        }
        return '';
      case AiEndpointType.googleGenerativeAi:
        final candidates = data['candidates'];
        if (candidates is! List || candidates.isEmpty) return '';
        final first = candidates.first;
        if (first is! Map) return '';
        final content = first['content'];
        if (content is! Map) return '';
        final parts = content['parts'];
        if (parts is! List) return '';
        final buffer = StringBuffer();
        for (final part in parts) {
          if (part is Map && part['text'] is String) {
            buffer.write(part['text']);
          }
        }
        return buffer.toString();
      case AiEndpointType.custom:
        return '';
    }
  }
}
