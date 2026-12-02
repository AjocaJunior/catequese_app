import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/vigilia.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/vigilia_service.dart';
import '../utils/formato_data.dart';
import '../utils/partilha_helper.dart';

const _acentos = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a',
  'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i',
  'ó': 'o', 'ò': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u',
  'ç': 'c', 'ñ': 'n',
};

/// Para filtrar por nome sem depender de acentos nem de maiúsculas.
String _semAcentos(String texto) {
  final b = StringBuffer();
  for (final ch in texto.toLowerCase().split('')) {
    b.write(_acentos[ch] ?? ch);
  }
  return b.toString();
}

/// A lista de participantes de uma vigília. Cada nome adicionado grava a hora
/// de chegada; a hora de saída é marcada só a quem os acolhedores quiserem.
class VigiliaScreen extends StatefulWidget {
  final Vigilia vigilia;
  const VigiliaScreen({super.key, required this.vigilia});

  @override
  State<VigiliaScreen> createState() => _VigiliaScreenState();
}

class _VigiliaScreenState extends State<VigiliaScreen> {
  late final VigiliaService _service;
  final TextEditingController _nomeCtrl = TextEditingController();
  final TextEditingController _contactoCtrl = TextEditingController();
  final TextEditingController _comunidadeCtrl = TextEditingController();
  final FocusNode _foco = FocusNode();
  final FocusNode _focoContacto = FocusNode();
  final FocusNode _focoComunidade = FocusNode();
  Timer? _atualizador;

  List<ParticipanteVigilia> _participantes = [];
  final Set<String> _ocupados = {};
  bool _loading = true;
  bool _adicionando = false;
  bool _imprimindo = false;
  bool _partilhando = false;
  String? _erro;

  // Vários acolhedores podem registar ao mesmo tempo, cada um no seu telemóvel:
  // a lista atualiza-se sozinha. Só vale a resposta do pedido mais recente.
  int _pedido = 0;
  int _emCurso = 0;

