import 'dart:typed_data';

import '../models/vigilia.dart';
import 'api_client.dart';

/// Vigílias da paróquia e a lista dos seus participantes (só o sector que
/// regista a chegada, o Acolhimento, e administradores têm acesso).
class VigiliaService {
  final ApiClient _client;
  VigiliaService(String? token) : _client = ApiClient(token);

  Future<List<Vigilia>> listar() async {
    final data = await _client.get('/vigilias') as List;
    return data.map((e) => Vigilia.fromJson(e as Map<String, dynamic>)).toList();
  }

  Future<Vigilia> criar(DadosVigilia dados) async {
    final resposta = await _client.post('/vigilias', {
      'titulo': dados.titulo,
      'data': _data(dados.data),
      if (dados.local != null && dados.local!.isNotEmpty) 'local': dados.local,
    });
    return Vigilia.fromJson(resposta as Map<String, dynamic>);
  }

  Future<Vigilia> editar(String vigiliaId, DadosVigilia dados) async {
    final resposta = await _client.put('/vigilias/$vigiliaId', {
      'titulo': dados.titulo,
      'data': _data(dados.data),
      // vazio apaga o local
      'local': dados.local ?? '',
    });
    return Vigilia.fromJson(resposta as Map<String, dynamic>);
  }

  Future<void> apagar(String vigiliaId) => _client.delete('/vigilias/$vigiliaId');

  Future<VigiliaDetalhe> obter(String vigiliaId) async {
    final resposta = await _client.get('/vigilias/$vigiliaId');
    return VigiliaDetalhe.fromJson(resposta as Map<String, dynamic>);
  }

  /// A hora de chegada é gravada pelo servidor no momento em que o nome é
  /// adicionado. Se já existir alguém com o mesmo nome o servidor responde 409
  /// (ApiException.statusCode == 409); com [forcar] adiciona na mesma.
  /// [contacto] e [comunidade] são opcionais.
  Future<ParticipanteVigilia> adicionar(
    String vigiliaId,
    String nome, {
    String? contacto,
    String? comunidade,
    bool forcar = false,
  }) async {
    final resposta = await _client.post('/vigilias/$vigiliaId/participantes', {
      'nome': nome,
      if (contacto != null && contacto.isNotEmpty) 'contacto': contacto,
      if (comunidade != null && comunidade.isNotEmpty) 'comunidade': comunidade,
      if (forcar) 'forcar': true,
    });
    return ParticipanteVigilia.fromJson(resposta as Map<String, dynamic>);
  }

  /// `saida: true` marca a hora de saída agora; `false` anula-a.
  Future<ParticipanteVigilia> marcarSaida(String vigiliaId, String participanteId, {required bool saida}) async {
    final resposta = await _client.patch(
      '/vigilias/$vigiliaId/participantes/$participanteId',
      {'saida': saida},
    );
    return ParticipanteVigilia.fromJson(resposta as Map<String, dynamic>);
  }

  /// Corrige os dados de um participante. Só se envia o que mudou; um
  /// [contacto] ou [comunidade] vazio ("") apaga o valor que lá estava.
  Future<ParticipanteVigilia> editarParticipante(
    String vigiliaId,
    String participanteId, {
    String? nome,
    String? contacto,
    String? comunidade,
    bool forcar = false,
  }) async {
    final resposta = await _client.patch(
      '/vigilias/$vigiliaId/participantes/$participanteId',
      {
        if (nome != null) 'nome': nome,
        if (contacto != null) 'contacto': contacto,
        if (comunidade != null) 'comunidade': comunidade,
        if (forcar) 'forcar': true,
      },
    );
    return ParticipanteVigilia.fromJson(resposta as Map<String, dynamic>);
  }

  Future<void> remover(String vigiliaId, String participanteId) =>
      _client.delete('/vigilias/$vigiliaId/participantes/$participanteId');

  Future<Uint8List> listaPdf(String vigiliaId) => _client.getBytes('/vigilias/$vigiliaId/relatorio');

  String _data(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
