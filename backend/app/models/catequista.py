from datetime import datetime
from typing import Optional

from pydantic import BaseModel, EmailStr, Field, ConfigDict


class CatequistaCreate(BaseModel):
    nome: str = Field(..., min_length=2, max_length=120)
    email: EmailStr
    password: str = Field(..., min_length=6, max_length=72)


class SectorResumoCatequista(BaseModel):
    """Versão reduzida do sector, usada dentro da CatequistaOut."""
    id: str
    nome: str


class CatequistaOut(BaseModel):
    id: str
    nome: str
    email: EmailStr
    contacto: Optional[str] = None
    is_admin: bool = False
    tem_fase_atribuida: bool = False
    sectores_responsavel: list[SectorResumoCatequista] = []
    # Ficha de catequisando a que esta conta está ligada (ex: um catequisando
    # que é responsável de um sector, ou um crismado que passou a catequista).
    catequisando_id: Optional[str] = None
    catequisando_nome: Optional[str] = None
    criado_em: datetime

    model_config = ConfigDict(from_attributes=True)


class AtualizarPerfilRequest(BaseModel):
    nome: Optional[str] = Field(None, min_length=2, max_length=120)
    contacto: Optional[str] = Field(None, max_length=50)


class Token(BaseModel):
    access_token: str
    token_type: str = "bearer"
    catequista: CatequistaOut


class AlterarSenhaRequest(BaseModel):
    senha_atual: str
    nova_senha: str = Field(..., min_length=6, max_length=72)


class EsqueciSenhaRequest(BaseModel):
    email: EmailStr


class LoginGoogleRequest(BaseModel):
    id_token: str


class RedefinirSenhaRequest(BaseModel):
    email: EmailStr
    codigo: str = Field(..., min_length=6, max_length=6)
    nova_senha: str = Field(..., min_length=6, max_length=72)


class LigarCatequisandoRequest(BaseModel):
    catequisando_id: Optional[str] = Field(None, description="Ficha a ligar a esta conta; vazio desliga")


class TornarCatequistaRequest(BaseModel):
    catequista_id: str = Field(..., description="Conta (já registada) da pessoa que passa a catequista")
    fase_ids: list[str] = Field(default_factory=list, description="Fases a que fica logo atribuída (opcional)")
