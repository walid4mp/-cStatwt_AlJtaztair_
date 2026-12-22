import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sawt_aljazair/core/api.dart';
import 'package:sawt_aljazair/core/config.dart';
import 'package:sawt_aljazair/core/i18n.dart';
import 'package:sawt_aljazair/core/i18n_strings.dart';
import 'package:sawt_aljazair/core/models.dart';

/// Every literal key passed to tr()/trNow() in lib/ must exist in all three languages,
/// so no button or message ever shows a raw key in Arabic, French or English.
Set<String> _usedKeys() {
  final keys = <String>{};
  final literal = RegExp(r"""\btr(?:Now)?\(\s*'([A-Za-z0-9_]+)'""");
  final ternary = RegExp(r"""\btr(?:Now)?\([^()']*\?\s*'([A-Za-z0-9_]+)'\s*:\s*'([A-Za-z0-9_]+)'""");
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
    if (f.path.endsWith('i18n_strings.dart')) continue;
    final src = f.readAsStringSync();
    for (final m in literal.allMatches(src)) {
      keys.add(m.group(1)!);
    }
    for (final m in ternary.allMatches(src)) {
      keys..add(m.group(1)!)..add(m.group(2)!);
    }
  }
  return keys;
}

void main() {
  test('all three languages define exactly the same keys', () {
    final ar = kStrings['ar']!.keys.toSet();
    expect(kStrings['fr']!.keys.toSet().difference(ar), isEmpty, reason: 'fr has keys missing in ar');
    expect(kStrings['en']!.keys.toSet().difference(ar), isEmpty, reason: 'en has keys missing in ar');
    expect(ar.difference(kStrings['fr']!.keys.toSet()), isEmpty, reason: 'ar has keys missing in fr');
    expect(ar.difference(kStrings['en']!.keys.toSet()), isEmpty, reason: 'ar has keys missing in en');
  });

  test('every key used in code is translated in ar, fr and en', () {
    final used = _usedKeys();
    expect(used.length, greaterThan(200));
    for (final lang in const ['ar', 'fr', 'en']) {
      final missing = used.difference(kStrings[lang]!.keys.toSet()).toList()..sort();
      expect(missing, isEmpty, reason: 'missing in $lang: $missing');
    }
  });

  test('keys built at runtime are translated', () {
    final dynamicKeys = <String>[
      for (final c in kNewsCategories) 'news_cat_${c.toLowerCase()}',
      for (final v in const ['everyone', 'following', 'nobody']) 'msg_privacy_$v',
      for (final p in const ['feed', 'news', 'banner']) 'adm_placement_$p',
      for (final t in const ['POST', 'COMMENT', 'REPORT', 'USER', 'LOSTFOUND', 'STORY', 'NEWS']) 'target_$t',
      for (final c in const ['SESSION_REVOKED', 'BLOCKED', 'MESSAGES_DISABLED', 'MESSAGES_FOLLOWING_ONLY', 'SOURCE_REQUIRED', 'INVALID_URL', 'NO_INTERNET', 'SERVER_UNREACHABLE', 'SERVER_NOT_FOUND', 'SERVER_UNAVAILABLE', 'TIMEOUT', 'TLS_FAILED', 'DB_UNAVAILABLE', 'INVALID_CREDENTIALS', 'EMAIL_TAKEN', 'USERNAME_TAKEN', 'ALREADY_EXISTS']) 'err_$c',
    ];
    for (final lang in const ['ar', 'fr', 'en']) {
      final missing = dynamicKeys.where((k) => !kStrings[lang]!.containsKey(k)).toList();
      expect(missing, isEmpty, reason: 'missing in $lang: $missing');
    }
  });

  test('placeholders survive translation', () {
    for (final key in const ['replying_to', 'views_n', 'story_views', 'adm_news_notified']) {
      final ph = RegExp(r'\{(\w+)\}').allMatches(kStrings['en']![key]!).map((m) => m.group(1)).toSet();
      for (final lang in const ['ar', 'fr']) {
        final got = RegExp(r'\{(\w+)\}').allMatches(kStrings[lang]![key]!).map((m) => m.group(1)).toSet();
        expect(got, ph, reason: '$lang/$key');
      }
    }
  });

  test('the app targets the live Render service by default', () {
    expect(AppConfig.apiBase, 'https://cstatwt-aljtaztair-1hke.onrender.com');
  });

  test('server error codes map to the current language', () {
    setCurrentLang('fr');
    expect(errMsg(const ApiException(401, 'SESSION_REVOKED', 'x')), kStrings['fr']!['err_SESSION_REVOKED']);
    setCurrentLang('ar');
    expect(errMsg(const ApiException(403, 'BLOCKED', 'x')), kStrings['ar']!['err_BLOCKED']);
  });

  group('models parse API payloads', () {
    test('comment reply + edit', () {
      final c = Comment.fromJson({'id': 'c1', 'body': 'hi', 'parentId': 'c0', 'editedAt': '2026-01-01T10:00:00Z', 'mine': true});
      expect(c.parentId, 'c0');
      expect(c.editedAt, isNotNull);
      expect(c.mine, isTrue);
    });

    test('story groups drop empty media and keep order', () {
      final g = StoryGroup.maybe({
        'user': {'id': 'u1', 'username': 'a', 'displayName': 'A'},
        'stories': [
          {'id': 's1', 'authorId': 'u1', 'mediaUrl': '/media/1', 'mediaType': 'VIDEO', 'viewed': true},
          {'id': 's2', 'authorId': 'u1', 'mediaUrl': ''},
        ],
      });
      expect(g, isNotNull);
      expect(g!.stories.length, 1);
      expect(g.stories.first.isVideo, isTrue);
      expect(g.allViewed, isTrue);
      expect(StoryGroup.maybe({'user': {'id': 'u1'}, 'stories': []}), isNull);
    });

    test('news article keeps its source', () {
      final n = NewsArticle.fromJson({'id': 'n1', 'title': 'T', 'sourceName': 'APS', 'sourceUrl': 'https://www.aps.dz', 'breaking': true, 'views': 4});
      expect(n.sourceName, 'APS');
      expect(n.breaking, isTrue);
      expect(n.views, 4);
    });

    test('message privacy defaults to everyone', () {
      expect(AppUser.fromJson({'id': 'u', 'username': 'x'}).messagePrivacy, 'EVERYONE');
      expect(AppUser.fromJson({'id': 'u', 'username': 'x', 'privacy': {'messagePrivacy': 'NOBODY'}}).messagePrivacy, 'NOBODY');
    });
  });
}