  @override
  void initState() {
    super.initState();
    _service = VigiliaService(context.read<AuthService>().token);
    // O que se escreve também filtra a lista, para ver logo se a pessoa já chegou
    _nomeCtrl.addListener(() {
      if (mounted) setState(() {});
    });
    _carregar();
    _atualizador = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _emCurso == 0 && !_adicionando) _carregar(silencioso: true);
    });
  }

  @override
  void dispose() {
    _atualizador?.cancel();
    _nomeCtrl.dispose();
    _contactoCtrl.dispose();
    _comunidadeCtrl.dispose();
    _foco.dispose();
    _focoContacto.dispose();
    _focoComunidade.dispose();
    super.dispose();
  }

  Future<void> _carregar({bool silencioso = false}) async {
    // Pode ser chamado depois de um pedido longo; se o ecrã já foi fechado, não faz nada
    if (!mounted) return;
    final meu = ++_pedido;
    _emCurso++;
    if (!silencioso) {
      setState(() {
        _loading = _participantes.isEmpty;
        _erro = null;
      });
    }
    try {
      final detalhe = await _service.obter(widget.vigilia.id);
      if (!mounted || meu != _pedido) return;
      setState(() {
        _participantes = detalhe.participantes;
        _erro = null;
      });
    } catch (e) {
      // Uma falha da atualização automática não deve atrapalhar quem está a escrever
      if (!mounted || silencioso || meu != _pedido) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar a lista');
    } finally {
      _emCurso--;
      if (mounted && _loading) setState(() => _loading = false);
    }
  }

  void _mostrarMensagem(String msg, {SnackBarAction? acao}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg), action: acao));
  }

  String _mensagemDeErro(Object e, String padrao) => e is ApiException ? e.message : padrao;

  /// Atualiza (ou acrescenta) um participante na lista local, sem esperar pela
  /// próxima recarga.
  void _substituir(ParticipanteVigilia p) {
    setState(() {
      final i = _participantes.indexWhere((x) => x.id == p.id);
      if (i >= 0) {
        _participantes[i] = p;
      } else {
        _participantes.add(p);
      }
      _participantes.sort((a, b) => a.ordem.compareTo(b.ordem));
    });
  }

  Future<bool?> _confirmarRepetido(String mensagem) {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nome já na lista'),
        content: Text(mensagem),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirmar')),
        ],
      ),
    );
  }

  String _limpo(String texto) => texto.trim().replaceAll(RegExp(r'\s+'), ' ');

  Future<void> _adicionar() async {
    if (_adicionando) return;
    final nome = _limpo(_nomeCtrl.text);
    final contacto = _limpo(_contactoCtrl.text);
    final comunidade = _limpo(_comunidadeCtrl.text);
    if (nome.length < 2) {
      _mostrarMensagem('Escreve o nome de quem chegou');
      _foco.requestFocus();
      return;
    }
    setState(() => _adicionando = true);
    try {
      ParticipanteVigilia novo;
      try {
        novo = await _service.adicionar(
          widget.vigilia.id,
          nome,
          contacto: contacto,
          comunidade: comunidade,
        );
      } on ApiException catch (e) {
        if (e.statusCode != 409) rethrow;
        // Já há alguém com este nome: só adiciona se for outra pessoa com o mesmo nome
        if (!mounted) return;
        final confirmar = await _confirmarRepetido(e.message);
        if (confirmar != true || !mounted) return;
        novo = await _service.adicionar(
          widget.vigilia.id,
          nome,
          contacto: contacto,
          comunidade: comunidade,
          forcar: true,
        );
      }
      if (!mounted) return;
      _substituir(novo);
      // Limpa tudo para o próximo: a comunidade fica à mão nas sugestões abaixo
      _nomeCtrl.clear();
      _contactoCtrl.clear();
      _comunidadeCtrl.clear();
      _foco.requestFocus();
      _mostrarMensagem('${novo.nome} · chegada às ${novo.chegadaHora}');
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao adicionar'));
    } finally {
      if (mounted) setState(() => _adicionando = false);
    }
  }

  Future<void> _marcarSaida(ParticipanteVigilia p) async {
    if (_ocupados.contains(p.id)) return;
    setState(() => _ocupados.add(p.id));
    try {
      final atualizado = await _service.marcarSaida(widget.vigilia.id, p.id, saida: true);
      if (!mounted) return;
      _substituir(atualizado);
      _mostrarMensagem(
        'Saída de ${atualizado.nome} às ${atualizado.saidaHora ?? ''}',
        acao: SnackBarAction(label: 'Anular', onPressed: () => _anularSaida(atualizado)),
      );
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao marcar a saída'));
    } finally {
      if (mounted) setState(() => _ocupados.remove(p.id));
    }
  }

  Future<void> _anularSaida(ParticipanteVigilia p) async {
    if (_ocupados.contains(p.id)) return;
    setState(() => _ocupados.add(p.id));
    try {
      final atualizado = await _service.marcarSaida(widget.vigilia.id, p.id, saida: false);
      if (!mounted) return;
      _substituir(atualizado);
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao anular a saída'));
    } finally {
      if (mounted) setState(() => _ocupados.remove(p.id));
    }
  }

  /// Corrige o nome, o contacto e a comunidade. Só envia o que mudou (assim, quem
  /// já foi aceite como "outra pessoa com o mesmo nome" pode ter o contacto
  /// corrigido sem novo aviso); campo apagado vai vazio e apaga o valor.
  Future<void> _editar(ParticipanteVigilia p) async {
    final novo = await showDialog<_DadosParticipante>(
      context: context,
      builder: (_) => _DadosDialog(participante: p),
    );
    if (novo == null) return;
    final mudouNome = novo.nome != p.nome;
    final mudouContacto = novo.contacto != (p.contacto ?? '');
    final mudouComunidade = novo.comunidade != (p.comunidade ?? '');
    if (!mudouNome && !mudouContacto && !mudouComunidade) return;

    Future<ParticipanteVigilia> enviar({bool forcar = false}) => _service.editarParticipante(
          widget.vigilia.id,
          p.id,
          nome: mudouNome ? novo.nome : null,
          contacto: mudouContacto ? novo.contacto : null,
          comunidade: mudouComunidade ? novo.comunidade : null,
          forcar: forcar,
        );

    try {
      ParticipanteVigilia atualizado;
      try {
        atualizado = await enviar();
      } on ApiException catch (e) {
        if (e.statusCode != 409) rethrow;
        if (!mounted) return;
        final confirmar = await _confirmarRepetido(e.message);
        if (confirmar != true || !mounted) return;
        atualizado = await enviar(forcar: true);
      }
      if (!mounted) return;
      _substituir(atualizado);
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao guardar as alterações'));
    }
  }

  Future<void> _remover(ParticipanteVigilia p) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Retirar da lista'),
        content: Text('Retirar "${p.nome}" da lista? A hora de chegada (${p.chegadaHora}) perde-se.'),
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
      await _service.remover(widget.vigilia.id, p.id);
      // As ordens dos seguintes mudam: recarrega a lista
      await _carregar(silencioso: true);
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao retirar'));
    }
  }

  Future<void> _imprimir() async {
    setState(() => _imprimindo = true);
    try {
      final bytes = await _service.listaPdf(widget.vigilia.id);
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao gerar o PDF'));
    } finally {
      if (mounted) setState(() => _imprimindo = false);
    }
  }

  Future<void> _partilhar() async {
    setState(() => _partilhando = true);
    try {
      final bytes = await _service.listaPdf(widget.vigilia.id);
      if (!mounted) return;
      await partilharPdf(
        context,
        bytes,
        nomeFicheiro: 'vigilia_${widget.vigilia.titulo}.pdf',
        legenda: 'Lista de participantes — ${widget.vigilia.titulo}',
      );
    } catch (e) {
      _mostrarMensagem(_mensagemDeErro(e, 'Erro ao gerar o PDF'));
    } finally {
      if (mounted) setState(() => _partilhando = false);
    }
  }

  Widget _icone(bool ocupado, IconData icon) => ocupado
      ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
      : Icon(icon);

  /// Mais recentes primeiro (é quem acabou de chegar que interessa ver); o
  /// que se escreve no campo filtra por nome.
  List<ParticipanteVigilia> get _visiveis {
    final q = _semAcentos(_nomeCtrl.text.trim());
    final lista = q.isEmpty ? _participantes : _participantes.where((p) => _semAcentos(p.nome).contains(q)).toList();
    return lista.reversed.toList();
  }

  Widget _cabecalho() {
    final v = widget.vigilia;
    final comSaida = _participantes.where((p) => p.temSaida).length;
    final detalhe = [
      formatarDataComDia(v.data),
      if (v.local != null && v.local!.isNotEmpty) v.local!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Row(
        children: [
          Expanded(child: Text(detalhe, style: TextStyle(color: Colors.grey.shade700))),
          Text(
            '${_participantes.length} na lista · $comSaida com saída',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  /// Comunidades já escritas nesta vigília, as mais frequentes primeiro: tocar
  /// numa preenche o campo (mais rápido e sem variações de escrita). Agrupa sem
  /// distinguir maiúsculas nem acentos e mostra a primeira grafia usada.
  List<String> get _comunidadesUsadas {
    final grafia = <String, String>{};
    final contagem = <String, int>{};
    for (final p in _participantes) {
      final c = p.comunidade;
      if (c == null || c.isEmpty) continue;
      final chave = _semAcentos(c);
      grafia.putIfAbsent(chave, () => c);
      contagem[chave] = (contagem[chave] ?? 0) + 1;
    }
    final chaves = contagem.keys.toList()..sort((a, b) => contagem[b]!.compareTo(contagem[a]!));
    return chaves.take(8).map((k) => grafia[k]!).toList();
  }

  Widget _sugestoesComunidade() {
    final comunidades = _comunidadesUsadas;
    if (comunidades.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
        children: [
          for (final c in comunidades)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ActionChip(
                label: Text(c),
                visualDensity: VisualDensity.compact,
                onPressed: () => _comunidadeCtrl.text = c,
              ),
            ),
        ],
      ),
    );
  }

  /// Nome (que também filtra a lista), contacto e comunidade — estes dois são
  /// opcionais. "Seguinte" no teclado passa de um campo ao outro; só o último
  /// (ou o botão) adiciona.
  Widget _formularioAdicionar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _nomeCtrl,
                  focusNode: _foco,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  onSubmitted: (_) => _focoContacto.requestFocus(),
                  decoration: InputDecoration(
                    labelText: 'Nome de quem chegou',
                    border: const OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _nomeCtrl.text.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            tooltip: 'Limpar',
                            onPressed: _nomeCtrl.clear,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: _adicionando ? null : _adicionar,
                child: _adicionando
                    ? const SizedBox(height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Adicionar'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 5,
                child: TextField(
                  controller: _contactoCtrl,
                  focusNode: _focoContacto,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [LengthLimitingTextInputFormatter(40)],
                  onSubmitted: (_) => _focoComunidade.requestFocus(),
                  decoration: const InputDecoration(
                    labelText: 'Contacto (opcional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 6,
                child: TextField(
                  controller: _comunidadeCtrl,
                  focusNode: _focoComunidade,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.done,
                  inputFormatters: [LengthLimitingTextInputFormatter(80)],
                  onSubmitted: (_) => _adicionar(),
                  decoration: const InputDecoration(
                    labelText: 'Comunidade (opcional)',
                    border: OutlineInputBorder(),
                    isDense: true,
                    prefixIcon: Icon(Icons.groups_outlined),
                  ),
                ),
              ),
            ],
          ),
          _sugestoesComunidade(),
        ],
      ),
    );
  }

  Widget _linha(ParticipanteVigilia p) {
    final ocupado = _ocupados.contains(p.id);
    // Contacto e comunidade só aparecem quando existem
    final dados = [
      if (p.contacto != null && p.contacto!.isNotEmpty) p.contacto!,
      if (p.comunidade != null && p.comunidade!.isNotEmpty) p.comunidade!,
    ].join(' · ');
    final horas = p.temSaida ? 'Chegada ${p.chegadaHora} · Saída ${p.saidaHora}' : 'Chegada ${p.chegadaHora}';
    return ListTile(
      leading: CircleAvatar(child: Text('${p.ordem}', style: const TextStyle(fontSize: 13))),
      title: Text(p.nome),
      isThreeLine: dados.isNotEmpty,
      subtitle: dados.isEmpty
          ? Text(horas)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(dados), Text(horas)],
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!p.temSaida)
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Marcar saída agora',
              onPressed: ocupado ? null : () => _marcarSaida(p),
            ),
          PopupMenuButton<String>(
            onSelected: (acao) {
              switch (acao) {
                case 'saida':
                  _marcarSaida(p);
                  break;
                case 'anular_saida':
                  _anularSaida(p);
                  break;
                case 'editar':
                  _editar(p);
                  break;
                case 'remover':
                  _remover(p);
                  break;
              }
            },
            itemBuilder: (_) => [
              if (p.temSaida)
                const PopupMenuItem(value: 'anular_saida', child: Text('Anular hora de saída'))
              else
                const PopupMenuItem(value: 'saida', child: Text('Marcar saída agora')),
              const PopupMenuItem(value: 'editar', child: Text('Editar dados')),
              const PopupMenuItem(value: 'remover', child: Text('Retirar da lista')),
            ],
          ),
        ],
      ),
    );
  }

  Widget _lista() {
    final visiveis = _visiveis;
    if (visiveis.isEmpty) {
      return ListView(
        children: [
          const SizedBox(height: 80),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 32),
            child: Text(
              _participantes.isEmpty
                  ? 'Ainda ninguém na lista.\n\n'
                      'Escreve o nome de quem chega (e, se quiseres, o contacto e a comunidade) '
                      'e toca em "Adicionar": a hora de chegada fica gravada nesse momento.'
                  : 'Ninguém com esse nome na lista.\n\n'
                      'Toca em "Adicionar" para o registar agora.',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 24),
      itemCount: visiveis.length,
      itemBuilder: (context, i) => _linha(visiveis[i]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.vigilia.titulo, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: _icone(_imprimindo, Icons.print_outlined),
            tooltip: 'Ver / imprimir a lista (PDF)',
            onPressed: _imprimindo ? null : _imprimir,
          ),
          IconButton(
            icon: _icone(_partilhando, Icons.share_outlined),
            tooltip: 'Partilhar a lista em PDF',
            onPressed: _partilhando ? null : _partilhar,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
          child: LayoutBuilder(
            builder: (context, caixa) => Column(
              children: [
                // O topo (cabeçalho + formulário) nunca ocupa mais de 60 % da altura
                // visível: com o teclado aberto num telemóvel pequeno passa a rolar
                // em vez de dar "overflow" e esconder a lista.
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: caixa.maxHeight * 0.6),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        _cabecalho(),
                        _formularioAdicionar(),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _erro != null
                          ? Center(child: Text(_erro!, style: const TextStyle(color: Colors.red)))
                          : RefreshIndicator(onRefresh: _carregar, child: _lista()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// O que se pode corrigir num participante. Contacto e comunidade vazios
/// significam "sem valor" (apagam o que lá estava).
class _DadosParticipante {
  final String nome;
  final String contacto;
  final String comunidade;
  const _DadosParticipante(this.nome, this.contacto, this.comunidade);
}

/// Corrigir o nome, o contacto e a comunidade de um participante.
class _DadosDialog extends StatefulWidget {
  final ParticipanteVigilia participante;
  const _DadosDialog({required this.participante});

  @override
  State<_DadosDialog> createState() => _DadosDialogState();
}

class _DadosDialogState extends State<_DadosDialog> {
  late final TextEditingController _nome;
  late final TextEditingController _contacto;
  late final TextEditingController _comunidade;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _nome = TextEditingController(text: widget.participante.nome);
    _contacto = TextEditingController(text: widget.participante.contacto ?? '');
    _comunidade = TextEditingController(text: widget.participante.comunidade ?? '');
  }

  @override
  void dispose() {
    _nome.dispose();
    _contacto.dispose();
    _comunidade.dispose();
    super.dispose();
  }

  String _limpo(String texto) => texto.trim().replaceAll(RegExp(r'\s+'), ' ');

  void _guardar() {
    final nome = _limpo(_nome.text);
    if (nome.length < 2) {
      setState(() => _erro = 'Indica o nome');
      return;
    }
    Navigator.pop(context, _DadosParticipante(nome, _limpo(_contacto.text), _limpo(_comunidade.text)));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Editar dados'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nome,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(labelText: 'Nome', errorText: _erro),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _contacto,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              inputFormatters: [LengthLimitingTextInputFormatter(40)],
              decoration: const InputDecoration(labelText: 'Contacto (opcional)'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _comunidade,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.done,
              inputFormatters: [LengthLimitingTextInputFormatter(80)],
              onSubmitted: (_) => _guardar(),
              decoration: const InputDecoration(labelText: 'Comunidade (opcional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: _guardar, child: const Text('Guardar')),
      ],
    );
  }
}
