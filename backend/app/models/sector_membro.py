from datetime import date
from enum import Enum
from typing import Optional

from pydantic import BaseModel, Field

from app.models.presenca import StatusPresenca


class TipoMembro(str, Enum):
    CATEQUISANDO = "catequisando"
    PESSOA = "pessoa"
    CATEQUISTA = "catequista"


class MembroSectorCreate(BaseModel):
    """Adiciona um membro ao sector. Duas formas:
    - pessoa já existente (catequisando, pessoa ou catequista): tipo + ref_id;
    - pessoa nova (só tipo 'pessoa'): tipo + nome (+ contacto) — é criada na hora."""
    tipo: TipoMembro
    ref_id: Optional[str] = None
    nome: Optional[str] = Field(None, min_length=2, max_length=150)
    contacto: Optional[str] = Field(None, max_length=50)


class MembroSectorOut(BaseModel):
    chave: str = Field(..., description="'tipo:ref_id' — identifica o membro neste sector")
    tipo: TipoMembro
    ref_id: str
    nome: str
    contacto: Optional[str] = None
    # Para catequisandos o contacto é o do encarregado (a ficha não tem outro)
    contacto_de: Optional[str] = None
    detalhe: Optional[str] = Field(None, description="Ex: fase do catequisando, 'Crismado(a)', 'Catequista'")


class CandidatoSectorOut(BaseModel):
    """Resultado da pesquisa para adicionar membros: só nome e contexto — o
    contacto só aparece depois de a pessoa ser adicionada ao sector."""
    chave: str
    tipo: TipoMembro
    ref_id: str
    nome: str
    detalhe: Optional[str] = None


class PresencaSectorItem(BaseModel):
    chave: str
    status: StatusPresenca


class MarcarPresencasSectorRequest(BaseModel):
    data: date
    presencas: list[PresencaSectorItem]


class PresencaSectorOut(BaseModel):
    chave: str
    tipo: TipoMembro
    ref_id: str
    nome: str
    status: StatusPresenca


class ListaPresencasSectorOut(BaseModel):
    sector_id: str
    data: date
    ja_marcada: bool = Field(..., description="Já existe registo de presenças neste dia")
    presencas: list[PresencaSectorOut]


class EncontroSectorOut(BaseModel):
    data: date
    presentes: int
    faltas: int
    faltas_justificadas: int
    total: int


class LinhaResumoSector(BaseModel):
    chave: str
    tipo: TipoMembro
    nome: str
    presencas: int
    faltas: int
    faltas_justificadas: int
    total: int
