# Setup: CBIA Enterprise RAG Assistant

Template setup guide. Update the placeholders as the implementation lands.

## Prerequisites

- Python 3.11+ (or your chosen runtime)
- Git
- An LLM API key (e.g. Anthropic)
- A vector store (e.g. Chroma, pgvector, Qdrant), local or hosted

## 1. Clone and create an environment

```bash
git clone https://github.com/deveshksrivastava/cbia-enterpise-rag-asstant.git
cd cbia-enterpise-rag-asstant
python -m venv .venv
source .venv/bin/activate
```

## 2. Install dependencies

```bash
pip install -r requirements.txt
```

## 3. Configure environment variables

Copy the example file and fill in values. Never commit `.env`.

```bash
cp .env.example .env
```

| Variable | Purpose |
|----------|---------|
| `ANTHROPIC_API_KEY` | LLM provider key |
| `VECTOR_STORE_URL` | Vector database connection |
| `EMBEDDING_MODEL` | Embedding model name |
| `DATA_DIR` | Folder containing source documents |

## 4. Ingest documents

Place enterprise documents in `DATA_DIR`, then build the index:

```bash
python -m app.ingest
```

## 5. Run the assistant

```bash
python -m app.main
```

## 6. Verify

- Ask a question that is answered by an ingested document.
- Confirm the response cites its source passages.

## Troubleshooting

- **Empty answers:** check that ingestion completed and the vector store is reachable.
- **Auth errors:** verify the API key in `.env`.
