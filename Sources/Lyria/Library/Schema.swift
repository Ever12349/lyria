import Foundation

enum Schema {
    /// v1. `user_hidden` is intentionally absent: remove-from-library deletes the track row.
    static let v1 = """
    CREATE TABLE fingerprints (
      fingerprint TEXT PRIMARY KEY,
      track_id TEXT NOT NULL UNIQUE,
      method TEXT NOT NULL,
      created_at INTEGER NOT NULL
    );
    CREATE TABLE tracks (
      id TEXT PRIMARY KEY,
      path TEXT NOT NULL,
      aliases_json TEXT NOT NULL DEFAULT '[]',
      title TEXT NOT NULL,
      artist_name TEXT NOT NULL,
      album_name TEXT NOT NULL,
      artist_id TEXT,
      album_id TEXT,
      duration_ms INTEGER NOT NULL,
      year INTEGER NOT NULL DEFAULT 0,
      size INTEGER NOT NULL,
      mtime INTEGER NOT NULL,
      missing INTEGER NOT NULL DEFAULT 0,
      encoding_suspect INTEGER NOT NULL DEFAULT 0,
      icloud_offline INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE artists (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      sort_name TEXT NOT NULL,
      track_count INTEGER NOT NULL DEFAULT 0
    );
    CREATE TABLE albums (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      artist_id TEXT,
      year INTEGER NOT NULL DEFAULT 0,
      track_count INTEGER NOT NULL DEFAULT 0,
      artwork_path TEXT
    );
    CREATE TABLE playlists (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE playlist_tracks (
      playlist_id TEXT NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
      track_id TEXT NOT NULL,
      position INTEGER NOT NULL,
      PRIMARY KEY (playlist_id, position)
    );
    CREATE UNIQUE INDEX idx_playlist_track_once ON playlist_tracks(playlist_id, track_id);
    CREATE TABLE settings (
      key TEXT PRIMARY KEY,
      value TEXT NOT NULL
    );
    CREATE TABLE scan_roots (
      id INTEGER PRIMARY KEY,
      path TEXT NOT NULL UNIQUE,
      bookmark BLOB,
      enabled INTEGER NOT NULL DEFAULT 1
    );
    CREATE INDEX idx_tracks_artist ON tracks(artist_id);
    CREATE INDEX idx_tracks_album ON tracks(album_id);
    CREATE INDEX idx_tracks_path ON tracks(path);
    CREATE INDEX idx_playlist_tracks_track ON playlist_tracks(track_id);
    """

    /// v2. Existing rows keep `last_used_at` NULL until something uses the playlist.
    static let v2 = """
    ALTER TABLE playlists ADD COLUMN last_used_at INTEGER;
    """

    /// v3. `added_at` is unix seconds, written on insert and left alone by later updates.
    /// Playlist links copy `position` into `added_at` first: adds always append, and nothing rewrites positions.
    /// Then the same wipe as `clearLibraryIndex`: fingerprints, tracks, artists, albums.
    /// Playlists and `playlist_tracks` stay. Runs once, from `PRAGMA user_version`.
    static let v3 = """
    ALTER TABLE tracks ADD COLUMN added_at INTEGER NOT NULL DEFAULT 0;
    ALTER TABLE playlist_tracks ADD COLUMN added_at INTEGER NOT NULL DEFAULT 0;
    UPDATE playlist_tracks SET added_at = position;
    DELETE FROM fingerprints;
    DELETE FROM tracks;
    DELETE FROM artists;
    DELETE FROM albums;
    """

    /// v4. Additive only: measured integrated LUFS and a ready/attempted flag.
    /// Existing rows stay; NULL LUFS with ready=0 is backfilled. Failures set ready=1 and leave LUFS NULL.
    /// Do not wipe the library.
    static let v4 = """
    ALTER TABLE tracks ADD COLUMN integrated_lufs REAL;
    ALTER TABLE tracks ADD COLUMN loudness_ready INTEGER NOT NULL DEFAULT 0;
    CREATE INDEX idx_tracks_loudness_pending ON tracks(loudness_ready, missing, icloud_offline) WHERE loudness_ready = 0;
    """

    /// v5. Additive. File tags stay on `tag_*`. Fills, choices, and ignores live beside them.
    /// Catalog cache is separate and is not cleared with the local library.
    static let v5 = """
    ALTER TABLE tracks ADD COLUMN tag_album_name TEXT;
    ALTER TABLE tracks ADD COLUMN tag_year INTEGER;
    UPDATE tracks SET tag_album_name = album_name WHERE tag_album_name IS NULL;
    UPDATE tracks SET tag_year = year WHERE tag_year IS NULL;
    CREATE TABLE metadata_state (
      track_id TEXT PRIMARY KEY,
      tag_album TEXT NOT NULL DEFAULT '',
      tag_year INTEGER NOT NULL DEFAULT 0,
      filled_album TEXT,
      filled_year INTEGER,
      chosen_album TEXT,
      chosen_album_over TEXT,
      chosen_year INTEGER,
      chosen_year_over INTEGER,
      online_album TEXT,
      online_year INTEGER,
      online_mbid TEXT,
      ambiguous INTEGER NOT NULL DEFAULT 0,
      checked INTEGER NOT NULL DEFAULT 0,
      artwork_filled INTEGER NOT NULL DEFAULT 0,
      cover_checked INTEGER NOT NULL DEFAULT 0,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE metadata_ignore (
      scope TEXT NOT NULL,
      scope_id TEXT NOT NULL,
      field TEXT NOT NULL,
      local_value TEXT NOT NULL,
      online_value TEXT NOT NULL,
      PRIMARY KEY (scope, scope_id, field, local_value, online_value)
    );
    CREATE TABLE catalog_release (
      mbid TEXT PRIMARY KEY,
      title TEXT NOT NULL,
      artist TEXT NOT NULL,
      year INTEGER NOT NULL DEFAULT 0,
      genre TEXT NOT NULL DEFAULT '',
      cover_path TEXT,
      tracks_json TEXT,
      updated_at INTEGER NOT NULL
    );
    CREATE TABLE catalog_shelf (
      shelf_key TEXT PRIMARY KEY,
      mbids_json TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    );
    """
}
