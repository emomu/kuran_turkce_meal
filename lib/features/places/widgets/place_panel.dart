import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/app_providers.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../data/models/quran_place.dart';
import '../../../shared/widgets/pressable.dart';
import '../../reader/view/reader_screen.dart' show CupertinoStyleLoader;
import '../providers/place_providers.dart';

/// Haritada seçilen yerin paneli.
///
/// AKIŞ
/// ----
/// - Yerde kutsal mekân varsa (Mekke → Kâbe, Mescid-i Haram…) önce onlar
///   listelenir; birine dokununca panel o mekânın ayetlerine geçer. Altta
///   yerin kendi ayetleri durur.
/// - Kutsal mekân yoksa doğrudan yerin ayetleri listelenir.
/// - Kutsal mekânın panelinde bağlı olduğu yere dönüş bağlantısı vardır.
///
/// Ayete dokununca okuma ekranı o ayette açılır.
///
/// Panel haritanın üstünde, sürüklenebilir bir yaprak: harita arkada
/// kullanılabilir kalır, başka bir yere dokunmak paneli o yere geçirir.
class PlacePanel extends ConsumerWidget {
  const PlacePanel({
    super.key,
    required this.place,
    required this.onSelect,
    required this.onClose,
  });

  final QuranPlace place;
  final ValueChanged<QuranPlace> onSelect;
  final VoidCallback onClose;

  /// Panelin açılıştaki yüksekliği (ekranın oranı). Harita seçilen yeri bu
  /// payın üstüne yerleştirir; ikisi aynı sabiti kullanır.
  static const initialSize = 0.4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final lang = context.locale.languageCode;
    final repo = ref.watch(placeDataProvider).valueOrNull;
    final sites = place.isSite || repo == null
        ? const <QuranPlace>[]
        : repo.sitesOf(place.id);
    final parent = place.parentId == null ? null : repo?.byId(place.parentId!);
    final ayahs = ref.watch(placeAyahsProvider(place.id));
    final prophets = ref.watch(prophetDataProvider).valueOrNull;
    final note = place.noteFor(lang);

