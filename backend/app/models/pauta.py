from datetime import datetime
from enum import Enum
from typing import Optional

from pydantic import BaseModel, Field


class Situacao(str, Enum):
    PERMANECE = "permanece"
    PROGRIDE = "progride"


class Comportamento(str, Enum):
    RAZOAVEL = "razoavel"
    BOM = "bom"
    EXCELENTE = "excelente"


class ItemPautaOut(BaseModel):
    catequisando_id: str
    catequisando_nome: str
    genero: Optional[str] = None
    total_presencas: int
    total_faltas: int
    total_faltas_justificadas: int
    situacao: Optional[Situacao] = None
    comportamento: Optional[Comportamento] = None
    observacao: Optional[str] = None
    # Preenchido quando a pessoa já não está nesta fase (mudou de fase a meio
    # do ano mas ainda consta aqui por ter presenças marcadas): a fase onde está agora.
    fase_atual_nome: Optional[str] = None


class ItemPautaBody(BaseModel):
    catequisando_id: str
    situacao: Optional[Situacao] = None
    comportamento: Optional[Comportamento] = None
    observacao: Optional[str] = Field(None, max_length=300)


class DefinirPautaRequest(BaseModel):
    situacoes: list[ItemPautaBody]


class RetirarDaPautaRequest(BaseModel):
    catequisando_id: str


class PautaOut(BaseModel):
    fase_id: str
    fase_nome: str
    ano_letivo: int
    itens: list[ItemPautaOut]
    atualizado_em: Optional[datetime] = None
    atualizado_por_nome: Optional[str] = None
