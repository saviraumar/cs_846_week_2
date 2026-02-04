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