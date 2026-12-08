import 'package:flutter/material.dart';

import 'portal_webview_tab.dart';

/// Membuka halaman portal (WebView) sebagai layar tersendiri dengan tombol kembali.
Future<void> openPortalPage(
  BuildContext context, {
  required String title,
  required String url,
}) {
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (ctx) => Scaffold(
        backgroundColor: const Color(0xFFF2EFE8),
        body: PortalWebViewTab(
          title: title,
          url: url,
          onBack: () => Navigator.of(ctx).maybePop(),
          reserveNavbarSpace: false,
        ),
      ),
    ),
  );
}
