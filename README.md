# 📚 Enterprise RAG Knowledge Assistant

> **Production-grade conversational RAG platform on Azure**
> Adaptive + Corrective RAG · RAGAS evaluation gate in CI/CD · LLMOps observability

---

## Architecture

![Production architecture](docs/architecture.svg)

> Solid arrows = primary flow · dashed = fallback / retry / telemetry (retries capped at 2). PNG export: [`docs/architecture.png`](docs/architecture.png).

**Azure Services:** Azure OpenAI (GPT-4o + text-embedding-3-large)

**AI/LLMOps Stack:** LangGraph · LangChain · LangSmith · RAGAS · FAISS · Tavily

**DevOps Stack:** Docker · FastAPI · Streamlit · Azure Pipelines

---

## Project Structure

```
enterprise-rag-assistant/
├── src/
│   ├── config.py                     # Pydantic settings (Azure OpenAI, paths, tuning)
│   ├── main.py                       # FastAPI app (/health, /ask, /ingest)
│   ├── llm/factory.py                # Azure OpenAI LLM + Embeddings factory
│   ├── ingestion/loader.py           # PDF → chunk → embed → FAISS
│   ├── rag/
│   │   ├── state.py                  # LangGraph GraphState TypedDict
│   │   ├── router.py                 # Adaptive RAG: structured-output query router
│   │   ├── graders.py                # Doc relevance, hallucination, answer graders
│   │   ├── nodes.py                  # retrieve, web_search, grade_documents, generate
│   │   └── graph.py                  # LangGraph graph: wiring + conditional edges
│   ├── guardrails/validators.py      # Input/output validation + injection blocking
│   └── observability/tracing.py     # LangSmith init + token cost tracker
├── app/streamlit_app.py              # Operator UI
├── evaluation/
│   ├── eval_dataset.json             # Golden Q&A pairs
│   └── run_ragas_eval.py             # RAGAS gate (CI fails if scores drop)
├── tests/test_graph.py               # Unit tests: router, guardrails
├── Dockerfile
├── docker-compose.yml
└── azure-pipelines.yml               # CI: test → RAGAS gate → Docker push
```

---

## Quick Start

### 1. Setup
```bash
git clone https://github.com/deveshksrivastava/enterpise-rag-assistant.git
cd enterpise-rag-assistant

python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt

cp .env.example .env
# Fill in your Azure OpenAI endpoint, API key, Tavily key, and LangSmith key (LANGCHAIN_API_KEY)
```

### 2. Add Documents
```bash
# Drop PDF files into the data/ folder
cp your-docs/*.pdf data/
```

### 3. Run
```bash
# API
uvicorn src.main:app --reload --port 8000

# UI (new terminal)
streamlit run app/streamlit_app.py

# Or both via Docker Compose
docker-compose up --build
```

### 4. Test & Evaluate
```bash
pytest tests/ -v
python -m evaluation.run_ragas_eval
```

---

## Azure Setup / Teardown

Two scripts manage the only cloud dependency. Both need `az login` and use the current subscription.

```bash
"./Azure setup/setup.sh"          # create RG + Azure OpenAI account + gpt-4.1 and text-embedding-3-large deployments, write endpoint/key/deployment names into .env
"./Azure destroying/destroy.sh"   # delete the resource group and purge the soft-deleted account (prompts; -y skips)
```

Defaults (override via env vars): `LOCATION=uksouth`, `RESOURCE_GROUP=rg-enterprise-rag`, `API_VERSION=2024-10-21`, gpt-4.1 `2025-04-14` on `GlobalStandard` (gpt-4o is deprecating and cannot be newly deployed), embeddings `Standard`. Deployment names equal the model names, which match the defaults in `src/config.py`. `setup.sh` is idempotent and edits only the `AZURE_OPENAI_*` lines in `.env`. `destroy.sh` does not clear `.env`, so the keys there become invalid after a destroy. Tavily and LangSmith keys are not provisioned by these scripts.

## API

| Endpoint | Method | Description |
|----------|--------|-------------|
| `/health` | GET | Health check |
| `/ask` | POST | `{"question": "..."}` → answer + sources + `usage` + `langsmith_run_id` |
| `/ingest` | POST | Re-embed all PDFs in `data/` |

---

## Observability (LangSmith)

Every graph run is traced in [LangSmith](https://smith.langchain.com): router, retrieval, each grader call, generation, and every OpenAI call with its tokens and latency. Set `LANGCHAIN_API_KEY` (and optionally `LANGCHAIN_PROJECT`, default `enterprise-rag-assistant`) in `.env` to turn it on.

- Each request is named `enterprise-rag`, tagged `rag`, and returned as `langsmith_run_id` in the `/ask` response. Search for that id in your LangSmith project to open the trace.
- `/ask` also returns a `usage` summary (`total_tokens`, `estimated_cost_usd`, `llm_calls`), and the API logs one `rag.telemetry` line per OpenAI call. The Streamlit UI shows the same figures under each answer.
- The cost is a rough GPT-4o estimate, and embedding calls are not counted.

---

## RAG Flow Detail

| Stage | Pattern | What it does |
|-------|---------|-------------|
| **Router** | Adaptive RAG | LLM classifies query → vectorstore or web |
| **Retrieve** | Standard RAG | FAISS top-k semantic search |
| **Grade docs** | Corrective RAG | LLM filters irrelevant chunks; falls back to web if all filtered |
| **Generate** | — | GPT-4o answers from grounded context only |
| **Grade generation** | Corrective RAG | Hallucination + answer quality checks; retries up to 2x |

---

## LLMOps Quality Gate (RAGAS in CI)

Every push to `main` runs `run_ragas_eval.py` in Azure Pipelines.
Build **fails** if any metric drops below threshold:

| Metric | Threshold |
|--------|-----------|
| Faithfulness | ≥ 0.80 |
| Answer Relevancy | ≥ 0.80 |
| Context Precision | ≥ 0.70 |

---

*Built by Devesh — AI Platform Engineer | LLMOps | Azure DevOps | LangGraph*
