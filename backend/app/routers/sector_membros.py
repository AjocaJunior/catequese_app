"""Membros e presenças de um sector (ex: Acolhimento, Acólitos).

Quem pode: administradores e as contas responsáveis pelo sector. Um membro
pode ser um catequisando (inclui crismados), uma pessoa (sem ligação à
catequese) ou um catequista — sempre por referência, nunca por cópia da ficha.
"""
import re
import unicodedata
from datetime import date, datetime, timezone

from bson import ObjectId
from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.core.auditoria import registar
from app.core.database import get_database
from app.core.deps import get_current_catequista
from app.core.mongo_utils import object_id_or_404
from app.core.permissoes import garantir_acesso_sector, ids_responsaveis
from app.models.auditoria import AcaoAuditoria
from app.models.catequista import CatequistaOut
from app.models.presenca import LinhaRelatorioPresencas, StatusPresenca
from app.models.sector_membro import (
    CandidatoSectorOut,
    EncontroSectorOut,
    LinhaResumoSector,
    ListaPresencasSectorOut,
    MarcarPresencasSectorRequest,
    MembroSectorCreate,
    MembroSectorOut,
    PresencaSectorOut,
    TipoMembro,
)
from app.services.pdf_relatorio_presencas import gerar_pdf_relatorio_presencas

router = APIRouter(prefix="/sectores", tags=["sectores — membros e presenças"])


# ----------------------------------------------------------------- utilitários

def _sem_acentos(texto: str) -> str:
    base = unicodedata.normalize("NFD", texto.strip().lower())
    return "".join(ch for ch in base if unicodedata.category(ch) != "Mn")


def _chave(tipo: str, ref_id: str) -> str:
    return f"{tipo}:{ref_id}"


def _separar_chave(chave: str) -> tuple[str, str]:
    tipo, _, ref_id = chave.partition(":")
    if tipo not in {t.value for t in TipoMembro} or not ref_id:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Membro inválido")
    return tipo, ref_id


def _dia(d: date) -> datetime:
    return datetime.combine(d, datetime.min.time())


async def _resolver_lote(db: AsyncIOMotorDatabase, pares: list[tuple[str, str]]) -> dict[tuple[str, str], dict]:
    """Nome, contacto e contexto de cada (tipo, ref_id). Referências que já não
    existem (ficha apagada) ficam de fora."""
    out: dict[tuple[str, str], dict] = {}

    def _ids(tipo: str) -> list[ObjectId]:
        return [ObjectId(r) for t, r in pares if t == tipo and ObjectId.is_valid(r)]

    ids_cat = _ids(TipoMembro.CATEQUISANDO.value)
    if ids_cat:
        docs = [d async for d in db.catequisandos.find({"_id": {"$in": ids_cat}})]
        fase_ids = [ObjectId(d["fase_id"]) for d in docs if d.get("fase_id") and ObjectId.is_valid(d["fase_id"])]
        fases = {str(f["_id"]): f["nome"] async for f in db.fases.find({"_id": {"$in": fase_ids}})} if fase_ids else {}
        for d in docs:
            situacao = d.get("situacao", "ativo")
            if situacao == "crismado":
                detalhe = "Crismado(a)"
            elif situacao == "transferido":
                detalhe = "Transferido(a)"
            else:
                detalhe = fases.get(d.get("fase_id"))
            contacto = d.get("encarregado_contacto")
            out[(TipoMembro.CATEQUISANDO.value, str(d["_id"]))] = {
                "nome": d["nome"],
                "contacto": contacto,
                "contacto_de": "encarregado" if contacto else None,
                "detalhe": detalhe,
            }

    ids_pes = _ids(TipoMembro.PESSOA.value)
    if ids_pes:
        async for d in db.pessoas.find({"_id": {"$in": ids_pes}}):
            out[(TipoMembro.PESSOA.value, str(d["_id"]))] = {
                "nome": d["nome"], "contacto": d.get("contacto"), "contacto_de": None, "detalhe": d.get("comunidade"),
            }

    ids_ct = _ids(TipoMembro.CATEQUISTA.value)
    if ids_ct:
        async for d in db.catequistas.find({"_id": {"$in": ids_ct}}):
            out[(TipoMembro.CATEQUISTA.value, str(d["_id"]))] = {
                "nome": d["nome"], "contacto": d.get("contacto"), "contacto_de": None, "detalhe": "Catequista",
            }
    return out


