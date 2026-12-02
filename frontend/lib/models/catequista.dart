class SectorResumoCatequista {
  final String id;
  final String nome;

  SectorResumoCatequista({required this.id, required this.nome});

  factory SectorResumoCatequista.fromJson(Map<String, dynamic> json) => SectorResumoCatequista(
        id: json['id'] as String,
        nome: json['nome'] as String,
      );
}

class Catequista {
  final String id;
  final String nome;
  final String email;
  final String? contacto;
  final bool isAdmin;
  final bool temFaseAtribuida;
  final List<SectorResumoCatequista> sectoresResponsavel;

  /// Ficha de catequisando a que a conta está ligada (ex: um catequisando que
  /// é responsável de um sector, ou um crismado que passou a catequista).
  final String? catequisandoId;
  final String? catequisandoNome;

  Catequista({
    required this.id,
    required this.nome,
    required this.email,
    this.contacto,
    required this.isAdmin,
    this.temFaseAtribuida = false,
    this.sectoresResponsavel = const [],
    this.catequisandoId,
    this.catequisandoNome,
  });

  /// Nível de acesso pleno: administrador, ou catequista atribuído a uma
  /// fase — vê todos os módulos de gestão da catequese.
  bool get temAcessoCompleto => isAdmin || temFaseAtribuida;

  /// É responsável por pelo menos um sector — vê o Inventário (limitado ao
  /// seu sector), mesmo sem acesso completo.
  bool get eResponsavelDeSector => sectoresResponsavel.isNotEmpty;

  /// Conta criada que ainda não tem nada atribuído: não é administradora, não
  /// está numa fase e não é responsável de nenhum sector.
  bool get aguardaAtribuicao => !isAdmin && !temFaseAtribuida && !eResponsavelDeSector;

  factory Catequista.fromJson(Map<String, dynamic> json) {
    return Catequista(
      id: json['id'] as String,
      nome: json['nome'] as String,
      email: json['email'] as String,
      contacto: json['contacto'] as String?,
      isAdmin: json['is_admin'] as bool? ?? false,
      temFaseAtribuida: json['tem_fase_atribuida'] as bool? ?? false,
      sectoresResponsavel: (json['sectores_responsavel'] as List? ?? [])
          .map((e) => SectorResumoCatequista.fromJson(e as Map<String, dynamic>))
          .toList(),
      catequisandoId: json['catequisando_id'] as String?,
      catequisandoNome: json['catequisando_nome'] as String?,
    );
  }
}
