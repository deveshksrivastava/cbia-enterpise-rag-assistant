# CBIA Enterprise RAG Assistant

A retrieval-augmented generation (RAG) assistant that answers questions over enterprise documents, grounding each response in cited source passages.

> Status: early stage. The project scaffold and documentation are in place; implementation is in progress.

## How it works

1. **Ingest**: load enterprise documents, split them into chunks and embed them into a vector store.
2. **Retrieve**: for each question, fetch the most relevant chunks.
3. **Generate**: pass the question and retrieved context to an LLM and return an answer with citations.

## Getting started

See [setup.md](setup.md) for prerequisites, configuration, ingestion and running the assistant.

## Project structure

Planned layout (subject to change):

```
.
├── app/            # ingestion, retrieval and generation code
├── data/           # source documents (not committed)
├── .env.example    # environment variable template
├── setup.md        # setup guide
└── README.md
```

## Contributing

Open an issue or pull request to propose changes.
