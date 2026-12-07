import '../../../../core/diagnostics/usage_events.dart';
import '../../../../core/theme/app_colors.dart';
import 'package:flutter/material.dart';
import '../../../notifications/help_alarm_screen.dart';
import '../../../notifications/phone_setup_screen.dart';

class ElderHome extends StatelessWidget {
  const ElderHome({
    super.key,
    required this.name,
    required this.onSelect,
    required this.overview,
    this.patientId,
    this.reminders,
    this.phonePush,
    this.onDraft,
    this.wearable,
  });

  final String name;
  final ValueChanged<int> onSelect;
  final ValueChanged<String>? onDraft;
  final Widget overview;
  final String? patientId;
  final Widget? reminders, phonePush, wearable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final date =
        MaterialLocalizations.of(context).formatFullDate(DateTime.now());
    final welcome = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        color: colors.primaryContainer,
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.favorite_rounded,
                color: AppColors.heartFor(theme.brightness), size: 30),
            const SizedBox(height: 8),
            Semantics(
              header: true,
              child: Text(
                '¡Hola, $name!',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: colors.onPrimaryContainer,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(date, style: TextStyle(color: colors.onPrimaryContainer)),
          ],
        ),
      ),
    );

    final shortcuts = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text('Mi espacio', style: theme.textTheme.titleLarge),
        ),
        const SizedBox(height: 8),
        for (final (id, label, description, icon, index, tone) in [
          (
            'home-chat',
            'Familia',
            'Habla y escucha a tu familia',
            Icons.chat_bubble_outline_rounded,
            1,
            SectionTone.chat,
          ),
          (
            'elder-photos',
            'Fotos',
            'Recuerdos de tu círculo',
            Icons.photo_library_outlined,
            5,
            SectionTone.photos,
          ),
          (
            'elder-entertainment',
            'Entretenimiento',
            'Juegos, chistes y adivinanzas',
            Icons.extension_outlined,
            10,
            SectionTone.circle,
          ),
          (
            'elder-news',
            'Alegrías 📰',
            'Buenas noticias para tu día',
            Icons.newspaper_outlined,
            11,
            SectionTone.joy,
          ),
          (
            'circle-tab-agenda',
            'Mis actividades',
            'Horarios y actividades',
            Icons.calendar_month_outlined,
            3,
            SectionTone.agenda,
          ),
          (
            'circle-tab-health',
            'Mis cuidados',
            'Medicamentos, controles y monitoreo',
            Icons.favorite_border_rounded,
            4,
            SectionTone.health,
          ),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                key: Key(id),
                minTileHeight: 68,
                leading: DecoratedBox(
                  decoration: BoxDecoration(
                    color: tone.tint(context),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(9),
                    child: Icon(icon, color: colors.onSurface),
                  ),
                ),
                title: Text(
                  label,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                subtitle: Text(description),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => onSelect(index),
              ),
            ),
          ),
      ],
    );

    final personal = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onDraft != null) ...[
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 60),
              backgroundColor: colors.errorContainer,
              foregroundColor: colors.onErrorContainer,
              textStyle: theme.textTheme.titleMedium?.copyWith(fontSize: 20),
            ),
            onPressed: () => _askForHelp(context),
            icon: const Icon(Icons.volunteer_activism_outlined),
            label: const Text('Necesito ayuda'),
          ),
          const SizedBox(height: 12),
        ],
        welcome,
        if (patientId != null)
          PhoneNoticeSummary(patient: patientId, circleName: name),
        if (phonePush != null) phonePush!,
        if (reminders != null) reminders!,
        if (onDraft != null) ...[
          const SizedBox(height: 14),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      '¿Cómo te sientes hoy?',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 4),
                  const Text('Si quieres, cuéntaselo a tu familia.'),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      // El color acompaña al emoji y al texto; nunca informa solo.
                      for (final (emoji, label, tone) in const [
                        ('😊', 'Bien', SectionTone.good),
                        ('😐', 'Regular', SectionTone.neutral),
                        ('😔', 'Mal', SectionTone.bad),
                      ])
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(0, 56),
                            backgroundColor: tone.tint(context),
                            foregroundColor: colors.onSurface,
                            side: BorderSide(color: colors.outlineVariant),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                          ),
                          onPressed: () => _checkIn(context, label),
                          icon: ExcludeSemantics(
                              child: Text(
                            emoji,
                            style: const TextStyle(
                                fontSize: 24,
                                height: 1.1,
                                fontFamilyFallback: ['Segoe UI Emoji']),
                          )),
                          label: Text(
                            label,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: LayoutBuilder(
          builder: (context, box) {
            final twoColumns = box.maxWidth >= 740 &&
                MediaQuery.textScalerOf(context).scale(16) <= 24;
            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                twoColumns ? 28 : 16,
                12,
                twoColumns ? 28 : 16,
                28,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (twoColumns)
                    Row(
                      key: const Key('elder-two-columns'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              personal,
                              const SizedBox(height: 12),
                              overview,
                              if (wearable != null) wearable!,
                            ],
                          ),
                        ),
                        const SizedBox(width: 24),
                        Expanded(child: shortcuts),
                      ],
                    )
                  else ...[
                    personal,
                    const SizedBox(height: 14),
                    shortcuts,
                    const SizedBox(height: 12),
                    overview,
                    if (wearable != null) wearable!,
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _checkIn(BuildContext context, String mood) async {
    final message = await showDialog<String>(
      context: context,
      builder: (context) => _ElderCheckIn(mood: mood),
    );
    if (context.mounted && message != null) onDraft?.call(message);
  }

  Future<void> _askForHelp(BuildContext context) async {
    final action = await showDialog<String>(
      context: context,
      builder: (context) => UsageScreen(
          feature: UsageFeature.sos,
          child: AlertDialog(
            scrollable: true,
            title: const Text('Necesito ayuda'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'En Android sonará una alarma en este teléfono y se intentará avisar a tu círculo. Si es urgente, llama al 131.'),
                TextButton(
                  onPressed: () => Navigator.pop(context, 'chat'),
                  child: const Text('Preparar mensaje'),
                ),
              ],
            ),
            actions: [
              TextButton(
                style: TextButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: () => Navigator.pop(context),
                child: const Text('Volver'),
              ),
              if (patientId != null)
                FilledButton(
                  style:
                      FilledButton.styleFrom(minimumSize: const Size(56, 56)),
                  onPressed: () => Navigator.pop(context, 'alarm'),
                  child: const Text('Activar alarma y avisar'),
                ),
            ],
          )),
    );
    if (!context.mounted) return;
    final prepare = action == 'chat' ||
        (action == 'alarm' &&
            await Navigator.of(context).push<bool>(MaterialPageRoute(
                  builder: (_) => HelpAlarmScreen(patientId: patientId!),
                )) ==
                true);
    if (context.mounted && prepare) {
      onDraft?.call('Necesito ayuda. ¿Pueden contactarme?');
    }
  }
}

