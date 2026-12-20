"""Verify legacy opt-outs and contact edits with the actual SQLite migrations."""
import pathlib
import sqlite3
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


class SuppressionMigrationTest(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(':memory:')
        self.db.executescript((ROOT / 'worker/migrations/0001_init.sql').read_text())
        self.db.execute("INSERT INTO users (id,email,email_lower,password_hash,password_salt,name,created_at,updated_at) VALUES ('u','a@x','a@x','h','s','name','now','now')")
        self.db.execute("INSERT INTO contacts (id,user_id,name,phone_number,opted_out,created_at,updated_at) VALUES ('c','u','name','+12025550170',1,'now','now')")
        self.db.executescript((ROOT / 'worker/migrations/0002_suppressions.sql').read_text())

    def tearDown(self):
        self.db.close()

    def test_backfill_and_audit(self):
        self.assertEqual(self.db.execute('SELECT user_id,phone_number FROM suppressions').fetchall(), [('u', '+12025550170')])
        self.assertEqual(self.db.execute('SELECT action FROM suppression_events').fetchall(), [('suppressed',)])

    def test_edit_delete_and_reimport(self):
        self.db.execute("UPDATE contacts SET phone_number='+12025550171' WHERE id='c'")
        self.assertEqual(self.db.execute("SELECT opted_out FROM contacts WHERE id='c'").fetchone(), (0,))
        self.db.execute("DELETE FROM contacts WHERE id='c'")
        self.db.execute("INSERT INTO contacts (id,user_id,name,phone_number,created_at,updated_at) VALUES ('d','u','name','+12025550170','now','now')")
        self.assertEqual(self.db.execute("SELECT opted_out FROM contacts WHERE id='d'").fetchone(), (1,))
        self.db.execute("DELETE FROM suppressions WHERE user_id='u' AND phone_number='+12025550170'")
        self.assertEqual(self.db.execute("SELECT opted_out FROM contacts WHERE id='d'").fetchone(), (0,))

    def test_account_deletion_cascades(self):
        self.db.execute("DELETE FROM users WHERE id='u'")
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM suppressions').fetchone(), (0,))
        self.assertEqual(self.db.execute('SELECT COUNT(*) FROM suppression_events').fetchone(), (0,))


if __name__ == '__main__':
    unittest.main()
