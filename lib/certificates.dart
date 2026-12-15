import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui.dart';

const certificatesTitle = 'Сертификаты|Certificates';
const addCertificateLabel = 'Прикрепить сертификат|Attach certificate';
const certificateFormats =
    'JPG, PNG или PDF · до 25 МБ|JPG, PNG or PDF · up to 25 MB';

class CertificateTile extends StatelessWidget {
  final String name, path;
  final VoidCallback? onRemove;
  const CertificateTile(this.name, this.path, {super.key, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final pdf = name.toLowerCase().endsWith('.pdf');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(pdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined),
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(pdf ? 'PDF' : name.toUpperCase().split('.').last),
      onTap: () => push(context, _CertificatePreview(name, path, pdf)),
      trailing: onRemove == null
          ? const Icon(Icons.chevron_right)
          : IconButton(
              tooltip: tr(context, 'Убрать из паспорта|Detach from passport'),
              onPressed: onRemove,
              icon: const Icon(Icons.close),
            ),
    );
  }
}

class _CertificatePreview extends StatefulWidget {
  final String name, path;
  final bool pdf;
  const _CertificatePreview(this.name, this.path, this.pdf);

  @override
  State<_CertificatePreview> createState() => _CertificatePreviewState();
}

class _CertificatePreviewState extends State<_CertificatePreview> {
  static const _documents = MethodChannel('dollarium/document');
  int _page = 0;
  late Future<(Uint8List, int)> _rendered;

  @override
  void initState() {
    super.initState();
    if (widget.pdf) _rendered = _render(0);
  }

  Future<(Uint8List, int)> _render(int index) async {
    final value = await _documents.invokeMapMethod<String, Object>(
      'certificatePage',
      {'path': widget.path, 'page': index},
    );
    return (value!['png']! as Uint8List, value['count']! as int);
  }

  void _go(int index) => setState(() {
    _page = index;
    _rendered = _render(index);
  });

  Widget _error(BuildContext c) => EmptyBox(
    Icons.broken_image_outlined,
    'Не удалось открыть сертификат|Could not open certificate',
    widget.pdf
        ? 'Проверьте, что PDF не повреждён и не защищён паролем.|Check that the PDF is intact and not password-protected.'
        : 'Проверьте файл и попробуйте прикрепить его заново.|Check the file and try attaching it again.',
  );

  Widget _zoom(Widget image) =>
      InteractiveViewer(minScale: 1, maxScale: 5, child: Center(child: image));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis)),
    body: widget.pdf
        ? FutureBuilder<(Uint8List, int)>(
            future: _rendered,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final page = snap.data;
              if (snap.hasError || page == null) return _error(context);
              return Column(
                children: [
                  Expanded(
                    child: _zoom(
                      Image.memory(
                        page.$1,
                        key: ValueKey(_page),
                        fit: BoxFit.contain,
                      ),
                    ),
                  ),
                  if (page.$2 > 1)
                    SafeArea(
                      top: false,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          IconButton(
                            tooltip: tr(
                              context,
                              'Предыдущая страница|Previous page',
                            ),
                            onPressed: _page == 0 ? null : () => _go(_page - 1),
                            icon: const Icon(Icons.chevron_left),
                          ),
                          Text('${_page + 1} / ${page.$2}'),
                          IconButton(
                            tooltip: tr(
                              context,
                              'Следующая страница|Next page',
                            ),
                            onPressed: _page + 1 == page.$2
                                ? null
                                : () => _go(_page + 1),
                            icon: const Icon(Icons.chevron_right),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          )
        : _zoom(
            Image.file(
              File(widget.path),
              cacheWidth: 2400,
              fit: BoxFit.contain,
              errorBuilder: (c, e, st) => _error(c),
            ),
          ),
  );
}
