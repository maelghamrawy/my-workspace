-- Optional per-workspace alert button / push body text (Go API path).

ALTER TABLE workspaces
    ADD COLUMN IF NOT EXISTS alert_label TEXT;

ALTER TABLE workspaces
    DROP CONSTRAINT IF EXISTS workspaces_alert_label_len;

ALTER TABLE workspaces
    ADD CONSTRAINT workspaces_alert_label_len CHECK (
        alert_label IS NULL
        OR (
            char_length(trim(alert_label)) BETWEEN 1 AND 60
            AND alert_label = trim(alert_label)
        )
    );
