# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Enterprise RAG Knowledge Assistant: answers questions over PDFs in `data/` (FAISS vector store) with web-search fallback (Tavily). It uses Adaptive + Corrective RAG orchestrated by LangGraph, runs on Azure OpenAI (GPT-4o + text-embedding-3-large), is traced in LangSmith, and is gated in CI by RAGAS scores. `diagram.md` has the architecture diagram.

## Commands

```bash
pip install -r requirements.txt            # Python 3.11 (matches Dockerfile / CI)
cp .env.example .env                       # then fill in Azure OpenAI + Tavily + LangSmith keys

uvicorn src.main:app --reload --port 8000  # API: /health, /ask, /ingest
streamlit run app/streamlit_app.py         # operator UI (calls the graph in-process, not the API)
docker-compose up --build                  # API on :8000, UI on :8501

pytest tests/ -v                           # unit tests
pytest tests/test_graph.py::test_guardrail_blocks_jailbreak -v   # single test
python -m evaluation.run_ragas_eval        # RAGAS gate; exits 1 if a metric is under threshold
```

No linter or formatter is configured. Run everything from the repo root: modules import as `src.*`, so `python -m` / `uvicorn src.main:app` are required, not direct script execution.

## Architecture

The core is the LangGraph state machine in `src/rag/graph.py`, which spans several files:

- `START` → conditional edge `route_question` (LLM structured-output router in `router.py`) → `retrieve` (FAISS) or `web_search` (Tavily).
- `retrieve` → `grade_documents` (per-chunk LLM relevance grader). If no chunks survive, it falls back to `web_search`; otherwise it goes to `generate`.
- `generate` → `grade_generation` (conditional edge, not a node): hallucination grader, then answer-quality grader. `not_grounded` loops back to `generate`, `not_useful` goes to `web_search`, and `useful` goes to `END`.
- `retries` in `GraphState` is incremented by `generate` and bounds the loop: once `retries >= MAX_RETRIES` (2), `grade_generation` returns `useful` without grading. After the cap, the answer is returned whether or not it is grounded.
- `documents` is a list of plain strings (page content), not LangChain `Document`s. Sources returned by the API are these strings.
- Graders (`graders.py`) and the router are built at import time, so importing `src.rag.graph` constructs LLM clients. Tests therefore import only `RouteQuery` and the guardrails, not the graph.

Surrounding layers:
- `src/main.py` (`/ask`): `validate_input` → `answer_question` → `validate_output` → usage summary. The Streamlit app does the same pipeline in-process. Guardrails are regex and length checks only (`TOXIC_WORDS` is an empty placeholder).
- `src/llm/factory.py`: `get_llm` / `get_embeddings` use Azure OpenAI if `AZURE_OPENAI_API_KEY` is set, and otherwise fall back to plain OpenAI (`OPENAI_API_KEY`). All config comes from `src/config.py` (pydantic-settings, reads `.env`).
- `src/ingestion/loader.py`: `PyPDFDirectoryLoader` → recursive chunking (1000/200) → FAISS, persisted at `VECTOR_STORE_PATH`. `load_vector_store` builds the index on first use if the directory is missing, and loads it with `allow_dangerous_deserialization=True`. After adding or changing PDFs, call `POST /ingest` or delete the index directory, because an existing index is never rebuilt automatically. `/ingest` also calls `reset_retriever()` in `src/rag/nodes.py`, which clears the cached retriever so the running API serves the new index without a restart.
- `src/observability/tracing.py`: `init_tracing` sets the LangSmith env vars. `UsageTracker` is a LangChain callback handler: `/ask` and the Streamlit app pass it to `answer_question(question, callbacks=[tracker])`, which logs one `rag.telemetry` line per OpenAI call and fills the `usage` summary (tokens, ~cost, call count). `answer_question` also returns `langsmith_run_id`, the root LangSmith run for the request. Embedding calls are not counted.

## Azure infrastructure (Azure OpenAI)

Two scripts manage the only cloud dependency. Both need `az login` and use the current subscription.

```bash
"./Azure setup/setup.sh"          # create RG + Azure OpenAI account + gpt-4.1 and text-embedding-3-large deployments, write endpoint/key/deployment names into .env
"./Azure destroying/destroy.sh"   # delete the resource group and purge the soft-deleted account (prompts; -y skips)
```

Defaults (override via env vars): `LOCATION=uksouth`, `RESOURCE_GROUP=rg-enterprise-rag`, `API_VERSION=2024-10-21`, gpt-4.1 `2025-04-14` on `GlobalStandard` (gpt-4o is deprecating and cannot be newly deployed), embeddings `Standard`. Deployment names equal the model names, which match the defaults in `src/config.py`. `setup.sh` is idempotent and edits only the `AZURE_OPENAI_*` lines in `.env`. `destroy.sh` does not clear `.env`, so the keys there become invalid after a destroy. Tavily and LangSmith keys are not provisioned by these scripts.

## Evaluation / CI

`azure-pipelines.yml` runs three stages in order: unit tests → RAGAS gate → Docker build and push to ACR. Thresholds are in `evaluation/run_ragas_eval.py` (faithfulness ≥ 0.80, answer_relevancy ≥ 0.80, context_precision ≥ 0.70). The gate runs the real graph against `evaluation/eval_dataset.json` (question + `ground_truth`), so it needs live Azure OpenAI and Tavily credentials and an indexed `data/` folder.

## Notes

- `chromadb` is in `requirements.txt` but unused. FAISS is the only vector store.
- `.env` holds real secrets and `.env.example` is the template; do not commit `.env`.


1. Activate the environment
cd "/Users/deveshsrivastava/Documents/code/Generative AI/AI_with_Rahul/ai-with-rahul-github/rag-mentor-rao/enterprise-rag-assistant"
source .venv/bin/activate

2. Terminal 1: start the API
uvicorn src.main:app --reload --port 8000
Check it with curl localhost:8000/health. You should get {"status":"ok"}.

3. Terminal 2: start the UI
source .venv/bin/activate
streamlit run app/streamlit_app.py
This opens http://localhost:8501. The UI runs the graph itself and doesn't call the API, so you can use it without Terminal 1.

4. Try a question

In the UI, ask "How many days of annual leave do employees get?" Or use the API:
curl -X POST localhost:8000/ask -H 'content-type: application/json' \
  -d '{"question":"What is the remote work core hours policy?"}'

5. Optional
- POST /ingest rebuilds the index after you add or change PDFs in PDF/.
- pytest tests/ -v runs the tests.
- python -m evaluation.run_ragas_eval runs the RAGAS gate. It needs working Azure and Tavily keys.

Things to know
- Questions the router sends to web search will fail until TAVILY_API_KEY is set in .env. Questions about the PDFs work without it.
- Azure is already provisioned, and the keys are in .env.
- When you're finished, run "./Azure destroying/destroy.sh" to delete the Azure resources.