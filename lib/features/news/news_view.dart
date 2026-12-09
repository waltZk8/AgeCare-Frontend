part of 'news_screen.dart';

abstract final class _NewsColors {
  static const border = Color(0xFFE3DED4);
  static const ink = Color(0xFF12283F);
  static const secondary = Color(0xFF5B6573);
  static const action = Color(0xFF0E7C7B);
  static const gold = Color(0xFFF8EBBF);
  static const goldBorder = Color(0xFFD9A300);
  static const cream = Color(0xFFEFEAE1);
  static const teal = Color(0xFFD9ECEB);
}

Color _newsFill(BuildContext context, Color color) {
  final scheme = Theme.of(context).colorScheme;
  if (MediaQuery.highContrastOf(context)) return scheme.surface;
  if (scheme.brightness == Brightness.light) return color;
  return Color.alphaBlend(color.withValues(alpha: .13), scheme.surface);
}

Color _newsInk(BuildContext context) =>
    Theme.of(context).colorScheme.brightness == Brightness.dark
        ? Theme.of(context).colorScheme.onSurface
        : _NewsColors.ink;

Color _newsSecondary(BuildContext context) =>
    Theme.of(context).colorScheme.brightness == Brightness.dark
        ? Theme.of(context).colorScheme.onSurfaceVariant
        : _NewsColors.secondary;

Color _newsBorder(BuildContext context) => MediaQuery.highContrastOf(context)
    ? Theme.of(context).colorScheme.onSurface
    : Theme.of(context).colorScheme.outlineVariant;

TextStyle _newsText(
  BuildContext context, {
  double size = 20,
  Color? color,
  FontWeight? weight,
  double height = 1.35,
}) {
  final theme = Theme.of(context).textTheme;
  final base = size >= 28 ? theme.headlineSmall : theme.bodyLarge;
  return (base ?? const TextStyle()).copyWith(
    color: color ?? _newsInk(context),
    fontSize: size,
    fontWeight: weight,
    height: height,
  );
}

class _NewsButton extends StatelessWidget {
  const _NewsButton(
    this.label,
    this.onPressed, {
    this.primary = false,
    this.round = false,
    this.semanticLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final bool round;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(64, 64)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      tapTargetSize: MaterialTapTargetSize.padded,
      animationDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 180),
      splashFactory: MediaQuery.disableAnimationsOf(context)
          ? NoSplash.splashFactory
          : null,
      shape: WidgetStatePropertyAll(round
          ? const StadiumBorder()
          : RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      textStyle: WidgetStatePropertyAll(
        _newsText(context, weight: FontWeight.w700, height: 1.2),
      ),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return _newsFill(context, _NewsColors.cream);
        }
        return primary
            ? _NewsColors.action
            : Theme.of(context).colorScheme.surface;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return _newsSecondary(context);
        }
        return primary ? Colors.white : _newsInk(context);
      }),
      side: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused)) {
          return BorderSide(color: _newsInk(context), width: 3);
        }
        if (states.contains(WidgetState.disabled)) {
          return BorderSide(color: _newsBorder(context));
        }
        return const BorderSide(color: _NewsColors.action);
      }),
      overlayColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.focused) ||
            states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.pressed)) {
          return (primary ? Colors.white : _NewsColors.action)
              .withValues(alpha: .16);
        }
        return null;
      }),
    );
    final text = Text(
      label,
      semanticsLabel: semanticLabel,
      textAlign: TextAlign.center,
    );
    return primary
        ? FilledButton(style: style, onPressed: onPressed, child: text)
        : OutlinedButton(style: style, onPressed: onPressed, child: text);
  }
}

class _NewsHeader extends StatelessWidget {
  const _NewsHeader({
    required this.wide,
    required this.onRefresh,
    required this.onListenAll,
    required this.voiceEnabled,
    required this.voiceMessage,
    this.filters,
  });

  final bool wide;
  final VoidCallback? onRefresh;
  final VoidCallback? onListenAll;
  final bool voiceEnabled;
  final String? voiceMessage;
  final Widget? filters;

