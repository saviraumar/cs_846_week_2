.PHONY: run test logs
run:
	uvicorn main:app --reload
test:
	pytest -q
logs:
	python scripts/export_logs.py