class _ElderCheckIn extends StatefulWidget {
  const _ElderCheckIn({required this.mood});

  final String mood;

  @override
  State<_ElderCheckIn> createState() => _ElderCheckInState();
}

class _ElderCheckInState extends State<_ElderCheckIn> {
  static const levels = ['Nada', 'Leve', 'Moderada', 'Intensa'];
  int? _pain;
  int? _stiffness;

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('Cuéntale cómo estás'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ánimo: ${widget.mood}'),
            const SizedBox(height: 8),
            const Text(
              'Puedes agregar estos detalles si quieres. Tú decides si envías el mensaje.',
            ),
            const SizedBox(height: 12),
            _level('Dolor', _pain, (value) => setState(() => _pain = value)),
            const SizedBox(height: 12),
            _level(
              'Rigidez',
              _stiffness,
              (value) => setState(() => _stiffness = value),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(
              context,
              [
                'Hoy me siento ${widget.mood.toLowerCase()}.',
                if (_pain case final level?)
                  'Dolor: ${_label('Dolor', level).toLowerCase()}.',
                if (_stiffness case final level?)
                  'Rigidez: ${levels[level].toLowerCase()}.',
              ].join(' '),
            ),
            child: const Text('Preparar mensaje'),
          ),
        ],
      );

  String _label(String field, int index) => field == 'Dolor'
      ? const ['Nada', 'Leve', 'Moderado', 'Intenso'][index]
      : levels[index];

  Widget _level(String field, int? selected, ValueChanged<int?> onSelect) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(field, style: Theme.of(context).textTheme.titleMedium),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var index = 0; index < levels.length; index++)
                ChoiceChip(
                  label: Text(_label(field, index)),
                  selected: selected == index,
                  onSelected: (active) => onSelect(active ? index : null),
                ),
            ],
          ),
        ],
      );
}
