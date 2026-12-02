import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/sector.dart';
import '../services/api_client.dart';
import '../services/auth_service.dart';
import '../services/sector_service.dart';
import 'sector_hub_screen.dart';

/// Os sectores de que a conta é responsável (membros, presenças, inventário).
/// Para administradores mostra todos os sectores.
class MeusSectoresScreen extends StatefulWidget {
  const MeusSectoresScreen({super.key});

  @override
  State<MeusSectoresScreen> createState() => _MeusSectoresScreenState();
}

class _MeusSectoresScreenState extends State<MeusSectoresScreen> {
  late final SectorService _service;
  late final String _meuId;
  late final bool _isAdmin;
  List<Sector> _sectores = [];
  bool _loading = true;
  String? _erro;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthService>();
    _service = SectorService(auth.token);
    _meuId = auth.catequista?.id ?? '';
    _isAdmin = auth.catequista?.isAdmin ?? false;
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
      final todos = await _service.listar();
      if (!mounted) return;
      setState(() {
        _sectores = _isAdmin ? todos : todos.where((s) => s.responsaveisIds.contains(_meuId)).toList();
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _erro = e is ApiException ? e.message : 'Erro ao carregar os sectores');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.of(context).size.width > 700;
    return Scaffold(
      appBar: AppBar(title: const Text('Os meus sectores')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _erro != null
              ? Center(child: Text(_erro!))
              : Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: isWide ? 640 : double.infinity),
                    child: RefreshIndicator(
                      onRefresh: _carregar,
                      child: _sectores.isEmpty
                          ? ListView(
                              children: const [
                                SizedBox(height: 100),
                                Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 32),
                                  child: Text(
                                    'Ainda não és responsável por nenhum sector.',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ],
                            )
                          : ListView.builder(
                              itemCount: _sectores.length,
                              itemBuilder: (context, i) {
                                final s = _sectores[i];
                                final encontro = s.diaSemana == null
                                    ? 'Sem encontro regular'
                                    : '${s.diaSemana!.rotulo}${s.hora != null ? ', ${s.hora}' : ''}';
                                return ListTile(
                                  leading: const CircleAvatar(child: Icon(Icons.groups_2_outlined)),
                                  title: Text(s.nome),
                                  subtitle: Text(encontro),
                                  trailing: const Icon(Icons.chevron_right),
                                  onTap: () => Navigator.of(context).push(
                                    MaterialPageRoute(builder: (_) => SectorHubScreen(sector: s)),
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
