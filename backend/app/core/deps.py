from bson import ObjectId
from bson.errors import InvalidId
from fastapi import Depends, HTTPException, status
from fastapi.security import OAuth2PasswordBearer
from jose import JWTError
from motor.motor_asyncio import AsyncIOMotorDatabase

from app.core.database import get_database
from app.core.security import decode_access_token
from app.models.catequista import CatequistaOut

oauth2_scheme = OAuth2PasswordBearer(tokenUrl="/auth/login")


async def get_current_catequista(
    token: str = Depends(oauth2_scheme),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> CatequistaOut:
    credentials_exception = HTTPException(
        status_code=status.HTTP_401_UNAUTHORIZED,
        detail="Credenciais inválidas ou sessão expirada",
        headers={"WWW-Authenticate": "Bearer"},
    )
    try:
        payload = decode_access_token(token)
        user_id = payload.get("sub")
        if user_id is None:
            raise credentials_exception
    except JWTError:
        raise credentials_exception

    try:
        doc = await db.catequistas.find_one({"_id": ObjectId(user_id)})
    except InvalidId:
        raise credentials_exception

    if doc is None:
        raise credentials_exception

    return CatequistaOut(
        id=str(doc["_id"]),
        nome=doc["nome"],
        email=doc["email"],
        contacto=doc.get("contacto"),
        is_admin=doc.get("is_admin", False),
        criado_em=doc["criado_em"],
    )


async def get_current_admin(catequista: CatequistaOut = Depends(get_current_catequista)) -> CatequistaOut:
    """Dependency adicional: exige que o catequista autenticado seja administrador."""
    if not catequista.is_admin:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Apenas administradores podem realizar esta ação",
        )
    return catequista


async def get_catequista_com_acesso(
    catequista: CatequistaOut = Depends(get_current_catequista),
    db: AsyncIOMotorDatabase = Depends(get_database),
) -> CatequistaOut:
    """Acesso aos dados da catequese (catequisandos, presenças, pautas, Caixa,
    pessoas, retiros): administrador, ou catequista atribuído a pelo menos uma
    fase. É o mesmo critério que a app já usava para mostrar ou esconder os
    menus — agora imposto também no servidor, para contas que não são da
    catequese (ex: responsável de um sector) não lerem estes dados pela API."""
    if catequista.is_admin:
        return catequista
    if await db.fases.find_one({"catequista_ids": catequista.id}) is None:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="A tua conta ainda não tem acesso à catequese. Pede a um administrador para te atribuir a uma fase.",
        )
    return catequista
