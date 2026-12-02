import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/vigilia.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/vigilia_service.dart';
import '../utils/formato_data.dart';
import 'vigilia_screen.dart';

/// As vigílias da paróquia. Aberto a partir do sector que regista quem chega
/// (Acolhimento). Cada vigília tem a sua lista de participantes, com hora de
/// chegada (automática) e hora de saída (opcional).
class SectorVigiliasScreen extends StatefulWidget {
  const SectorVigiliasScreen({super.key});

  @override
  State<SectorVigiliasScreen> createState() => _SectorVigiliasScreenState();
}

class _SectorVigiliasScreenState extends State<SectorVigiliasScreen> {
  late final VigiliaService _service;
  List<Vigilia> _vigilias = [];
  bool _loading = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _service = VigiliaService(context.read<AuthService>().token);
    _carregar();
  }

  Future<void> _carregar() async {
    // Pode ser chamado depois de um pedido longo; se o ecrã já foi fechado, não faz nada
    if (!mounted) return;
    setState(() {
      _loading = true;
      _erro = null;
    });
    try {
      final vigilias = await _service.listar();
      if (!mounted) return;
      setState(() => _vigilias = vigilias);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar as vigílias');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _mostrarMensagem(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _mensagemDeErro(Object e, String padrao) => e is ApiException ? e.message : padrao;

  Future<void> _abrir(Vigilia v) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => VigiliaScreen(vigilia: v)),
    );
    // Os totais mudam enquanto se regista gente
    await _carregar();
  }

  Future<void> _nova() async {
    final dados = await showDialog<DadosVigilia>(
      context: context,
      builder: (_) => const _VigiliaDialog(),
    );
    if (dados == null) return;
    try {
      final criada = await _service.criar(dados);
      if (!mounted) return;
      // Segue direto para a lista, pronta a receber os primeiros nomes
      await _abrir(criada);
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao criar a vigília'));
    }
  }

  Future<void> _editar(Vigilia v) async {
    final dados = await showDialog<DadosVigilia>(
      context: context,
      builder: (_) => _VigiliaDialog(inicial: v),
    );
    if (dados == null) return;
    try {
      await _service.editar(v.id, dados);
      await _carregar();
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao guardar a vigília'));
    }
  }

  Future<void> _apagar(Vigilia v) async {
    final aviso = v.totalParticipantes == 0
        ? 'A lista está vazia.'
        : 'Vai apagar também a lista com ${v.totalParticipantes} participante(s), '
            'com as horas de chegada e saída.';
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apagar vigília'),
        content: Text('Apagar "${v.titulo}"?\n\n$aviso Isto não pode ser anulado.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apagar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await _service.apagar(v.id);
      await _carregar();
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao apagar a vigília'));
    }
  }

  String _detalhe(Vigilia v) {
    final partes = <String>[
      formatarDataComDia(v.data),
      if (v.local != null && v.local!.isNotEmpty) v.local!,
      v.totalParticipantes == 1 ? '1 participante' : '${v.totalParticipantes} participantes',
    ];
    return partes.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    return Scaffold(
      appBar: AppBar(title: const Text('Vigílias')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _nova,
        icon: const Icon(Icons.add),
        label: const Text('Nova vigília'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
                    child: RefreshIndicator(
                      onRefresh: _carregar,
                      child: _vigilias.isEmpty
                          ? ListView(
                              children: const [
                                SizedBox(height: 100),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 32),
                                  child: Text(
                                    'Ainda não há vigílias.\n\n'
                                    'Toca em "Nova vigília" e vai escrevendo os nomes de quem chega: '
                                    'a hora de chegada fica gravada ao adicionar.',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 88),
                              itemCount: _vigilias.length,
                              itemBuilder: (context, i) {
                                final v = _vigilias[i];
                                return ListTile(
                                  leading: const CircleAvatar(child: Icon(Icons.nights_stay_outlined)),
                                  title: Text(v.titulo),
                                  subtitle: Text(_detalhe(v)),
                                  onTap: () => _abrir(v),
                                  trailing: PopupMenuButton<String>(
                                    onSelected: (acao) {
                                      if (acao == 'editar') _editar(v);
                                      if (acao == 'apagar') _apagar(v);
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(value: 'editar', child: Text('Editar título, data e local')),
                                      PopupMenuItem(value: 'apagar', child: Text('Apagar vigília')),
                                    ],
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ),
    );
  }
}

/// Criar ou editar uma vigília (título, data e local).
class _VigiliaDialog extends StatefulWidget {
  final Vigilia? inicial;
  const _VigiliaDialog({this.inicial});

  @override
  State<_VigiliaDialog> createState() => _VigiliaDialogState();
}

class _VigiliaDialogState extends State<_VigiliaDialog> {
  late final TextEditingController _titulo;
  late final TextEditingController _local;
  late DateTime _data;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _titulo = TextEditingController(text: widget.inicial?.titulo ?? '');
    _local = TextEditingController(text: widget.inicial?.local ?? '');
    _data = widget.inicial?.data ?? DateTime.now();
  }

  @override
  void dispose() {
    _titulo.dispose();
    _local.dispose();
    super.dispose();
  }

  Future<void> _escolherData() async {
    final agora = DateTime.now();
    final primeira = DateTime(agora.year - 5);
    final ultima = DateTime(agora.year + 2, 12, 31);
    final escolhida = await showDatePicker(
      context: context,
      initialDate: _data,
      // a data atual da vigília tem de caber sempre no intervalo do calendário
      firstDate: _data.isBefore(primeira) ? _data : primeira,
      lastDate: _data.isAfter(ultima) ? _data : ultima,
      helpText: 'Dia da vigília',
    );
    if (escolhida == null || !mounted) return;
    setState(() => _data = escolhida);
  }

  void _guardar() {
    final titulo = _titulo.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (titulo.length < 2) {
      setState(() => _erro = 'Indica o título da vigília');
      return;
    }
    Navigator.pop(
      context,
      DadosVigilia(titulo: titulo, data: _data, local: _local.text.trim()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.inicial == null ? 'Nova vigília' : 'Editar vigília'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _titulo,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Título',
                hintText: 'Ex: Vigília de Natal',
                errorText: _erro,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _escolherData,
              icon: const Icon(Icons.event_outlined),
              label: Text(formatarDataComDia(_data)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _local,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Local (opcional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _guardar,
          child: Text(widget.inicial == null ? 'Criar' : 'Guardar'),
        ),
      ],
    );
  }
}
