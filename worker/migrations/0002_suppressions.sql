-- Phone-based suppression survives contact deletion, editing and imports.
CREATE TABLE suppressions (
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  phone_number TEXT NOT NULL,
  created_at TEXT NOT NULL,
  PRIMARY KEY (user_id, phone_number)
);
CREATE TABLE suppression_events (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  phone_number TEXT NOT NULL,
  action TEXT NOT NULL CHECK (action IN ('suppressed', 'restored')),
  note TEXT NOT NULL,
  created_at TEXT NOT NULL
);
CREATE INDEX idx_suppression_events_user ON suppression_events(user_id, created_at DESC);

INSERT INTO suppressions (user_id, phone_number, created_at)
SELECT user_id, phone_number, updated_at FROM contacts WHERE opted_out = 1;
INSERT INTO suppression_events (id, user_id, phone_number, action, note, created_at)
SELECT lower(hex(randomblob(16))), user_id, phone_number, 'suppressed', 'Migrated existing contact opt-out', updated_at
FROM contacts WHERE opted_out = 1;

-- Keep the legacy contact flag consistent for existing clients and exports.
CREATE TRIGGER suppression_insert_contact AFTER INSERT ON suppressions BEGIN
  UPDATE contacts SET opted_out = 1 WHERE user_id = NEW.user_id AND phone_number = NEW.phone_number;
END;
CREATE TRIGGER suppression_delete_contact AFTER DELETE ON suppressions BEGIN
  UPDATE contacts SET opted_out = 0 WHERE user_id = OLD.user_id AND phone_number = OLD.phone_number;
END;
CREATE TRIGGER contact_insert_suppression AFTER INSERT ON contacts BEGIN
  UPDATE contacts SET opted_out = EXISTS(SELECT 1 FROM suppressions WHERE user_id = NEW.user_id AND phone_number = NEW.phone_number)
  WHERE id = NEW.id;
END;
CREATE TRIGGER contact_change_phone_suppression AFTER UPDATE OF phone_number ON contacts BEGIN
  UPDATE contacts SET opted_out = EXISTS(SELECT 1 FROM suppressions WHERE user_id = NEW.user_id AND phone_number = NEW.phone_number)
  WHERE id = NEW.id;
END;
