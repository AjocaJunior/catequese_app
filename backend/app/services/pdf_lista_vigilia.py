import io
import re
from datetime import date, datetime
from xml.sax.saxutils import escape

from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle
from reportlab.lib.units import cm
from reportlab.platypus import KeepTogether, Paragraph, SimpleDocTemplate, Spacer, Table, TableStyle

from app.models.vigilia import ParticipanteVigiliaOut
from app.services.pdf_comum import (
    COR_AZUL_ESCURO,
    COR_LINHA_ALTERNADA,
    bloco_assinatura,
    bloco_cabecalho,
    campo_rotulo_valor,
    estilos_documento,
    formatar_data_extenso,
)


def _contacto_para_pdf(contacto: str | None) -> str:
    """Escapa o texto e impede que um número de telefone se parta a meio
    ("84 123 / 4567"): os espaços dentro de cada número não quebram a linha; só
    quebra junto a "/", "," ou ";" (quando há mais de um número)."""
    if not contacto:
        return ""
    partes = re.split(r"(\s*[/,;]\s*)", contacto)  # os separadores ficam nas posições ímpares
    return "".join(
        escape(parte if i % 2 else parte.replace(" ", " ")) for i, parte in enumerate(partes)
    )


def gerar_pdf_lista_vigilia(
    titulo: str,
    dia: date,
    local: str | None,
    participantes: list[ParticipanteVigiliaOut],
    gerado_em: datetime | None = None,
) -> bytes:
    """Lista de participantes de uma vigília: Ord., Nome, Contacto, Comunidade,
    Hora Chegada e Hora Saída. Contacto, comunidade e hora de saída são
    opcionais — ficam em branco quando não foram registados.
    `gerado_em` deve vir já na hora de Moçambique."""
    buffer = io.BytesIO()
    doc = SimpleDocTemplate(
        buffer,
        pagesize=A4,
        topMargin=1.8 * cm,
        bottomMargin=1.8 * cm,
        leftMargin=2 * cm,
        rightMargin=2 * cm,
    )
    e = estilos_documento()
    elementos: list = []

    elementos += bloco_cabecalho(e, doc.width)
    elementos.append(Paragraph("Lista de Participantes", e["titulo_doc"]))

    # Os textos livres (título, local, nomes) podem ter & ou <, que o ReportLab
    # interpretaria como marcação — por isso vão sempre escapados.
    metade = doc.width / 2
    campos = Table(
        [
            [
                campo_rotulo_valor(e, "VIGÍLIA", escape(titulo)),
                campo_rotulo_valor(e, "DATA", formatar_data_extenso(dia)),
            ],
            [
                campo_rotulo_valor(e, "LOCAL", escape(local) if local else ""),
                campo_rotulo_valor(e, "TOTAL DE PARTICIPANTES", str(len(participantes))),
            ],
        ],
        colWidths=[metade, metade],
    )
    campos.setStyle(TableStyle([
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("LEFTPADDING", (0, 0), (-1, -1), 0),
        ("TOPPADDING", (0, 0), (-1, -1), 3),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 3),
    ]))
    elementos.append(campos)
    elementos.append(Spacer(1, 12))

    estilo_cabecalho = ParagraphStyle(
        "cabecalho_vigilia", fontName="Helvetica-Bold", fontSize=9,
        textColor=colors.white, alignment=TA_CENTER,
    )
    estilo_cabecalho_esq = ParagraphStyle("cabecalho_vigilia_esq", parent=estilo_cabecalho, alignment=TA_LEFT)
    estilo_celula = ParagraphStyle(
        "celula_vigilia", fontName="Helvetica", fontSize=9,
        textColor=colors.black, alignment=TA_CENTER,
    )
    estilo_celula_esq = ParagraphStyle("celula_vigilia_esq", parent=estilo_celula, alignment=TA_LEFT)

    def _c(texto: str, estilo=estilo_celula) -> Paragraph:
        return Paragraph(texto, estilo)

    dados_tabela = [[
        _c("Ord.", estilo_cabecalho),
        _c("NOME", estilo_cabecalho_esq),
        _c("CONTACTO", estilo_cabecalho_esq),
        _c("COMUNIDADE", estilo_cabecalho_esq),
        _c("HORA CHEGADA", estilo_cabecalho),
        _c("HORA SAÍDA", estilo_cabecalho),
    ]]
    for p in participantes:
        dados_tabela.append([
            _c(str(p.ordem)),
            _c(escape(p.nome), estilo_celula_esq),
            _c(_contacto_para_pdf(p.contacto), estilo_celula_esq),
            _c(escape(p.comunidade or ""), estilo_celula_esq),
            _c(p.chegada_hora),
            _c(p.saida_hora or ""),  # opcional: em branco quando não foi registada
        ])
    if not participantes:
        dados_tabela.append([
            _c("—"), _c("Ainda sem participantes registados", estilo_celula_esq),
            _c(""), _c(""), _c("—"), _c(""),
        ])

    # Largura total ≈ 17 cm (A4 com margens de 2 cm). O nome ocupa o que sobra e
    # quebra em duas linhas se for comprido. As larguras fixas medem-se pelo
    # texto mais largo de cada coluna: "CHEGADA" (cabeçalho) e "+258 84 123 4567".
    col_ord = 1.1 * cm
    col_contacto = 3.1 * cm
    col_comunidade = 3.2 * cm
    col_hora = 2.3 * cm
    col_nome = doc.width - col_ord - col_contacto - col_comunidade - 2 * col_hora
    tabela = Table(
        dados_tabela,
        colWidths=[col_ord, col_nome, col_contacto, col_comunidade, col_hora, col_hora],
        repeatRows=1,
    )
    estilo_tabela = [
        ("BACKGROUND", (0, 0), (-1, 0), COR_AZUL_ESCURO),
        ("GRID", (0, 0), (-1, -1), 0.5, colors.HexColor("#DDDDDD")),
        ("VALIGN", (0, 0), (-1, -1), "MIDDLE"),
        ("TOPPADDING", (0, 0), (-1, -1), 5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ("LEFTPADDING", (0, 0), (-1, -1), 6),
    ]
    for i in range(1, len(dados_tabela)):
        if i % 2 == 0:
            estilo_tabela.append(("BACKGROUND", (0, i), (-1, i), COR_LINHA_ALTERNADA))
    tabela.setStyle(TableStyle(estilo_tabela))
    elementos.append(tabela)

    if gerado_em is not None:
        elementos.append(Spacer(1, 8))
        elementos.append(Paragraph(
            f"Lista extraída em {gerado_em.strftime('%d/%m/%Y')} às {gerado_em.strftime('%H:%M')}",
            e["rodape"],
        ))

    elementos.append(KeepTogether(bloco_assinatura(e, cargo="Responsável do Acolhimento")))

    doc.build(elementos)
    return buffer.getvalue()