  @override
  Widget build(BuildContext context) {
    // En horizontal la altura es escasa: el filtro comparte fila con el título.
    final size = MediaQuery.sizeOf(context);
    final inlineFilters = wide || (size.width >= 600 && size.height < 480);
    final subtitle = Text(
      'Buenas noticias para tu día',
      style: _newsText(context,
          weight: FontWeight.w700,
          color: Theme.of(context).colorScheme.onSurface),
    );
    final date = Text(
      formatNewsDate(DateTime.now()),
      style: _newsText(context,
          color: Theme.of(context).colorScheme.onSurfaceVariant),
    );
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                'Noticias 📰',
                style: _newsText(context,
                    size: 34,
                    weight: FontWeight.w800,
                    color: SectionTone.news.accent(context)),
              ),
            ),
          ),
          if (inlineFilters && filters != null) Flexible(child: filters!),
        ]),
        if (wide)
          Wrap(spacing: 16, runSpacing: 2, children: [subtitle, date])
        else ...[subtitle, const SizedBox(height: 4), date],
      ],
    );
    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      alignment: wide ? WrapAlignment.end : WrapAlignment.start,
      children: [
        if (onListenAll != null)
          _NewsButton(
            'Escuchar todas 🔊',
            voiceEnabled ? onListenAll : null,
            primary: true,
            semanticLabel: 'Escuchar todas las noticias',
          ),
        if (onRefresh != null)
          _NewsButton(
            'Actualizar',
            onRefresh,
            semanticLabel: 'Actualizar noticias',
          ),
        if (!inlineFilters && filters != null) filters!,
      ],
    );
    final hasActions = onListenAll != null || onRefresh != null;
    return Padding(
      padding: wide
          ? const EdgeInsets.fromLTRB(16, 4, 16, 8)
          : const EdgeInsets.fromLTRB(16, 12, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (wide && hasActions)
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(flex: 7, child: heading),
                const SizedBox(width: 16),
                Expanded(flex: 4, child: actions),
              ],
            )
          else ...[
            heading,
            if (hasActions) ...[const SizedBox(height: 12), actions],
          ],
          if (voiceMessage case final message?) ...[
            const SizedBox(height: 8),
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: _newsText(context,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NewsFilters extends StatelessWidget {
  const _NewsFilters(
      {required this.categories,
      required this.selected,
      required this.onSelected});
  final List<String> categories;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
        key: const Key('news-category-filter'),
        tooltip: 'Filtrar noticias cargadas',
        initialValue: selected ?? '',
        onSelected: (value) => onSelected(value.isEmpty ? null : value),
        itemBuilder: (_) => [
          const PopupMenuItem(value: '', child: Text('Todas')),
          for (final category in categories)
            PopupMenuItem(value: category, child: Text(category)),
        ],
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.filter_list, color: SectionTone.news.accent(context)),
              const SizedBox(width: 6),
              Flexible(child: Text('Categoría: ${selected ?? 'Todas'}')),
              const Icon(Icons.arrow_drop_down),
            ]),
          ),
        ),
      );
}

class _NewsList extends StatelessWidget {
  const _NewsList({
    required this.header,
    required this.onRefresh,
    this.children = const [],
    this.count,
    this.itemBuilder,
    this.grid = false,
  });

  final Widget header;
  final RefreshCallback onRefresh;
  final List<Widget> children;
  final int? count;
  final Widget Function(int)? itemBuilder;
  final bool grid;

