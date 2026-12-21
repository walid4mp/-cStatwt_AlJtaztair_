import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sawt_aljazair/core/i18n.dart';
import 'package:sawt_aljazair/core/i18n_strings.dart';
import 'package:sawt_aljazair/core/theme.dart';
import 'package:sawt_aljazair/widgets/common.dart';

Widget _app(String lang, Widget child, {Brightness b = Brightness.light}) => MaterialApp(
      theme: buildTheme(b),
      locale: Locale(lang),
      supportedLocales: const [Locale('ar'), Locale('fr'), Locale('en')],
      localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
      home: Scaffold(body: child),
    );

void main() {
  for (final lang in const ['ar', 'fr', 'en']) {
    testWidgets('empty state renders translated text and correct direction ($lang)', (t) async {
      await t.pumpWidget(_app(lang, Builder(builder: (c) => EmptyState(icon: Icons.newspaper_rounded, title: c.tr('no_news'), subtitle: c.tr('no_news_sub')))));
      await t.pumpAndSettle();
      expect(find.text(kStrings[lang]!['no_news']!), findsOneWidget);
      final dir = Directionality.of(t.element(find.byType(EmptyState)));
      expect(dir, lang == 'ar' ? TextDirection.rtl : TextDirection.ltr);
    });
  }

  testWidgets('dark theme + skeleton loader build without errors', (t) async {
    await t.pumpWidget(_app('ar', const FeedSkeleton(), b: Brightness.dark));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(Skeleton), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
