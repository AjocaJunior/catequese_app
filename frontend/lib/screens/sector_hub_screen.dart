import 'package:flutter/material.dart';

import '../models/sector.dart';
import '../widgets/cartao_menu.dart';
import 'inventario_screen.dart';
import 'sector_historico_screen.dart';
import 'sector_membros_screen.dart';
import 'sector_presencas_screen.dart';
import 'sector_vigilias_screen.dart';

/// Entrada de um sector: membros, presenças, histórico, vigílias e inventário.
class SectorHubScreen extends StatelessWidget {
  final Sector sector;
  const SectorHubScreen({super.key, required this.sector});

  String get _encontro {
    if (sector.diaSemana == null) return 'Sem encontro regular';
    return '${sector.diaSemana!.rotulo}${sector.hora != null ? ', ${sector.hora}' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    final detalhes = [
      _encontro,
      if (sector.local != null && sector.local!.isNotEmpty) sector.local!,
      if (sector.ministerioNome != null) 'Ministério: ${sector.ministerioNome}',
    ].join(' · ');

    return Scaffold(
      appBar: AppBar(title: Text(sector.nome)),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(detalhes, style: TextStyle(color: Colors.grey.shade700)),
              const SizedBox(height: 16),
              CartaoMenu(
                icon: Icons.people_alt_outlined,
                titulo: 'Membros',
                subtitulo: 'Quem faz parte do sector e os seus contactos',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => SectorMembrosScreen(sector: sector)),
                ),
              ),
              const SizedBox(height: 12),
              CartaoMenu(
                icon: Icons.check_circle_outline,
                titulo: 'Marcar presenças',
                subtitulo: 'Presença, falta ou falta justificada',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => SectorPresencasScreen(sector: sector)),
                ),
              ),
              const SizedBox(height: 12),
              CartaoMenu(
                icon: Icons.history_outlined,
                titulo: 'Histórico e relatório',
                subtitulo: 'Encontros anteriores, totais por pessoa e PDF',
                onTap: () async {
                  final escolhida = await Navigator.of(context).push<DateTime>(
                    MaterialPageRoute(builder: (_) => SectorHistoricoScreen(sector: sector)),
                  );
                  if (escolhida == null || !context.mounted) return;
                  await Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => SectorPresencasScreen(sector: sector, dataInicial: escolhida),
                    ),
                  );
                },
              ),
              // A vigília é de todos os sectores, mas quem chega é registado só por este
              if (sector.registaVigilias) ...[
                const SizedBox(height: 12),
                CartaoMenu(
                  icon: Icons.nights_stay_outlined,
                  titulo: 'Vigílias — participantes',
                  subtitulo: 'Quem chega e sai, com a hora, e a lista em PDF',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SectorVigiliasScreen()),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              CartaoMenu(
                icon: Icons.inventory_2_outlined,
                titulo: 'Inventário',
                subtitulo: 'Material do sector',
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const InventarioScreen()),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
