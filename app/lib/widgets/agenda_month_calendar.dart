import 'package:flutter/material.dart';

/// Sunday-first monthly calendar. Civil dates never depend on the device zone.
class AgendaMonthCalendar extends StatelessWidget {
  const AgendaMonthCalendar(
      {super.key,
      required this.month,
      required this.selected,
      required this.today,
      required this.onSelect,
      required this.onMonth,
      required this.onToday,
      required this.hasEvent});
  final DateTime month, selected, today;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<int> onMonth;
  final VoidCallback onToday;
  final bool Function(DateTime) hasEvent;
  static const months = [
    'Janeiro',
    'Fevereiro',
    'Março',
    'Abril',
    'Maio',
    'Junho',
    'Julho',
    'Agosto',
    'Setembro',
    'Outubro',
    'Novembro',
    'Dezembro'
  ];
  static String dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final offset = DateTime(month.year, month.month).weekday % 7;
    final count = DateTime(month.year, month.month + 1, 0).day;
    return Column(children: [
      Row(children: [
        IconButton(
            tooltip: 'Mês anterior',
            onPressed: () => onMonth(-1),
            icon: const Icon(Icons.chevron_left)),
        Expanded(
            child: Text('${months[month.month - 1]} ${month.year}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium)),
        IconButton(
            tooltip: 'Próximo mês',
            onPressed: () => onMonth(1),
            icon: const Icon(Icons.chevron_right)),
      ]),
      Align(
          alignment: Alignment.centerRight,
          child: TextButton(onPressed: onToday, child: const Text('Hoje'))),
      Row(children: [
        for (final day in ['Dom', 'Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb'])
          Expanded(
              child: Center(
                  child: Text(day,
                      style: Theme.of(context).textTheme.labelMedium)))
      ]),
      const SizedBox(height: 8),
      GridView.builder(
          key: const ValueKey('month-grid'),
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7, mainAxisExtent: 52),
          itemCount: ((offset + count + 6) ~/ 7) * 7,
          itemBuilder: (context, index) {
            final number = index - offset + 1;
            if (number < 1 || number > count) return const SizedBox.shrink();
            final day = DateTime(month.year, month.month, number);
            final chosen = dateKey(day) == dateKey(selected);
            final isToday = dateKey(day) == dateKey(today);
            final marked = hasEvent(day);
            return Semantics(
              selected: chosen,
              label:
                  '${day.day}/${day.month}/${day.year}${isToday ? ', hoje' : ''}${marked ? ', com eventos' : ''}',
              child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Material(
                    color: chosen ? scheme.primary : scheme.surface,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: isToday
                            ? BorderSide(color: scheme.primary, width: 2)
                            : BorderSide.none),
                    child: InkWell(
                        key: ValueKey('day-${dateKey(day)}'),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => onSelect(day),
                        child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text('$number',
                                  style: TextStyle(
                                      color: chosen
                                          ? scheme.onPrimary
                                          : scheme.onSurface,
                                      fontWeight: isToday || chosen
                                          ? FontWeight.bold
                                          : FontWeight.normal)),
                              SizedBox(
                                  height: 6,
                                  child: marked
                                      ? Center(
                                          child: Container(
                                              width: 4,
                                              height: 4,
                                              decoration: BoxDecoration(
                                                  shape: BoxShape.circle,
                                                  color: chosen
                                                      ? scheme.onPrimary
                                                      : scheme.primary)))
                                      : null),
                            ])),
                  )),
            );
          }),
    ]);
  }
}
