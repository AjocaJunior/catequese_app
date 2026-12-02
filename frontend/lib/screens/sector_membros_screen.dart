import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sector.dart';
import '../models/sector_membro.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/sector_membro_service.dart';

/// Quem faz parte de um sector: catequisandos (incluindo crismados), pessoas
/// sem ligação à catequese e catequistas. Sempre por referência à ficha.
class SectorMembrosScreen extends StatefulWidget {
  final Sector sector;
  const SectorMembrosScreen({super.key, required this.sector});

  @override
  State<SectorMembrosScreen> createState() => _SectorMembrosScreenState();
}

class _SectorMembrosScreenState extends State<SectorMembrosScreen> {
  late final SectorMembroService _service;
  List<MembroSector> _membros = [];
  bool _loading = true;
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
      _loading = true;
      _erro = null;
    });
    try {
      final membros = await _service.membros(widget.sector.id);
      if (!mounted) return;
      setState(() => _membros = membros);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar os membros');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _mostrarMensagem(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _mensagemDeErro(Object e, String padrao) => e is ApiException ? e.message : padrao;

  Future<void> _adicionar() async {
    final novo = await showDialog<NovoMembro>(
      context: context,
      builder: (_) => _AdicionarMembroDialog(service: _service, sectorId: widget.sector.id),
    );
    if (novo == null) return;
    try {
      final membro = await _service.adicionar(
        widget.sector.id,
        tipo: novo.tipo,
        refId: novo.refId,
        nome: novo.nome,
        contacto: novo.contacto,
      );
      await _carregar();
      _mostrarMensagem('${membro.nome} adicionado(a) ao sector');
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao adicionar'));
    }
  }

  Future<void> _remover(MembroSector m) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Retirar do sector'),
        content: Text(
          'Retirar "${m.nome}" do sector ${widget.sector.nome}?\n\n'
          'A ficha da pessoa e o histórico de presenças são mantidos.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Retirar'),
          ),
        ],
      ),
    );
    if (confirmar != true) return;
    try {
      await _service.remover(widget.sector.id, m.chave);
      await _carregar();
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao retirar'));
    }
  }

  IconData _icone(TipoMembro t) {
    switch (t) {
      case TipoMembro.catequisando:
        return Icons.school_outlined;
      case TipoMembro.catequista:
        return Icons.badge_outlined;
      case TipoMembro.pessoa:
        return Icons.person_outline;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    return Scaffold(
      appBar: AppBar(title: Text('Membros — ${widget.sector.nome}')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
                    child: RefreshIndicator(
                      onRefresh: _carregar,
                      child: _membros.isEmpty
                          ? ListView(
                              children: const [
                                SizedBox(height: 100),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 32),
                                  child: Text(
                                    'Este sector ainda não tem membros.\nToca em + para adicionar.',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 88),
                              itemCount: _membros.length + 1,
                              itemBuilder: (context, i) {
                                if (i == 0) {
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                                    child: Text(
                                      '${_membros.length} membro(s)',
                                      style: const TextStyle(fontWeight: FontWeight.w600),
                                    ),
                                  );
                                }
                                final m = _membros[i - 1];
                                final contacto = m.contacto == null || m.contacto!.isEmpty
                                    ? null
                                    : (m.contactoDe == 'encarregado' ? 'Encarregado: ${m.contacto}' : m.contacto!);
                                return ListTile(
                                  leading: CircleAvatar(child: Icon(_icone(m.tipo))),
                                  title: Text(m.nome),
                                  subtitle: Text([
                                    m.tipo.rotulo + (m.detalhe != null ? ' · ${m.detalhe}' : ''),
                                    if (contacto != null) contacto,
                                  ].join('\n')),
                                  isThreeLine: contacto != null,
                                  trailing: IconButton(
                                    icon: const Icon(Icons.person_remove_outlined),
                                    tooltip: 'Retirar do sector',
                                    onPressed: () => _remover(m),
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _adicionar,
        icon: const Icon(Icons.person_add_alt_1_outlined),
        label: const Text('Adicionar'),
      ),
    );
  }
}

/// O que o diálogo devolve: alguém que já existe (tipo + refId) ou uma pessoa
/// nova (tipo pessoa + nome + contacto).
class NovoMembro {
  final TipoMembro tipo;
  final String? refId;
  final String? nome;
  final String? contacto;

  const NovoMembro({required this.tipo, this.refId, this.nome, this.contacto});
}

class _AdicionarMembroDialog extends StatefulWidget {
  final SectorMembroService service;
  final String sectorId;

  const _AdicionarMembroDialog({required this.service, required this.sectorId});

  @override
  State<_AdicionarMembroDialog> createState() => _AdicionarMembroDialogState();
}

class _AdicionarMembroDialogState extends State<_AdicionarMembroDialog> {
  final _pesquisaController = TextEditingController();
  final _nomeController = TextEditingController();
  final _contactoController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  Timer? _debounce;

  List<CandidatoSector> _resultados = [];
  bool _pesquisando = false;
  bool _pesquisou = false;
  String? _erro;
  bool _pessoaNova = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _pesquisaController.dispose();
    _nomeController.dispose();
    _contactoController.dispose();
    super.dispose();
  }

  void _aoEscrever(String texto) {
    _debounce?.cancel();
    final termo = texto.trim();
    if (termo.length < 2) {
      setState(() {
        _resultados = [];
        _pesquisou = false;
        _erro = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () => _pesquisar(termo));
  }

  Future<void> _pesquisar(String termo) async {
    setState(() {
      _pesquisando = true;
      _erro = null;
    });
    try {
      final resultados = await widget.service.candidatos(widget.sectorId, termo);
      if (!mounted) return;
      // ignora respostas de pesquisas que já não são a atual
      if (_pesquisaController.text.trim() != termo) return;
      setState(() {
        _resultados = resultados;
        _pesquisou = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro na pesquisa');
    } finally {
      if (mounted) setState(() => _pesquisando = false);
    }
  }

  Widget _conteudoPesquisa() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _pesquisaController,
          autofocus: true,
          onChanged: _aoEscrever,
          decoration: const InputDecoration(
            labelText: 'Pesquisar pelo nome',
            hintText: 'Catequisando, pessoa ou catequista',
            prefixIcon: Icon(Icons.search),
          ),
        ),
        const SizedBox(height: 8),
        if (_pesquisando) const LinearProgressIndicator(),
        if (_erro != null) Text(_erro!, style: const TextStyle(color: Colors.red)),
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 260),
          child: _resultados.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _pesquisou
                        ? 'Ninguém encontrado com esse nome (ou já é membro).'
                        : 'Escreve pelo menos 2 letras do nome.',
                    style: TextStyle(color: Colors.grey.shade600),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: _resultados.length,
                  itemBuilder: (context, i) {
                    final c = _resultados[i];
                    return ListTile(
                      dense: true,
                      title: Text(c.nome),
                      subtitle: Text(c.tipo.rotulo + (c.detalhe != null ? ' · ${c.detalhe}' : '')),
                      onTap: () => Navigator.pop(context, NovoMembro(tipo: c.tipo, refId: c.refId)),
                    );
                  },
                ),
        ),
        const Divider(),
        TextButton.icon(
          onPressed: () => setState(() {
            _pessoaNova = true;
            _nomeController.text = _pesquisaController.text.trim();
          }),
          icon: const Icon(Icons.person_add_outlined),
          label: const Text('Não encontras? Adicionar pessoa nova'),
        ),
      ],
    );
  }

  Widget _conteudoPessoaNova() {
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _nomeController,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(labelText: 'Nome completo'),
            validator: (v) => (v == null || v.trim().length < 2) ? 'Nome demasiado curto' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _contactoController,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Contacto (opcional)'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_pessoaNova ? 'Pessoa nova' : 'Adicionar membro'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(child: _pessoaNova ? _conteudoPessoaNova() : _conteudoPesquisa()),
      ),
      actions: _pessoaNova
          ? [
              TextButton(onPressed: () => setState(() => _pessoaNova = false), child: const Text('Voltar')),
              FilledButton(
                onPressed: () {
                  if (!_formKey.currentState!.validate()) return;
                  Navigator.pop(
                    context,
                    NovoMembro(
                      tipo: TipoMembro.pessoa,
                      nome: _nomeController.text.trim(),
                      contacto: _contactoController.text.trim(),
                    ),
                  );
                },
                child: const Text('Adicionar'),
              ),
            ]
          : [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'))],
    );
  }
}
