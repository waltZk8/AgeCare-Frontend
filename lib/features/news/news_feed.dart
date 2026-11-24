import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/network/api_exception.dart';
import '../../core/providers/core_providers.dart';
import '../auth/presentation/providers/session_provider.dart';

bool isNewsUrl(Uri uri) =>
    uri.scheme == 'https' &&
    uri.host.isNotEmpty &&
    uri.userInfo.isEmpty &&
    !uri.authority.contains('@') &&
    !uri.toString().contains(RegExp(r'[\s\\]'));

const _maxImageUrlLength = 2048;
final _userInfoInAuthority = RegExp(r'^https://[^/?#]*@', caseSensitive: false);
final _numericHost = RegExp(r'^[0-9.]+$');
final _hostLabel =
    RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$', caseSensitive: false);

Uri? _parseNewsUri(String value) {
  // Uri normalizes away an explicitly empty userinfo marker.
  return _userInfoInAuthority.hasMatch(value) ? null : Uri.tryParse(value);
}

bool isNewsImageUrl(Uri uri) {
  if (!isNewsUrl(uri) ||
      uri.toString().length > _maxImageUrlLength ||
      (uri.hasPort && (uri.port < 1 || uri.port > 65535))) {
    return false;
  }
  final host = uri.host.endsWith('.')
      ? uri.host.substring(0, uri.host.length - 1)
      : uri.host;
  // Uri already validates the syntax of bracketed IPv6 literals.
  if (host.contains(':')) return true;
  if (_numericHost.hasMatch(host)) {
    try {
      Uri.parseIPv4Address(host);
      return true;
    } on FormatException {
      return false;
    }
  }
  return host.length <= 253 && host.split('.').every(_hostLabel.hasMatch);
}

// El analizador no ve el indicador `unicode: true`, que habilita \p{...}.
final _emojiUnit = RegExp(
  // ignore: valid_regexps
  r'^(?:\p{Regional_Indicator}{2}|[#*0-9]\uFE0F?\u20E3|'
  r'\p{Extended_Pictographic}\uFE0F?\p{Emoji_Modifier}?'
  r'(?:[\u{E0020}-\u{E007E}]+\u{E007F})?'
  r'(?:\u200D\p{Extended_Pictographic}\uFE0F?\p{Emoji_Modifier}?)*)$',
  unicode: true,
);

bool isNewsEmoji(String value) =>
    value.length <= 64 && _emojiUnit.hasMatch(value);

Uri? _mediaUrl(String raw) {
  if (raw.length > _maxImageUrlLength ||
      RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(raw)) {
    return null;
  }
  final uri = _parseNewsUri(raw);
  return uri != null && isNewsImageUrl(uri) ? uri : null;
}

class NewsItem {
  const NewsItem({
    required this.id,
    required this.title,
    required this.summary,
    required this.sourceName,
    required this.sourceUrl,
    required this.publishedAt,
    required this.category,
    this.emoji,
    this.imageUrl,
    this.imageCredit,
  });
  final String id, title, summary, sourceName, category;
  final Uri sourceUrl;
  final DateTime publishedAt;
  final Uri? imageUrl;
  final String? emoji;
  final String? imageCredit;

