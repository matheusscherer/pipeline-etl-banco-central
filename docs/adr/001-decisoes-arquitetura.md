# ADR 001: Decisões de Arquitetura, Persistência, Idempotência e Testes

## Status
Aceito (reflete o estado atual implementado no código)

## Contexto
O projeto consome a API pública PTAX do Banco Central do Brasil para registrar cotações diárias do dólar (compra e venda), calcular métricas derivadas (spread, variação percentual diária e tendência) e gerar uma agregação semanal para consulta analítica.

## Decisões Implementadas Hoje

### 1. Extração com Fallback Offline (`src/pipeline_etl/extract.py`)
- `extrair_cotacoes(dias)` consulta o endpoint OData da API PTAX do BCB com `requests.get(..., timeout=10)` e marca `fonte = "api_bcb_ptax"`.
- Em qualquer falha de rede ou HTTP, o pipeline aciona `_gerar_dados_offline(dias)` com `random.seed(42)`, mantendo o mesmo contrato de colunas (`cotacaoCompra`, `cotacaoVenda`, `dataHoraCotacao`) e `fonte = "dados_sinteticos_offline"`. Isso garante execução local e em CI sem depender da disponibilidade externa do Banco Central.

### 2. Organização em Camadas (`src/pipeline_etl/transform.py` e `load.py`)
- **Não há camadas físicas Bronze / Silver / Gold (Arquitetura Medalhão) implementadas no código atual.**
- O código adota uma divisão modular clássica de **Extract → Transform → Load**, com duas tabelas de saída na carga:
  - `fato_cotacao_diaria`: granularidade diária após renomeação para `snake_case`, tipagem, deduplicação e cálculo de `spread`, `variacao_pct_dia_anterior` e `tendencia`.
  - `agregado_cotacao_semanal`: visão analítica agrupada por `ano_semana` (`cotacao_media`, `cotacao_min`, `cotacao_max`, `dias_em_alta`, `dias_em_baixa`).

### 3. Persistência Local em SQLite vs. Preparação para PostgreSQL (`src/pipeline_etl/load.py`)
- **Estado atual:** `carregar_no_banco()` e `rodar_pipeline()` utilizam exclusivamente `sqlite3` da biblioteca padrão, gravando em `cotacoes.db`.
- **Gap conhecido para evolução:** `requirements.txt` já lista `psycopg[binary]`, `sqlalchemy` e `python-dotenv` (e existe um `.env.example` vazio na raiz), porém essas bibliotecas ainda não são importadas em `src/pipeline_etl/`. A migração de SQLite para PostgreSQL permanece como evolução pendente.

### 4. Idempotência por Substituição (`transform.py` e `load.py`)
- **Dentro do lote:** `transformar_cotacoes()` ordena por `data_hora_cotacao` e executa `drop_duplicates(subset="data", keep="last")`, mantendo apenas a última cotação válida de cada dia.
- **Entre execuções:** `carregar_no_banco()` persiste os DataFrames via `df.to_sql(..., if_exists="replace", index=False)`. Isso garante idempotência operacional para janelas pequenas (reprocessar não duplica linhas), mas **não implementa carga incremental (`UPSERT`)** nem preservação de histórico além da janela extraída.

### 5. Estrutura de Testes (`tests/`)
- `tests/test_extract.py`: 1 teste unitário cobrindo o fallback offline (`_gerar_dados_offline`).
- `tests/test_transform.py`: 3 testes unitários com `pytest` cobrindo schema de `transformar_cotacoes()`, cálculo de `spread` e geração de `gerar_agregado_semanal()`.
- **Lacuna atual:** `load.py` e `pipeline.py` ainda não possuem testes dedicados em `tests/`.

## Consequências e Próximos Passos Reais
- **Positivo:** zero dependência de infraestrutura externa para rodar e testar o fluxo completo (`pytest` e fallback offline).
- **Trade-off atual:** `if_exists="replace"` no SQLite não escala para séries históricas incrementais em produção; a adoção de PostgreSQL exigirá reescrever `load.py` com SQLAlchemy/`psycopg` e chave única com `ON CONFLICT DO UPDATE` (`UPSERT`), além de preencher `.env.example` e adicionar testes de integração para `load.py`.