  @override
  Widget build(BuildContext context) {
    final total = count ?? children.length;
    final columns = grid ? 2 : 1;
    Widget item(int index) => itemBuilder?.call(index) ?? children[index];
    return RefreshIndicator.noSpinner(
      onRefresh: onRefresh,
      semanticsLabel: 'Actualizar noticias',
      child: ListView(
        key: const PageStorageKey('news-feed-scroll'),
        // Con letra grande la cabecera ocupa más de una pantalla.
        scrollCacheExtent: const ScrollCacheExtent.pixels(800),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          header,
          // Son 20 noticias como máximo: se construyen juntas para que el
          // lector de pantalla y el teclado lleguen a todas.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: LayoutBuilder(
              builder: (context, limits) {
                const gap = 12.0;
                final width = (limits.maxWidth - gap * (columns - 1)) / columns;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    for (var index = 0; index < total; index++)
                      SizedBox(width: width, child: item(index)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _NewsSplit extends StatelessWidget {
  const _NewsSplit({
    required this.header,
    required this.onRefresh,
    required this.count,
    required this.entryBuilder,
    required this.detail,
  });

  final Widget header;
  final RefreshCallback onRefresh;
  final int count;
  final Widget Function(int) entryBuilder;
  final Widget detail;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator.noSpinner(
      onRefresh: onRefresh,
      semanticsLabel: 'Actualizar noticias',
      notificationPredicate: (notification) => notification.depth == 1,
      child: NestedScrollView(
        key: const PageStorageKey('news-split-scroll'),
        physics: const AlwaysScrollableScrollPhysics(),
        headerSliverBuilder: (_, __) => [SliverToBoxAdapter(child: header)],
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                flex: 4,
                child: FocusTraversalGroup(
                  child: ListView.separated(
                    primary: true,
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.only(bottom: 16),
                    itemCount: count,
                    itemBuilder: (context, index) => entryBuilder(index),
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 8),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                flex: 6,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Align(alignment: Alignment.topCenter, child: detail),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

({String label, String emoji, Color tint}) _newsCategory(String value) {
  final name = value.trim();
  return switch (name.toLowerCase()) {
    'comunidad' => (label: 'Comunidad', emoji: '🌱', tint: _NewsColors.teal),
    'naturaleza' => (label: 'Naturaleza', emoji: '🐦', tint: AppColors.ok100),
    'cultura' => (label: 'Cultura', emoji: '📚', tint: const Color(0xFFDCE4EE)),
    'ciencia' || 'science' => (
        label: 'Ciencia',
        emoji: '🔭',
        tint: const Color(0xFFDDE9F7)
      ),
    'innovacion' || 'innovación' => (
        label: 'Innovación',
        emoji: '💡',
        tint: _NewsColors.gold
      ),
    'salud_bienestar' => (
        label: 'Bienestar',
        emoji: '💚',
        tint: AppColors.healthSoft
      ),
    _ => (
        label: name.isEmpty || name.toLowerCase() == 'otros'
            ? 'Otras noticias'
            : name,
        emoji: '✨',
        tint: _NewsColors.cream
      ),
  };
}

class _NewsCategory extends StatelessWidget {
  const _NewsCategory(this.value, {this.showIcon = true, this.emoji});

  final String value;
  final bool showIcon;

  /// Tema de la propia noticia; sustituye al emoji genérico de la categoría.
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    final category = _newsCategory(value);
    return Semantics(
      label: '${emoji ?? category.emoji} ${category.label}',
      excludeSemantics: true,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (showIcon) _NewsCategoryIcon(value, emoji: emoji),
          _NewsPill(
            category.label,
            category.tint,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          ),
        ],
      ),
    );
  }
}

class _NewsCategoryIcon extends StatelessWidget {
  const _NewsCategoryIcon(this.value, {this.emoji});

  final String value;
  final String? emoji;

  @override
  Widget build(BuildContext context) {
    final category = _newsCategory(value);
    return DecoratedBox(
      decoration: BoxDecoration(
          shape: BoxShape.circle, color: _newsFill(context, category.tint)),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child:
            Text(emoji ?? category.emoji, style: _newsText(context, size: 28)),
      ),
    );
  }
}

class _NewsIndexEntry extends StatelessWidget {
  const _NewsIndexEntry({
    super.key,
    required this.item,
    required this.featured,
    required this.selected,
    required this.readingLabel,
    required this.onSelect,
  });

  final NewsItem item;
  final bool featured;
  final bool selected;
  final String? readingLabel;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final category = _newsCategory(item.category);
    final active = selected || readingLabel != null;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: _newsFill(
            context, selected ? _NewsColors.teal : AppColors.surfaceCard),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: active ? _NewsColors.action : _newsBorder(context),
            width: active ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onSelect,
          focusColor: _NewsColors.action.withValues(alpha: .20),
          splashFactory: MediaQuery.disableAnimationsOf(context)
              ? NoSplash.splashFactory
              : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                children: [
                  ExcludeSemantics(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _newsFill(context, category.tint),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(item.emoji ?? category.emoji,
                            style: _newsText(context, height: 1.1)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            _NewsPill(category.label, category.tint),
                            if (featured)
                              const _NewsPill(
                                  '⭐ Noticia del día', _NewsColors.gold),
                            if (readingLabel case final label?)
                              _NewsPill(label, _NewsColors.teal),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          item.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: _newsText(context,
                              weight: FontWeight.w800, height: 1.15),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NewsPill extends StatelessWidget {
  const _NewsPill(this.label, this.color,
      {this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 2)});

  final String label;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: _newsFill(context, color),
      ),
      child: Padding(
        padding: padding,
        child: Text(label, style: _newsText(context, weight: FontWeight.w700)),
      ),
    );
  }
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({
    super.key,
    required this.item,
    required this.featured,
    required this.selected,
    required this.expanded,
    required this.readingLabel,
    required this.onSelect,
    required this.showVoice,
    required this.onListen,
    required this.onOpen,
  });

  final NewsItem item;
  final bool featured;
  final bool selected;
  final bool expanded;
  final String? readingLabel;
  final VoidCallback onSelect;
  final bool showVoice;
  final VoidCallback? onListen;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final reading = readingLabel != null;
    final shape =
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(24));
    return AnimatedContainer(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      decoration: ShapeDecoration(
        color: _newsFill(
            context, featured ? _NewsColors.gold : AppColors.surfaceCard),
        shape: shape.copyWith(
          side: BorderSide(
            color: reading || selected
                ? _NewsColors.action
                : featured
                    ? _NewsColors.goldBorder
                    : _newsBorder(context),
            width: reading
                ? 3
                : selected
                    ? 2
                    : 1,
          ),
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              container: true,
              button: true,
              selected: selected,
              expanded: expanded,
              child: InkWell(
                onTap: onSelect,
                splashFactory: MediaQuery.disableAnimationsOf(context)
                    ? NoSplash.splashFactory
                    : null,
                focusColor: _NewsColors.action.withValues(alpha: .20),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16, featured ? 18 : 14, 16, 8),
                  child: _NewsContent(
                    item: item,
                    featured: featured,
                    large: expanded,
                    readingLabel: readingLabel,
                    expandIcon:
                        expanded ? Icons.expand_less : Icons.expand_more,
                  ),
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(16, 4, 16, expanded ? 22 : 16),
              child: _NewsActions(
                item: item,
                showVoice: showVoice,
                onListen: onListen,
                onOpen: onOpen,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NewsDetail extends StatelessWidget {
  const _NewsDetail({
    super.key,
    required this.item,
    required this.featured,
    required this.readingLabel,
    required this.showVoice,
    required this.onListen,
    required this.onOpen,
  });

  final NewsItem item;
  final bool featured;
  final String? readingLabel;
  final bool showVoice;
  final VoidCallback? onListen;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return _NewsSurface(
      color: _newsFill(
          context, featured ? _NewsColors.gold : AppColors.surfaceCard),
      border: readingLabel != null
          ? _NewsColors.action
          : featured
              ? _NewsColors.goldBorder
              : _newsBorder(context),
      child: LayoutBuilder(builder: (context, limits) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: ListView(
                key: ValueKey<Key?>(key),
                primary: false,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  _NewsContent(
                    item: item,
                    featured: featured,
                    featuredSize: 24,
                    readingLabel: readingLabel,
                    large: true,
                  ),
                ],
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: limits.maxHeight),
              child: SingleChildScrollView(
                primary: false,
                padding: const EdgeInsets.only(top: 12),
                child: _NewsActions(
                  item: item,
                  showVoice: showVoice,
                  onListen: onListen,
                  onOpen: onOpen,
                  keepTogether: true,
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}

class _NewsContent extends StatelessWidget {
  const _NewsContent({
    required this.item,
    required this.featured,
    required this.large,
    required this.readingLabel,
    this.expandIcon,
    this.featuredSize = 20,
  });

  final NewsItem item;
  final bool featured;
  final bool large;
  final String? readingLabel;
  final IconData? expandIcon;
  final double featuredSize;

  @override
  Widget build(BuildContext context) {
    final candidate = item.imageUrl;
    final imageUrl =
        candidate != null && isNewsImageUrl(candidate) ? candidate : null;
    final image = [
      if (imageUrl != null) ...[
        _NewsImage(item: item, uri: imageUrl),
        if (item.imageCredit case final credit?) ...[
          const SizedBox(height: 6),
          Text(
              'Imagen: ${credit.replaceFirst(RegExp(r'^(?:Imagen:\s*)+', caseSensitive: false), '')}',
              style: _newsText(context, color: _newsSecondary(context))),
        ],
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!large && image.isNotEmpty) ...[
          ...image,
          const SizedBox(height: 12),
        ],
        if (featured) ...[
          Text(
            'Noticia del día',
            style:
                _newsText(context, size: featuredSize, weight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                child: _NewsCategory(item.category,
                    showIcon: imageUrl == null, emoji: item.emoji)),
            if (expandIcon != null)
              ExcludeSemantics(
                  child: Icon(expandIcon, size: 28, color: _newsInk(context))),
          ],
        ),
        if (readingLabel case final label?) ...[
          const SizedBox(height: 6),
          Text(label, style: _newsText(context, weight: FontWeight.w800)),
        ],
        const SizedBox(height: 8),
        Semantics(
          header: true,
          child: Text(
            item.title,
            style: _newsText(
              context,
              size: large
                  ? 34
                  : featured
                      ? 32
                      : 28,
              weight: FontWeight.w800,
              height: 1.2,
            ),
          ),
        ),
        if (item.summary.isNotEmpty) ...[
          SizedBox(height: large ? 12 : 8),
          Text(item.summary, style: _newsText(context, size: large ? 24 : 20)),
        ],
        if (large && image.isNotEmpty) ...[
          const SizedBox(height: 12),
          ...image,
        ],
        SizedBox(height: large ? 12 : 8),
        Text(
          'Fuente: ${item.sourceName} · ${item.dateLabel}',
          style: _newsText(context, color: _newsSecondary(context)),
        ),
      ],
    );
  }
}

class _NewsActions extends StatelessWidget {
  const _NewsActions({
    required this.item,
    required this.showVoice,
    required this.onListen,
    required this.onOpen,
    this.keepTogether = false,
  });

  final NewsItem item;
  final bool showVoice;
  final VoidCallback? onListen;
  final VoidCallback onOpen;
  final bool keepTogether;

  @override
  Widget build(BuildContext context) {
    final source = _NewsButton(
      'Leer la nota',
      onOpen,
      semanticLabel: 'Leer la nota: ${item.title}',
    );
    if (!showVoice) {
      return Align(alignment: Alignment.centerLeft, child: source);
    }
    final listen = _NewsButton('Escuchar', onListen,
        semanticLabel: 'Escuchar ${item.title}');
    return LayoutBuilder(builder: (context, limits) {
      final scale = MediaQuery.textScalerOf(context).scale(20) / 20;
      final rowWidth = keepTogether ? 220 : 280;
      if (limits.maxWidth >= rowWidth * scale) {
        return Row(children: [
          Flexible(flex: 2, child: listen),
          const SizedBox(width: 8),
          Flexible(flex: 3, child: source),
        ]);
      }
      return Wrap(spacing: 8, runSpacing: 8, children: [listen, source]);
    });
  }
}

class _NewsSurface extends StatelessWidget {
  const _NewsSurface({
    required this.child,
    this.color = AppColors.surfaceCard,
    this.border = _NewsColors.border,
  });

  final Widget child;
  final Color color;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _newsFill(context, color),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color:
                border == _NewsColors.border ? _newsBorder(context) : border),
      ),
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    );
  }
}

class _NewsLoading extends StatelessWidget {
  const _NewsLoading();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      label: 'Cargando noticias',
      excludeSemantics: true,
      child: LayoutBuilder(builder: (context, limits) {
        const gap = 12.0;
        final width = limits.maxWidth >= 568
            ? (limits.maxWidth - gap) / 2
            : limits.maxWidth;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var index = 0; index < 2; index++)
              SizedBox(
                key: ValueKey('news-skeleton-$index'),
                width: width,
                child: const _NewsSurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SkeletonBlock(width: 48, height: 48),
                      SizedBox(height: 16),
                      _SkeletonBlock(width: 210, height: 26),
                      SizedBox(height: 12),
                      _SkeletonBlock(width: double.infinity, height: 14),
                      SizedBox(height: 8),
                      _SkeletonBlock(width: 150, height: 14),
                    ],
                  ),
                ),
              ),
          ],
        );
      }),
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({required this.width, required this.height});

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: _newsFill(context, _NewsColors.cream),
        borderRadius: BorderRadius.circular(height / 2),
      ),
    );
  }
}

