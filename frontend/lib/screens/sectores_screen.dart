import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/catequista.dart';
import '../models/ministerio.dart';
import '../models/sector.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/catequista_service.dart';
import '../services/ministerio_service.dart';
import '../services/sector_service.dart';
import 'sector_hub_screen.dart';

class SectoresScreen extends StatefulWidget {
  const SectoresScreen({super.key});

  @override
  State<SectoresScreen> createState() => _SectoresScreenState();
}

class _SectoresScreenState extends State<SectoresScreen> {
  late SectorService _service;
  late MinisterioService _ministerioService;
  late CatequistaService _catequistaService;
  bool _isAdmin = false;
  String _meuId = '';
  List<Sector> _sectores = [];
  bool _loading = true;
  String? _erro;

  bool _carregouInicial = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthService>();
    _service = SectorService(auth.token);
    _ministerioService = MinisterioService(auth.token);
    _catequistaService = CatequistaService(auth.token);
    _isAdmin = auth.catequista?.isAdmin ?? false;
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
      final sectores = await _service.listar();
      if (!mounted) return;
      setState(() => _sectores = sectores);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar sectores');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _mostrarFormulario({Sector? sector}) async {
    List<Ministerio> ministerios;
    List<Catequista> catequistas = [];
    try {
      ministerios = await _ministerioService.listar();
      if (_isAdmin) catequistas = await _catequistaService.listar();
    } catch (e) {
      _mostrarErro(e);
      return;
    }
    if (!mounted) return;

