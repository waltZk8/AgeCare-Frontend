import '../../core/theme/section_widgets.dart';
import 'package:flutter/material.dart';
import 'market_controller.dart';
import 'professional_photo.dart';
import 'caregiver_reviews_screen.dart';

class MarketRating extends StatelessWidget {
  const MarketRating({super.key, required this.item});
  final Map<String, dynamic> item;
  @override
  Widget build(BuildContext context) {
    final average = item['rating_average'], count = item['review_count'];
    return Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (average is num && count is num && count > 0)
            ExcludeSemantics(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
              for (var n = 0; n < 5; n++)
                Icon(
                    average - n >= .75
                        ? Icons.star
                        : average - n >= .25
                            ? Icons.star_half
                            : Icons.star_border,
                    size: 18,
                    color: Theme.of(context).colorScheme.primary)
            ])),
          Text(reviewSummary(item)),
        ]);
  }
}

class MarketBadge extends StatelessWidget {
  const MarketBadge(this.text, {super.key, this.highlight = false});
  final String text;
  final bool highlight;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
            color: highlight ? c.primaryContainer : c.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(18)),
        child: Text(text,
            style: TextStyle(
                color: highlight ? c.onPrimaryContainer : c.onSurface)));
  }
}

List<String> caregiverServices(String text) => text
    .split(RegExp(r'[,;\n]+'))
    .map((part) => part.trim())
    .where((part) => part.isNotEmpty)
    .toList(growable: false);

class CaregiverServices extends StatelessWidget {
  const CaregiverServices(this.value, {super.key});
  final String value;

  @override
  Widget build(BuildContext context) {
    final labels = caregiverServices(value);
    if (labels.length < 2) return Text(value);
    return Wrap(spacing: 8, runSpacing: 8, children: [
      for (final label in labels) MarketBadge(label),
    ]);
  }
}

class CaregiverHeader extends StatelessWidget {
  const CaregiverHeader(
      {super.key,
      required this.item,
      required this.repository,
      this.avatarPath,
      this.loadAvatar});
  final Map<String, dynamic> item;
  final MarketRepository repository;
  final String? avatarPath;
  final bool? loadAvatar;

  @override
  Widget build(BuildContext context) {
    final name = (item['display_name'] as String?)?.trim();
    final displayName =
        name == null || name.isEmpty ? 'Perfil sin nombre' : name;
    final theme = Theme.of(context);
    final commune = (item['commune'] as String?)?.trim();
    final years = item['years_experience'];
    final availability = (item['availability'] as String?)?.trim();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ProfessionalAvatar(
          key: ValueKey(item['caregiver_id']),
          repository: repository,
          path:
              avatarPath ?? '/caregivers/${item['caregiver_id']}/assets/avatar',
          name: displayName,
          load: loadAvatar ?? item['has_avatar'] == true,
          radius: 42,
        ),
        const SizedBox(width: 12),
        Expanded(
            child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(displayName,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: SectionTone.caregivers.accent(context),
                )),
            if (commune != null && commune.isNotEmpty)
              _CaregiverFact(Icons.location_on_outlined, 'Zona: $commune'),
          ],
        )),
      ]),
      const SizedBox(height: 10),
      MarketRating(item: item),
      if (item['featured'] == true) ...[
        const SizedBox(height: 8),
        const MarketBadge('Destacada', highlight: true),
      ],
      if (years is num)
        _CaregiverFact(Icons.work_outline, '$years años de experiencia'),
      if (availability != null && availability.isNotEmpty)
        _CaregiverFact(
            Icons.schedule_outlined, 'Disponibilidad: $availability'),
    ]);
  }
}

class _CaregiverFact extends StatelessWidget {
  const _CaregiverFact(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ExcludeSemantics(
              child: Icon(icon,
                  size: 20, color: SectionTone.caregivers.accent(context))),
          const SizedBox(width: 6),
          Expanded(child: Text(label)),
        ]),
      );
}

class CaregiverCard extends StatelessWidget {
  const CaregiverCard({
    super.key,
    required this.item,
    required this.repository,
    required this.open,
    required this.contact,
    this.preview = false,
  });
  final Map<String, dynamic> item;
  final MarketRepository repository;
  final VoidCallback? open, contact;
  final bool preview;

  @override
  Widget build(BuildContext context) {
    final services = (item['services'] as String?)?.trim() ?? '';
    final body = SectionSurface(
      tone: SectionTone.caregivers,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CaregiverHeader(
            item: item,
            repository: repository,
            avatarPath: preview ? '/profile/assets/avatar' : null,
            loadAvatar: preview ? true : null),
        if (services.isNotEmpty) ...[
          const SizedBox(height: 8),
          CaregiverServices(services),
        ],
        const SizedBox(height: 8),
        const Text('Perfil autodeclarado · Sin verificación profesional'),
        if (!preview) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(
              onPressed: open,
              style: OutlinedButton.styleFrom(minimumSize: const Size(120, 48)),
              child: const Text('Ver perfil'),
            ),
            FilledButton(
              key: Key('contact-${item['caregiver_id']}'),
              onPressed: contact,
              style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
              child: const Text('Contactar'),
            ),
          ]),
        ],
      ]),
    );
    if (preview) return body;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
            key: Key('listing-${item['caregiver_id']}'),
            borderRadius: BorderRadius.circular(16),
            onTap: open,
            child: body),
      ),
    );
  }
}

class MarketSkeletons extends StatelessWidget {
  const MarketSkeletons({super.key});
  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.surfaceContainerHighest;
    return Semantics(
      label: 'Cargando perfiles de cuidadores',
      child: ExcludeSemantics(
        child: Column(children: [
          for (var i = 0; i < 3; i++)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [
                        CircleAvatar(radius: 30, backgroundColor: color),
                        const SizedBox(width: 16),
                        Expanded(child: Container(height: 22, color: color))
                      ]),
                      const SizedBox(height: 16),
                      Container(height: 16, color: color),
                      const SizedBox(height: 12),
                      Container(height: 16, color: color),
                    ]),
              ),
            ),
        ]),
      ),
    );
  }
}
