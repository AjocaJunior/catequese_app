import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'package:provider/provider.dart';

import '../models/catequisando.dart';
import '../models/catequista.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/catequisando_service.dart';
import '../services/catequista_service.dart';

class GerirCatequistasScreen extends StatefulWidget {
  const GerirCatequistasScreen({super.key});

  @override
  State<GerirCatequistasScreen> createState() => _GerirCatequistasScreenState();
}

class _GerirCatequistasScreenState extends State<GerirCatequistasScreen> {
  late CatequistaService _service;
  String _meuId = '';
  List<Catequista> _catequistas = [];
  bool _loading = true;
  bool _imprimindo = false;
  String? _erro;

  bool _carregouInicial = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthService>();
    _service = CatequistaService(auth.token);
    _meuId = auth.catequista?.id ?? '';
    // Só carrega uma vez: didChangeDependencies volta a correr quando o
    // MediaQuery muda (ex.: teclado do telemóvel a abrir) e isso recarregava
    // o ecrã, fechando o teclado e o campo em edição.
    if (_carregouInicial) return;
    _carregouInicial = true;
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
      final lista = await _service.listar();
      // Contas novas, ainda sem nada atribuído, aparecem primeiro
      final aguardam = lista.where((c) => c.aguardaAtribuicao).toList();
      final restantes = lista.where((c) => !c.aguardaAtribuicao).toList();
      if (!mounted) return;
      setState(() => _catequistas = [...aguardam, ...restantes]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar catequistas');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _alternarAdmin(Catequista c, bool novoValor) async {
    try {
      await _service.alterarAdmin(c.id, novoValor);
      _carregar();
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : 'Erro ao alterar permissão';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Future<void> _ligarFicha(Catequista c) async {
    final escolhida = await showDialog<Catequisando>(
      context: context,
      builder: (_) => _LigarFichaDialog(service: CatequisandoService(context.read<AuthService>().token)),
    );
    if (escolhida == null) return;
    try {
      await _service.ligarCatequisando(c.id, escolhida.id);
      _carregar();
    } catch (e) {
      _mostrarErro(e, 'Erro ao ligar à ficha');
    }
  }

  Future<void> _desligarFicha(Catequista c) async {
    try {
      await _service.ligarCatequisando(c.id, null);
      _carregar();
    } catch (e) {
      _mostrarErro(e, 'Erro ao desligar da ficha');
    }
  }

  void _mostrarErro(Object e, String padrao) {
    if (!mounted) return;
    final msg = e is ApiException ? e.message : padrao;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _imprimirLista() async {
    setState(() => _imprimindo = true);
    try {
      final bytes = await _service.baixarListaPdf();
      await Printing.layoutPdf(onLayout: (_) async => bytes);
    } catch (e) {
      if (!mounted) return;
      final msg = e is ApiException ? e.message : 'Erro ao gerar a lista';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } finally {
      if (mounted) setState(() => _imprimindo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Gerir catequistas'),
        actions: [
          IconButton(
            icon: _imprimindo
                ? const SizedBox(
                    height: 18, width: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : const Icon(Icons.print_outlined),
            tooltip: 'Imprimir lista por fase',
            onPressed: _imprimindo ? null : _imprimirLista,
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: ListView.builder(
                    itemCount: _catequistas.length + 1,
                    itemBuilder: (context, i) {
                      if (i == 0) {
                        final pendentes = _catequistas.where((c) => c.aguardaAtribuicao).length;
                        if (pendentes == 0) return const SizedBox.shrink();
                        return Card(
                          margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                          color: Colors.amber.withValues(alpha: 0.12),
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(color: Colors.amber.shade300),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Text(
                              '$pendentes conta(s) a aguardar atribuição. Atribui uma fase (em Fases catequéticas) '
                              'ou um sector (em Sectores) para a conta passar a ter acesso.',
                            ),
                          ),
                        );
                      }
                      final c = _catequistas[i - 1];
                      final souEu = c.id == _meuId;
                      final acesso = c.isAdmin
                          ? 'Administrador'
                          : c.temFaseAtribuida
                              ? 'Atribuído a fase(s)'
                              : c.eResponsavelDeSector
                                  ? 'Responsável: ${c.sectoresResponsavel.map((s) => s.nome).join(', ')}'
                                  : 'A aguardar atribuição (sem fase nem sector)';
                      final contactos = c.contacto != null && c.contacto!.isNotEmpty ? '${c.email} · ${c.contacto}' : c.email;
                      final ficha = c.catequisandoNome != null ? '\nFicha de catequisando: ${c.catequisandoNome}' : '';
                      return ListTile(
                        leading: CircleAvatar(
                          child: Icon(c.isAdmin ? Icons.shield_outlined : Icons.person_outline),
                        ),
                        title: Text(c.nome + (souEu ? ' (tu)' : '')),
                        subtitle: Text('$contactos\n$acesso$ficha'),
                        isThreeLine: true,
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Switch(
                              value: c.isAdmin,
                              onChanged: souEu ? null : (v) => _alternarAdmin(c, v),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Mais opções',
                              onSelected: (acao) {
                                if (acao == 'ligar') _ligarFicha(c);
                                if (acao == 'desligar') _desligarFicha(c);
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'ligar',
                                  child: Text(c.catequisandoId == null ? 'Ligar a ficha de catequisando' : 'Mudar a ficha ligada'),
                                ),
                                if (c.catequisandoId != null)
                                  const PopupMenuItem(value: 'desligar', child: Text('Desligar da ficha')),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}


/// Escolher a ficha de catequisando a ligar a uma conta. É um StatefulWidget
/// para que o controlador do campo de pesquisa seja libertado só quando o
/// diálogo desaparece de vez.
class _LigarFichaDialog extends StatefulWidget {
  final CatequisandoService service;
  const _LigarFichaDialog({required this.service});

  @override
  State<_LigarFichaDialog> createState() => _LigarFichaDialogState();
}

class _LigarFichaDialogState extends State<_LigarFichaDialog> {
  final _pesquisaController = TextEditingController();
  List<Catequisando> _todos = [];
  bool _carregando = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void dispose() {
    _pesquisaController.dispose();
    super.dispose();
  }

  Future<void> _carregar() async {
    try {
      final lista = await widget.service.listar();
      if (!mounted) return;
      setState(() => _todos = lista);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar catequisandos');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final termo = _pesquisaController.text.trim().toLowerCase();
    final filtrados = termo.length < 2
        ? <Catequisando>[]
        : _todos.where((c) => c.nome.toLowerCase().contains(termo)).take(30).toList();

    return AlertDialog(
      title: const Text('Ligar a ficha de catequisando'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _pesquisaController,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Pesquisar pelo nome',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 8),
            if (_carregando) const LinearProgressIndicator(),
            if (_erro != null) Text(_erro!, style: const TextStyle(color: Colors.red)),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 280),
              child: filtrados.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        termo.length < 2 ? 'Escreve pelo menos 2 letras do nome.' : 'Ninguém encontrado.',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: filtrados.length,
                      itemBuilder: (context, i) {
                        final c = filtrados[i];
                        return ListTile(
                          dense: true,
                          title: Text(c.nome),
                          subtitle: Text(c.faseNome),
                          onTap: () => Navigator.pop(context, c),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'))],
    );
  }
}
