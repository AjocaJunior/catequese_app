import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/sector.dart';
import '../models/sector_membro.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/sector_membro_service.dart';
import '../utils/formato_data.dart';
import '../utils/partilha_helper.dart';

/// Histórico dos encontros do sector e totais por pessoa, com relatório em PDF.
/// Tocar num encontro devolve a data a quem abriu este ecrã (para o rever/editar).
class SectorHistoricoScreen extends StatefulWidget {
  final Sector sector;
  const SectorHistoricoScreen({super.key, required this.sector});

  @override
  State<SectorHistoricoScreen> createState() => _SectorHistoricoScreenState();
}

class _SectorHistoricoScreenState extends State<SectorHistoricoScreen> {
  late final SectorMembroService _service;
  List<EncontroSector> _encontros = [];
  List<LinhaResumoSector> _resumo = [];
  DateTime? _de;
  DateTime? _ate;
  bool _carregando = true;
  bool _imprimindo = false;
  bool _partilhando = false;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _service = SectorMembroService(context.read<AuthService>().token);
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
      final encontros = await _service.encontros(widget.sector.id);
      final resumo = await _service.resumo(widget.sector.id, de: _de, ate: _ate);
      if (!mounted) return;
      setState(() {
        _encontros = encontros;
        _resumo = resumo;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar o histórico');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  Future<void> _escolher({required bool inicio}) async {
    final agora = DateTime.now();
    final atual = inicio ? _de : _ate;
    final escolhida = await showDatePicker(
      context: context,
      initialDate: atual ?? agora,
      firstDate: DateTime(agora.year - 5),
      lastDate: DateTime(agora.year + 1, 12, 31),
      helpText: inicio ? 'Início do período' : 'Fim do período',
    );
    if (escolhida == null || !mounted) return;
    setState(() {
      if (inicio) {
        _de = escolhida;
      } else {
        _ate = escolhida;
      }
    });
    await _carregar();
  }

  Future<void> _limparPeriodo() async {
    setState(() {
      _de = null;
      _ate = null;
    });
    await _carregar();
  }

  void _mostrarErro(Object e, String padrao) {
    if (!mounted) return;
    final msg = e is ApiException ? e.message : padrao;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _imprimir() async {
    setState(() => _imprimindo = true);
    try {
      final bytes = await _service.relatorioPdf(widget.sector.id, de: _de, ate: _ate);
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (e) {
      _mostrarErro(e, 'Erro ao gerar o relatório');
    } finally {
      if (mounted) setState(() => _imprimindo = false);
    }
  }

  Future<void> _partilhar() async {
    setState(() => _partilhando = true);
    try {
      final bytes = await _service.relatorioPdf(widget.sector.id, de: _de, ate: _ate);
      if (!mounted) return;
      await partilharPdf(
        context,
        bytes,
        nomeFicheiro: 'presencas_${widget.sector.nome}.pdf',
        legenda: 'Relatório de Presenças — ${widget.sector.nome}',
      );
    } catch (e) {
      _mostrarErro(e, 'Erro ao gerar o relatório');
    } finally {
      if (mounted) setState(() => _partilhando = false);
    }
  }

  Widget _icone(bool ocupado, IconData icon) => ocupado
      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
      : Icon(icon);

  Widget _separadorEncontros() {
    if (_encontros.isEmpty) {
      return const Center(child: Text('Ainda não há presenças marcadas neste sector.'));
    }
    return ListView.builder(
      itemCount: _encontros.length,
      itemBuilder: (context, i) {
        final e = _encontros[i];
        return ListTile(
          leading: const CircleAvatar(child: Icon(Icons.event_available_outlined)),
          title: Text(formatarDataComDia(e.data)),
          subtitle: Text('P: ${e.presentes} · F: ${e.faltas} · FJ: ${e.faltasJustificadas}  (de ${e.total})'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pop(e.data),
        );
      },
    );
  }

  Widget _separadorPessoas() {
    if (_resumo.isEmpty) {
      return const Center(child: Text('Sem membros nem registos neste período.'));
    }
    return ListView.builder(
      itemCount: _resumo.length,
      itemBuilder: (context, i) {
        final l = _resumo[i];
        final assiduidade = l.assiduidade;
        return ListTile(
          title: Text(l.nome),
          subtitle: Text('P: ${l.presencas} · F: ${l.faltas} · FJ: ${l.faltasJustificadas}  (de ${l.total})'),
          trailing: Text(
            assiduidade == null ? '—' : '$assiduidade%',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Histórico — ${widget.sector.nome}'),
          actions: [
            IconButton(
              icon: _icone(_imprimindo, Icons.summarize_outlined),
              tooltip: 'Relatório de presenças (PDF)',
              onPressed: _imprimindo ? null : _imprimir,
            ),
            IconButton(
              icon: _icone(_partilhando, Icons.share_outlined),
              tooltip: 'Partilhar relatório',
              onPressed: _partilhando ? null : _partilhar,
            ),
          ],
          bottom: const TabBar(
            tabs: [Tab(text: 'Encontros'), Tab(text: 'Por pessoa')],
          ),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Período (totais por pessoa e PDF):', style: TextStyle(fontSize: 12)),
                      OutlinedButton(
                        onPressed: () => _escolher(inicio: true),
                        child: Text(_de == null ? 'Desde o início' : formatarData(_de!)),
                      ),
                      OutlinedButton(
                        onPressed: () => _escolher(inicio: false),
                        child: Text(_ate == null ? 'Até hoje' : formatarData(_ate!)),
                      ),
                      if (_de != null || _ate != null)
                        TextButton(onPressed: _limparPeriodo, child: const Text('Limpar')),
                    ],
                  ),
                ),
                if (_erro != null)
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_erro!, style: const TextStyle(color: Colors.red)),
                  ),
                Expanded(
                  child: _carregando
                      ? const Center(child: CircularProgressIndicator())
                      : TabBarView(children: [_separadorEncontros(), _separadorPessoas()]),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
