CREATE UNIQUE INDEX IF NOT EXISTS idx_media_ingest_jobs_session_msg
    ON media_ingest_jobs (session_id, message_id);