    return DraggableScrollableSheet(
      initialChildSize: initialSize,
      minChildSize: 0.18,
      maxChildSize: 0.92,
      snap: true,
      snapSizes: const [initialSize],
      builder: (context, scrollController) => DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(Radii.xl),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.12),
              blurRadius: 16,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        // Başlık (tutamaç, geri bağlantısı, ad, kapatma) sabit durur; not,
        // çipler ve ayetler altından kayar. Kaydırılan listenin içinde bir
        // sabit başlık olarak durur ki panel ondan tutulup sürüklenebilsin.
        child: ClipRRect(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(Radii.xl),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final header = _PanelHeader(
                title: place.nameFor(lang),
                parentName: parent?.nameFor(lang),
                onParent: parent == null ? null : () => onSelect(parent),
                onClose: onClose,
              );
              return CustomScrollView(
                controller: scrollController,
                slivers: [
                  SliverPersistentHeader(
                    pinned: true,
                    delegate: _PinnedHeader(
                      height: header.heightFor(
                        context,
                        constraints.maxWidth - Insets.screenGutter * 2,
                      ),
                      color: theme.colorScheme.surface,
                      divider: theme.dividerColor,
                      child: header,
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      Insets.screenGutter,
                      0,
                      Insets.screenGutter,
                      MediaQuery.paddingOf(context).bottom + Insets.xl,
                    ),
                    sliver: SliverList.list(
                      children: [
                        if (place.isDisputed) ...[
                          const SizedBox(height: Insets.xxs),
                          _DisputedBadge(),
                        ],
                        if (note != null) ...[
                          const SizedBox(height: Insets.xs),
                          Text(
                            note,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.65,
                              ),
                              height: 1.45,
                            ),
                          ),
                        ],
                        if (prophets != null &&
                            place.prophetIds.isNotEmpty) ...[
                          const SizedBox(height: Insets.sm),
                          Wrap(
                            spacing: Insets.xs,
                            runSpacing: Insets.xs,
                            children: [
                              for (final id in place.prophetIds)
                                if (prophets.byId(id) case final prophet?)
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.groups_2_rounded,
                                      size: 16,
                                    ),
                                    label: Text(prophet.nameFor(lang)),
                                    onPressed: () => context.push('/kissa/$id'),
                                    visualDensity: VisualDensity.compact,
                                    // Görünmez 48 px dokunma payı çip sıraları arasında
                                    // ve altta fazladan boşluk açıyordu.
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                            ],
                          ),
                        ],
                        if (sites.isNotEmpty) ...[
                          _SectionHeading('places.sitesHeading'.tr()),
                          for (final site in sites)
                            _SiteTile(
                              site: site,
                              lang: lang,
                              onTap: () => onSelect(site),
                            ),
                        ],
                        _SectionHeading(
                          'places.ayahsHeading'.tr(),
                          trailing: 'places.ayahCount'.tr(
                            args: ['${place.ayahIds.length}'],
                          ),
                        ),
                        ...ayahs.when(
                          loading: () => const [
                            Padding(
                              padding: EdgeInsets.all(Insets.lg),
                              child: Center(child: CupertinoStyleLoader()),
                            ),
                          ],
                          error: (error, _) => [Text('$error')],
                          data: (data) => [
                            for (final e in data.named)
                              _AyahEntry(entry: e, lang: lang),
                            // Adı geçmese de bu yerde geçen olaylar. Kesin olanlardan
                            // ayrı durur: derlemedir, kaynağına göre yoruma dayanabilir.
                            if (data.related.isNotEmpty) ...[
                              _SectionHeading(
                                'places.relatedHeading'.tr(),
                                trailing: 'places.ayahCount'.tr(
                                  args: [
                                    '${data.related.fold<int>(0, (n, g) => n + g.entries.length)}',
                                  ],
                                ),
                              ),
                              Text(
                                'places.relatedNote'.tr(),
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurface.withValues(
                                    alpha: 0.6,
                                  ),
                                  height: 1.4,
                                ),
                              ),
                              for (final group in data.related)
                                _RelatedGroup(
                                  key: ValueKey('${place.id}/${group.about}'),
                                  group: group,
                                  lang: lang,
                                ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Panelin sabit başlığı: tutamaç, bağlı olduğu yere dönüş, ad ve kapatma.
class _PanelHeader extends StatelessWidget {
  const _PanelHeader({
    required this.title,
    required this.parentName,
    required this.onParent,
    required this.onClose,
  });

  final String title;
  final String? parentName;
  final VoidCallback? onParent;
  final VoidCallback onClose;

  static const _top = Insets.xs;
  static const _grabber = 4.0;
  static const _grabberGap = Insets.sm;
  static const _parentLink = 32.0;
  static const _closeButton = 40.0;
  static const _bottom = Insets.sm;
  static const _titleLines = 2;

  TextStyle? _titleStyle(BuildContext context) =>
      Theme.of(context).textTheme.headlineSmall;

  /// Başlığın yüksekliği. Sabit başlık yüksekliğini önceden bilmek ister;
  /// ad uzunsa ("Meş'ar-i Haram (Müzdelife)") iki satıra iner, bu yüzden
  /// metnin gerçek boyu ölçülür.
  double heightFor(BuildContext context, double width) {
    final painter = TextPainter(
      text: TextSpan(text: title, style: _titleStyle(context)),
      maxLines: _titleLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width - _closeButton - Insets.xs);
    final titleHeight = painter.height < _closeButton
        ? _closeButton
        : painter.height;
    painter.dispose();
    return (_top +
            _grabber +
            _grabberGap +
            (parentName == null ? 0 : _parentLink) +
            titleHeight +
            _bottom)
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Insets.screenGutter,
        _top,
        Insets.screenGutter,
        _bottom,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 36,
              height: _grabber,
              margin: const EdgeInsets.only(bottom: _grabberGap),
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(Radii.pill),
              ),
            ),
          ),
          // Mekânsa üstte bağlı olduğu yer (dönüş bağlantısı). Dokunma payı
          // (48 px) başlığın üstünde boş bir şerit bırakıyordu; bağlantı
          // kendi boyunda durur.
          if (parentName != null)
            SizedBox(
              height: _parentLink,
              child: TextButton.icon(
                onPressed: onParent,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, _parentLink),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 14),
                label: Text(parentName!),
              ),
            ),
          // Başlık ve kapatma düğmesi aynı hizada; düğmenin ikonu içeriğin
          // sağ kenarına oturur (dokunma alanı kenar boşluğuna taşar).
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    title,
                    style: _titleStyle(context),
                    maxLines: _titleLines,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: Insets.xs),
                Transform.translate(
                  offset: const Offset(Insets.xs, 0),
                  child: IconButton(
                    onPressed: onClose,
                    icon: const Icon(Icons.close_rounded),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    style: IconButton.styleFrom(
                      minimumSize: const Size(_closeButton, _closeButton),
                      padding: EdgeInsets.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// [_PanelHeader]'ı listenin üstünde sabit tutar. Altından içerik kayınca
/// ince bir çizgi belirir; başlığın nerede bittiği görülür.
class _PinnedHeader extends SliverPersistentHeaderDelegate {
  _PinnedHeader({
    required this.height,
    required this.color,
    required this.divider,
    required this.child,
  });

  final double height;
  final Color color;
  final Color divider;
  final Widget child;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        border: Border(
          bottom: BorderSide(
            color: overlaps ? divider : Colors.transparent,
            width: 0.5,
          ),
        ),
      ),
      child: child,
    );
  }

  @override
  bool shouldRebuild(_PinnedHeader old) =>
      old.height != height ||
      old.color != color ||
      old.divider != divider ||
      old.child != child;
}

class _DisputedBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(
          Icons.help_outline_rounded,
          size: 15,
          color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
        ),
        const SizedBox(width: Insets.xxs),
        Text(
          'places.disputed'.tr(),
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
          ),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title, {this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Insets.lg, bottom: Insets.xs),
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
          if (trailing != null)
            Text(
              trailing!,
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
              ),
            ),
        ],
      ),
    );
  }
}

