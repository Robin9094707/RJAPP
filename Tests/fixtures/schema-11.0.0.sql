-- The database as RJ Love 11.0.0 created it (structure only, no data).
CREATE TABLE ai_consent (user_id TEXT PRIMARY KEY,enabled INTEGER NOT NULL DEFAULT 0);
CREATE TABLE ai_sharing (user_id TEXT PRIMARY KEY,enabled INTEGER NOT NULL DEFAULT 0,updated_at TEXT NOT NULL);
CREATE TABLE ai_summaries (fingerprint TEXT PRIMARY KEY,payload TEXT NOT NULL,created_at TEXT NOT NULL);
CREATE TABLE ai_usage (id TEXT PRIMARY KEY,local_day TEXT NOT NULL,created_at TEXT NOT NULL);
CREATE TABLE app_activity (user_id TEXT PRIMARY KEY,foreground_at TEXT,foreground_ended_at TEXT,background_sync_at TEXT,background_source TEXT);
CREATE TABLE app_openings (user_id TEXT PRIMARY KEY,opened_at TEXT NOT NULL);
CREATE TABLE app_releases (id TEXT PRIMARY KEY,asset_id TEXT NOT NULL,version TEXT NOT NULL,build TEXT NOT NULL,created_at TEXT NOT NULL);
CREATE TABLE app_settings (user_id TEXT PRIMARY KEY, payload TEXT NOT NULL, revision INTEGER NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE assets (id TEXT PRIMARY KEY, owner_id TEXT NOT NULL, filename TEXT NOT NULL, mime_type TEXT NOT NULL, size_bytes INTEGER NOT NULL, sha256 TEXT NOT NULL, path TEXT NOT NULL, ready INTEGER NOT NULL DEFAULT 0, created_at TEXT NOT NULL);
CREATE TABLE audio_versions (clip_id TEXT NOT NULL, revision INTEGER NOT NULL, path TEXT NOT NULL, size_bytes INTEGER NOT NULL, PRIMARY KEY(clip_id,revision));
CREATE TABLE battery_alerts (user_id TEXT NOT NULL, level INTEGER NOT NULL, sent_at TEXT NOT NULL, PRIMARY KEY(user_id,level));
CREATE TABLE cinema_details (room_id TEXT PRIMARY KEY, payload TEXT NOT NULL);
CREATE TABLE cinema_members (
                    room_id TEXT NOT NULL, user_id TEXT NOT NULL, seen REAL NOT NULL,
                    playing INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(room_id,user_id)
                );
CREATE TABLE cinema_rooms (
                    id TEXT PRIMARY KEY, owner_id TEXT NOT NULL, provider TEXT NOT NULL,
                    media_id TEXT NOT NULL, title TEXT NOT NULL, position REAL NOT NULL DEFAULT 0,
                    playing INTEGER NOT NULL DEFAULT 0, revision INTEGER NOT NULL DEFAULT 1,
                    updated REAL NOT NULL, expires REAL NOT NULL, sleep_until REAL,
                    closed INTEGER NOT NULL DEFAULT 0
                );
CREATE TABLE cinema_stats (
                    room_id TEXT PRIMARY KEY, provider TEXT NOT NULL, seconds REAL NOT NULL DEFAULT 0,
                    accounted REAL NOT NULL, created REAL NOT NULL
                );
CREATE TABLE command_receipts (command_id TEXT PRIMARY KEY, target_id TEXT NOT NULL, status TEXT NOT NULL, reason TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE commands (
                    id TEXT PRIMARY KEY,
                    owner_id TEXT NOT NULL,
                    target_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    payload TEXT NOT NULL,
                    due_at TEXT,
                    created_at TEXT NOT NULL,
                    acknowledged_at TEXT
                );
CREATE TABLE credential_versions (user_id TEXT PRIMARY KEY, fingerprint TEXT NOT NULL);
CREATE TABLE daily_answers (
                    user_id TEXT NOT NULL,
                    day TEXT NOT NULL,
                    question TEXT NOT NULL,
                    answer TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    PRIMARY KEY(user_id, day)
                );
CREATE TABLE devices (
                    id TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    device_token TEXT NOT NULL UNIQUE,
                    environment TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                , bundle_id TEXT, team_id TEXT);
CREATE TABLE document_favorites (user_id TEXT NOT NULL, folder_id TEXT NOT NULL, PRIMARY KEY(user_id,folder_id));
CREATE TABLE document_folders (id TEXT PRIMARY KEY, parent_id TEXT, name TEXT NOT NULL, owner_id TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE document_names (document_id TEXT PRIMARY KEY, filename TEXT NOT NULL);
CREATE TABLE events (
                    id TEXT PRIMARY KEY,
                    target_id TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    title TEXT NOT NULL,
                    body TEXT NOT NULL,
                    payload TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    read_at TEXT
                );
CREATE TABLE fart_clips (
                    id TEXT PRIMARY KEY, owner_id TEXT NOT NULL, title TEXT NOT NULL,
                    caption TEXT NOT NULL, category TEXT NOT NULL, duration REAL NOT NULL,
                    waveform TEXT NOT NULL, audio BLOB NOT NULL, size_bytes INTEGER NOT NULL,
                    created_at TEXT NOT NULL
                , audio_path TEXT NOT NULL DEFAULT '', revision INTEGER NOT NULL DEFAULT 1, updated_at TEXT, last_edit_id TEXT, recorded_at TEXT, location TEXT, situation TEXT);
CREATE TABLE fart_comments (id TEXT PRIMARY KEY,clip_id TEXT NOT NULL,user_id TEXT NOT NULL,text TEXT NOT NULL,created_at TEXT NOT NULL);
CREATE TABLE fart_ratings (
                    clip_id TEXT NOT NULL, user_id TEXT NOT NULL, overall INTEGER NOT NULL,
                    power INTEGER NOT NULL, style INTEGER NOT NULL, comment TEXT NOT NULL,
                    updated_at TEXT NOT NULL, PRIMARY KEY(clip_id,user_id)
                );
CREATE TABLE fart_reactions (
                    clip_id TEXT NOT NULL, user_id TEXT NOT NULL, emoji TEXT NOT NULL,
                    PRIMARY KEY(clip_id,user_id,emoji)
                );
CREATE TABLE journey_points (user_id TEXT NOT NULL, at TEXT NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL, accuracy REAL NOT NULL, speed REAL, trip_id TEXT, PRIMARY KEY(user_id,at));
CREATE TABLE journey_settings (user_id TEXT PRIMARY KEY, payload TEXT NOT NULL);
CREATE TABLE live_activities (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, token TEXT NOT NULL, environment TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE live_location (user_id TEXT PRIMARY KEY, watcher_id TEXT NOT NULL, expires_at TEXT NOT NULL);
CREATE TABLE love_notes (id TEXT PRIMARY KEY, sender_id TEXT NOT NULL, target_id TEXT NOT NULL, kind TEXT NOT NULL, signal TEXT NOT NULL, caption TEXT NOT NULL, image BLOB, created_at TEXT NOT NULL, seen_at TEXT);
CREATE TABLE media_tickets (token_hash TEXT PRIMARY KEY,asset_id TEXT NOT NULL,user_id TEXT NOT NULL,session_hash TEXT NOT NULL,expires_at TEXT NOT NULL);
CREATE TABLE nearby (user_id TEXT PRIMARY KEY, token TEXT NOT NULL, expires_at TEXT NOT NULL);
CREATE TABLE opened_records (record_id TEXT NOT NULL,user_id TEXT NOT NULL,opened_at TEXT NOT NULL,PRIMARY KEY(record_id,user_id));
CREATE TABLE photo_request_nudges (request_id TEXT PRIMARY KEY, nudged_at TEXT NOT NULL);
CREATE TABLE place_visits (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL, accuracy REAL NOT NULL, name TEXT, arrived_at TEXT NOT NULL, departed_at TEXT NOT NULL, open INTEGER NOT NULL, samples INTEGER NOT NULL);
CREATE TABLE presence (
                    user_id TEXT PRIMARY KEY,
                    payload TEXT NOT NULL,
                    updated_at TEXT NOT NULL
                );
CREATE TABLE push_deliveries (id TEXT PRIMARY KEY, target_id TEXT NOT NULL, kind TEXT NOT NULL, status TEXT NOT NULL, reason TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE push_migrations (user_id TEXT PRIMARY KEY, migrated_at TEXT NOT NULL);
CREATE TABLE radio_events (seq INTEGER PRIMARY KEY AUTOINCREMENT, transmission_id TEXT NOT NULL, chunk_index INTEGER NOT NULL, user_id TEXT NOT NULL, kind TEXT NOT NULL, audio BLOB, text TEXT NOT NULL, created_at TEXT NOT NULL, UNIQUE(transmission_id,chunk_index));
CREATE TABLE radio_floor (id INTEGER PRIMARY KEY CHECK(id=1), user_id TEXT NOT NULL, transmission_id TEXT NOT NULL, expires_at TEXT NOT NULL);
CREATE TABLE radio_members (user_id TEXT PRIMARY KEY, token TEXT NOT NULL, environment TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE radio_transmissions (id TEXT PRIMARY KEY, sender_id TEXT NOT NULL, target_id TEXT NOT NULL, started_at TEXT NOT NULL, ended_at TEXT, heard_at TEXT);
CREATE TABLE radio_volumes (user_id TEXT PRIMARY KEY, level REAL NOT NULL, locked INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL);
CREATE TABLE records (
                    id TEXT PRIMARY KEY,
                    kind TEXT NOT NULL,
                    owner_id TEXT NOT NULL,
                    payload TEXT NOT NULL,
                    size_bytes INTEGER NOT NULL DEFAULT 0,
                    created_at TEXT NOT NULL,
                    updated_at TEXT NOT NULL,
                    deleted_at TEXT
                );
CREATE TABLE sessions (
                    token_hash TEXT PRIMARY KEY,
                    user_id TEXT NOT NULL,
                    device_id TEXT NOT NULL,
                    created_at TEXT NOT NULL,
                    expires_at TEXT NOT NULL,
                    last_seen_at TEXT NOT NULL
                );
CREATE TABLE shared_documents (id TEXT PRIMARY KEY, folder_id TEXT, asset_id TEXT NOT NULL UNIQUE, owner_id TEXT NOT NULL, created_at TEXT NOT NULL);
CREATE TABLE thought_events (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, occurred_at TEXT, received_at TEXT NOT NULL);
CREATE TABLE thoughts (
                    user_id TEXT NOT NULL,
                    local_day TEXT NOT NULL,
                    count INTEGER NOT NULL DEFAULT 0,
                    updated_at TEXT NOT NULL,
                    PRIMARY KEY(user_id, local_day)
                );
CREATE TABLE trips (id TEXT PRIMARY KEY, user_id TEXT NOT NULL, mode TEXT NOT NULL, started_at TEXT NOT NULL, ended_at TEXT NOT NULL, distance_m REAL NOT NULL, max_speed REAL NOT NULL, start_latitude REAL NOT NULL, start_longitude REAL NOT NULL, end_latitude REAL NOT NULL, end_longitude REAL NOT NULL, start_name TEXT, end_name TEXT, open INTEGER NOT NULL, votes TEXT NOT NULL, announced INTEGER NOT NULL);
CREATE TABLE tv_action_ids (id TEXT PRIMARY KEY,user_id TEXT NOT NULL,created REAL NOT NULL);
CREATE TABLE tv_shared_state (id INTEGER PRIMARY KEY CHECK(id=1),revision INTEGER NOT NULL,payload TEXT NOT NULL,updated REAL NOT NULL);
CREATE TABLE update_feeds (token_hash TEXT PRIMARY KEY,user_id TEXT NOT NULL,base_url TEXT NOT NULL);
CREATE TABLE update_notices (user_id TEXT NOT NULL, version TEXT NOT NULL, sent_at TEXT NOT NULL, PRIMARY KEY(user_id,version));
CREATE TABLE user_preferences (user_id TEXT PRIMARY KEY, dashboard TEXT NOT NULL, revision INTEGER NOT NULL, updated_at TEXT NOT NULL);
CREATE TABLE user_status (user_id TEXT PRIMARY KEY, payload TEXT NOT NULL);
CREATE TABLE walkie_messages (
                    id TEXT PRIMARY KEY,
                    sender_id TEXT NOT NULL,
                    target_id TEXT NOT NULL,
                    asset_id TEXT NOT NULL,
                    duration REAL NOT NULL,
                    created_at TEXT NOT NULL,
                    played_at TEXT,
                    deleted_at TEXT
                );
CREATE TABLE widget_tokens (user_id TEXT PRIMARY KEY, token TEXT NOT NULL, environment TEXT NOT NULL, updated_at TEXT NOT NULL);
CREATE INDEX commands_target ON commands(target_id, acknowledged_at);
CREATE INDEX devices_user ON devices(user_id);
CREATE INDEX document_folder_parent ON document_folders(parent_id);
CREATE INDEX events_target ON events(target_id, read_at, created_at);
CREATE INDEX fart_clip_date ON fart_clips(created_at);
CREATE INDEX fart_comments_clip ON fart_comments(clip_id,created_at,id);
CREATE INDEX gallery_date ON records(kind,deleted_at,julianday(COALESCE(json_extract(payload,'$.captured_at'),created_at)) DESC,id DESC);
CREATE INDEX journey_points_trip ON journey_points(trip_id,at);
CREATE INDEX love_notes_target ON love_notes(target_id,created_at);
CREATE INDEX media_ticket_expiry ON media_tickets(expires_at);
CREATE UNIQUE INDEX one_open_photo_request_per_sender ON records(owner_id) WHERE kind='photo_request' AND deleted_at IS NULL AND COALESCE(json_extract(payload,'$.completed'),0)=0;
CREATE INDEX place_visits_user ON place_visits(user_id,arrived_at);
CREATE INDEX records_owner ON records(owner_id, deleted_at);
CREATE INDEX records_visible ON records(kind, deleted_at, updated_at);
CREATE INDEX sessions_user ON sessions(user_id);
CREATE INDEX thought_event_date ON thought_events(received_at);
CREATE INDEX trips_user ON trips(user_id,started_at);
CREATE INDEX walkie_sender ON walkie_messages(sender_id, created_at);
CREATE INDEX walkie_target ON walkie_messages(target_id, created_at);
