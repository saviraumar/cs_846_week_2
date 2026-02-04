#!/usr/bin/env bash
set -euo pipefail

# Creates the microblog project files and packages them into microblog.zip
# Usage:
#   chmod +x create_and_zip.sh
#   ./create_and_zip.sh
#
# Result: ./microblog.zip containing the project directory "microblog/"

ROOT_DIR="microblog"
ZIP_NAME="microblog.zip"

echo "Creating project in ./${ROOT_DIR} ..."

rm -rf "${ROOT_DIR}"
mkdir -p "${ROOT_DIR}"
mkdir -p "${ROOT_DIR}/templates"
mkdir -p "${ROOT_DIR}/static"
mkdir -p "${ROOT_DIR}/tests"
mkdir -p "${ROOT_DIR}/scripts"
mkdir -p "${ROOT_DIR}/logs"

# requirements.txt
cat > "${ROOT_DIR}/requirements.txt" <<'PYREQ'
fastapi==0.98.1
uvicorn[standard]==0.22.0
sqlmodel==0.0.8
passlib[bcrypt]==1.7.5
python-jose==3.3.0
jinja2==3.1.2
httpx==0.24.1
pytest==7.4.0
pytest-asyncio==0.22.0
python-json-logger==2.0.4
PYREQ

# database.py
cat > "${ROOT_DIR}/database.py" <<'PYDB'
from sqlmodel import SQLModel, create_engine, Session
import os

DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./microblog.db")
engine = create_engine(
    DATABASE_URL,
    connect_args={"check_same_thread": False} if "sqlite" in DATABASE_URL else {}
)

def init_db():
    SQLModel.metadata.create_all(engine)

def get_session():
    return Session(engine)
PYDB

# models.py
cat > "${ROOT_DIR}/models.py" <<'PYMODELS'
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
PYMODELS

# auth.py
cat > "${ROOT_DIR}/auth.py" <<'PYAUTH'
from datetime import datetime, timedelta
from jose import JWTError, jwt
from passlib.context import CryptContext
from typing import Optional
import os

SECRET_KEY = os.getenv("JWT_SECRET", "dev-secret-key-change-me")
ALGORITHM = "HS256"
ACCESS_TOKEN_EXPIRE_MINUTES = 60 * 24 * 7  # 7 days

pwd_context = CryptContext(schemes=["bcrypt"], deprecated="auto")

def hash_password(password: str) -> str:
    return pwd_context.hash(password)

def verify_password(plain: str, hashed: str) -> bool:
    return pwd_context.verify(plain, hashed)

def create_access_token(data: dict, expires_delta: Optional[timedelta] = None):
    to_encode = data.copy()
    expire = datetime.utcnow() + (expires_delta if expires_delta else timedelta(minutes=ACCESS_TOKEN_EXPIRE_MINUTES))
    to_encode.update({"exp": expire})
    encoded_jwt = jwt.encode(to_encode, SECRET_KEY, algorithm=ALGORITHM)
    return encoded_jwt

def decode_access_token(token: str) -> Optional[dict]:
    try:
        payload = jwt.decode(token, SECRET_KEY, algorithms=[ALGORITHM])
        return payload
    except JWTError:
        return None
PYAUTH

# schemas.py
cat > "${ROOT_DIR}/schemas.py" <<'PYSCHEMA'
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
PYSCHEMA

# main.py
cat > "${ROOT_DIR}/main.py" <<'PYMAIN'
from fastapi import FastAPI, Request, HTTPException, Depends, status, Response, Form
from fastapi.responses import HTMLResponse, RedirectResponse
from fastapi.staticfiles import StaticFiles
from fastapi.templating import Jinja2Templates
from sqlmodel import select
from database import init_db, get_session
from models import User, Post, Like
from auth import hash_password, verify_password, create_access_token, decode_access_token
from schemas import UserCreate, PostCreate, PostOut, UserOut
from typing import Optional, List
from datetime import datetime
import logging
import os
from pythonjsonlogger import jsonlogger

