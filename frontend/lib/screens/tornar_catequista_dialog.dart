import 'package:flutter/material.dart';

import '../models/catequisando.dart';
import '../models/catequista.dart';
import '../models/fase.dart';
import '../services/api_client.dart';
import '../services/catequista_service.dart';
import '../services/fase_service.dart';

/// O que o administrador escolheu: a conta da pessoa e, opcionalmente, as
/// fases a que passa logo a ficar atribuída.
class EscolhaTornarCatequista {
  final String catequistaId;
  final List<String> faseIds;

  const EscolhaTornarCatequista({required this.catequistaId, required this.faseIds});
}

/// Passar um catequisando crismado a catequista: escolhe-se a conta que a
/// pessoa já criou na app e as fases (opcional). É um StatefulWidget para que
/// o controlador da pesquisa só seja libertado quando o diálogo desaparece.
class TornarCatequistaDialog extends StatefulWidget {
  final Catequisando catequisando;
  final String? token;

  const TornarCatequistaDialog({super.key, required this.catequisando, required this.token});

  @override
  State<TornarCatequistaDialog> createState() => _TornarCatequistaDialogState();
}

class _TornarCatequistaDialogState extends State<TornarCatequistaDialog> {
  final _pesquisaController = TextEditingController();
  List<Catequista> _contasLivres = [];
  List<Fase> _fases = [];
  bool _carregando = true;
  String? _erro;
  String? _contaId;
  final Set<String> _faseIds = {};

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
      final contas = await CatequistaService(widget.token).listar();
      final fases = await FaseService(widget.token).listar();
      if (!mounted) return;
      setState(() {
        // só contas que ainda não estão ligadas à ficha de ninguém
        _contasLivres = contas.where((c) => c.catequisandoId == null).toList();
        _fases = fases;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar as contas');
    } finally {
      if (mounted) setState(() => _carregando = false);
    }
  }

  /// A conta tem o primeiro nome do catequisando — provável correspondência.
  bool _parecida(Catequista c) {
    final partes = widget.catequisando.nome.trim().split(RegExp(r'\s+'));
    final primeiro = partes.first.toLowerCase();
    return primeiro.length >= 3 && c.nome.toLowerCase().contains(primeiro);
  }

  List<Catequista> _contasVisiveis() {
    final termo = _pesquisaController.text.trim().toLowerCase();
    final lista = _contasLivres.where((c) => termo.isEmpty || c.nome.toLowerCase().contains(termo)).toList();
    lista.sort((a, b) {
      final pa = _parecida(a) ? 0 : 1;
      final pb = _parecida(b) ? 0 : 1;
      if (pa != pb) return pa.compareTo(pb);
      return a.nome.toLowerCase().compareTo(b.nome.toLowerCase());
    });
    return lista;
  }

  @override
  Widget build(BuildContext context) {
    final visiveis = _contasVisiveis();
    final mostradas = visiveis.take(10).toList();

    return AlertDialog(
      title: const Text('Tornar catequista'),
      content: SizedBox(
        width: 440,
        child: _carregando
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${widget.catequisando.nome} passa a catequista: a conta dela(e) fica ligada a esta ficha. '
                      'A ficha e o histórico de catequisando mantêm-se como estão.',
                      style: TextStyle(fontSize: 13, color: Colors.grey.shade700),
                    ),
                    if (_erro != null) ...[
                      const SizedBox(height: 8),
                      Text(_erro!, style: const TextStyle(color: Colors.red)),
                    ],
                    const SizedBox(height: 16),
                    const Text('Conta da pessoa', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    TextField(
                      controller: _pesquisaController,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        hintText: 'Pesquisar pelo nome da conta',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                      ),
                    ),
                    if (_contasLivres.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'Não há contas livres. A pessoa precisa primeiro de criar a sua conta na app '
                          '("Registar"); depois voltas aqui.',
                          style: TextStyle(color: Colors.grey.shade700),
                        ),
                      )
                    else if (mostradas.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text('Nenhuma conta com esse nome.', style: TextStyle(color: Colors.grey.shade700)),
                      )
                    else
                      ...mostradas.map(
                        (c) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          selected: _contaId == c.id,
                          leading: Icon(_contaId == c.id ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                          title: Text(c.nome),
                          subtitle: Text(_parecida(c) ? '${c.email} · possível correspondência' : c.email),
                          onTap: () => setState(() => _contaId = c.id),
                        ),
                      ),
                    if (visiveis.length > mostradas.length)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Mais ${visiveis.length - mostradas.length} conta(s): escreve parte do nome para filtrar.',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                      ),
                    const SizedBox(height: 16),
                    const Text('Atribuir a fases (opcional)', style: TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      'Só com uma fase atribuída a conta passa a ter acesso à catequese. '
                      'Podes também fazê-lo depois, em "Fases catequéticas".',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                    ..._fases.map(
                      (f) => CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        value: _faseIds.contains(f.id),
                        title: Text(f.nome),
                        onChanged: (marcado) => setState(() {
                          if (marcado == true) {
                            _faseIds.add(f.id);
                          } else {
                            _faseIds.remove(f.id);
                          }
                        }),
                      ),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(
          onPressed: _contaId == null
              ? null
              : () => Navigator.pop(
                    context,
                    EscolhaTornarCatequista(catequistaId: _contaId!, faseIds: _faseIds.toList()),
                  ),
          child: const Text('Confirmar'),
        ),
      ],
    );
  }
}
