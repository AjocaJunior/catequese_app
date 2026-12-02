/// Uma vigília da paróquia (ex: Vigília de Natal). É de todos os sectores; a
/// lista de participantes é só do sector que regista a chegada (Acolhimento).
class Vigilia {
  final String id;
  final String titulo;
  final DateTime data;
  final String? local;
  final int totalParticipantes;
  final int totalComSaida;

  Vigilia({
    required this.id,
    required this.titulo,
    required this.data,
    this.local,
    this.totalParticipantes = 0,
    this.totalComSaida = 0,
  });

  factory Vigilia.fromJson(Map<String, dynamic> json) => Vigilia(
        id: json['id'] as String,
        titulo: json['titulo'] as String,
        data: DateTime.parse(json['data'] as String),
        local: json['local'] as String?,
        totalParticipantes: (json['total_participantes'] as num?)?.toInt() ?? 0,
        totalComSaida: (json['total_com_saida'] as num?)?.toInt() ?? 0,
      );
}

/// Alguém que está (ou esteve) na vigília. As horas vêm já formatadas pelo
/// servidor em hora de Moçambique (HH:MM), para o ecrã e o PDF coincidirem
/// mesmo que o telemóvel esteja noutro fuso horário.
class ParticipanteVigilia {
  final String id;
  final int ordem;
  final String nome;
  // Opcionais: quem não os tem (ou foi registado antes de existirem) fica sem valor
  final String? contacto;
  final String? comunidade;
  final String chegadaHora;
  final String? saidaHora;

  ParticipanteVigilia({
    required this.id,
    required this.ordem,
    required this.nome,
    this.contacto,
    this.comunidade,
    required this.chegadaHora,
    this.saidaHora,
  });

  bool get temSaida => saidaHora != null;

  factory ParticipanteVigilia.fromJson(Map<String, dynamic> json) => ParticipanteVigilia(
        id: json['id'] as String,
        ordem: (json['ordem'] as num).toInt(),
        nome: json['nome'] as String,
        contacto: json['contacto'] as String?,
        comunidade: json['comunidade'] as String?,
        chegadaHora: json['chegada_hora'] as String,
        saidaHora: json['saida_hora'] as String?,
      );
}

/// A vigília com a lista completa de participantes, por ordem de chegada.
class VigiliaDetalhe {
  final Vigilia vigilia;
  final List<ParticipanteVigilia> participantes;

  VigiliaDetalhe({required this.vigilia, required this.participantes});

  factory VigiliaDetalhe.fromJson(Map<String, dynamic> json) => VigiliaDetalhe(
        vigilia: Vigilia.fromJson(json),
        participantes: (json['participantes'] as List? ?? [])
            .map((e) => ParticipanteVigilia.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

/// Dados do formulário de criar/editar vigília.
class DadosVigilia {
  final String titulo;
  final DateTime data;
  final String? local;

  DadosVigilia({required this.titulo, required this.data, this.local});
}
