"""Vigílias da paróquia: lista de participantes com hora de chegada (gravada
automaticamente ao adicionar) e hora de saída opcional.

A vigília é de todos os sectores, mas o registo de quem chega é só do sector
que o faz (Acolhimento): administradores e responsáveis desse sector. Os outros
sectores não veem nem gerem esta lista. Os participantes são só nomes escritos
na hora; não precisam de existir como catequisandos nem pessoas.
"""
import unicodedata
from datetime import date, datetime, time, timedelta, timezone

from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, Response, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.core.auditoria import registar
from app.core.database import get_database
from app.core.deps import get_current_catequista
from app.core.mongo_utils import object_id_or_404
from app.core.permissoes import garantir_acesso_vigilias
from app.models.auditoria import AcaoAuditoria
from app.models.catequista import CatequistaOut
from app.models.vigilia import (
    ParticipanteVigiliaCreate,
    ParticipanteVigiliaOut,
    ParticipanteVigiliaUpdate,
    VigiliaCreate,
    VigiliaDetalheOut,
    VigiliaOut,
    VigiliaUpdate,
)
from app.services.pdf_lista_vigilia import gerar_pdf_lista_vigilia

router = APIRouter(tags=["vigílias"])

_FUSO_MOCAMBIQUE = timezone(timedelta(hours=2))  # Moçambique: sempre UTC+2, sem horário de verão


# ----------------------------------------------------------------- utilitários

def _agora() -> datetime:
    """Agora em UTC, com milissegundos (o que o MongoDB guarda), para que a
    ordem de chegada seja a mesma antes e depois de gravar."""
    agora = datetime.now(timezone.utc)
    return agora.replace(microsecond=(agora.microsecond // 1000) * 1000)


def _utc(dt: datetime) -> datetime:
    """O MongoDB devolve datas sem fuso (em UTC); aqui ficam explícitas."""
    return dt.replace(tzinfo=timezone.utc) if dt.tzinfo is None else dt


def _hora(dt: datetime) -> str:
    return _utc(dt).astimezone(_FUSO_MOCAMBIQUE).strftime("%H:%M")


def _hoje_mocambique() -> date:
    return datetime.now(_FUSO_MOCAMBIQUE).date()


def _dia(d: date) -> datetime:
    return datetime.combine(d, time.min)


def _nome_limpo(nome: str) -> str:
    """Sem espaços a mais (inclui os do início, do fim e os duplicados)."""
    return " ".join(nome.split())


def _chave_nome(nome: str) -> str:
    """Para detetar nomes repetidos: sem acentos, maiúsculas nem espaços a mais."""
    base = unicodedata.normalize("NFD", _nome_limpo(nome).lower())
    return "".join(ch for ch in base if unicodedata.category(ch) != "Mn")


def _texto_opcional(valor: str | None) -> str | None:
    """Contacto/comunidade: sem espaços a mais; vazio fica sem valor (None)."""
    return _nome_limpo(valor or "") or None


def _validar_nome(nome: str) -> str:
    limpo = _nome_limpo(nome)
    if len(limpo) < 2:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Indica o nome do participante")
    return limpo


async def _acesso_vigilias(
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
) -> CatequistaOut:
    """Dependência de todas as rotas: só administradores e o sector que regista
    os participantes."""
    await garantir_acesso_vigilias(db, utilizador)
    return utilizador


async def _obter_vigilia(db: AsyncIOMotorDatabase, vigilia_id: str) -> dict:
    vigilia = await db.vigilias.find_one({"_id": object_id_or_404(vigilia_id)})
    if vigilia is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Vigília não encontrada")
    return vigilia


async def _ordem_de(db: AsyncIOMotorDatabase, vigilia_id: str, participante: dict) -> int:
    """Posição de chegada (1 = primeiro a chegar)."""
    antes = await db.vigilia_participantes.count_documents({
        "vigilia_id": vigilia_id,
        "$or": [
            {"chegada_em": {"$lt": participante["chegada_em"]}},
            {"chegada_em": participante["chegada_em"], "_id": {"$lt": participante["_id"]}},
        ],
    })
    return antes + 1


def _participante_out(doc: dict, ordem: int) -> ParticipanteVigiliaOut:
    saida = doc.get("saida_em")
    return ParticipanteVigiliaOut(
        id=str(doc["_id"]),
        ordem=ordem,
        nome=doc["nome"],
        # Participantes registados antes destes campos existirem não os têm
        contacto=doc.get("contacto"),
        comunidade=doc.get("comunidade"),
        chegada_em=_utc(doc["chegada_em"]),
        saida_em=_utc(saida) if saida else None,
        chegada_hora=_hora(doc["chegada_em"]),
        saida_hora=_hora(saida) if saida else None,
    )


async def _participantes_out(db: AsyncIOMotorDatabase, vigilia_id: str) -> list[ParticipanteVigiliaOut]:
    docs = [
        d async for d in db.vigilia_participantes.find({"vigilia_id": vigilia_id}).sort(
            [("chegada_em", 1), ("_id", 1)]
        )
    ]
    return [_participante_out(d, i) for i, d in enumerate(docs, start=1)]


async def _vigilia_out(db: AsyncIOMotorDatabase, doc: dict) -> VigiliaOut:
    vigilia_id = str(doc["_id"])
    return VigiliaOut(
        id=vigilia_id,
        titulo=doc["titulo"],
        data=doc["data"].date(),
        local=doc.get("local"),
        total_participantes=await db.vigilia_participantes.count_documents({"vigilia_id": vigilia_id}),
        total_com_saida=await db.vigilia_participantes.count_documents(
            {"vigilia_id": vigilia_id, "saida_em": {"$ne": None}}
        ),
        criado_em=_utc(doc["criado_em"]),
    )


async def _verificar_repetido(
    db: AsyncIOMotorDatabase, vigilia_id: str, nome: str, ignorar_id: ObjectId | None = None
) -> None:
    """409 se já houver alguém com o mesmo nome — para não duplicar por engano
    (toque duplo, pessoa que já chegou). O cliente pode confirmar com `forcar`."""
    filtro: dict = {"vigilia_id": vigilia_id, "nome_normalizado": _chave_nome(nome)}
    if ignorar_id is not None:
        filtro["_id"] = {"$ne": ignorar_id}
    existente = await db.vigilia_participantes.find_one(filtro)
    if existente is not None:
        # A comunidade ajuda o acolhedor a decidir se é a mesma pessoa
        onde = f" ({existente['comunidade']})" if existente.get("comunidade") else ""
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                f"'{existente['nome']}'{onde} já está na lista (chegou às {_hora(existente['chegada_em'])}). "
                "Se for outra pessoa com o mesmo nome, confirma para adicionar."
            ),
        )