class _SiteTile extends StatelessWidget {
  const _SiteTile({
    required this.site,
    required this.lang,
    required this.onTap,
  });

  final QuranPlace site;
  final String lang;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Insets.xs),
      child: Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Radii.md),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: Insets.sm,
            vertical: Insets.sm,
          ),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Row(
            children: [
              Icon(
                Icons.mosque_rounded,
                size: 18,
                // Haritadaki mekân işaretleriyle aynı altın.
                color: theme.brightness == Brightness.dark
                    ? AppColors.goldDark
                    : AppColors.goldLight,
              ),
              const SizedBox(width: Insets.sm),
              Expanded(
                child: Text(
                  site.nameFor(lang),
                  style: theme.textTheme.bodyLarge,
                ),
              ),
              Text(
                'places.ayahCount'.tr(args: ['${site.totalAyahCount}']),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                ),
              ),
              const SizedBox(width: Insets.xxs),
              Icon(
                Icons.chevron_right_rounded,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.35),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// İlgili ayetlerin bir grubu ("Bedir Savaşı"), açılıp kapanabilir.
///
/// Hepsi kapalı gelir: panel bir bakışta yerin hangi olaylarla anıldığını
/// konu başlıklarıyla gösterir (Mısır'da yüzlerce ayet de olsa liste kısa
/// kalır). Başlıkta konu ve ayet sayısı durur; kullanıcı ne açacağını
/// bilerek açar.
class _RelatedGroup extends StatefulWidget {
  const _RelatedGroup({super.key, required this.group, required this.lang});

  final RelatedEntries group;
  final String lang;

  @override
  State<_RelatedGroup> createState() => _RelatedGroupState();
}

class _RelatedGroupState extends State<_RelatedGroup> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = widget.group;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: Insets.sm),
          child: Pressable(
            onTap: () => setState(() => _open = !_open),
            scale: 0.99,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: Insets.xs),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.lang == 'en' ? group.aboutEn : group.about,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                  Text(
                    'places.ayahCount'.tr(args: ['${group.entries.length}']),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
                    ),
                  ),
                  const SizedBox(width: Insets.xxs),
                  AnimatedRotation(
                    turns: _open ? 0.5 : 0,
                    duration: Motion.fast,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: 20,
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_open)
          for (final e in group.entries)
            _AyahEntry(entry: e, lang: widget.lang),
      ],
    );
  }
}

class _AyahEntry extends StatelessWidget {
  const _AyahEntry({required this.entry, required this.lang});

  final PlaceAyahEntry entry;
  final String lang;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ayah = entry.ayah;
    return Pressable(
      onTap: () =>
          context.push('/sure/${ayah.surahNumber}?ayet=${ayah.ayahNumber}'),
      scale: 0.99,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: Insets.xs + 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${entry.surah.nameFor(lang)} ${ayah.numberLabel}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: Insets.xxs),
            Text(
              ayah.translationFor(lang),
              style: theme.textTheme.bodyMedium?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}