    final nomeController = TextEditingController(text: sector?.nome ?? '');
    final horaController = TextEditingController(text: sector?.hora ?? '');
    final localController = TextEditingController(text: sector?.local ?? '');
    final responsavelController = TextEditingController(text: sector?.responsavelNome ?? '');
    DiaSemana? diaSemana = sector?.diaSemana;
    String? ministerioId = sector?.ministerioId;
    // Contas com acesso a gerir o sector (a primeira escolhida é a principal)
    final responsaveisIds = <String>{...(sector?.responsaveisIds ?? const <String>[])};
    // Só o sector que regista quem chega às vigílias (Acolhimento) vê essa lista
    bool registaVigilias = sector?.registaVigilias ?? false;
    final formKey = GlobalKey<FormState>();

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Text(sector == null ? 'Novo sector' : 'Editar sector'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: nomeController,
                      autofocus: true,
                      decoration: const InputDecoration(
                        labelText: 'Nome do sector',
                        hintText: 'Ex: Acolhimento, Acólitos',
                      ),
                      validator: (v) => (v == null || v.trim().length < 2) ? 'Nome demasiado curto' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<DiaSemana?>(
                      value: diaSemana,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Dia da semana do encontro (opcional)',
                        helperText: 'Deixa em branco para sectores sem encontro regular (ex: Finanças)',
                      ),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Sem encontro regular')),
                        ...DiaSemana.values.map((d) => DropdownMenuItem(value: d, child: Text(d.rotulo))),
                      ],
                      onChanged: (v) => setStateDialog(() => diaSemana = v),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: horaController,
                      decoration: const InputDecoration(labelText: 'Hora (opcional)', hintText: 'Ex: 18:00'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: localController,
                      decoration: const InputDecoration(labelText: 'Local (opcional)'),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      value: ministerioId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Ministério (opcional)'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Sem ministério')),
                        ...ministerios.map((m) => DropdownMenuItem(
                              value: m.id,
                              child: Text(m.nome, overflow: TextOverflow.ellipsis),
                            )),
                      ],
                      onChanged: (v) => setStateDialog(() => ministerioId = v),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: responsavelController,
                      enabled: _isAdmin || responsaveisIds.isEmpty,
                      decoration: const InputDecoration(
                        labelText: 'Responsável pelo sector (opcional)',
                        hintText: 'Nome de quem coordena este sector',
                      ),
                    ),
                    if (_isAdmin) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: registaVigilias,
                        title: const Text('Regista os participantes das vigílias'),
                        subtitle: const Text(
                          'Só este sector (ex: Acolhimento) vê e gere a lista de quem chega à vigília.',
                          style: TextStyle(fontSize: 12),
                        ),
                        onChanged: (v) => setStateDialog(() => registaVigilias = v),
                      ),
                      const SizedBox(height: 8),
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Text('Contas com acesso ao sector', style: TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 2),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Podem gerir membros, presenças e inventário deste sector. Pode haver mais de uma.',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                        ),
                      ),
                      ...catequistas.map(
                        (c) => CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: responsaveisIds.contains(c.id),
                          title: Text(c.nome, overflow: TextOverflow.ellipsis),
                          subtitle: c.aguardaAtribuicao ? const Text('Conta nova, ainda sem atribuição') : null,
                          onChanged: (marcado) => setStateDialog(() {
                            if (marcado == true) {
                              responsaveisIds.add(c.id);
                              if (responsavelController.text.trim().isEmpty) responsavelController.text = c.nome;
                            } else {
                              responsaveisIds.remove(c.id);
                            }
                          }),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) Navigator.pop(context, true);
              },
              child: const Text('Guardar'),
            ),
          ],
        ),
      ),
    );

    if (confirmar != true) return;

    try {
      if (sector == null) {
        await _service.criar(
          nome: nomeController.text.trim(),
          diaSemana: diaSemana,
          hora: horaController.text.trim().isEmpty ? null : horaController.text.trim(),
          local: localController.text.trim(),
          ministerioId: ministerioId,
          responsavelNome: responsavelController.text.trim(),
          responsaveisIds: _isAdmin ? responsaveisIds.toList() : null,
          registaVigilias: _isAdmin ? registaVigilias : null,
        );
      } else {
        await _service.atualizar(
          sector.id,
          nome: nomeController.text.trim(),
          diaSemana: diaSemana,
          hora: horaController.text.trim().isEmpty ? null : horaController.text.trim(),
          local: localController.text.trim(),
          ministerioId: ministerioId,
          responsavelNome: responsavelController.text.trim(),
          responsaveisIds: _isAdmin ? responsaveisIds.toList() : null,
          registaVigilias: _isAdmin ? registaVigilias : null,
        );
      }
      _carregar();
    } catch (e) {
      _mostrarErro(e);
    }
  }

  Future<void> _apagar(Sector sector) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apagar sector'),
        content: Text(
          'Tens a certeza que queres apagar "${sector.nome}"?\n\n'
          'Os membros do sector e o histórico das suas presenças também são apagados. '
          'As fichas das pessoas não são afetadas.',
        ),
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
      await _service.apagar(sector.id);
      _carregar();
    } catch (e) {
      _mostrarErro(e);
    }
  }

  void _mostrarErro(Object e) {
    if (!mounted) return;
    final msg = e is ApiException ? e.message : 'Ocorreu um erro';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Sectores')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: _sectores.isEmpty
                      ? ListView(
                          children: const [
                            SizedBox(height: 100),
                            Center(child: Text('Ainda não há sectores.\nToca em + para criar o primeiro.', textAlign: TextAlign.center)),
                          ],
                        )
                      : ListView.builder(
                          itemCount: _sectores.length,
                          itemBuilder: (context, i) {
                            final s = _sectores[i];
                            final detalhes = [
                              if (s.diaSemana != null) '${s.diaSemana!.rotulo}, ${s.hora ?? "hora por definir"}'
                              else 'Sem encontro regular',
                              if (s.local != null) s.local!,
                              if (s.ministerioNome != null) 'Ministério: ${s.ministerioNome}',
                              if (s.responsavelNome != null) 'Responsável: ${s.responsavelNome}',
                              if (s.responsaveis.isNotEmpty) 'Acesso: ${s.responsaveis.map((r) => r.nome).join(', ')}',
                            ].join(' · ');
                            final podeGerir = _isAdmin || s.responsaveisIds.contains(_meuId);
                            return ListTile(
                              leading: const CircleAvatar(child: Icon(Icons.groups_2_outlined)),
                              title: Text(s.nome),
                              subtitle: Text(detalhes),
                              isThreeLine: detalhes.length > 45,
                              onTap: podeGerir
                                  ? () => Navigator.of(context).push(
                                        MaterialPageRoute(builder: (_) => SectorHubScreen(sector: s)),
                                      )
                                  : null,
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (podeGerir)
                                    IconButton(
                                      icon: const Icon(Icons.people_alt_outlined),
                                      tooltip: 'Membros e presenças',
                                      onPressed: () => Navigator.of(context).push(
                                        MaterialPageRoute(builder: (_) => SectorHubScreen(sector: s)),
                                      ),
                                    ),
                                  IconButton(
                                    icon: const Icon(Icons.edit_outlined),
                                    tooltip: 'Editar',
                                    onPressed: () => _mostrarFormulario(sector: s),
                                  ),
                                  if (_isAdmin)
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline),
                                      tooltip: 'Apagar',
                                      onPressed: () => _apagar(s),
                                    ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _mostrarFormulario(),
        tooltip: 'Novo sector',
        child: const Icon(Icons.add),
      ),
    );
  }
}