# Logging setup - produce JSON logs
os.makedirs("logs", exist_ok=True)
logger = logging.getLogger("microblog")
logger.setLevel(logging.INFO)
logHandler = logging.FileHandler("logs/app.log")
fmt = jsonlogger.JsonFormatter('%(asctime)s %(levelname)s %(name)s %(message)s')
logHandler.setFormatter(fmt)
logger.addHandler(logHandler)

app = FastAPI()
templates = Jinja2Templates(directory="templates")
app.mount("/static", StaticFiles(directory="static"), name="static")

# Initialize DB on startup
@app.on_event("startup")
def on_startup():
    init_db()
    logger.info("app_startup", extra={"event": "startup"})

def get_current_user(request: Request) -> Optional[User]:
    token = request.cookies.get("access_token")
    if not token:
        return None
    data = decode_access_token(token)
    if not data:
        return None
    session = get_session()
    user = session.get(User, data.get("user_id"))
    return user

@app.get("/", response_class=HTMLResponse)
def index(request: Request, limit: int = 20, offset: int = 0):
    session = get_session()
    stmt = select(Post).order_by(Post.created_at.desc()).limit(limit).offset(offset)
    posts = session.exec(stmt).all()
    # attach likes_count and author
    out = []
    for p in posts:
        likes_count = session.exec(select(Like).where(Like.post_id == p.id)).all()
        out.append({
            "post": p,
            "likes_count": len(likes_count),
            "author": session.get(User, p.author_id)
        })
    user = get_current_user(request)
    return templates.TemplateResponse("index.html", {"request": request, "posts": out, "user": user})

@app.get("/register", response_class=HTMLResponse)
def register_get(request: Request):
    return templates.TemplateResponse("register.html", {"request": request})

@app.post("/register")
def register_post(username: str = Form(...), display_name: str = Form(...), password: str = Form(...)):
    session = get_session()
    # simple uniqueness check
    existing = session.exec(select(User).where(User.username == username)).first()
    if existing:
        raise HTTPException(status_code=400, detail="username taken")
    u = User(username=username, display_name=display_name, password_hash=hash_password(password))
    session.add(u)
    session.commit()
    session.refresh(u)
    logger.info("user_registered", extra={"user_id": u.id, "username": u.username})
    response = RedirectResponse("/", status_code=303)
    token = create_access_token({"user_id": u.id})
    response.set_cookie("access_token", token, httponly=True)
    return response

@app.get("/login", response_class=HTMLResponse)
def login_get(request: Request):
    return templates.TemplateResponse("login.html", {"request": request})

@app.post("/login")
def login_post(username: str = Form(...), password: str = Form(...)):
    session = get_session()
    u = session.exec(select(User).where(User.username == username)).first()
    if not u or not verify_password(password, u.password_hash):
        raise HTTPException(status_code=400, detail="invalid credentials")
    token = create_access_token({"user_id": u.id})
    response = RedirectResponse("/", status_code=303)
    response.set_cookie("access_token", token, httponly=True)
    logger.info("user_logged_in", extra={"user_id": u.id})
    return response

@app.post("/logout")
def logout():
    resp = RedirectResponse("/", status_code=303)
    resp.delete_cookie("access_token")
    return resp

@app.post("/posts")
def create_post(request: Request, content: str = Form(...), reply_to_id: Optional[int] = Form(None)):
    user = get_current_user(request)
    if not user:
        raise HTTPException(status_code=401, detail="auth required")
    if reply_to_id:
        session = get_session()
        parent = session.get(Post, int(reply_to_id))
        if not parent:
            raise HTTPException(status_code=400, detail="reply target not found")
        # enforce one level deep
        if parent.reply_to_id is not None:
            raise HTTPException(status_code=400, detail="cannot reply to a reply")
    session = get_session()
    p = Post(author_id=user.id, content=content[:280], reply_to_id=reply_to_id)
    session.add(p)
    session.commit()
    session.refresh(p)
    logger.info("post_created", extra={"post_id": p.id, "author_id": user.id})
    return RedirectResponse("/", status_code=303)