async def _pares_do_sector(db: AsyncIOMotorDatabase, sector_id: str) -> list[tuple[str, str]]:
    """Membros registados no sector + catequisandos cuja ficha já indicava este
    sector (campo antigo `sector_id`), sem repetidos."""
    pares: dict[tuple[str, str], None] = {}
    async for m in db.membros_sector.find({"sector_id": sector_id}):
        pares[(m["tipo"], m["ref_id"])] = None
    async for c in db.catequisandos.find({"sector_id": sector_id}, {"_id": 1}):
        pares[(TipoMembro.CATEQUISANDO.value, str(c["_id"]))] = None
    return list(pares)


async def _membros_do_sector(db: AsyncIOMotorDatabase, sector_id: str) -> list[MembroSectorOut]:
    pares = await _pares_do_sector(db, sector_id)
    info = await _resolver_lote(db, pares)
    membros = [
        MembroSectorOut(chave=_chave(t, r), tipo=TipoMembro(t), ref_id=r, **info[(t, r)])
        for (t, r) in pares if (t, r) in info
    ]
    membros.sort(key=lambda m: _sem_acentos(m.nome))
    return membros


# --------------------------------------------------------------------- membros

@router.get("/{sector_id}/membros", response_model=list[MembroSectorOut])
async def listar_membros(
    sector_id: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    await garantir_acesso_sector(db, sector_id, utilizador)
    return await _membros_do_sector(db, sector_id)


@router.get("/{sector_id}/candidatos", response_model=list[CandidatoSectorOut])
async def pesquisar_candidatos(
    sector_id: str,
    q: str = Query(..., min_length=2, max_length=100, description="Parte do nome"),
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    """Pesquisa por nome quem ainda não é membro: catequisandos (incluindo
    crismados), pessoas e catequistas. Só devolve o nome e o contexto — o
    contacto só se vê depois de a pessoa ser adicionada ao sector."""
    await garantir_acesso_sector(db, sector_id, utilizador)
    procura = _sem_acentos(q)
    ja_membros = set(await _pares_do_sector(db, sector_id))

    candidatos: list[tuple[str, str, str]] = []  # (tipo, ref_id, nome)
    async for c in db.catequisandos.find({"situacao": {"$ne": "transferido"}}, {"nome": 1}):
        if procura in _sem_acentos(c["nome"]):
            candidatos.append((TipoMembro.CATEQUISANDO.value, str(c["_id"]), c["nome"]))
    async for p in db.pessoas.find({}, {"nome": 1}):
        if procura in _sem_acentos(p["nome"]):
            candidatos.append((TipoMembro.PESSOA.value, str(p["_id"]), p["nome"]))
    async for c in db.catequistas.find({}, {"nome": 1}):
        if procura in _sem_acentos(c["nome"]):
            candidatos.append((TipoMembro.CATEQUISTA.value, str(c["_id"]), c["nome"]))

    candidatos = [c for c in candidatos if (c[0], c[1]) not in ja_membros]
    candidatos.sort(key=lambda c: _sem_acentos(c[2]))
    candidatos = candidatos[:25]

    info = await _resolver_lote(db, [(t, r) for t, r, _ in candidatos])
    return [
        CandidatoSectorOut(chave=_chave(t, r), tipo=TipoMembro(t), ref_id=r, nome=nome, detalhe=info.get((t, r), {}).get("detalhe"))
        for t, r, nome in candidatos
    ]


@router.post("/{sector_id}/membros", response_model=MembroSectorOut, status_code=status.HTTP_201_CREATED)
async def adicionar_membro(
    sector_id: str,
    dados: MembroSectorCreate,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    sector = await garantir_acesso_sector(db, sector_id, utilizador)
    tipo = dados.tipo.value
    ref_id = dados.ref_id
    pessoa_nova = False

    if not ref_id:
        if dados.tipo != TipoMembro.PESSOA:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Indica quem queres adicionar")
        nome = (dados.nome or "").strip()
        if len(nome) < 2:
            raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Indica o nome da pessoa")
        existente = await db.pessoas.find_one({"nome": {"$regex": f"^{re.escape(nome)}$", "$options": "i"}})
        if existente is not None:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail=f"Já existe uma pessoa chamada '{existente['nome']}'. Procura-a pelo nome e adiciona-a em vez de criar outra.",
            )
        resultado = await db.pessoas.insert_one({
            "nome": nome,
            "contacto": (dados.contacto or "").strip() or None,
            "criado_em": datetime.now(timezone.utc),
        })
        ref_id = str(resultado.inserted_id)
        pessoa_nova = True

    info = (await _resolver_lote(db, [(tipo, ref_id)])).get((tipo, ref_id))
    if info is None:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="A pessoa indicada não existe")
    if tipo == TipoMembro.CATEQUISANDO.value and info["detalhe"] == "Transferido(a)":
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Este catequisando foi transferido")

    if (tipo, ref_id) in set(await _pares_do_sector(db, sector_id)):
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="Já é membro deste sector")

    await db.membros_sector.insert_one({
        "sector_id": sector_id,
        "tipo": tipo,
        "ref_id": ref_id,
        "criado_em": datetime.now(timezone.utc),
        "criado_por": utilizador.id,
    })
    await registar(
        db, utilizador, AcaoAuditoria.ATUALIZAR, "Sector", sector_id,
        f"Adicionou '{info['nome']}' ao sector '{sector['nome']}'{' (pessoa nova)' if pessoa_nova else ''}",
    )
    return MembroSectorOut(chave=_chave(tipo, ref_id), tipo=dados.tipo, ref_id=ref_id, **info)