  static NewsItem? tryParse(Object? value) {
    if (value is! Map) return null;
    String field(String key) =>
        value[key] is String ? (value[key] as String).trim() : '';
    final title = field('title');
    final uri = _parseNewsUri(field('source_url'));
    final rawDate = field('published_at');
    final date = DateTime.tryParse(rawDate);
    if (title.isEmpty ||
        uri == null ||
        !isNewsUrl(uri) ||
        date == null ||
        !RegExp(
          r'(Z|[+-]\d{2}:?\d{2})$',
          caseSensitive: false,
        ).hasMatch(rawDate)) {
      return null;
    }
    // DateTime accepts overflowing calendar dates; reject those too.
    final calendar = RegExp(r'^(\d{4})-(\d{2})-(\d{2})T').firstMatch(rawDate);
    if (calendar == null) return null;
    final y = int.parse(calendar[1]!);
    final m = int.parse(calendar[2]!);
    final d = int.parse(calendar[3]!);
    final normalized = DateTime.utc(y, m, d);
    if (normalized.year != y || normalized.month != m || normalized.day != d) {
      return null;
    }
    final emoji = field('emoji');
    final credit = field('image_credit');
    return NewsItem(
      id: field('id'),
      title: title,
      summary: field('summary'),
      sourceName: field('source_name').isEmpty
          ? 'Fuente no indicada'
          : field('source_name'),
      sourceUrl: uri,
      publishedAt: date,
      category: field('category'),
      imageUrl: _mediaUrl(field('image_url')),
      emoji: isNewsEmoji(emoji) ? emoji : null,
      imageCredit: credit.isNotEmpty &&
              credit.length <= 160 &&
              !RegExp(r'[\x00-\x1f\x7f]').hasMatch(credit)
          ? credit
          : null,
    );
  }

  static List<NewsItem> parseFeed(Object? data) {
    final items = data is Map ? data['items'] : data;
    return items is List
        ? items.map(tryParse).whereType<NewsItem>().toList()
        : [];
  }

  String get spokenText => '$title. $summary. Fuente: $sourceName';
  String get dateLabel => formatNewsDate(publishedAt);
}

String formatNewsDate(DateTime value) {
  const months = [
    'enero',
    'febrero',
    'marzo',
    'abril',
    'mayo',
    'junio',
    'julio',
    'agosto',
    'septiembre',
    'octubre',
    'noviembre',
    'diciembre',
  ];
  final date = value.toLocal();
  return '${date.day} de ${months[date.month - 1]} de ${date.year}';
}

abstract interface class NewsRepository {
  Future<List<NewsItem>> load(CancelToken cancel);
}

class ApiNewsRepository implements NewsRepository {
  ApiNewsRepository(this.ref);
  final Ref ref;
  @override
  Future<List<NewsItem>> load(CancelToken cancel) => guardApiCall(() async {
        final response = await ref.read(apiClientProvider).dio.get<Object?>(
              '/content/news',
              queryParameters: {'limit': 20, 'locale': 'es'},
              cancelToken: cancel,
            );
        return NewsItem.parseFeed(response.data);
      });
}

final newsRepositoryProvider = Provider<NewsRepository>(ApiNewsRepository.new);
final newsFeedProvider = FutureProvider.autoDispose<List<NewsItem>>((
  ref,
) async {
  final session = ref.watch(sessionProvider);
  if (session.isLoading || session.valueOrNull == null) return [];
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return ref.watch(newsRepositoryProvider).load(cancel);
});

abstract interface class UrlOpener {
  Future<bool> open(Uri uri);
}

class NewsArticleOpener implements UrlOpener {
  const NewsArticleOpener({
    Future<bool> Function(LaunchMode) supports = supportsLaunchMode,
    Future<bool> Function(Uri, {required LaunchMode mode}) launch = launchUrl,
  })  : _supports = supports,
        _launch = launch;

  final Future<bool> Function(LaunchMode) _supports;
  final Future<bool> Function(Uri, {required LaunchMode mode}) _launch;

  @override
  Future<bool> open(Uri uri) async {
    if (!isNewsUrl(uri)) return false;
    try {
      const integrated = LaunchMode.inAppBrowserView;
      if (await _supports(integrated) && await _launch(uri, mode: integrated)) {
        return true;
      }
    } on PlatformException {
      // A browser may disappear between checking support and opening.
    } on MissingPluginException {
      // Some platforms register only an external launcher.
    }
    return _launch(uri, mode: LaunchMode.externalApplication);
  }
}

final newsUrlOpenerProvider =
    Provider<UrlOpener>((_) => const NewsArticleOpener());
