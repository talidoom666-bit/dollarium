import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'ui.dart';

enum LegalDocument {
  privacy('privacy', 'Политика конфиденциальности|Privacy policy'),
  terms(
    'terms',
    'Пользовательское соглашение и условия использования|User agreement and terms of use',
  ),
  age('age', 'Возрастная маркировка|Age rating');

  final String asset, label;
  const LegalDocument(this.asset, this.label);
}

class LegalReader extends StatefulWidget {
  final LegalDocument document;
  const LegalReader(this.document, {super.key});

  @override
  State<LegalReader> createState() => _LegalReaderState();
}

class _LegalReaderState extends State<LegalReader> {
  late final text = rootBundle.loadString(
    'assets/legal/${widget.document.asset}.md',
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'Правовая информация|Legal information')),
      ),
      body: FutureBuilder<String>(
        future: text,
        builder: (context, snap) {
          if (snap.hasError) {
            return const EmptyBox(
              Icons.article_outlined,
              'Документ не открылся|Document unavailable',
              'Попробуйте снова открыть раздел.|Try opening the section again.',
            );
          }
          final document = snap.data;
          if (document == null)
            return const Center(child: CircularProgressIndicator());
          return SelectionArea(
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(19, 13, 19, 28),
                  children: [
                    for (final line in document.trim().split('\n'))
                      if (line.isNotEmpty)
                        Padding(
                          padding: EdgeInsets.only(
                            top: line.startsWith('## ') ? 13 : 0,
                            bottom: 11,
                          ),
                          child: Text(
                            line.startsWith('## ')
                                ? line.substring(3)
                                : line.startsWith('# ')
                                ? line.substring(2)
                                : line,
                            style: line.startsWith('## ')
                                ? theme.textTheme.titleLarge
                                : line.startsWith('# ')
                                ? theme.textTheme.headlineSmall
                                : theme.textTheme.bodyMedium?.copyWith(
                                    height: 1.5,
                                  ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
