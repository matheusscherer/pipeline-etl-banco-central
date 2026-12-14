.PHONY: setup lint test up down

setup:
	python -m pip install --upgrade pip
	pip install -r requirements.txt
	pip install -e ".[dev]"
	pip install ruff

lint:
	python -m ruff check .

test:
	python -m pytest -v --cov=pipeline_etl --cov-report=term-missing

up:
	docker compose up -d --build

down:
	docker compose down
