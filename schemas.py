from pydantic import BaseModel, Field
from typing import Optional
from datetime import datetime

class UserCreate(BaseModel):
    username: str = Field(min_length=3, max_length=32)
    display_name: str = Field(min_length=1, max_length=64)
    password: str = Field(min_length=6)

class UserOut(BaseModel):
    id: int
    username: str
    display_name: str
    bio: Optional[str]
    created_at: datetime

class Token(BaseModel):
    access_token: str
    token_type: str = "bearer"

class PostCreate(BaseModel):
    content: str = Field(min_length=1, max_length=280)
    reply_to_id: Optional[int] = None

class PostOut(BaseModel):
    id: int
    author_id: int
    content: str
    created_at: datetime
    reply_to_id: Optional[int]
    likes_count: int