import pytest
from httpx import AsyncClient
from main import app
from database import init_db, engine
from sqlmodel import SQLModel
import asyncio

@pytest.fixture(autouse=True)
def setup_db():
    # recreate DB (file-based SQLite) for deterministic tests
    SQLModel.metadata.drop_all(engine)
    SQLModel.metadata.create_all(engine)
    yield

@pytest.mark.asyncio
async def test_register_login_post_flow():
    async with AsyncClient(app=app, base_url="http://test") as ac:
        # register
        r = await ac.post("/register", data={"username":"alice","display_name":"Alice","password":"secret"})
        assert r.status_code in (200, 303)
        # login
        r = await ac.post("/login", data={"username":"alice","password":"secret"})
        assert r.status_code in (200, 303)
        # create post (cookie stored)
        cookies = r.cookies
        r = await ac.post("/posts", data={"content":"Hello world"}, cookies=cookies)
        assert r.status_code in (200,303)
        # feed
        r = await ac.get("/")
        assert "Hello world" in r.text