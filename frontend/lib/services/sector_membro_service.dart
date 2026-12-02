import 'dart:typed_data';

import '../models/presenca.dart';
import '../models/sector_membro.dart';
import 'api_client.dart';

/// Membros e presenças de um sector (Acolhimento, Acólitos, ...).
class SectorMembroService {
  final ApiClient _client;
  SectorMembroService(String? token) : _client = ApiClient(token);

  Future<List<MembroSector>> membros(String sectorId) async {
    final data = await _client.get('/sectores/$sectorId/membros') as List;
    return data.map((e) => MembroSector.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<CandidatoSector>> candidatos(String sectorId, String pesquisa) async {
    final data = await _client.get('/sectores/$sectorId/candidatos', query: {'q': pesquisa}) as List;
    return data.map((e) => CandidatoSector.fromJson(e as Map<String, dynamic>)).toList();
  }

  /// Adiciona alguém que já existe (tipo + refId) ou cria uma pessoa nova
  /// (tipo pessoa, sem refId, com nome e contacto opcional).
  Future<MembroSector> adicionar(
    String sectorId, {
    required TipoMembro tipo,
    String? refId,
    String? nome,
    String? contacto,
  }) async {
    final data = await _client.post('/sectores/$sectorId/membros', {
      'tipo': tipo.valor,
      if (refId != null) 'ref_id': refId,
      if (nome != null) 'nome': nome,
      if (contacto != null && contacto.isNotEmpty) 'contacto': contacto,
    });
    return MembroSector.fromJson(data as Map<String, dynamic>);
  }

  Future<void> remover(String sectorId, String chave) =>
      _client.delete('/sectores/$sectorId/membros/${Uri.encodeComponent(chave)}');

  Future<ListaPresencasSector> presencas(String sectorId, DateTime data) async {
    final resposta = await _client.get('/sectores/$sectorId/presencas', query: {'data': _data(data)});
    return ListaPresencasSector.fromJson(resposta as Map<String, dynamic>);
  }

  Future<ListaPresencasSector> marcar(String sectorId, DateTime data, List<PresencaSector> presencas) async {
    final resposta = await _client.put('/sectores/$sectorId/presencas', {
      'data': _data(data),
      'presencas': presencas.map((p) => p.toRequestJson()).toList(),
    });
    return ListaPresencasSector.fromJson(resposta as Map<String, dynamic>);
  }

  Future<List<EncontroSector>> encontros(String sectorId) async {
    final data = await _client.get('/sectores/$sectorId/presencas/encontros') as List;
    return data.map((e) => EncontroSector.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<List<LinhaResumoSector>> resumo(String sectorId, {DateTime? de, DateTime? ate}) async {
    final data = await _client.get('/sectores/$sectorId/presencas/resumo', query: _periodo(de, ate)) as List;
    return data.map((e) => LinhaResumoSector.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Uint8List> relatorioPdf(String sectorId, {DateTime? de, DateTime? ate}) {
    final query = _periodo(de, ate);
    final sufixo = query == null ? '' : '?${Uri(queryParameters: query).query}';
    return _client.getBytes('/sectores/$sectorId/presencas/relatorio$sufixo');
  }

  Map<String, String>? _periodo(DateTime? de, DateTime? ate) {
    final q = <String, String>{
      if (de != null) 'de': _data(de),
      if (ate != null) 'ate': _data(ate),
    };
    return q.isEmpty ? null : q;
  }

  String _data(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
