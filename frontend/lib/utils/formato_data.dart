const _diasSemana = [
  'Segunda-feira',
  'Terça-feira',
  'Quarta-feira',
  'Quinta-feira',
  'Sexta-feira',
  'Sábado',
  'Domingo',
];

/// 06/12/2026
String formatarData(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

/// Domingo, 06/12/2026
String formatarDataComDia(DateTime d) => '${_diasSemana[d.weekday - 1]}, ${formatarData(d)}';
