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

class CaregiverCard extends StatelessWidget {
  const CaregiverCard(
      {super.key,
      required this.item,
      required this.repository,
      required this.open,
      required this.contact});
  final Map<String, dynamic> item;
  final MarketRepository repository;
  final VoidCallback? open, contact;
  @override
  Widget build(BuildContext context) {
    final name = item['display_name'] as String? ?? 'Perfil sin nombre';
    return Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
            key: Key('listing-${item['caregiver_id']}'),
            onTap: open,
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ProfessionalAvatar(
                                key: ValueKey(item['caregiver_id']),
                                repository: repository,
                                path:
                                    '/caregivers/${item['caregiver_id']}/assets/avatar',
                                name: name,
                                load: item['has_avatar'] == true,
                                radius: 32),
                            const SizedBox(width: 12),
                            Expanded(
                                child: Text(name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                            fontWeight: FontWeight.bold)))
                          ]),
                      const SizedBox(height: 12),
                      if (item['featured'] == true)
                        const Padding(
                            padding: EdgeInsets.only(bottom: 8),
                            child: MarketBadge('Destacada', highlight: true)),
                      if (item['services'] is String)
                        Text(item['services'] as String,
                            style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 8),
                      MarketRating(item: item),
                      const SizedBox(height: 12),
                      Wrap(spacing: 6, runSpacing: 6, children: [
                        if (item['commune'] is String &&
                            '${item['commune']}'.trim().isNotEmpty)
                          MarketBadge('Zona: ${item['commune']}'),
                        if (item['years_experience'] is num)
                          MarketBadge(
                              '${item['years_experience']} años de experiencia'),
                        if (item['availability'] is String &&
                            '${item['availability']}'.trim().isNotEmpty)
                          MarketBadge(
                              'Disponibilidad: ${item['availability']}'),
                      ]),
                      const SizedBox(height: 16),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        OutlinedButton(
                            onPressed: open,
                            style: OutlinedButton.styleFrom(
                                minimumSize: const Size(120, 48)),
                            child: const Text('Ver perfil')),
                        FilledButton(
                            key: Key('contact-${item['caregiver_id']}'),
                            onPressed: contact,
                            style: FilledButton.styleFrom(
                                minimumSize: const Size(120, 48)),
                            child: const Text('Contactar')),
                      ]),
                    ]))));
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
