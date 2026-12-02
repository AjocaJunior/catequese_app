import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/presenca.dart';
import '../models/sector.dart';
import '../models/sector_membro.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/sector_membro_service.dart';
import '../utils/formato_data.dart';
import 'sector_historico_screen.dart';

/// Marcar presenças de um encontro do sector, com os mesmos três estados da
/// catequese: presença, falta e falta justificada.
class SectorPresencasScreen extends StatefulWidget {
  final Sector sector;
  final DateTime? dataInicial;

  const SectorPresencasScreen({super.key, required this.sector, this.dataInicial});

  @override
  State<SectorPresencasScreen> createState() => _SectorPresencasScreenState();
}

class _SectorPresencasScreenState extends State<SectorPresencasScreen> {
  late final SectorMembroService _service;
  late DateTime _data;
  ListaPresencasSector? _lista;
  bool _carregando = true;
  bool _guardando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _service = SectorMembroService(context.read<AuthService>().token);
    final hoje = DateTime.now();
    final inicial = widget.dataInicial ?? hoje;
    _data = DateTime(inicial.year, inicial.month, inicial.day);
    _carregar();
  }

  Future<void> _carregar() async {
    // Pode ser chamado depois de um pedido longo; se o ecrã já foi fechado, não faz nada
    if (!mounted) return;
    setState(() {
      _carregando = true;
      _erro = null;
    });
    try {
      final lista = await _service.presencas(widget.sector.id, _data);
      if (!mounted) return;
      setState(() => _lista = lista);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar as presenças');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _escolherData() async {
    final agora = DateTime.now();
    final escolhida = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(agora.year - 2),
      lastDate: DateTime(agora.year, agora.month, agora.day).add(const Duration(days: 30)),
      helpText: 'Data do encontro',
    );
    if (escolhida == null || !mounted) return;
    setState(() => _data = DateTime(escolhida.year, escolhida.month, escolhida.day));
    await _carregar();
  }

  Future<void> _guardar() async {
    final lista = _lista;
    if (lista == null) return;
    setState(() => _guardando = true);
    try {
      final atualizada = await _service.marcar(widget.sector.id, _data, lista.presencas);
      if (!mounted) return;
      setState(() => _lista = atualizada);
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Presenças guardadas')));
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : 'Erro ao guardar as presenças';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  Future<void> _abrirHistorico() async {
    final escolhida = await Navigator.of(context).push<DateTime>(
      MaterialPageRoute(builder: (_) => SectorHistoricoScreen(sector: widget.sector)),
    );
    if (escolhida == null || !mounted) return;
    setState(() => _data = DateTime(escolhida.year, escolhida.month, escolhida.day));
    await _carregar();
  }

  void _marcarTodos(StatusPresenca status) {
    final lista = _lista;
    if (lista == null) return;
    setState(() {
      for (final p in lista.presencas) {
        p.status = status;
      }
    });
  }

  Color _cor(StatusPresenca s) {
    switch (s) {
      case StatusPresenca.presente:
        return Colors.green;
      case StatusPresenca.falta:
        return Colors.red;
      case StatusPresenca.faltaJustificada:
        return Colors.orange;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    final lista = _lista;
    final presencas = lista?.presencas ?? const <PresencaSector>[];

    return Scaffold(
      appBar: AppBar(
        title: Text('Presenças — ${widget.sector.nome}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history_outlined),
            tooltip: 'Histórico e relatório',
            onPressed: _abrirHistorico,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: InkWell(
                  onTap: _escolherData,
                  child: InputDecorator(
                    decoration: const InputDecoration(
                      labelText: 'Data do encontro',
                      border: OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: Icon(Icons.calendar_today_outlined, size: 18),
                    ),
                    child: Text(formatarDataComDia(_data)),
                  ),
                ),
              ),
              if (lista != null && presencas.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: StatusPresenca.values.map((s) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(width: 10, height: 10, color: _cor(s)),
                            const SizedBox(width: 4),
                            Text('${s.rotuloCurto} = ${s.rotulo}', style: const TextStyle(fontSize: 11)),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          lista.jaMarcada
                              ? 'Já existem presenças registadas neste dia.'
                              : 'Ainda sem registo neste dia — todos começam como falta.',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _marcarTodos(StatusPresenca.presente),
                        child: const Text('Todos presentes'),
                      ),
                    ],
                  ),
                ),
              ],
              if (_erro != null)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(_erro!, style: const TextStyle(color: Colors.red)),
                ),
              if (_carregando)
                const Expanded(child: Center(child: CircularProgressIndicator()))
              else if (presencas.isEmpty)
                const Expanded(
                  child: Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Este sector ainda não tem membros.\nAdiciona-os primeiro em "Membros".',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: ListView.builder(
                    itemCount: presencas.length,
                    itemBuilder: (context, i) {
                      final p = presencas[i];
                      return ListTile(
                        title: Text(p.nome),
                        subtitle: Text(p.tipo.rotulo, style: const TextStyle(fontSize: 11)),
                        trailing: SegmentedButton<StatusPresenca>(
                          segments: StatusPresenca.values
                              .map((s) => ButtonSegment(value: s, label: Text(s.rotuloCurto)))
                              .toList(),
                          selected: {p.status},
                          showSelectedIcon: false,
                          onSelectionChanged: (novo) => setState(() => p.status = novo.first),
                          style: SegmentedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                            selectedBackgroundColor: _cor(p.status).withValues(alpha: 0.2),
                            selectedForegroundColor: _cor(p.status),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              if (presencas.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton.icon(
                      onPressed: _guardando ? null : _guardar,
                      icon: _guardando
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.save_outlined),
                      label: Text(_guardando ? 'A guardar...' : 'Guardar presenças'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
