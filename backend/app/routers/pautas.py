from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, Response, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.core.ano_letivo import obter_ano_letivo_atual
from app.core.auditoria import registar
from app.core.database import get_database
from app.core.deps import get_catequista_com_acesso
from app.core.mongo_utils import object_id_or_404
from app.core.pauta_helpers import SITUACOES_FORA_DA_PAUTA, montar_pauta
from app.core.permissoes import garantir_acesso_fase
from app.models.auditoria import AcaoAuditoria
from app.models.catequista import CatequistaOut
from app.models.pauta import DefinirPautaRequest, PautaOut, RetirarDaPautaRequest
from app.services.pdf_pauta import gerar_pdf_pauta

router = APIRouter(prefix="/pautas", tags=["pautas"])


@router.get("", response_model=PautaOut)
async def obter_pauta(
    fase_id: str = Query(...),
    ano_letivo: int | None = Query(None),
    db: AsyncIOMotorDatabase = Depends(get_database),
    catequista: CatequistaOut = Depends(get_catequista_com_acesso),
):
    fase = await garantir_acesso_fase(db, fase_id, catequista)
    ano = ano_letivo or await obter_ano_letivo_atual(db)
    return await montar_pauta(db, fase, ano)


@router.put("", response_model=PautaOut)
async def definir_pauta(
    dados: DefinirPautaRequest,
    fase_id: str = Query(...),
    ano_letivo: int | None = Query(None),
    db: AsyncIOMotorDatabase = Depends(get_database),
    catequista: CatequistaOut = Depends(get_catequista_com_acesso),
):
    fase = await garantir_acesso_fase(db, fase_id, catequista)
    ano = ano_letivo or await obter_ano_letivo_atual(db)

    situacoes = {
        item.catequisando_id: {
            "situacao": item.situacao.value if item.situacao else None,
            "comportamento": item.comportamento.value if item.comportamento else None,
            "observacao": (item.observacao or "").strip() or None,
        }
        for item in dados.situacoes
    }

    await db.pautas.update_one(
        {"fase_id": fase_id, "ano_letivo": ano},
        {
            "$set": {
                "situacoes": situacoes,
                "atualizado_em": datetime.now(timezone.utc),
                "atualizado_por_nome": catequista.nome,
            }
        },
        upsert=True,
    )

    await registar(
        db, catequista, AcaoAuditoria.ATUALIZAR, "Pauta", fase_id,
        f"Definiu a pauta de '{fase['nome']}' para o ano {ano} ({len(situacoes)} entrada(s) preenchida(s))",
    )

    return await montar_pauta(db, fase, ano)


@router.post("/retirar", status_code=status.HTTP_204_NO_CONTENT)
async def retirar_da_pauta(
    dados: RetirarDaPautaRequest,
    fase_id: str = Query(...),
    ano_letivo: int | None = Query(None),
    db: AsyncIOMotorDatabase = Depends(get_database),
    catequista: CatequistaOut = Depends(get_catequista_com_acesso),
):
    """Tira da pauta desta fase quem já mudou para outra fase mas continuava a
    constar aqui por ter presenças marcadas nela este ano. Não apaga nada: as
    presenças ficam guardadas; a pessoa só deixa de aparecer nesta pauta e nos
    relatórios que dela dependem. Quem ainda está nesta fase não pode ser retirado."""
    fase = await garantir_acesso_fase(db, fase_id, catequista)
    ano = ano_letivo or await obter_ano_letivo_atual(db)

    ficha = await db.catequisandos.find_one({"_id": object_id_or_404(dados.catequisando_id)})
    if ficha is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Catequisando não encontrado")
    if ficha.get("fase_id") == fase_id and ficha.get("situacao") not in SITUACOES_FORA_DA_PAUTA:
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail="Esta pessoa ainda está nesta fase. Para a tirar daqui, muda a fase na ficha dela.",
        )

    cid = dados.catequisando_id
    await db.pautas.update_one(
        {"fase_id": fase_id, "ano_letivo": ano},
        {"$addToSet": {"excluidos_ids": cid}, "$unset": {f"situacoes.{cid}": ""}},
        upsert=True,
    )
    await registar(
        db, catequista, AcaoAuditoria.ATUALIZAR, "Pauta", fase_id,
        f"Retirou '{ficha['nome']}' da pauta de '{fase['nome']}' do ano {ano} (já não está nesta fase)",
    )


@router.get("/pdf")
async def gerar_pdf(
    fase_id: str = Query(...),
    ano_letivo: int | None = Query(None),
    db: AsyncIOMotorDatabase = Depends(get_database),
    catequista: CatequistaOut = Depends(get_catequista_com_acesso),
):
    fase = await garantir_acesso_fase(db, fase_id, catequista)
    ano = ano_letivo or await obter_ano_letivo_atual(db)
    pauta = await montar_pauta(db, fase, ano)

    pdf_bytes = gerar_pdf_pauta(pauta)

    nome_ficheiro = "pauta_" + "".join(ch if ch.isalnum() else "_" for ch in fase["nome"]) + f"_{ano}.pdf"
    return Response(
        content=pdf_bytes,
        media_type="application/pdf",
        headers={"Content-Disposition": f'inline; filename="{nome_ficheiro}"'},
    )
