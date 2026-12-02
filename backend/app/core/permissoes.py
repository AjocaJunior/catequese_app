import unicodedata

from fastapi import HTTPException, status
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.core.mongo_utils import object_id_or_404
from app.models.catequista import CatequistaOut


async def garantir_acesso_fase(db: AsyncIOMotorDatabase, fase_id: str, catequista: CatequistaOut) -> dict:
    """Confirma que a fase existe e que o catequista pode aceder a ela
    (admin acede a tudo; catequista comum só às fases a que está atribuído).
    Devolve o documento da fase se o acesso for permitido."""
    fase_oid = object_id_or_404(fase_id)
    fase = await db.fases.find_one({"_id": fase_oid})
    if fase is None:
        raise HTTPException(status_code=status.HTTP_400_BAD_REQUEST, detail="A fase indicada não existe")

    if not catequista.is_admin and catequista.id not in fase.get("catequista_ids", []):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Não estás atribuído a esta fase",
        )

    return fase


def ids_responsaveis(sector: dict) -> list[str]:
    """Ids das contas responsáveis por um sector. Lê `responsaveis_ids` e, em
    sectores antigos (anteriores aos vários responsáveis), o campo único
    `responsavel_catequista_id` — sem precisar de migração."""
    ids = list(sector.get("responsaveis_ids") or [])
    legado = sector.get("responsavel_catequista_id")
    if legado and legado not in ids:
        ids.append(legado)
    return ids


def filtro_sectores_do_responsavel(catequista_id: str) -> dict:
    """Filtro Mongo para os sectores de que a conta é responsável."""
    return {"$or": [{"responsaveis_ids": catequista_id}, {"responsavel_catequista_id": catequista_id}]}


async def garantir_acesso_sector(db: AsyncIOMotorDatabase, sector_id: str, catequista: CatequistaOut) -> dict:
    """O sector existe e a conta pode geri-lo: administrador, ou um dos
    responsáveis do sector. Devolve o documento do sector."""
    sector = await db.sectores.find_one({"_id": object_id_or_404(sector_id)})
    if sector is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Sector não encontrado")
    if not catequista.is_admin and catequista.id not in ids_responsaveis(sector):
        raise HTTPException(status_code=status.HTTP_403_FORBIDDEN, detail="Não és responsável por este sector")
    return sector


def _sem_acentos(texto: str) -> str:
    base = unicodedata.normalize("NFD", texto.strip().lower())
    return "".join(ch for ch in base if unicodedata.category(ch) != "Mn")


def regista_participantes_vigilia(sector: dict) -> bool:
    """O sector responsável por registar quem chega às vigílias (o Acolhimento).
    O administrador define-o no sector (`regista_vigilias`); enquanto isso não
    for definido, conta como tal o sector chamado "Acolhimento"."""
    marcado = sector.get("regista_vigilias")
    if marcado is None:
        return _sem_acentos(sector.get("nome", "")) == "acolhimento"
    return bool(marcado)


async def garantir_acesso_vigilias(db: AsyncIOMotorDatabase, catequista: CatequistaOut) -> None:
    """A lista de participantes das vigílias é só do sector que a regista
    (Acolhimento): administradores e responsáveis desse sector. Os outros
    sectores participam nas vigílias, mas não veem nem gerem esta parte."""
    if catequista.is_admin:
        return
    async for sector in db.sectores.find(filtro_sectores_do_responsavel(catequista.id)):
        if regista_participantes_vigilia(sector):
            return
    raise HTTPException(
        status_code=status.HTTP_403_FORBIDDEN,
        detail="Só o sector que regista os participantes das vigílias (Acolhimento) pode gerir esta lista",
    )
