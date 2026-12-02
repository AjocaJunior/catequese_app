import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/catequista.dart';
import '../models/fase.dart';
import '../models/sector.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/catequista_service.dart';
import '../services/fase_service.dart';

class FasesScreen extends StatefulWidget {
  const FasesScreen({super.key});

  @override
  State<FasesScreen> createState() => _FasesScreenState();
}

class _FasesScreenState extends State<FasesScreen> {
  late FaseService _service;
  late CatequistaService _catequistaService;
  bool _isAdmin = false;
  List<Fase> _fases = [];
  bool _loading = true;
  String? _erro;

  bool _carregouInicial = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final auth = context.read<AuthService>();
    _service = FaseService(auth.token);
    _catequistaService = CatequistaService(auth.token);
    _isAdmin = auth.catequista?.isAdmin ?? false;
    // Só carrega uma vez: didChangeDependencies volta a correr quando o
    // MediaQuery muda (ex.: teclado do telemóvel a abrir) e isso recarregava
    // o ecrã, fechando o teclado e o campo em edição.
    if (_carregouInicial) return;
    _carregouInicial = true;
    _carregar();
  }

  Future<void> _carregar() async {
    setState(() {
      _loading = true;
      _erro = null;
    });
    try {
      final fases = await _service.listar();
      if (!mounted) return;
      setState(() => _fases = fases);
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar fases');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _mostrarFormulario({Fase? fase}) async {
    final nomeController = TextEditingController(text: fase?.nome ?? '');
    final catecismoController = TextEditingController(text: fase?.nomeCatecismo ?? '');
    final horaController = TextEditingController(text: fase?.hora ?? '');
    final localController = TextEditingController(text: fase?.local ?? '');
    final programaController = TextEditingController(text: fase?.programaPdfUrl ?? '');
    DiaSemana? diaSemana = fase?.diaSemana;
    // Só aceita como valor inicial uma fase seguinte que ainda exista na lista
    // (e que não seja a própria) — o Dropdown rebenta com valores sem item.
    String? faseSeguinteId = _fases.any((f) => f.id == fase?.faseSeguinteId && f.id != fase?.id)
        ? fase?.faseSeguinteId
        : null;
    bool transitoria = fase?.transitoria ?? false;
    final formKey = GlobalKey<FormState>();

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Text(fase == null ? 'Nova fase' : 'Editar fase'),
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
                        labelText: 'Nome da fase',
                        hintText: 'Ex: 1º Ano, Crisma, Pré-Catequese...',
                      ),
                      validator: (v) => (v == null || v.trim().length < 2) ? 'Nome demasiado curto' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: catecismoController,
                      decoration: const InputDecoration(
                        labelText: 'Catecismo (opcional)',
                        hintText: 'Ex: Jesus Entre Nós',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<DiaSemana?>(
                      value: diaSemana,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Dia da semana (opcional)'),
                      items: [
                        const DropdownMenuItem(value: null, child: Text('Não definido')),
                        ...DiaSemana.values.map((d) => DropdownMenuItem(value: d, child: Text(d.rotulo))),
                      ],
                      onChanged: (v) => setStateDialog(() => diaSemana = v),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: horaController,
                      decoration: const InputDecoration(labelText: 'Hora (opcional)', hintText: 'Ex: 08H30'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: localController,
                      decoration: const InputDecoration(
                        labelText: 'Local (opcional)',
                        hintText: 'Ex: Sala 1',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: programaController,
                      decoration: const InputDecoration(
                        labelText: 'Link do programa em PDF (opcional)',
                        hintText: 'Link do Google Drive',
                      ),
                      keyboardType: TextInputType.url,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      value: faseSeguinteId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Fase seguinte (para quem progride)',
                        helperText: 'Para onde vai quem "Progride" quando o ano letivo avança.',
                        helperMaxLines: 2,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('Nenhuma (última etapa)')),
                        ..._fases.where((f) => f.id != fase?.id).map(
                              (f) => DropdownMenuItem<String?>(
                                value: f.id,
                                child: Text(f.nome, overflow: TextOverflow.ellipsis),
                              ),
                            ),
                      ],
                      onChanged: (v) => setStateDialog(() => faseSeguinteId = v),
                    ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Fase transitória'),
                      subtitle: const Text(
                        'Ex: Sacramento do Baptismo. Quem está nela passa para a fase seguinte '
                        'assim que se regista a sua data de baptismo.',
                      ),
                      value: transitoria,
                      onChanged: (v) => setStateDialog(() => transitoria = v),
                    ),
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
      if (fase == null) {
        await _service.criar(
          nomeController.text.trim(),
          nomeCatecismo: catecismoController.text.trim(),
          diaSemana: diaSemana,
          hora: horaController.text.trim().isEmpty ? null : horaController.text.trim(),
          local: localController.text.trim(),
          programaPdfUrl: programaController.text.trim(),
          faseSeguinteId: faseSeguinteId,
          transitoria: transitoria,
        );
      } else {
        await _service.atualizar(
          fase.id,
          nome: nomeController.text.trim(),
          nomeCatecismo: catecismoController.text.trim(),
          diaSemana: diaSemana,
          hora: horaController.text.trim().isEmpty ? null : horaController.text.trim(),
          local: localController.text.trim(),
          programaPdfUrl: programaController.text.trim(),
          faseSeguinteId: faseSeguinteId,
          definirFaseSeguinte: true,
          transitoria: transitoria,
        );
      }
      _carregar();
    } catch (e) {
      _mostrarErro(e);
    }
  }

  Future<void> _apagar(Fase fase) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apagar fase'),
        content: Text('Tens a certeza que queres apagar "${fase.nome}"?'),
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
      await _service.apagar(fase.id);
      _carregar();
    } catch (e) {
      _mostrarErro(e);
    }
  }

  Future<void> _gerirCatequistasDaFase(Fase fase) async {
    List<Catequista> todos;
    try {
      todos = await _catequistaService.listar();
    } catch (e) {
      _mostrarErro(e);
      return;
    }
    if (!mounted) return;

    final selecionados = <String>{...fase.catequistas.map((c) => c.id)};

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setStateDialog) => AlertDialog(
          title: Text('Catequistas de "${fase.nome}"'),
          content: SizedBox(
            width: double.maxFinite,
            child: todos.isEmpty
                ? const Text('Ainda não há catequistas registados.')
                : ListView(
                    shrinkWrap: true,
                    children: todos.map((c) {
                      return CheckboxListTile(
                        title: Text(c.nome),
                        subtitle: Text(c.email),
                        value: selecionados.contains(c.id),
                        onChanged: (v) {
                          setStateDialog(() {
                            if (v == true) {
                              selecionados.add(c.id);
                            } else {
                              selecionados.remove(c.id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Guardar')),
          ],
        ),
      ),
    );

    if (confirmar != true) return;

    try {
      await _service.definirCatequistas(fase.id, selecionados.toList());
      _carregar();
    } catch (e) {
      _mostrarErro(e);
    }
  }

  Future<void> _abrirPrograma(Fase fase) async {
    final url = fase.programaPdfUrl;
    if (url == null || url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri == null) {
      _mostrarErro('Link do programa inválido');
      return;
    }
    final abriu = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!abriu && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o link do programa')),
      );
    }
  }

  void _mostrarErro(Object e) {
    if (!mounted) return;
    final msg = e is ApiException ? e.message : e.toString();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Fases catequéticas')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : RefreshIndicator(
                  onRefresh: _carregar,
                  child: _fases.isEmpty
                      ? ListView(
                          children: [
                            const SizedBox(height: 100),
                            Center(
                              child: Text(
                                _isAdmin
                                    ? 'Ainda não há fases.\nToca em + para criar a primeira.'
                                    : 'Ainda não há fases criadas.',
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ],
                        )
                      : ListView.builder(
                          itemCount: _fases.length,
                          itemBuilder: (context, i) {
                            final fase = _fases[i];
                            final nomesCatequistas = fase.catequistas.map((c) => c.nome).join(', ');
                            final detalhes = [
                              if (fase.transitoria) 'Transitória',
                              if (fase.faseSeguinteNome != null) '→ ${fase.faseSeguinteNome}',
                              if (fase.diaSemana != null)
                                '${fase.diaSemana!.rotulo}${fase.hora != null ? ', ${fase.hora}' : ''}',
                              if (fase.nomeCatecismo != null && fase.nomeCatecismo!.isNotEmpty)
                                'Catecismo: ${fase.nomeCatecismo}',
                              if (fase.local != null && fase.local!.isNotEmpty) 'Local: ${fase.local}',
                              nomesCatequistas.isEmpty ? 'Sem catequistas atribuídos' : nomesCatequistas,
                            ].join(' · ');
                            return ListTile(
                              leading: CircleAvatar(child: Text('${fase.ordem}')),
                              title: Text(fase.nome, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(detalhes, maxLines: 2, overflow: TextOverflow.ellipsis),
                              trailing: PopupMenuButton<String>(
                                icon: const Icon(Icons.more_vert),
                                onSelected: (valor) {
                                  switch (valor) {
                                    case 'programa':
                                      _abrirPrograma(fase);
                                      break;
                                    case 'catequistas':
                                      _gerirCatequistasDaFase(fase);
                                      break;
                                    case 'editar':
                                      _mostrarFormulario(fase: fase);
                                      break;
                                    case 'apagar':
                                      _apagar(fase);
                                      break;
                                  }
                                },
                                itemBuilder: (context) => [
                                  if (fase.programaPdfUrl != null && fase.programaPdfUrl!.isNotEmpty)
                                    const PopupMenuItem(
                                      value: 'programa',
                                      child: ListTile(
                                        leading: Icon(Icons.picture_as_pdf_outlined),
                                        title: Text('Abrir programa (PDF)'),
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  if (_isAdmin) ...[
                                    const PopupMenuItem(
                                      value: 'catequistas',
                                      child: ListTile(
                                        leading: Icon(Icons.group_outlined),
                                        title: Text('Catequistas da fase'),
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'editar',
                                      child: ListTile(
                                        leading: Icon(Icons.edit_outlined),
                                        title: Text('Editar'),
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                    const PopupMenuItem(
                                      value: 'apagar',
                                      child: ListTile(
                                        leading: Icon(Icons.delete_outline),
                                        title: Text('Apagar'),
                                        contentPadding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                ),
      floatingActionButton: _isAdmin
          ? FloatingActionButton(
              onPressed: () => _mostrarFormulario(),
              tooltip: 'Nova fase',
              child: const Icon(Icons.add),
            )
          : null,
    );
  }
}