@app.post("/posts/{post_id}/like")
def like_post(request: Request, post_id: int):
    user = get_current_user(request)
    if not user:
        raise HTTPException(status_code=401, detail="auth required")
    session = get_session()
    # idempotent like
    existing = session.exec(select(Like).where(Like.user_id == user.id, Like.post_id == post_id)).first()
    if existing:
        # unlike
        session.delete(existing)
        session.commit()
        logger.info("post_unliked", extra={"post_id": post_id, "user_id": user.id})
    else:
        l = Like(user_id=user.id, post_id=post_id)
        session.add(l)
        session.commit()
        logger.info("post_liked", extra={"post_id": post_id, "user_id": user.id})
    return RedirectResponse("/", status_code=303)

@app.get("/users/{username}", response_class=HTMLResponse)
def user_profile(request: Request, username: str, limit: int = 20, offset: int = 0):
    session = get_session()
    user_obj = session.exec(select(User).where(User.username == username)).first()
    if not user_obj:
        raise HTTPException(status_code=404, detail="user not found")
    stmt = select(Post).where(Post.author_id == user_obj.id).order_by(Post.created_at.desc()).limit(limit).offset(offset)
    posts = session.exec(stmt).all()
    # attach likes_count
    out = []
    for p in posts:
        likes_count = session.exec(select(Like).where(Like.post_id == p.id)).all()
        out.append({"post": p, "likes_count": len(likes_count)})
    current = get_current_user(request)
    return templates.TemplateResponse("profile.html", {"request": request, "profile": user_obj, "posts": out, "user": current})
PYMAIN

# templates/base.html (markdown block requires escaping when included earlier; here we write plain HTML)
cat > "${ROOT_DIR}/templates/base.html" <<'PYBASE'
<!doctype html>
<html>
<head>
  <meta charset="utf-8"/>
  <title>Microblog</title>
  <link rel="stylesheet" href="/static/style.css"/>
</head>
<body>
  <header>
    <h1><a href="/">Microblog</a></h1>
    <nav>
      {% if user %}
        <span>Hi, {{ user.display_name }}</span>
        <a href="/users/{{ user.username }}">Profile</a>
        <form method="post" action="/logout" style="display:inline"><button>Logout</button></form>
      {% else %}
        <a href="/login">Login</a> | <a href="/register">Register</a>
      {% endif %}
    </nav>
  </header>
  <main>
    {% block content %}{% endblock %}
  </main>
  <footer>Microblog demo</footer>
</body>
</html>
PYBASE

# templates/index.html
cat > "${ROOT_DIR}/templates/index.html" <<'PYINDEX'
{% extends "base.html" %}
{% block content %}
  <section id="composer">
    {% if user %}
    <form method="post" action="/posts">
      <textarea name="content" rows="3" maxlength="280" placeholder="What's happening?"></textarea><br/>
      <button type="submit">Post</button>
    </form>
    {% else %}
      <p><a href="/login">Log in</a> to post.</p>
    {% endif %}
  </section>
  <section id="feed">
    {% for item in posts %}
      <article class="post">
        <header>
          <a href="/users/{{ item.author.username }}">{{ item.author.display_name }}</a>
          <span class="meta">{{ item.post.created_at }}</span>
        </header>
        <p>{{ item.post.content }}</p>
        {% if item.post.reply_to_id %}
          <p class="reply">Reply to post #{{ item.post.reply_to_id }}</p>
        {% endif %}
        <form method="post" action="/posts/{{ item.post.id }}/like" style="display:inline;">
          <button type="submit">Like ({{ item.likes_count }})</button>
        </form>
        {% if user %}
        <form method="post" action="/posts" style="display:inline;">
          <input type="hidden" name="reply_to_id" value="{{ item.post.id }}"/>
          <input name="content" placeholder="Reply" maxlength="280"/>
          <button type="submit">Reply</button>
        </form>
        {% endif %}
      </article>
    {% endfor %}
  </section>
{% endblock %}
PYINDEX

# templates/register.html
cat > "${ROOT_DIR}/templates/register.html" <<'PYREG'
{% extends "base.html" %}
{% block content %}
  <h2>Register</h2>
  <form method="post" action="/register">
    <label>Username <input name="username" /></label><br/>
    <label>Display name <input name="display_name" /></label><br/>
    <label>Password <input type="password" name="password" /></label><br/>
    <button type="submit">Sign Up</button>
  </form>
{% endblock %}
PYREG

#*
