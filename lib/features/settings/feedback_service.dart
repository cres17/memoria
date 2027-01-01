import 'dart:io';

import 'package:http/http.dart' as http;

import '../../core/error/crash_reporter.dart';
import '../../core/error/error_handler.dart';
import 'legal_support_pages.dart' show memoriaSupportUrl;

enum FeedbackKind { trouble, bug, idea, praise }

/// 피드백이 모이는 구글 폼. 주소의 번호와 질문마다의 번호는 공개되는 값이다.
class FeedbackForm {
  final String id;
  final String kind;
  final String message;
  final String contact;
  final String device;

  const FeedbackForm({
    required this.id,
    required this.kind,
    required this.message,
    required this.contact,
    required this.device,
  });
}

/// 폼을 만들면 여기에 적는다. 비어 있는 동안에는 GitHub 글쓰기 화면을 연다.
const FeedbackForm? memoriaFeedbackForm = null;

class FeedbackDraft {
  final FeedbackKind kind;
  final String message;
  final String contact;

  /// 함께 보내지 않기로 했으면 null이다.
  final String? device;

  const FeedbackDraft({
    required this.kind,
    required this.message,
    this.contact = '',
    this.device,
  });
}

class FeedbackService {
  static const _timeout = Duration(seconds: 10);

  /// 글에서 옮길 수 있는 길이. 주소가 너무 길면 GitHub이 열지 못한다.
  static const maxLength = 1000;

  final FeedbackForm? form;
  final http.Client Function() _client;

  FeedbackService({
    this.form = memoriaFeedbackForm,
    http.Client Function()? client,
  }) : _client = client ?? http.Client.new;

  bool get sendsInApp => form != null;

  static String deviceSummary() =>
      '${CrashReporter.release}, ${Platform.operatingSystem} '
      '${Platform.operatingSystemVersion}';

  /// 폼으로 보낸다. 받은 것이 확인되지 않으면 false다.
  Future<bool> send(FeedbackDraft draft) async {
    final form = this.form!;
    final client = _client();
    try {
      final response = await client.post(
        Uri.https('docs.google.com', '/forms/d/e/${form.id}/formResponse'),
        body: {
          'entry.${form.kind}': draft.kind.name,
          'entry.${form.message}': draft.message,
          if (draft.contact.isNotEmpty) 'entry.${form.contact}': draft.contact,
          if (draft.device case final device?) 'entry.${form.device}': device,
        },
      ).timeout(_timeout);
      return response.statusCode == 200;
    } catch (error, stackTrace) {
      ErrorLogger.log('Feedback not sent', error.runtimeType, stackTrace);
      return false;
    } finally {
      client.close();
    }
  }

  /// 적은 내용이 채워진 GitHub 글쓰기 주소.
  Uri issueUrl(FeedbackDraft draft, String kindLabel) {
    final firstLine = draft.message.trim().split('\n').first;
    final title =
        firstLine.length > 60 ? '${firstLine.substring(0, 60)}…' : firstLine;
    return Uri.parse('$memoriaSupportUrl/new').replace(queryParameters: {
      'title': '[$kindLabel] $title',
      'body': [
        draft.message.trim(),
        if (draft.device case final device?) device,
      ].join('\n\n'),
    });
  }
}