# -------------------------------------------------------------------- vigílias

@router.get("/vigilias", response_model=list[VigiliaOut])
async def listar_vigilias(
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    docs = [d async for d in db.vigilias.find().sort([("data", -1), ("criado_em", -1)])]
    return [await _vigilia_out(db, d) for d in docs]


@router.post("/vigilias", response_model=VigiliaOut, status_code=status.HTTP_201_CREATED)
async def criar_vigilia(
    dados: VigiliaCreate,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    titulo = _nome_limpo(dados.titulo)
    if len(titulo) < 2:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Indica o título da vigília")
    dia = dados.data or _hoje_mocambique()

    doc = {
        "titulo": titulo,
        "data": _dia(dia),
        "local": (dados.local or "").strip() or None,
        "criado_em": datetime.now(timezone.utc),
        "criado_por": utilizador.id,
    }
    resultado = await db.vigilias.insert_one(doc)
    doc["_id"] = resultado.inserted_id
    await registar(
        db, utilizador, AcaoAuditoria.CRIAR, "Vigília", str(resultado.inserted_id),
        f"Criou a vigília '{titulo}' ({dia})",
    )
    return await _vigilia_out(db, doc)


@router.get("/vigilias/{vigilia_id}", response_model=VigiliaDetalheOut)
async def obter_vigilia(
    vigilia_id: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    vigilia = await _obter_vigilia(db, vigilia_id)
    resumo = await _vigilia_out(db, vigilia)
    return VigiliaDetalheOut(**resumo.model_dump(), participantes=await _participantes_out(db, vigilia_id))


@router.put("/vigilias/{vigilia_id}", response_model=VigiliaOut)
async def editar_vigilia(
    vigilia_id: str,
    dados: VigiliaUpdate,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    vigilia = await _obter_vigilia(db, vigilia_id)
    campos = dados.model_dump(exclude_unset=True)
    alteracoes: dict = {}
    if campos.get("titulo") is not None:
        titulo = _nome_limpo(campos["titulo"])
        if len(titulo) < 2:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Indica o título da vigília")
        alteracoes["titulo"] = titulo
    if campos.get("data") is not None:
        alteracoes["data"] = _dia(campos["data"])
    if "local" in campos:
        alteracoes["local"] = (campos["local"] or "").strip() or None
    if not alteracoes:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Nada para atualizar")

    await db.vigilias.update_one({"_id": vigilia["_id"]}, {"$set": alteracoes})
    vigilia.update(alteracoes)
    await registar(
        db, utilizador, AcaoAuditoria.ATUALIZAR, "Vigília", vigilia_id,
        f"Editou a vigília '{vigilia['titulo']}'",
    )
    return await _vigilia_out(db, vigilia)


@router.delete("/vigilias/{vigilia_id}", status_code=status.HTTP_204_NO_CONTENT)
async def apagar_vigilia(
    vigilia_id: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    """Apaga a vigília e toda a sua lista de participantes."""
    vigilia = await _obter_vigilia(db, vigilia_id)
    apagados = (await db.vigilia_participantes.delete_many({"vigilia_id": vigilia_id})).deleted_count
    await db.vigilias.delete_one({"_id": vigilia["_id"]})
    await registar(
        db, utilizador, AcaoAuditoria.APAGAR, "Vigília", vigilia_id,
        f"Apagou a vigília '{vigilia['titulo']}' ({apagados} participante(s) removidos)",
    )


# ---------------------------------------------------------------- participantes

@router.post(
    "/vigilias/{vigilia_id}/participantes",
    response_model=ParticipanteVigiliaOut,
    status_code=status.HTTP_201_CREATED,
)
async def adicionar_participante(
    vigilia_id: str,
    dados: ParticipanteVigiliaCreate,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    """Acrescenta à lista e grava a hora de chegada (agora, no servidor)."""
    await _obter_vigilia(db, vigilia_id)
    nome = _validar_nome(dados.nome)
    if not dados.forcar:
        await _verificar_repetido(db, vigilia_id, nome)

    doc = {
        "vigilia_id": vigilia_id,
        "nome": nome,
        "nome_normalizado": _chave_nome(nome),
        "contacto": _texto_opcional(dados.contacto),
        "comunidade": _texto_opcional(dados.comunidade),
        "chegada_em": _agora(),
        "saida_em": None,
        "criado_por": utilizador.id,
    }
    resultado = await db.vigilia_participantes.insert_one(doc)
    doc["_id"] = resultado.inserted_id
    return _participante_out(doc, await _ordem_de(db, vigilia_id, doc))


@router.patch("/vigilias/{vigilia_id}/participantes/{participante_id}", response_model=ParticipanteVigiliaOut)
async def atualizar_participante(
    vigilia_id: str,
    participante_id: str,
    dados: ParticipanteVigiliaUpdate,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    """Marca ou anula a hora de saída (só para quem os acolhedores quiserem) ou
    corrige o nome, o contacto e a comunidade."""
    await _obter_vigilia(db, vigilia_id)
    enviados = dados.model_fields_set  # distingue "não enviado" de "enviado vazio" (que apaga)
    if dados.nome is None and dados.saida is None and not ({"contacto", "comunidade"} & enviados):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Nada para atualizar")

    oid = object_id_or_404(participante_id)
    doc = await db.vigilia_participantes.find_one({"_id": oid, "vigilia_id": vigilia_id})
    if doc is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Participante não encontrado")

    alteracoes: dict = {}
    if dados.nome is not None:
        nome = _validar_nome(dados.nome)
        chave = _chave_nome(nome)
        # Só confere repetidos se o nome mudou de facto: quem já foi aceite como
        # "outra pessoa com o mesmo nome" pode ter o contacto corrigido sem novo aviso
        if chave != doc.get("nome_normalizado") and not dados.forcar:
            await _verificar_repetido(db, vigilia_id, nome, ignorar_id=oid)
        alteracoes["nome"] = nome
        alteracoes["nome_normalizado"] = chave
    if "contacto" in enviados:
        alteracoes["contacto"] = _texto_opcional(dados.contacto)
    if "comunidade" in enviados:
        alteracoes["comunidade"] = _texto_opcional(dados.comunidade)
    if dados.saida is True and not doc.get("saida_em"):
        # Se já tem hora de saída, um segundo toque não a altera
        alteracoes["saida_em"] = _agora()
        alteracoes["saida_por"] = utilizador.id
    elif dados.saida is False:
        alteracoes["saida_em"] = None
        alteracoes["saida_por"] = None

    if alteracoes:
        await db.vigilia_participantes.update_one({"_id": oid}, {"$set": alteracoes})
        doc.update(alteracoes)
    return _participante_out(doc, await _ordem_de(db, vigilia_id, doc))


@router.delete("/vigilias/{vigilia_id}/participantes/{participante_id}", status_code=status.HTTP_204_NO_CONTENT)
async def remover_participante(
    vigilia_id: str,
    participante_id: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    """Tira da lista alguém que foi adicionado por engano."""
    await _obter_vigilia(db, vigilia_id)
    resultado = await db.vigilia_participantes.delete_one(
        {"_id": object_id_or_404(participante_id), "vigilia_id": vigilia_id}
    )
    if resultado.deleted_count == 0:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Participante não encontrado")


# -------------------------------------------------------------------------- PDF

@router.get("/vigilias/{vigilia_id}/relatorio")
async def lista_vigilia_pdf(
    vigilia_id: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(_acesso_vigilias),
):
    vigilia = await _obter_vigilia(db, vigilia_id)
    participantes = await _participantes_out(db, vigilia_id)
    pdf = gerar_pdf_lista_vigilia(
        vigilia["titulo"],
        vigilia["data"].date(),
        vigilia.get("local"),
        participantes,
        gerado_em=datetime.now(_FUSO_MOCAMBIQUE),
    )
    nome_ficheiro = "vigilia_" + "".join(ch if ch.isalnum() else "_" for ch in vigilia["titulo"]) + ".pdf"
    return Response(
        content=pdf,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="{nome_ficheiro}"'},
    )