@router.delete("/{sector_id}/membros/{chave}", status_code=status.HTTP_204_NO_CONTENT)
async def remover_membro(
    sector_id: str,
    chave: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    """Tira a pessoa do sector. Não apaga a ficha nem o histórico de presenças."""
    sector = await garantir_acesso_sector(db, sector_id, utilizador)
    tipo, ref_id = _separar_chave(chave)

    removido = (await db.membros_sector.delete_one({"sector_id": sector_id, "tipo": tipo, "ref_id": ref_id})).deleted_count
    if tipo == TipoMembro.CATEQUISANDO.value and ObjectId.is_valid(ref_id):
        # Fichas antigas que apontavam para o sector pelo campo `sector_id`
        r = await db.catequisandos.update_one({"_id": ObjectId(ref_id), "sector_id": sector_id}, {"$set": {"sector_id": None}})
        removido += r.modified_count
    if not removido:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Esta pessoa não é membro do sector")

    info = (await _resolver_lote(db, [(tipo, ref_id)])).get((tipo, ref_id))
    await registar(
        db, utilizador, AcaoAuditoria.ATUALIZAR, "Sector", sector_id,
        f"Retirou '{info['nome'] if info else ref_id}' do sector '{sector['nome']}'",
    )


# -------------------------------------------------------------------- presenças

async def _lista_do_dia(db: AsyncIOMotorDatabase, sector_id: str, dia: date) -> ListaPresencasSectorOut:
    registos = {
        _chave(p["tipo"], p["ref_id"]): p["status"]
        async for p in db.presencas_sector.find({"sector_id": sector_id, "data": _dia(dia)})
    }
    membros = await _membros_do_sector(db, sector_id)
    presencas = [
        PresencaSectorOut(
            chave=m.chave, tipo=m.tipo, ref_id=m.ref_id, nome=m.nome,
            # sem registo nesse dia conta como falta, como na catequese
            status=registos.get(m.chave, StatusPresenca.FALTA.value),
        )
        for m in membros
    ]
    # Quem já saiu do sector mas tem registo neste dia continua a aparecer
    em_falta = [_separar_chave(c) for c in registos if c not in {m.chave for m in membros}]
    if em_falta:
        info = await _resolver_lote(db, em_falta)
        for (t, r), i in info.items():
            presencas.append(PresencaSectorOut(
                chave=_chave(t, r), tipo=TipoMembro(t), ref_id=r, nome=i["nome"], status=registos[_chave(t, r)],
            ))
        presencas.sort(key=lambda p: _sem_acentos(p.nome))
    return ListaPresencasSectorOut(sector_id=sector_id, data=dia, ja_marcada=bool(registos), presencas=presencas)


@router.get("/{sector_id}/presencas", response_model=ListaPresencasSectorOut)
async def listar_presencas_sector(
    sector_id: str,
    data: date = Query(...),
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    await garantir_acesso_sector(db, sector_id, utilizador)
    return await _lista_do_dia(db, sector_id, data)


@router.put("/{sector_id}/presencas", response_model=ListaPresencasSectorOut)
async def marcar_presencas_sector(
    sector_id: str,
    dados: MarcarPresencasSectorRequest,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    sector = await garantir_acesso_sector(db, sector_id, utilizador)

    validas = {m.chave for m in await _membros_do_sector(db, sector_id)}
    validas |= {
        _chave(p["tipo"], p["ref_id"])
        async for p in db.presencas_sector.find({"sector_id": sector_id, "data": _dia(dados.data)})
    }
    desconhecidos = [i.chave for i in dados.presencas if i.chave not in validas]
    if desconhecidos:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Há pessoas na lista que não pertencem a este sector",
        )

    agora = datetime.now(timezone.utc)
    for item in dados.presencas:
        tipo, ref_id = _separar_chave(item.chave)
        await db.presencas_sector.update_one(
            {"sector_id": sector_id, "tipo": tipo, "ref_id": ref_id, "data": _dia(dados.data)},
            {"$set": {"status": item.status.value, "marcado_por": utilizador.id, "atualizado_em": agora}},
            upsert=True,
        )

    resultado = await _lista_do_dia(db, sector_id, dados.data)
    contagem = {s: sum(1 for p in resultado.presencas if p.status == s) for s in StatusPresenca}
    await registar(
        db, utilizador, AcaoAuditoria.ATUALIZAR, "Presença de sector", sector_id,
        f"Marcou presenças do sector '{sector['nome']}' em {dados.data} "
        f"({contagem[StatusPresenca.PRESENTE]} presença(s), {contagem[StatusPresenca.FALTA]} falta(s), "
        f"{contagem[StatusPresenca.FALTA_JUSTIFICADA]} justificada(s))",
    )
    return resultado


@router.get("/{sector_id}/presencas/encontros", response_model=list[EncontroSectorOut])
async def listar_encontros(
    sector_id: str,
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    """Histórico: os dias em que houve presenças marcadas, do mais recente ao mais antigo."""
    await garantir_acesso_sector(db, sector_id, utilizador)
    por_dia: dict[date, dict[str, int]] = {}
    async for p in db.presencas_sector.find({"sector_id": sector_id}):
        c = por_dia.setdefault(p["data"].date(), {s.value: 0 for s in StatusPresenca})
        c[p["status"]] += 1
    return [
        EncontroSectorOut(
            data=d,
            presentes=c[StatusPresenca.PRESENTE.value],
            faltas=c[StatusPresenca.FALTA.value],
            faltas_justificadas=c[StatusPresenca.FALTA_JUSTIFICADA.value],
            total=sum(c.values()),
        )
        for d, c in sorted(por_dia.items(), reverse=True)
    ]


async def _resumo(db: AsyncIOMotorDatabase, sector_id: str, de: date | None, ate: date | None) -> list[LinhaResumoSector]:
    filtro: dict = {"sector_id": sector_id}
    if de or ate:
        filtro["data"] = {}
        if de:
            filtro["data"]["$gte"] = _dia(de)
        if ate:
            filtro["data"]["$lte"] = _dia(ate)

    contagens: dict[tuple[str, str], dict[str, int]] = {}
    async for p in db.presencas_sector.find(filtro):
        c = contagens.setdefault((p["tipo"], p["ref_id"]), {s.value: 0 for s in StatusPresenca})
        c[p["status"]] += 1

    # Membros atuais (mesmo sem registos) + quem já saiu mas tem registos no período
    pares = set(await _pares_do_sector(db, sector_id)) | set(contagens)
    info = await _resolver_lote(db, list(pares))
    linhas = []
    for (t, r), i in info.items():
        c = contagens.get((t, r), {s.value: 0 for s in StatusPresenca})
        linhas.append(LinhaResumoSector(
            chave=_chave(t, r), tipo=TipoMembro(t), nome=i["nome"],
            presencas=c[StatusPresenca.PRESENTE.value],
            faltas=c[StatusPresenca.FALTA.value],
            faltas_justificadas=c[StatusPresenca.FALTA_JUSTIFICADA.value],
            total=sum(c.values()),
        ))
    linhas.sort(key=lambda l: _sem_acentos(l.nome))
    return linhas


@router.get("/{sector_id}/presencas/resumo", response_model=list[LinhaResumoSector])
async def resumo_presencas_sector(
    sector_id: str,
    de: date | None = Query(None),
    ate: date | None = Query(None),
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    await garantir_acesso_sector(db, sector_id, utilizador)
    return await _resumo(db, sector_id, de, ate)


@router.get("/{sector_id}/presencas/relatorio")
async def relatorio_presencas_sector(
    sector_id: str,
    de: date | None = Query(None),
    ate: date | None = Query(None),
    db: AsyncIOMotorDatabase = Depends(get_database),
    utilizador: CatequistaOut = Depends(get_current_catequista),
):
    sector = await garantir_acesso_sector(db, sector_id, utilizador)
    linhas = await _resumo(db, sector_id, de, ate)

    nomes_responsaveis: list[str] = []
    ids = [ObjectId(i) for i in ids_responsaveis(sector) if ObjectId.is_valid(i)]
    if ids:
        async for c in db.catequistas.find({"_id": {"$in": ids}}).sort("nome", 1):
            nomes_responsaveis.append(c["nome"])
    if not nomes_responsaveis and sector.get("responsavel_nome"):
        nomes_responsaveis.append(sector["responsavel_nome"])

    periodo = None
    if de or ate:
        periodo = f"{de.strftime('%d/%m/%Y') if de else 'início'} a {ate.strftime('%d/%m/%Y') if ate else 'hoje'}"

    pdf = gerar_pdf_relatorio_presencas(
        sector["nome"],
        nomes_responsaveis,
        [
            LinhaRelatorioPresencas(
                catequisando_id=l.chave, nome=l.nome, presencas=l.presencas, faltas=l.faltas,
                faltas_justificadas=l.faltas_justificadas, total=l.total,
            )
            for l in linhas
        ],
        rotulo_responsaveis="RESPONSÁVEL(EIS) DO SECTOR",
        texto_vazio="Sem membros neste sector",
        periodo=periodo,
    )
    nome_ficheiro = "presencas_sector_" + "".join(ch if ch.isalnum() else "_" for ch in sector["nome"]) + ".pdf"
    return Response(
        content=pdf,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="{nome_ficheiro}"'},
    )
