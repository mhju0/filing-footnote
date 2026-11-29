-- Drop Filing Digest's vector search leftovers (D94 removed the code that used them).
--
-- Removes the HNSW index on filing_chunks.embedding, the embedding column and the pgvector
-- extension. After this, the schema needs only stock PostgreSQL 16, which docker-compose.yml
-- and CI use. On a database created from the old pgvector/pgvector image, run this while
-- that image still serves the volume, then switch the image: stock PostgreSQL cannot load
-- the extension's library to drop it. Any stored embeddings are deleted; nothing reads them.
-- Keep the result identical to db/init.sql's filing_chunks.

BEGIN;

DROP INDEX IF EXISTS idx_filing_chunks_embedding;
ALTER TABLE filing_chunks DROP COLUMN IF EXISTS embedding;
DROP EXTENSION IF EXISTS vector;

COMMIT;