class _NewsStatus extends StatelessWidget {
  const _NewsStatus(this.icon, this.message, this.button, this.onRefresh);

  factory _NewsStatus.empty(VoidCallback onRefresh) => _NewsStatus(
        Icons.wb_sunny_outlined,
        'Hoy no hay noticias nuevas. Vuelve más tarde 🌤️',
        'Actualizar',
        onRefresh,
      );

  factory _NewsStatus.error(Object error, VoidCallback onRefresh) {
    if (error is ApiException && error.statusCode == 403) {
      return _NewsStatus(
        Icons.lock_outline,
        'Noticias está disponible para adultos mayores y familiares. Revisa tu perfil.',
        'Reintentar',
        onRefresh,
      );
    }
    if (error is ApiException && error.code == 'NETWORK_ERROR') {
      return _NewsStatus(
        Icons.wifi_off_outlined,
        'No hay conexión. Revisa tu conexión a internet y vuelve a intentarlo.',
        'Reintentar',
        onRefresh,
      );
    }
    return _NewsStatus(
      Icons.refresh,
      'No pudimos cargar las noticias. Inténtalo de nuevo.',
      'Reintentar',
      onRefresh,
    );
  }

  final IconData icon;
  final String message;
  final String button;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return _NewsSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
              child: Icon(icon, size: 36, color: _newsInk(context))),
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Text(message,
                style: _newsText(context, weight: FontWeight.w700)),
          ),
          const SizedBox(height: 16),
          _NewsButton(button, onRefresh),
        ],
      ),
    );
  }
}

