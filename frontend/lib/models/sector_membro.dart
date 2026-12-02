import 'presenca.dart';

/// De onde vem um membro do sector: sempre por referência à ficha original.
enum TipoMembro {
  catequisando,
  pessoa,
  catequista;

  String get valor => name;

  String get rotulo {
    switch (this) {
      case TipoMembro.catequisando:
        return 'Catequisando';
      case TipoMembro.pessoa:
        return 'Pessoa';
      case TipoMembro.catequista:
        return 'Catequista';
    }
  }

  static TipoMembro fromValor(String? v) =>
      TipoMembro.values.firstWhere((t) => t.valor == v, orElse: () => TipoMembro.pessoa);
}

class MembroSector {
  /// 'tipo:ref_id' — identifica o membro dentro do sector.
  final String chave;
  final TipoMembro tipo;
  final String refId;
  final String nome;
  final String? contacto;

  /// 'encarregado' quando o contacto é o do encarregado (catequisandos).
  final String? contactoDe;
  final String? detalhe;

  MembroSector({
    required this.chave,
    required this.tipo,
    required this.refId,
    required this.nome,
    this.contacto,
    this.contactoDe,
    this.detalhe,
  });

  factory MembroSector.fromJson(Map<String, dynamic> json) => MembroSector(
        chave: json['chave'] as String,
        tipo: TipoMembro.fromValor(json['tipo'] as String?),
        refId: json['ref_id'] as String,
        nome: json['nome'] as String,
        contacto: json['contacto'] as String?,
        contactoDe: json['contacto_de'] as String?,
        detalhe: json['detalhe'] as String?,
      );
}

/// Resultado da pesquisa para adicionar membros (sem contacto).
class CandidatoSector {
  final String chave;
  final TipoMembro tipo;
  final String refId;
  final String nome;
  final String? detalhe;

  CandidatoSector({
    required this.chave,
    required this.tipo,
    required this.refId,
    required this.nome,
    this.detalhe,
  });

  factory CandidatoSector.fromJson(Map<String, dynamic> json) => CandidatoSector(
        chave: json['chave'] as String,
        tipo: TipoMembro.fromValor(json['tipo'] as String?),
        refId: json['ref_id'] as String,
        nome: json['nome'] as String,
        detalhe: json['detalhe'] as String?,
      );
}

class PresencaSector {
  final String chave;
  final TipoMembro tipo;
  final String nome;
  StatusPresenca status;

  PresencaSector({required this.chave, required this.tipo, required this.nome, required this.status});

  factory PresencaSector.fromJson(Map<String, dynamic> json) => PresencaSector(
        chave: json['chave'] as String,
        tipo: TipoMembro.fromValor(json['tipo'] as String?),
        nome: json['nome'] as String,
        status: StatusPresenca.fromValor(json['status'] as String),
      );

  Map<String, dynamic> toRequestJson() => {'chave': chave, 'status': status.valor};
}

class ListaPresencasSector {
  final bool jaMarcada;
  final List<PresencaSector> presencas;

  ListaPresencasSector({required this.jaMarcada, required this.presencas});

  factory ListaPresencasSector.fromJson(Map<String, dynamic> json) => ListaPresencasSector(
        jaMarcada: json['ja_marcada'] as bool? ?? false,
        presencas: (json['presencas'] as List)
            .map((e) => PresencaSector.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class EncontroSector {
  final DateTime data;
  final int presentes;
  final int faltas;
  final int faltasJustificadas;
  final int total;

  EncontroSector({
    required this.data,
    required this.presentes,
    required this.faltas,
    required this.faltasJustificadas,
    required this.total,
  });

  factory EncontroSector.fromJson(Map<String, dynamic> json) => EncontroSector(
        data: DateTime.parse(json['data'] as String),
        presentes: json['presentes'] as int,
        faltas: json['faltas'] as int,
        faltasJustificadas: json['faltas_justificadas'] as int,
        total: json['total'] as int,
      );
}

class LinhaResumoSector {
  final String chave;
  final TipoMembro tipo;
  final String nome;
  final int presencas;
  final int faltas;
  final int faltasJustificadas;
  final int total;

  LinhaResumoSector({
    required this.chave,
    required this.tipo,
    required this.nome,
    required this.presencas,
    required this.faltas,
    required this.faltasJustificadas,
    required this.total,
  });

  /// Percentagem de presenças sobre os dias em que houve registo.
  int? get assiduidade => total == 0 ? null : (presencas * 100 / total).round();

  factory LinhaResumoSector.fromJson(Map<String, dynamic> json) => LinhaResumoSector(
        chave: json['chave'] as String,
        tipo: TipoMembro.fromValor(json['tipo'] as String?),
        nome: json['nome'] as String,
        presencas: json['presencas'] as int,
        faltas: json['faltas'] as int,
        faltasJustificadas: json['faltas_justificadas'] as int,
        total: json['total'] as int,
      );
}
