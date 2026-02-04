from sqlmodel import SQLModel, Field, Relationship
from typing import Optional, List
from datetime import datetime

class User(SQLModel, table=True):
    id: Optional[int] = Field(default=None, primary_key=True)
    username: str = Field(index=True, unique=True)
    display_name: str
    password_hash: str
    bio: Optional[str] = None
    created_at: datetime = Field(default_factory=datetime.utcnow, index=True)

    posts: List["Post"] = Relationship(back_populates="author")
    likes: List["Like"] = Relationship(back_populates="user")

class Post(SQLModel, table=True):
    id: Optional[int] = Field(default=None, primary_key=True)
    author_id: int = Field(foreign_key="user.id", index=True)
    content: str = Field(max_length=280)
    created_at: datetime = Field(default_factory=datetime.utcnow, index=True)
    reply_to_id: Optional[int] = Field(default=None, foreign_key="post.id", index=True)

    author: Optional[User] = Relationship(back_populates="posts")
    likes: List["Like"] = Relationship(back_populates="post")

class Like(SQLModel, table=True):
    id: Optional[int] = Field(default=None, primary_key=True)
    user_id: int = Field(foreign_key="user.id", index=True)
    post_id: int = Field(foreign_key="post.id", index=True)
    created_at: datetime = Field(default_factory=datetime.utcnow, index=True)

    user: Optional[User] = Relationship(back_populates="likes")
    post: Optional[Post] = Relationship(back_populates="likes")