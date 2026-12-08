import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/theme/app_theme.dart';

/// Aplikasi memakai halaman katalog/peta yang sudah disediakan server Django.
/// URL diinjeksikan melalui ReportConfig agar lokal dan production bisa diganti.
///
/// Mode tab (tanpa [onBack]): halaman portal memenuhi seluruh area di atas
/// navbar, tanpa baris judul tambahan. Mode layar tersendiri (dengan
/// [onBack]): ada baris judul dengan tombol kembali dan muat ulang.
class PortalWebViewTab extends StatefulWidget {
  const PortalWebViewTab({
    super.key,
    required this.title,
    required this.url,
    this.onBack,
  });

  final String title;
  final String url;

  /// Bila diisi, layar memiliki baris judul dengan tombol kembali.
  final VoidCallback? onBack;

  @override
  State<PortalWebViewTab> createState() => PortalWebViewTabState();
}

class PortalWebViewTabState extends State<PortalWebViewTab> {
  static const Color _background = Color(0xFFF2EFE8);

  late final WebViewController _controller;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(_background)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _errorMessage = null;
            });
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _isLoading = false);
          },
          onWebResourceError: (error) {
            if ((error.isForMainFrame ?? true) && mounted) {
              setState(() {
                _isLoading = false;
                _errorMessage = error.description;
              });
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  void _reload() {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    _controller.loadRequest(Uri.parse(widget.url));
  }

  /// Tombol Kembali Android: mundur di riwayat halaman portal dulu.
  /// Mengembalikan false bila sudah di halaman pertama.
  Future<bool> handleBack() async {
    if (_errorMessage == null && await _controller.canGoBack()) {
      await _controller.goBack();
      return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final Widget content = Stack(
      children: [
        if (_errorMessage != null)
          _ErrorView(onRetry: _reload)
        else
          WebViewWidget(controller: _controller),
        if (_isLoading)
          const LinearProgressIndicator(
            minHeight: 3,
            color: AppColors.primary,
            backgroundColor: Color(0xFFDADFD4),
          ),
      ],
    );

    return ColoredBox(
      color: _background,
      child: SafeArea(
        bottom: false,
        child: widget.onBack == null
            ? content
            : Column(
                children: [
                  _TitleBar(
                    title: widget.title,
                    onBack: widget.onBack!,
                    onReload: _reload,
                  ),
                  Expanded(child: content),
                ],
              ),
      ),
    );
  }
}

class _TitleBar extends StatelessWidget {
  const _TitleBar({required this.title, required this.onBack, required this.onReload});

  final String title;
  final VoidCallback onBack;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.darkGreen.withValues(alpha: 0.12)),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.arrow_back_rounded, color: AppColors.darkGreen),
            onPressed: onBack,
            tooltip: 'Kembali',
          ),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.darkGreen,
                fontSize: 15,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.refresh, color: AppColors.darkGreen),
            onPressed: onReload,
            tooltip: 'Muat ulang',
          ),
        ],
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.wifi_off_rounded, size: 48, color: AppColors.darkGreen),
            const SizedBox(height: 12),
            const Text(
              'Halaman portal belum dapat dimuat',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 16,
                color: AppColors.darkGreen,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Periksa koneksi internet, lalu coba lagi.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.darkGreen.withValues(alpha: 0.75),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Coba lagi'),
            ),
          ],
        ),
      ),
    );
  }
}
