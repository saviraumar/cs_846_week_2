# Microblog (Twitter-like) - Demo App

Features:

- Create user profile & login (JWT cookie)
- Post short text updates (280 char limit)
- Global chronological feed (paginated)
- Like posts (idempotent)
- Reply to posts (one level deep)
- View user profile and their posts
- No private messaging, no reposts, no follower graph

Quickstart (local)

1. python -m venv .venv && source .venv/bin/activate
2. pip install -r requirements.txt
3. uvicorn main:app --reload
4. open http://127.0.0.1:8000

Run tests:

- pytest

Export logs:

- python scripts/export_logs.py
- Outputs: logs/logs.json and logs/logs.md

Docker:

- docker build -t microblog .
- docker run -p 8000:8000 microblog

Push to GitHub (manual)

1. git init
2. git add .
3. git commit -m "Initial microblog app"
4. Create a GitHub repo under your account (e.g. saviraumar1999/microblog)
5. git remote add origin git@github.com:saviraumar1999/microblog.git
6. git push -u origin main

Notes:

- For production, use PostgreSQL and a proper secrets setup. Set DATABASE_URL and JWT_SECRET env vars.
- Add migrations (alembic) before running in production.
