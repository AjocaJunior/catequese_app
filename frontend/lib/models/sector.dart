enum DiaSemana {
  segunda,
  terca,
  quarta,
  quinta,
  sexta,
  sabado,
  domingo;

  String get valor {
    switch (this) {
      case DiaSemana.segunda:
        return 'segunda';
      case DiaSemana.terca:
        return 'terca';
      case DiaSemana.quarta:
        return 'quarta';
      case DiaSemana.quinta:
        return 'quinta';
      case DiaSemana.sexta:
        return 'sexta';
      case DiaSemana.sabado:
        return 'sabado';
      case DiaSemana.domingo:
        return 'domingo';
    }
  }

  String get rotulo {
    switch (this) {
      case DiaSemana.segunda:
        return 'Segunda-feira';
      case DiaSemana.terca:
        return 'Terça-feira';
      case DiaSemana.quarta:
        return 'Quarta-feira';
      case DiaSemana.quinta:
        return 'Quinta-feira';
      case DiaSemana.sexta:
        return 'Sexta-feira';
      case DiaSemana.sabado:
        return 'Sábado';
      case DiaSemana.domingo:
        return 'Domingo';
    }
  }

  static DiaSemana? fromValor(String? v) {
    if (v == null) return null;
    return DiaSemana.values.firstWhere((d) => d.valor == v, orElse: () => DiaSemana.sabado);
  }
}

class ResponsavelSector {
  final String id;
  final String nome;
  final String? contacto;

  ResponsavelSector({required this.id, required this.nome, this.contacto});

  factory ResponsavelSector.fromJson(Map<String, dynamic> json) => ResponsavelSector(
        id: json['id'] as String,
        nome: json['nome'] as String,
        contacto: json['contacto'] as String?,
      );
}

class Sector {
  final String id;
  final String nome;
  final DiaSemana? diaSemana;
  final String? hora;
  final String? local;
  final String? ministerioId;
  final String? ministerioNome;
  final String? responsavelNome;
  final String? responsavelCatequistaId;

  /// Contas com acesso a gerir o sector (inventário, membros, presenças).
  final List<String> responsaveisIds;
  final List<ResponsavelSector> responsaveis;

  /// Este sector regista quem chega às vigílias (Acolhimento): só ele vê e
  /// gere a lista de participantes das vigílias.
  final bool registaVigilias;

  Sector({
    required this.id,
    required this.nome,
    this.diaSemana,
    this.hora,
    this.local,
    this.ministerioId,
    this.ministerioNome,
    this.responsavelNome,
    this.responsavelCatequistaId,
    this.responsaveisIds = const [],
    this.responsaveis = const [],
    this.registaVigilias = false,
  });

  factory Sector.fromJson(Map<String, dynamic> json) => Sector(
        id: json['id'] as String,
        nome: json['nome'] as String,
        diaSemana: DiaSemana.fromValor(json['dia_semana'] as String?),
        hora: json['hora'] as String?,
        local: json['local'] as String?,
        ministerioId: json['ministerio_id'] as String?,
        ministerioNome: json['ministerio_nome'] as String?,
        responsavelNome: json['responsavel_nome'] as String?,
        responsavelCatequistaId: json['responsavel_catequista_id'] as String?,
        responsaveisIds: (json['responsaveis_ids'] as List? ?? []).map((e) => e as String).toList(),
        responsaveis: (json['responsaveis'] as List? ?? [])
            .map((e) => ResponsavelSector.fromJson(e as Map<String, dynamic>))
            .toList(),
        registaVigilias: json['regista_vigilias'] as bool? ?? false,
      );
}