class _NewsPlayer extends StatelessWidget {
  const _NewsPlayer({
    super.key,
    required this.wide,
    required this.title,
    required this.paused,
    required this.onPrevious,
    required this.onToggle,
    required this.onNext,
  });

  final bool wide;
  final String title;
  final bool paused;
  final VoidCallback? onPrevious;
  final VoidCallback? onToggle;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        border: Border(top: BorderSide(color: _newsBorder(context))),
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          primary: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: LayoutBuilder(builder: (context, limits) {
              final status = Semantics(
                liveRegion: true,
                child: Text(
                  paused ? 'En pausa: $title' : 'Leyendo: $title',
                  style: _newsText(context, weight: FontWeight.w800),
                ),
              );
              final controls = Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _NewsButton('Anterior', onPrevious, round: true),
                  _NewsButton(
                    paused ? 'Reanudar' : 'Pausar',
                    onToggle,
                    primary: true,
                    round: true,
                  ),
                  _NewsButton('Siguiente', onNext, round: true),
                ],
              );
              final inline = limits.maxWidth >= 720 &&
                  MediaQuery.textScalerOf(context).scale(20) <= 26;
              if (wide || inline) {
                return Row(
                  children: [
                    Expanded(flex: wide ? 4 : 1, child: status),
                    const SizedBox(width: 12),
                    if (wide) Flexible(flex: 6, child: controls) else controls,
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [status, const SizedBox(height: 8), controls],
              );
            }),
          ),
        ),
      ),
    );
  }
}
