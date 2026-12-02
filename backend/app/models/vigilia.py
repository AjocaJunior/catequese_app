from datetime import date, datetime
from typing import Optional

from pydantic import BaseModel, Field


class VigiliaCreate(BaseModel):
    titulo: str = Field(..., min_length=2, max_length=120, description="Ex: Vigília de Natal")
    data: Optional[date] = Field(None, description="Dia da vigília; se vazio, usa hoje (hora de Moçambique)")
    local: Optional[str] = Field(None, max_length=100)


class VigiliaUpdate(BaseModel):
    titulo: Optional[str] = Field(None, min_length=2, max_length=120)
    data: Optional[date] = None
    local: Optional[str] = Field(None, max_length=100, description="Vazio apaga o local")


class ParticipanteVigiliaCreate(BaseModel):
    nome: str = Field(..., min_length=2, max_length=150)
    contacto: Optional[str] = Field(None, max_length=40, description="Telefone; opcional")
    comunidade: Optional[str] = Field(None, max_length=80, description="Comunidade de origem; opcional")
    forcar: bool = Field(
        False,
        description="Adicionar mesmo que já exista alguém com o mesmo nome (duas pessoas com o mesmo nome)",
    )


class ParticipanteVigiliaUpdate(BaseModel):
    nome: Optional[str] = Field(None, min_length=2, max_length=150, description="Corrigir o nome")
    contacto: Optional[str] = Field(None, max_length=40, description="Vazio (ou null) apaga o contacto")
    comunidade: Optional[str] = Field(None, max_length=80, description="Vazio (ou null) apaga a comunidade")
    saida: Optional[bool] = Field(
        None,
        description="true = marca a hora de saída agora; false = anula a hora de saída",
    )
    forcar: bool = False


class ParticipanteVigiliaOut(BaseModel):
    id: str
    ordem: int
    nome: str
    contacto: Optional[str] = None
    comunidade: Optional[str] = None
    chegada_em: datetime
    saida_em: Optional[datetime] = None
    # Hora de Moçambique (UTC+2) já formatada, para o ecrã e o PDF mostrarem o mesmo
    chegada_hora: str
    saida_hora: Optional[str] = None


class VigiliaOut(BaseModel):
    id: str
    titulo: str
    data: date
    local: Optional[str] = None
    total_participantes: int = 0
    total_com_saida: int = 0
    criado_em: datetime


class VigiliaDetalheOut(VigiliaOut):
    participantes: list[ParticipanteVigiliaOut] = []
